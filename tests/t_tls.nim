## The real transport over TLS (BearSSL) against tests/fake_apiserver.py, with certificates that
## tests/make_certs.py makes (it needs the `openssl` command).
import std/[net, os, osproc, sequtils, strutils]
import unittest2
import yyjson
import kubeclient

let work = getTempDir() / "kubeclient-t-tls"
let certs = work / "certs"
let tokenFile = work / "token"

proc run(cmd: string; args: seq[string]) =
  let p = startProcess(cmd, args = args, options = {poParentStreams, poUsePath})
  let code = p.waitForExit()
  p.close()
  doAssert code == 0, cmd & " " & args.join(" ") & " exited with " & $code

removeDir work
createDir work
writeFile(tokenFile, "good-1\n")
run("python3", @["-I", currentSourcePath().parentDir / "make_certs.py", certs])

type Fake = object
  p: Process
  port: string
  dir: string

var serial = 0

proc start(words: varargs[string]): Fake =
  inc serial
  result.dir = work / ("srv" & $serial)
  createDir result.dir
  var args = @["-I", currentSourcePath().parentDir / "fake_apiserver.py", result.dir / "port", result.dir / "seen"]
  for w in words: args.add w
  result.p = startProcess("python3", args = args, options = {poParentStreams, poUsePath})
  for _ in 1 .. 100:
    if fileExists(result.dir / "port"):
      result.port = readFile(result.dir / "port").strip()
      return
    sleep 50
  raise newException(IOError, "the fake server did not start: " & words.join(" "))

proc stop(f: Fake) =
  f.p.kill()
  discard f.p.waitForExit()
  f.p.close()

proc tlsWith(name: string): string = "tls=" & certs / name & ".pem," & certs / name & ".key"

proc cfg(url, caFile: string; timeoutMs = 0): ClusterConfig =
  result = devConfig(url, tokenFile)
  result.caFile = caFile
  result.timeoutMs = timeoutMs

proc names(c: Client): (ListResult, seq[string]) =
  var seen: seq[string]
  let r = c.listAll(Pods, proc(o: JsonVal) = (seen.add o["metadata"].getStr("name")), pageSize = 2)
  (r, seen)

const all = @["p1", "p2", "p3", "p4", "p5"]

suite "TLS: what must work":
  test "an IP address in the certificate, EC key: paged list, get, create":
    let f = start(tlsWith("server"))
    defer: f.stop()
    let c = newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem"))
    let (r, seen) = c.names()
    check r.ok and r.error == ""
    check seen == all
    check c.getObject(Pods, "ns", "p1").found
    check c.create(Secrets, "fresh", """{"a":1}""").outcome == oCreated
    check readFile(f.dir / "seen").splitLines()[0] == "Bearer good-1"

  test "a DNS name (localhost)":
    let f = start(tlsWith("server"))
    defer: f.stop()
    let (r, seen) = newClient(cfg("https://localhost:" & f.port, certs / "ca.pem")).names()
    check r.ok and seen == all

  test "an RSA key":
    let f = start(tlsWith("rsa"))
    defer: f.stop()
    let (r, seen) = newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem")).names()
    check r.ok and seen == all

  test "chunked answers":
    let f = start(tlsWith("server"), "chunked")
    defer: f.stop()
    let c = newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem"))
    let (r, seen) = c.names()
    check r.ok and seen == all
    let g = c.getObject(Pods, "ns", "p3")
    check g.found and g.body == """{"metadata": {"name": "p3"}}"""

  test "a bundle with several CAs and a private key between them":
    let f = start(tlsWith("server"))
    defer: f.stop()
    let (r, seen) = newClient(cfg("https://127.0.0.1:" & f.port, certs / "bundle.pem")).names()
    check r.ok and seen == all

  test "TLS 1.3 when the server has it, and the next connection resumes the session":
    let f = start(tlsWith("server"))
    defer: f.stop()
    let c = newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem"))
    for _ in 1 .. 3:
      check c.getObject(Pods, "ns", "p1").found
    check readFile(f.dir / "seen.tls").splitLines()[0 .. 2] == @["TLSv1.3 False", "TLSv1.3 True", "TLSv1.3 True"]

  test "a server with TLS 1.3 only":
    let f = start(tlsWith("server"), "tls13")
    defer: f.stop()
    check newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem")).getObject(Pods, "ns", "p1").found
    check readFile(f.dir / "seen.tls").splitLines()[0] == "TLSv1.3 False"

  test "a server with TLS 1.2 only":
    # (Python's server does not resume a TLS 1.2 session here: http.server closes without an
    # SSL_shutdown, and OpenSSL then drops the session from its cache. That is the server's doing.)
    let f = start(tlsWith("server"), "tls12")
    defer: f.stop()
    let c = newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem"))
    check c.getObject(Pods, "ns", "p1").found
    check c.getObject(Pods, "ns", "p2").found
    check readFile(f.dir / "seen.tls").splitLines()[0 .. 1].mapIt(it.split()[0]) == @["TLSv1.2", "TLSv1.2"]

  test "IPv6 (::1)":
    let f = start(tlsWith("server"), "bindv6")
    defer: f.stop()
    let (r, seen) = newClient(cfg("https://[::1]:" & f.port, certs / "ca.pem")).names()
    check r.ok and r.error == ""
    check seen == all

  test "no CA file: SSL_CERT_FILE is the bundle":
    let f = start(tlsWith("server"))
    defer: f.stop()
    putEnv("SSL_CERT_FILE", certs / "ca.pem")
    defer: delEnv("SSL_CERT_FILE")
    let (r, seen) = newClient(cfg("https://127.0.0.1:" & f.port, "")).names()
    check r.ok and seen == all

