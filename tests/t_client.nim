import std/[httpcore, strutils, tables]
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

suite "reason of a Status":
  test "statusInfo reads code, reason and message":
    let st = statusInfo("""{"kind":"Status","reason":"Forbidden","message":"no"}""", 403)
    check st.code == 403 and st.reason == "Forbidden" and st.message == "no"

  test "an answer that is not a Status has no reason and the message HTTP <code>":
    let st = statusInfo("<html>", 502)
    check st.reason == "" and st.message == "HTTP 502"

  test "the reason is on every kind of result":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "GET /api/v1/pods?limit=200": HttpResult(code: 403, body: """{"reason":"Forbidden","message":"f"}"""),
      "GET /api/v1/namespaces/a/pods/x": HttpResult(code: 401, body: """{"reason":"Unauthorized","message":"u"}"""),
      "POST /api/v1/namespaces/a/secrets": HttpResult(code: 409, body: """{"reason":"AlreadyExists","message":"e"}"""),
      "POST /api/v1/namespaces/b/secrets": HttpResult(code: 422, body: """{"reason":"Invalid","message":"i"}"""),
      "DELETE /api/v1/namespaces/a/secrets/y": HttpResult(code: 404, body: """{"reason":"NotFound","message":"n"}""")}.toTable))
    check c.listAll(Pods, proc(o: JsonVal) = discard).reason == "Forbidden"
    check c.getObject(Pods, "a", "x").reason == "Unauthorized"
    check c.create(Secrets, "a", "{}").reason == "AlreadyExists"
    check c.create(Secrets, "b", "{}").reason == "Invalid"
    check c.remove(Secrets, "a", "y").reason == "NotFound"

suite "replace":
  test "replaced, conflict, absent, failed; the body is sent as it is":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "PUT /api/v1/namespaces/a/configmaps/ok": HttpResult(code: 200, body: "{}"),
      "PUT /api/v1/namespaces/a/configmaps/old": HttpResult(code: 409,
        body: """{"reason":"Conflict","message":"the object has been modified"}"""),
      "PUT /api/v1/namespaces/a/configmaps/gone": HttpResult(code: 404, body: """{"reason":"NotFound"}"""),
      "PUT /api/v1/namespaces/a/configmaps/bad": HttpResult(code: 422,
        body: """{"reason":"Invalid","message":"data too big"}""")}.toTable))
    check c.replace(ConfigMaps, "a", "ok", """{"x":1}""").outcome == oReplaced
    check seen.bodies[0] == """{"x":1}"""
    let conflict = c.replace(ConfigMaps, "a", "old", "{}")
    check conflict.outcome == oConflict and conflict.reason == "Conflict" and "modified" in conflict.detail
    check c.replace(ConfigMaps, "a", "gone", "{}").outcome == oAbsent
    let bad = c.replace(ConfigMaps, "a", "bad", "{}")
    check bad.outcome == oFailed and bad.reason == "Invalid" and bad.detail == "data too big"

  test "a bad name is refused, not sent":
    let c = newClient("http://k", proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.} =
      raise newException(IOError, "must not be called"))
    expect ValueError: discard c.replace(ConfigMaps, "a", "A/b", "{}")
    expect ValueError: discard c.getObject(Pods, "a", "A/b")
    expect ValueError: discard c.create(Secrets, "../b", "{}")
    expect ValueError: discard c.remove(Pods, "a", "A/b")

suite "remove options":
  test "grace period and propagation go in the query":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "DELETE /api/v1/namespaces/a/pods/x": HttpResult(code: 200, body: "{}"),
      "DELETE /api/v1/namespaces/a/pods/x?gracePeriodSeconds=0": HttpResult(code: 200, body: "{}"),
      "DELETE /api/v1/namespaces/a/pods/x?gracePeriodSeconds=30&propagationPolicy=Foreground": HttpResult(code: 202, body: "{}"),
      "DELETE /api/v1/namespaces/a/pods/x?propagationPolicy=Background": HttpResult(code: 200, body: "{}")}.toTable))
    check c.remove(Pods, "a", "x").outcome == oDeleted
    check c.remove(Pods, "a", "x", gracePeriodSeconds = 0).outcome == oDeleted
    check c.remove(Pods, "a", "x", gracePeriodSeconds = 30, propagationPolicy = "Foreground").outcome == oDeleted
    check c.remove(Pods, "a", "x", propagationPolicy = "Background").outcome == oDeleted
    check seen.calls.len == 4

  test "values that the server does not know are refused, not sent":
    let c = newClient("http://k", proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.} =
      raise newException(IOError, "must not be called"))
    expect ValueError: discard c.remove(Pods, "a", "x", gracePeriodSeconds = -2)
    expect ValueError: discard c.remove(Pods, "a", "x", propagationPolicy = "Later")

