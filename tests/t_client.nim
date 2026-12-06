import std/[httpclient, strutils, tables]
import unittest2
import yyjson
import kubeclient

type Seen = ref object
  calls: seq[string]     ## "GET /path?query"
  bodies: seq[string]

proc fake(seen: Seen; answers: Table[string, HttpResult]): Transport =
  ## answers are keyed by "METHOD url-without-host"; a key that is a prefix match is not used
  result = proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.} =
    {.cast(gcsafe).}:
      let key = $meth & " " & url["http://k".len .. ^1]
      seen.calls.add key
      seen.bodies.add body
      if key notin answers:
        return HttpResult(code: 500, body: """{"message":"unexpected """ & key & """"}""")
      answers[key]

proc page(names: seq[string]; cont = ""): string =
  var items: seq[string]
  for n in names:
    items.add """{"metadata":{"name":"""" & n & """"}}"""
  """{"metadata":{"continue":"""" & cont & """"},"items":[""" & items.join(",") & "]}"

suite "listAll":
  test "reads every page and passes the continue token":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "GET /api/v1/pods?limit=2": HttpResult(code: 200, body: page(@["a", "b"], "T1")),
      "GET /api/v1/pods?limit=2&continue=T1": HttpResult(code: 200, body: page(@["c", "d"], "T 2")),
      "GET /api/v1/pods?limit=2&continue=T+2": HttpResult(code: 200, body: page(@["e"]))
      }.toTable))
    var names: seq[string]
    let r = c.listAll(Pods, proc(o: JsonVal) = (names.add o["metadata"].getStr("name")), pageSize = 2)
    check r.ok
    check r.objects == 5
    check names == @["a", "b", "c", "d", "e"]

  test "a failure on page two: not ok, the first page was seen":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "GET /apis/batch/v1/cronjobs?limit=2": HttpResult(code: 200, body: page(@["a", "b"], "T1")),
      "GET /apis/batch/v1/cronjobs?limit=2&continue=T1": HttpResult(code: 410,
        body: """{"kind":"Status","message":"The provided continue parameter is too old"}""")
      }.toTable))
    var n = 0
    let r = c.listAll(CronJobs, proc(o: JsonVal) = (inc n), pageSize = 2)
    check not r.ok
    check n == 2
    check "too old" in r.error
    check "/apis/batch/v1/cronjobs" in r.error

  test "namespace and selectors":
    let seen = Seen()
    let c = newClient("http://k/", fake(seen, {
      "GET /api/v1/namespaces/ci/pods?limit=200&labelSelector=app%3Dx": HttpResult(code: 200, body: page(@[]))
      }.toTable))
    let r = c.listAll(Pods, proc(o: JsonVal) = discard, namespace = "ci", labelSelector = "app=x")
    check r.ok
    check r.objects == 0

  test "a transport that raises is an error, not a crash":
    let c = newClient("http://k", proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.} =
      raise newException(IOError, "connection refused"))
    let r = c.listAll(Pods, proc(o: JsonVal) = discard)
    check not r.ok
    check r.error == "connection refused"

  test "an answer that is not JSON is an error":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "GET /api/v1/pods?limit=200": HttpResult(code: 200, body: "<html>")}.toTable))
    let r = c.listAll(Pods, proc(o: JsonVal) = discard)
    check not r.ok
    check r.error.startsWith("bad JSON")

suite "get, create, remove":
  test "get: found, absent, failed":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "GET /api/v1/namespaces/a/pods/x": HttpResult(code: 200, body: """{"a":1}"""),
      "GET /api/v1/namespaces/a/pods/y": HttpResult(code: 404, body: ""),
      "GET /api/v1/namespaces/a/pods/z": HttpResult(code: 403,
        body: """{"message":"pods \"z\" is forbidden"}""")}.toTable))
    check c.getObject(Pods, "a", "x").found
    let y = c.getObject(Pods, "a", "y")
    check not y.found and y.error == ""
    let z = c.getObject(Pods, "a", "z")
    check not z.found and "forbidden" in z.error

  test "create: created, exists, failed; the body is sent as it is":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "POST /api/v1/namespaces/a/secrets": HttpResult(code: 201, body: "{}"),
      "POST /api/v1/namespaces/b/secrets": HttpResult(code: 409, body: """{"message":"exists"}"""),
      "POST /api/v1/namespaces/c/secrets": HttpResult(code: 422, body: """{"message":"invalid"}""")}.toTable))
    check c.create(Secrets, "a", """{"k":1}""").outcome == oCreated
    check seen.bodies[0] == """{"k":1}"""
    check c.create(Secrets, "b", "{}").outcome == oExists
    let r = c.create(Secrets, "c", "{}")
    check r.outcome == oFailed and r.detail == "invalid" and r.code == 422

  test "remove: deleted, absent, failed":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "DELETE /api/v1/namespaces/a/secrets/x": HttpResult(code: 200, body: "{}"),
      "DELETE /api/v1/namespaces/a/secrets/y": HttpResult(code: 404, body: ""),
      "DELETE /api/v1/namespaces/a/secrets/z": HttpResult(code: 500, body: "boom")}.toTable))
    check c.remove(Secrets, "a", "x").outcome == oDeleted
    check c.remove(Secrets, "a", "y").outcome == oAbsent
    let z = c.remove(Secrets, "a", "z")
    check z.outcome == oFailed and z.detail == "HTTP 500"

  test "statusMessage falls back to the code":
    check statusMessage("", 502) == "HTTP 502"
    check statusMessage("""{"kind":"Status"}""", 400) == "HTTP 400"
    check statusMessage("""{"message":"m"}""", 400) == "m"