suite "TLS: what must fail":
  test "a server signed by another CA":
    let f = start(tlsWith("server"))
    defer: f.stop()
    let g = newClient(cfg("https://127.0.0.1:" & f.port, certs / "other-ca.pem")).getObject(Pods, "ns", "p1")
    check not g.found
    check "not signed by a trusted CA" in g.error

  test "the system bundle does not trust a private CA":
    let f = start(tlsWith("server"))
    defer: f.stop()
    putEnv("SSL_CERT_FILE", certs / "other-ca.pem")
    defer: delEnv("SSL_CERT_FILE")
    let g = newClient(cfg("https://127.0.0.1:" & f.port, "")).getObject(Pods, "ns", "p1")
    check "not signed by a trusted CA" in g.error

  test "an IP address that the certificate does not name":
    let f = start(tlsWith("noip"))
    defer: f.stop()
    let g = newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem")).getObject(Pods, "ns", "p1")
    check not g.found
    check "server name does not match" in g.error
    # the same certificate is good for the name it has
    check newClient(cfg("https://localhost:" & f.port, certs / "ca.pem")).getObject(Pods, "ns", "p1").found

  test "an expired certificate":
    let f = start(tlsWith("expired"))
    defer: f.stop()
    let g = newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem")).getObject(Pods, "ns", "p1")
    check "expired" in g.error

  test "an answer cut short in the body, without a TLS close":
    let f = start(tlsWith("server"), "shortbody")
    defer: f.stop()
    let (r, _) = newClient(cfg("https://127.0.0.1:" & f.port, certs / "ca.pem")).names()
    check not r.ok
    check "cut short" in r.error

  test "an answer cut short in the body, plain HTTP":
    let f = start("shortbody")
    defer: f.stop()
    let (r, _) = newClient(devConfig("http://127.0.0.1:" & f.port, tokenFile)).names()
    check not r.ok
    check "cut short" in r.error

  test "a server that accepts and says nothing: the timeout holds":
    let s = newSocket()
    defer: s.close()
    s.bindAddr(Port(0), "127.0.0.1")
    s.listen()
    let port = $s.getLocalAddr()[1]
    let c = newClient(cfg("https://127.0.0.1:" & port, certs / "ca.pem", timeoutMs = 300))
    let g = c.getObject(Pods, "ns", "p1")
    check "timed out after 300 ms" in g.error

  test "a CA file that is missing, or has no certificate, is a KubeError at newClient":
    expect KubeError:
      discard newClient(cfg("https://127.0.0.1:1", work / "nothing.pem"))
    expect KubeError:
      discard newClient(cfg("https://127.0.0.1:1", certs / "ca.key"))
    writeFile(work / "bad.pem", "-----BEGIN CERTIFICATE-----\nnot base64 !!\n-----END CERTIFICATE-----\n")
    expect KubeError:
      discard newClient(cfg("https://127.0.0.1:1", work / "bad.pem"))

suite "the TLS context goes with the client":
  test "a context is made for an https client and destroyed when the client is dropped":
    let before = tlsContextsInUse()
    block:
      var clients: seq[Client]
      for i in 1 .. 20:
        clients.add newClient(cfg("https://127.0.0.1:1", certs / "bundle.pem"))
      check tlsContextsInUse() == before + 20
    check tlsContextsInUse() == before

  test "an http client has none":
    let before = tlsContextsInUse()
    let c = newClient(devConfig("http://127.0.0.1:1", ""))
    check tlsContextsInUse() == before
    discard c