suite "log of a Pod":
  test "the text comes back as it is, with the query":
    let seen = Seen()
    let c = newClient("http://k", fake(seen, {
      "GET /api/v1/namespaces/a/pods/p/log?tailLines=40": HttpResult(code: 200, body: "a\nb\n"),
      "GET /api/v1/namespaces/a/pods/p/log?container=main&tailLines=5&limitBytes=100&previous=true&timestamps=true":
        HttpResult(code: 200, body: "x"),
      "GET /api/v1/namespaces/a/pods/p/log": HttpResult(code: 200, body: "whole"),
      "GET /api/v1/namespaces/a/pods/q/log?tailLines=40": HttpResult(code: 404, body: """{"reason":"NotFound"}"""),
      "GET /api/v1/namespaces/a/pods/m/log?tailLines=40": HttpResult(code: 400,
        body: """{"reason":"BadRequest","message":"a container name must be specified"}""")}.toTable))
    let r = c.podLog("a", "p")
    check r.found and r.body == "a\nb\n"
    check c.podLog("a", "p", container = "main", tailLines = 5, limitBytes = 100, previous = true, timestamps = true).body == "x"
    check c.podLog("a", "p", tailLines = -1).body == "whole"
    let q = c.podLog("a", "q")
    check not q.found and q.error == "" and q.reason == "NotFound"
    let m = c.podLog("a", "m")
    check not m.found and m.reason == "BadRequest" and "container name" in m.error

  test "bad input is refused, not sent":
    let c = newClient("http://k", proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.} =
      raise newException(IOError, "must not be called"))
    expect ValueError: discard c.podLog("a", "p", container = "a/b")
    expect ValueError: discard c.podLog("a", "p", tailLines = -2)
    expect ValueError: discard c.podLog("a", "p", limitBytes = -1)
    expect ValueError: discard c.podLog("a", "../p")

type TypedSeen = ref object
  calls: seq[string]
  types: seq[string]
  bodies: seq[string]

proc typedFake(seen: TypedSeen; code: int; body = "{}"): TypedTransport =
  result = proc(meth: HttpMethod; url, reqBody, contentType: string): HttpResult {.gcsafe.} =
    {.cast(gcsafe).}:
      seen.calls.add $meth & " " & url["http://k".len .. ^1]
      seen.types.add contentType
      seen.bodies.add reqBody
      HttpResult(code: code, body: body)

suite "patch":
  test "a merge patch: the type, the path and the body as they are; the outcomes":
    let seen = TypedSeen()
    var c = newClient("http://k", typedFake(seen, 200))
    check c.patch(ConfigMaps, "a", "cm", """{"data":{"x":null}}""").outcome == oPatched
    check seen.calls == @["PATCH /api/v1/namespaces/a/configmaps/cm"]
    check seen.types == @["application/merge-patch+json"]
    check seen.bodies == @["""{"data":{"x":null}}"""]
    c = newClient("http://k", typedFake(seen, 409, """{"kind":"Status","reason":"Conflict","message":"changed"}"""))
    let conflict = c.patch(ConfigMaps, "a", "cm", "{}")
    check conflict.outcome == oConflict and conflict.detail == "changed" and conflict.reason == "Conflict"
    check newClient("http://k", typedFake(seen, 404)).patch(ConfigMaps, "a", "cm", "{}").outcome == oAbsent
    let unsupported = newClient("http://k", typedFake(seen, 415, """{"message":"unsupported media type"}""")).patch(
      ConfigMaps, "a", "cm", "{}")
    check unsupported.outcome == oFailed and unsupported.detail == "unsupported media type"
    expect ValueError: discard c.patch(ConfigMaps, "a", "A/b", "{}")
    expect ValueError: discard c.patch(ConfigMaps, "", "cm", "{}")

  test "a failure of the transport is an oFailed result":
    let c = newClient("http://k", proc(meth: HttpMethod; url, body, contentType: string): HttpResult {.gcsafe.} =
      raise newException(IOError, "connection reset"))
    let r = c.patch(ConfigMaps, "a", "cm", "{}")
    check r.outcome == oFailed and r.detail == "connection reset"
    check c.apply(ConfigMaps, "a", "cm", "{}", "prog").outcome == oFailed

suite "apply":
  test "the apply type, the field manager and force in the query":
    let seen = TypedSeen()
    let c = newClient("http://k", typedFake(seen, 201))
    let r = c.apply(Deployments, "a", "d", """{"kind":"Deployment"}""", "my/prog")
    check r.outcome == oApplied and r.code == 201
    check c.apply(Deployments, "a", "d", "{}", "prog", force = true).outcome == oApplied
    check seen.calls == @["PATCH /apis/apps/v1/namespaces/a/deployments/d?fieldManager=my%2Fprog",
                          "PATCH /apis/apps/v1/namespaces/a/deployments/d?fieldManager=prog&force=true"]
    check seen.types == @["application/apply-patch+yaml", "application/apply-patch+yaml"]

  test "a conflict names the fields; 404 is absent; a bad field manager sends nothing":
    let seen = TypedSeen()
    let conflict = newClient("http://k", typedFake(seen, 409,
      """{"kind":"Status","reason":"Conflict","message":"Apply failed with 1 conflict: .data.a"}""")).apply(
      ConfigMaps, "a", "cm", "{}", "prog")
    check conflict.outcome == oConflict and ".data.a" in conflict.detail
    check newClient("http://k", typedFake(seen, 404)).apply(ConfigMaps, "a", "cm", "{}", "prog").outcome == oAbsent
    let before = seen.calls.len
    let c = newClient("http://k", typedFake(seen, 200))
    expect ValueError: discard c.apply(ConfigMaps, "a", "cm", "{}", "")
    expect ValueError: discard c.apply(ConfigMaps, "a", "cm", "{}", repeat('x', 129))
    expect ValueError: discard c.apply(ConfigMaps, "a", "cm", "{}", "a\nb")
    expect ValueError: discard c.apply(ConfigMaps, "a", "A/b", "{}", "prog")
    check seen.calls.len == before
