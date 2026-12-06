## Calls on the API: paged list, get, create, delete.

import std/[httpclient, strutils]
import yyjson
import ./[types, config, paths, transport]

type
  Client* = object
    apiBase: string
    send: Transport

  ListResult* = object
    ok*: bool          ## false: the list is incomplete, do not trust what was seen
    objects*: int      ## how many items the callback saw
    error*: string

  GetResult* = object
    found*: bool
    body*: string      ## the JSON of the object when found
    error*: string     ## set when the call failed; not set for "not found"

  Outcome* = enum
    oCreated, oExists, oDeleted, oAbsent, oFailed

  WriteResult* = object
    outcome*: Outcome
    code*: int
    detail*: string    ## the message of the server when it failed

const DefaultPageSize* = 200

proc newClient*(cfg: ClusterConfig): Client =
  Client(apiBase: cfg.apiBase.strip(chars = {'/'}), send: newTransport(cfg))

proc newClient*(apiBase: string; send: Transport): Client =
  ## For tests: any `Transport` in place of the network.
  Client(apiBase: apiBase.strip(chars = {'/'}), send: send)

proc statusMessage*(body: string; code: int): string =
  ## A failed call answers with a Status object; its `message` is what a
  ## person needs.
  try:
    var doc = readJson(body)
    defer: doc.close()
    let m = doc.root().getStr("message")
    if m.len > 0:
      return m
  except CatchableError:
    discard
  "HTTP " & $code

proc listAll*(c: Client; r: Resource; onItem: proc(item: JsonVal) {.closure.};
    namespace = ""; labelSelector = ""; fieldSelector = "";
    pageSize = DefaultPageSize): ListResult =
  ## Reads every page and calls `onItem` for each object. The JsonVal is valid
  ## only during the call: copy what you need. On an error the callback has
  ## already seen the earlier pages, and `ok` is false. A continue token that
  ## expired (HTTP 410) is such an error: start the list again.
  let base = c.apiBase & collectionPath(r, namespace)
  var cont = ""
  while true:
    var resp: HttpResult
    try:
      resp = c.send(HttpGet, base & listQuery(pageSize, cont, labelSelector, fieldSelector), "")
    except CatchableError as e:
      result.error = e.msg
      return
    if resp.code != 200:
      result.error = statusMessage(resp.body, resp.code) & " (" & collectionPath(r, namespace) & ")"
      return
    try:
      var doc = readJson(resp.body)
      defer: doc.close()
      let root = doc.root()
      let items = root["items"]
      if items.isArray:
        for obj in items.items:
          inc result.objects
          onItem(obj)
      cont = root["metadata"].getStr("continue")
    except CatchableError as e:
      result.error = "bad JSON from " & collectionPath(r, namespace) & ": " & e.msg
      return
    if cont.len == 0:
      result.ok = true
      return

proc getObject*(c: Client; r: Resource; namespace, name: string): GetResult =
  var resp: HttpResult
  try:
    resp = c.send(HttpGet, c.apiBase & objectPath(r, namespace, name), "")
  except CatchableError as e:
    result.error = e.msg
    return
  case resp.code
  of 200:
    result.found = true
    result.body = resp.body
  of 404:
    discard
  else:
    result.error = statusMessage(resp.body, resp.code)

proc create*(c: Client; r: Resource; namespace, json: string): WriteResult =
  ## 201 is created; 409 (AlreadyExists) is `oExists`, which is as good for a
  ## program that creates again after a retry.
  var resp: HttpResult
  try:
    resp = c.send(HttpPost, c.apiBase & collectionPath(r, namespace), json)
  except CatchableError as e:
    return WriteResult(outcome: oFailed, detail: e.msg)
  result.code = resp.code
  case resp.code
  of 200, 201, 202: result.outcome = oCreated
  of 409: result.outcome = oExists
  else:
    result.outcome = oFailed
    result.detail = statusMessage(resp.body, resp.code)

proc remove*(c: Client; r: Resource; namespace, name: string): WriteResult =
  ## 404 is `oAbsent`: the object is gone, which is what was wanted.
  var resp: HttpResult
  try:
    resp = c.send(HttpDelete, c.apiBase & objectPath(r, namespace, name), "")
  except CatchableError as e:
    return WriteResult(outcome: oFailed, detail: e.msg)
  result.code = resp.code
  case resp.code
  of 200, 202: result.outcome = oDeleted
  of 404: result.outcome = oAbsent
  else:
    result.outcome = oFailed
    result.detail = statusMessage(resp.body, resp.code)
