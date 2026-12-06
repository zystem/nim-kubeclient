## Calls on the API: paged list, get, create, replace, delete, and the log of a Pod.

import std/[httpclient, strutils, uri]
import yyjson
import ./[types, config, paths, transport]

type
  Client* = object
    apiBase: string
    send: Transport

  StatusInfo* = object
    code*: int         ## the HTTP code
    reason*: string    ## `reason` of the Status object: "AlreadyExists", "NotFound", "Forbidden", "Conflict", "Invalid", ...; "" if the answer is not a Status
    message*: string   ## `message` of the Status object, or "HTTP <code>"

  ListResult* = object
    ok*: bool          ## false: the list is incomplete, do not trust what was seen
    objects*: int      ## how many items the callback saw
    error*: string
    reason*: string    ## `reason` of the Status when the server refused

  GetResult* = object
    found*: bool
    body*: string      ## the JSON of the object when found
    error*: string     ## set when the call failed; not set for "not found"
    reason*: string    ## `reason` of the Status when the server refused

  Outcome* = enum
    oCreated, oExists, oDeleted, oAbsent, oFailed
    oReplaced, oConflict   ## added in 0.2.0, by `replace`

  WriteResult* = object
    outcome*: Outcome
    code*: int
    detail*: string    ## the message of the server when it failed
    reason*: string    ## `reason` of the Status of any answer that was not a success

const DefaultPageSize* = 200

proc newClient*(cfg: ClusterConfig): Client =
  Client(apiBase: cfg.apiBase.strip(chars = {'/'}), send: newTransport(cfg))

proc newClient*(apiBase: string; send: Transport): Client =
  ## For tests: any `Transport` in place of the network.
  Client(apiBase: apiBase.strip(chars = {'/'}), send: send)

proc statusInfo*(body: string; code: int): StatusInfo =
  ## A failed call answers with a Status object. Its `message` is what a
  ## person needs, and its `reason` is what a program should decide on.
  result = StatusInfo(code: code, message: "HTTP " & $code)
  try:
    var doc = readJson(body)
    defer: doc.close()
    let root = doc.root()
    result.reason = root.getStr("reason")
    let m = root.getStr("message")
    if m.len > 0:
      result.message = m
  except CatchableError:
    discard

proc statusMessage*(body: string; code: int): string =
  statusInfo(body, code).message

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
      let st = statusInfo(resp.body, resp.code)
      result.error = st.message & " (" & collectionPath(r, namespace) & ")"
      result.reason = st.reason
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
  ## Raises ValueError for a bad name or namespace (nothing is sent).
  let url = c.apiBase & objectPath(r, namespace, name)
  var resp: HttpResult
  try:
    resp = c.send(HttpGet, url, "")
  except CatchableError as e:
    result.error = e.msg
    return
  case resp.code
  of 200:
    result.found = true
    result.body = resp.body
  of 404:
    result.reason = statusInfo(resp.body, resp.code).reason
  else:
    let st = statusInfo(resp.body, resp.code)
    result.error = st.message
    result.reason = st.reason

proc create*(c: Client; r: Resource; namespace, json: string): WriteResult =
  ## 201 is created; 409 (AlreadyExists) is `oExists`, which is as good for a
  ## program that creates again after a retry. Raises ValueError for a bad
  ## namespace (nothing is sent).
  let url = c.apiBase & collectionPath(r, namespace)
  var resp: HttpResult
  try:
    resp = c.send(HttpPost, url, json)
  except CatchableError as e:
    return WriteResult(outcome: oFailed, detail: e.msg)
  result.code = resp.code
  case resp.code
  of 200, 201, 202: result.outcome = oCreated
  of 409:
    result.outcome = oExists
    result.reason = statusInfo(resp.body, resp.code).reason
  else:
    let st = statusInfo(resp.body, resp.code)
    result.outcome = oFailed
    result.detail = st.message
    result.reason = st.reason

proc removeQuery(gracePeriodSeconds: int; propagationPolicy: string): string =
  if gracePeriodSeconds < -1:
    raise newException(ValueError, "gracePeriodSeconds must be -1 (the default of the server) or more")
  if propagationPolicy notin ["", "Background", "Foreground", "Orphan"]:
    raise newException(ValueError, "bad propagationPolicy '" & propagationPolicy & "'")
  var parts: seq[string]
  if gracePeriodSeconds >= 0:
    parts.add "gracePeriodSeconds=" & $gracePeriodSeconds
  if propagationPolicy.len > 0:
    parts.add "propagationPolicy=" & propagationPolicy
  if parts.len > 0: "?" & parts.join("&") else: ""

