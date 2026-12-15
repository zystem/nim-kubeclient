## The real transport against tests/fake_apiserver.py (HTTP, no TLS).
import std/[os, osproc, strutils]
import unittest2
import yyjson
import kubeclient

let work = getTempDir() / "kubeclient-t-http"
let tokenFile = work / "token"
let portFile = work / "port"
let seenFile = work / "seen"
var server: Process

proc startServer(mode = "") =
  removeDir work
  createDir work
  writeFile(tokenFile, "good-1\n")
  var args = @["-I", currentSourcePath().parentDir / "fake_apiserver.py", portFile, seenFile]
  if mode.len > 0:
    args.add mode
  server = startProcess("python3", args = args, options = {poParentStreams, poUsePath})
  for _ in 1 .. 100:
    if fileExists(portFile): return
    sleep 50
  raise newException(IOError, "the fake server did not start")

proc stopServer() =
  if server != nil:
    server.kill()
    discard server.waitForExit()
    server = nil
  removeDir work

suite "http":
  setup:
    if server == nil: startServer()
  suiteTeardown:
    stopServer()

  test "paged list, with the token":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    var names: seq[string]
    let r = c.listAll(Pods, proc(o: JsonVal) = (names.add o["metadata"].getStr("name")), pageSize = 2)
    check r.ok
    check names == @["p1", "p2", "p3", "p4", "p5"]

  test "the token is read again for every request":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    writeFile(seenFile, "")
    check c.getObject(Pods, "ns", "p1").found
    writeFile(tokenFile, "good-2\n")
    check c.getObject(Pods, "ns", "p2").found
    check readFile(seenFile).splitLines()[0 .. 1] == @["Bearer good-1", "Bearer good-2"]

  test "401 is an error that says why":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), ""))
    let r = c.getObject(Pods, "ns", "p1")
    check not r.found
    check r.error == "Unauthorized"

  test "create and remove":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    check c.create(Secrets, "fresh", """{"a":1}""").outcome == oCreated
    check c.create(Secrets, "dup", """{"a":1}""").outcome == oExists
    check c.remove(Secrets, "ns", "there").outcome == oDeleted
    check c.remove(Secrets, "ns", "gone-1").outcome == oAbsent

  test "replace: replaced, conflict, absent":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    check c.replace(ConfigMaps, "ns", "cm", """{"metadata":{"resourceVersion":"7"}}""").outcome == oReplaced
    let conflict = c.replace(ConfigMaps, "ns", "cm", """{"metadata":{"resourceVersion":"old"}}""")
    check conflict.outcome == oConflict and conflict.reason == "Conflict"
    check c.replace(ConfigMaps, "ns", "gone-1", "{}").outcome == oAbsent

  test "patch: the merge patch type, patched, conflict, absent, invalid":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    check c.patch(ConfigMaps, "ns", "cm", """{"data":{"a":"1"}}""").outcome == oPatched
    check readFile(seenFile & ".req").strip() == "PATCH /api/v1/namespaces/ns/configmaps/cm"
    check readFile(seenFile & ".ct").strip() == "application/merge-patch+json"
    check readFile(seenFile & ".body") == """{"data":{"a":"1"}}"""
    let conflict = c.patch(ConfigMaps, "ns", "cm", """{"metadata":{"resourceVersion":"old"}}""")
    check conflict.outcome == oConflict and conflict.reason == "Conflict"
    check c.patch(ConfigMaps, "ns", "gone-1", "{}").outcome == oAbsent
    let bad = c.patch(ConfigMaps, "ns", "bad-1", "{}")
    check bad.outcome == oFailed and bad.code == 422 and bad.reason == "Invalid"

  test "apply: the apply patch type, the field manager, created, changed, conflict, force":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    let obj = """{"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"cm","namespace":"ns"},"data":{"a":"1"}}"""
    let changed = c.apply(ConfigMaps, "ns", "cm", obj, "my prog")
    check changed.outcome == oApplied and changed.code == 200
    check readFile(seenFile & ".req").strip() == "PATCH /api/v1/namespaces/ns/configmaps/cm?fieldManager=my+prog"
    check readFile(seenFile & ".ct").strip() == "application/apply-patch+yaml"
    check readFile(seenFile & ".body") == obj
    let made = c.apply(ConfigMaps, "ns", "new-1", obj, "prog")
    check made.outcome == oApplied and made.code == 201
    let conflict = c.apply(ConfigMaps, "ns", "owned-1", obj, "prog")
    check conflict.outcome == oConflict and conflict.reason == "Conflict" and ".data.a" in conflict.detail
    check c.apply(ConfigMaps, "ns", "owned-1", obj, "prog", force = true).outcome == oApplied
    check readFile(seenFile & ".req").strip() == "PATCH /api/v1/namespaces/ns/configmaps/owned-1?fieldManager=prog&force=true"

  test "delete options reach the server":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    check c.remove(Pods, "ns", "p1", gracePeriodSeconds = 0, propagationPolicy = "Background").outcome == oDeleted
    check readFile(seenFile & ".req").strip() == "DELETE /api/v1/namespaces/ns/pods/p1?gracePeriodSeconds=0&propagationPolicy=Background"

  test "the log is text, tailLines and limitBytes are honoured, a missing container is a 400":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    let r = c.podLog("ns", "p1", tailLines = 3)
    check r.found and r.body == "line 8\nline 9\nline 10\n"
    check c.podLog("ns", "p1", tailLines = -1).body.splitLines().len == 11   # 10 lines and the empty one after the last
    check c.podLog("ns", "p1", tailLines = -1, limitBytes = 6).body == "line 1"
    check not c.podLog("ns", "nope").found
    let multi = c.podLog("ns", "multi")
    check not multi.found and multi.reason == "BadRequest" and "container name" in multi.error
    check c.podLog("ns", "multi", container = "a").found

  test "a server that is not there is an error, after one retry":
    let c = newClient(devConfig("http://127.0.0.1:1", ""))
    let r = c.getObject(Pods, "ns", "p1")
    check not r.found
    check r.error.len > 0

