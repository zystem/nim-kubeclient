## Calls on the API: paged list, get, create, replace, patch, apply, delete, and the log of a Pod.

import std/[httpcore, strutils, uri]
import yyjson
import ./[types, config, paths, transport]

type
  Client* = object
    apiBase: string
    send: TypedTransport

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
    oPatched, oApplied     ## added in 0.5.0, by `patch` and `apply`

  WriteResult* = object
    outcome*: Outcome
    code*: int
    detail*: string    ## the message of the server when it failed
    reason*: string    ## `reason` of the Status of any answer that was not a success

const DefaultPageSize* = 200

proc newClient*(cfg: ClusterConfig): Client =
  ## Writes one line to stderr when the config sends a token to a remote `http` server (see
  ## `cleartextTokenWarning`); it still works, because `http` is the way to reach `kubectl proxy`.
  let warning = cfg.cleartextTokenWarning()
  if warning.len > 0: stderr.writeLine warning
  Client(apiBase: cfg.apiBase.strip(chars = {'/'}), send: newTypedTransport(cfg))

proc newClient*(apiBase: string; send: TypedTransport): Client =
  ## For tests: any `TypedTransport` in place of the network; it sees the Content-Type of a patch.
  Client(apiBase: apiBase.strip(chars = {'/'}), send: send)

proc newClient*(apiBase: string; send: Transport): Client =
  ## For tests: any `Transport` in place of the network. It does not see the Content-Type: use a
  ## `TypedTransport` to test `patch` and `apply`.
  newClient(apiBase, proc(meth: HttpMethod; url, body, contentType: string): HttpResult {.gcsafe.} =
    send(meth, url, body))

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
  except JsonError:
    # not JSON (a proxy's page, a cut body): the plain message of the status code stays
    result.message = "HTTP " & $code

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
      resp = c.send(HttpGet, base & listQuery(pageSize, cont, labelSelector, fieldSelector), "", "")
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
    resp = c.send(HttpGet, url, "", "")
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
    resp = c.send(HttpPost, url, json, "")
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
    resp = c.send(HttpDelete, url, "", "")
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
    resp = c.send(HttpPut, url, json, "")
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

proc sendPatch(c: Client; url, json, contentType: string; success: Outcome): WriteResult =
  var resp: HttpResult
  try:
    resp = c.send(HttpPatch, url, json, contentType)
  except CatchableError as e:
    return WriteResult(outcome: oFailed, detail: e.msg)
  result.code = resp.code
  case resp.code
  of 200, 201: result.outcome = success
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

proc patch*(c: Client; r: Resource; namespace, name, json: string): WriteResult =
  ## A JSON merge patch (RFC 7386, `application/merge-patch+json`): `json` holds only what changes;
  ## an object is merged into the one on the server, `null` removes a key, and a list is replaced
  ## whole. Put `metadata.resourceVersion` into `json` to make the patch fail with `oConflict` (409)
  ## when the object changed since you read it. 404 is `oAbsent`; a patch that the server refuses
  ## (422 "Invalid", 415 for a resource that has no merge patch) is `oFailed` with its message.
  ## Success is `oPatched`. The transport sends a request once more after a failure of the
  ## connection: a merge patch that was accepted the first time is then applied again, which
  ## changes nothing (it sets the same values), unless `json` holds a `resourceVersion`.
  ## Raises ValueError for a bad name or namespace (nothing is sent).
  sendPatch(c, c.apiBase & objectPath(r, namespace, name), json, "application/merge-patch+json", oPatched)

proc apply*(c: Client; r: Resource; namespace, name, json, fieldManager: string;
    force = false): WriteResult =
  ## Server-side apply (`application/apply-patch+yaml`; JSON is YAML). `json` is the whole
  ## object that you want to own, with `apiVersion`, `kind` and `metadata.name` (and
  ## `metadata.namespace` for a namespaced one) equal to `name` and `namespace`; the server makes it,
  ## or changes only the fields that this `fieldManager` owns, and drops the ones it owned before and
  ## left out now. Do not put `resourceVersion` or `managedFields` in `json`. Success is `oApplied`:
  ## `code` is 201 when the object was made and 200 when it was changed. `oConflict` (409) means
  ## that another manager owns a field you set to another value: `detail` lists them; `force =
  ## true` takes them over. A request that fails in the connection is sent once more; an apply is
  ## the same when it is sent again. `fieldManager` is the name of the program: required, up to 128
  ## characters, the same one for every call of the program. Raises ValueError for a bad name,
  ## namespace or `fieldManager` (nothing is sent).
  if fieldManager.len == 0 or fieldManager.len > 128:
    raise newException(ValueError, "fieldManager must be 1 to 128 characters")
  for ch in fieldManager:
    if ch < ' ' or ch == '\x7f':
      raise newException(ValueError, "bad fieldManager")
  let url = c.apiBase & objectPath(r, namespace, name) & "?fieldManager=" & encodeUrl(fieldManager) &
    (if force: "&force=true" else: "")
  sendPatch(c, url, json, "application/apply-patch+yaml", oApplied)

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
    resp = c.send(HttpGet, url, "", "")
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