proc remove*(c: Client; r: Resource; namespace, name: string;
    gracePeriodSeconds = -1; propagationPolicy = ""): WriteResult =
  ## 404 is `oAbsent`: the object is gone, which is what was wanted.
  ## Raises ValueError for a bad name or namespace. `gracePeriodSeconds` -1 leaves the default of the object; 0 is at once.
  ## `propagationPolicy` is "", "Background", "Foreground" or "Orphan".
  ## A value that is none of these raises ValueError too (nothing is sent).
  let url = c.apiBase & objectPath(r, namespace, name) &
    removeQuery(gracePeriodSeconds, propagationPolicy)
  var resp: HttpResult
  try:
    resp = c.send(HttpDelete, url, "")
  except CatchableError as e:
    return WriteResult(outcome: oFailed, detail: e.msg)
  result.code = resp.code
  case resp.code
  of 200, 202: result.outcome = oDeleted
  of 404:
    result.outcome = oAbsent
    result.reason = statusInfo(resp.body, resp.code).reason
  else:
    let st = statusInfo(resp.body, resp.code)
    result.outcome = oFailed
    result.detail = st.message
    result.reason = st.reason

proc replace*(c: Client; r: Resource; namespace, name, json: string): WriteResult =
  ## PUT of the whole object. Put the `resourceVersion` that you read into
  ## `json`: if the object changed since, the answer is 409 and the outcome
  ## `oConflict` (reread, change, replace again; nothing is retried here).
  ## 404 is `oAbsent`. The transport sends a request once more after a
  ## failure of the connection: a PUT that was accepted the first time then
  ## answers 409, so a conflict may mean "already replaced by this call".
  ## Raises ValueError for a bad name or namespace (nothing is sent).
  let url = c.apiBase & objectPath(r, namespace, name)
  var resp: HttpResult
  try:
    resp = c.send(HttpPut, url, json)
  except CatchableError as e:
    return WriteResult(outcome: oFailed, detail: e.msg)
  result.code = resp.code
  case resp.code
  of 200, 201: result.outcome = oReplaced
  of 404:
    result.outcome = oAbsent
    result.reason = statusInfo(resp.body, resp.code).reason
  of 409:
    result.outcome = oConflict
    let st = statusInfo(resp.body, resp.code)
    result.detail = st.message
    result.reason = st.reason
  else:
    let st = statusInfo(resp.body, resp.code)
    result.outcome = oFailed
    result.detail = st.message
    result.reason = st.reason

func isLabel(s: string): bool =
  if s.len == 0 or s.len > 63:
    return false
  for ch in s:
    if ch notin {'a'..'z', '0'..'9', '-'}:
      return false
  true

proc podLog*(c: Client; namespace, name: string; container = ""; tailLines = 40;
    limitBytes = 0; previous = false; timestamps = false): GetResult =
  ## The log of a Pod as text (`body`), not JSON. `tailLines` 0 or more asks
  ## for that many lines from the end (0 is none), -1 for the whole log;
  ## `limitBytes` 0 puts no limit. A Pod with more than one container needs
  ## `container` (the server answers 400 without it). 404 is `found = false`.
  ## Raises ValueError for a bad name, container or number.
  if container.len > 0 and not isLabel(container):
    raise newException(ValueError, "bad container name '" & container & "'")
  if tailLines < -1 or limitBytes < 0:
    raise newException(ValueError, "tailLines must be -1 or more, limitBytes 0 or more")
  var parts: seq[string]
  if container.len > 0: parts.add "container=" & encodeUrl(container)
  if tailLines >= 0: parts.add "tailLines=" & $tailLines
  if limitBytes > 0: parts.add "limitBytes=" & $limitBytes
  if previous: parts.add "previous=true"
  if timestamps: parts.add "timestamps=true"
  let url = c.apiBase & objectPath(Pods, namespace, name) & "/log" &
    (if parts.len > 0: "?" & parts.join("&") else: "")
  var resp: HttpResult
  try:
    resp = c.send(HttpGet, url, "")
  except CatchableError as e:
    result.error = e.msg
    return
  case resp.code
  of 200:
    result.found = true
    result.body = resp.body
  of 404:
    result.reason = statusInfo(resp.body, resp.code).reason
  else:
    let st = statusInfo(resp.body, resp.code)
    result.error = st.message
    result.reason = st.reason