suite "a server that closes the connection after every answer":
  # Nim 2.2's std/net `send` loops for ever when it writes the body of a request
  # to a connection that the server has closed (fixed in 2.4): every request
  # must therefore use a connection of its own. Before that change this suite
  # hung on Nim 2.2 and the CI job ran into its time limit.
  setup:
    if server == nil: startServer("close")   # the suite above has stopped its server
  suiteTeardown:
    stopServer()

  test "many calls with a body, one after the other":
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    for i in 1 .. 20:
      check c.create(Secrets, "fresh", """{"a":1}""").outcome == oCreated
      check c.getObject(Pods, "ns", "p1").found
    var n = 0
    let r = c.listAll(Pods, proc(o: JsonVal) = (inc n), pageSize = 2)
    check r.ok and n == 5

suite "a server that cuts its answer short":
  # std/httpclient indexes the parts of the status line: an answer that is not whole is an IndexDefect, which would end the program of the caller.
  setup:
    if server == nil: startServer("cutshort")
  suiteTeardown:
    stopServer()

  test "it is a failed call, not a Defect":
    # a Defect that reaches the test is reported by unittest2 as a passed test with the rest of the body skipped, so it is caught here and checked
    let c = newClient(devConfig("http://127.0.0.1:" & readFile(portFile).strip(), tokenFile))
    var defect = ""
    var g: GetResult
    var l: ListResult
    try:
      g = c.getObject(Pods, "ns", "p1")
      l = c.listAll(Pods, proc(o: JsonVal) = discard, pageSize = 2)
    except Defect as e:
      defect = e.msg
    check defect == ""
    check not g.found and "cut short" in g.error
    check not l.ok and "cut short" in l.error
