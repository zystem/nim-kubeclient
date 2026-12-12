## Several threads, each with a client of its own, over TLS against tests/fake_apiserver.py
## (certificates from tests/make_certs.py). Meant for `nimble tsan`: a data race in the transport,
## the TLS layer or the counter of contexts shows up there. A client is not shared between threads
## (a `ref` under `--mm:orc` is not safe to share), so each thread makes its own.
import std/[os, osproc, strutils]
import unittest2
import yyjson
import kubeclient

const
  threadCount = 4
  rounds = 15

let work = getTempDir() / "kubeclient-t-threads"
let certs = work / "certs"
let tokenFile = work / "token"

removeDir work
createDir work
writeFile(tokenFile, "good-1\n")
block:
  let p = startProcess("python3", args = @["-I", currentSourcePath().parentDir / "make_certs.py", certs],
                       options = {poParentStreams, poUsePath})
  doAssert p.waitForExit() == 0, "make_certs.py failed"
  p.close()

type Job = object
  url, ca: string
  failures: ptr int   # one slot for each thread, so no two threads write the same one

proc worker(j: Job) {.thread.} =
  {.cast(gcsafe).}:
    var cfg = devConfig(j.url, tokenFile)
    cfg.caFile = j.ca
    let c = newClient(cfg)
    for _ in 1 .. rounds:
      var n = 0
      proc count(o: JsonVal) = inc n
      let r = c.listAll(Pods, count, pageSize = 2)
      if not (r.ok and n == 5) or not c.getObject(Pods, "ns", "p1").found:
        inc j.failures[]

proc runThreads(words: varargs[string]): (int, int) =
  ## Starts the fake server with `words`, runs the threads against it, returns (failures, contexts left).
  let dir = work / ("srv" & words.join("_"))
  createDir dir
  var args = @["-I", currentSourcePath().parentDir / "fake_apiserver.py", dir / "port", dir / "seen"]
  for w in words: args.add w
  let srv = startProcess("python3", args = args, options = {poParentStreams, poUsePath})
  defer:
    srv.kill()
    discard srv.waitForExit()
    srv.close()
  for _ in 1 .. 100:
    if fileExists(dir / "port"): break
    sleep 50
  let port = readFile(dir / "port").strip()
  var failures: array[threadCount, int]
  var ts: array[threadCount, Thread[Job]]
  for i in 0 ..< threadCount:
    createThread(ts[i], worker, Job(url: "https://127.0.0.1:" & port, ca: certs / "ca.pem", failures: addr failures[i]))
  joinThreads(ts)
  for f in failures: result[0] += f
  result[1] = tlsContextsInUse()

suite "threads, a client for each":
  test "TLS 1.3 (sessions are resumed)":
    let (failures, left) = runThreads("tls=" & certs / "server.pem" & "," & certs / "server.key", "tls13")
    check failures == 0
    check left == 0
  test "TLS 1.2":
    let (failures, left) = runThreads("tls=" & certs / "server.pem" & "," & certs / "server.key", "tls12")
    check failures == 0
    check left == 0
