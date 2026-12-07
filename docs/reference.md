# Reference

Import `kubeclient`. Build with `-d:ssl --threads:on`. Not run in a cluster; see [status.md](status.md).

## Config

| Proc | Does |
|---|---|
| `inClusterConfig(saDir = "/var/run/secrets/kubernetes.io/serviceaccount")` | Reads `KUBERNETES_SERVICE_HOST` and `KUBERNETES_SERVICE_PORT` (default 443; an IPv6 host is put in brackets) and needs `token` and `ca.crt` in `saDir`. Raises `KubeError` when one is missing. |
| `devConfig(apiBase, tokenFile = "")` | For `kubectl proxy` or a fake server. Plain HTTP is allowed. An empty `tokenFile` sends no token. |
| `ownNamespace(saDir)` | The namespace of this Pod, "" outside a cluster. |

`ClusterConfig.timeoutMs` 0 means 30000 ms. `caFile` empty means the system roots.

## Resources

Ready: `Namespaces`, `Pods`, `Secrets`, `ConfigMaps`, `ServiceAccounts`, `Deployments`, `StatefulSets`, `DaemonSets`, `ReplicaSets`, `Jobs`, `CronJobs`. Another one: `resource(group, version, plural, namespaced = true)`.

`collectionPath` and `objectPath` raise `ValueError` for a name or namespace that is not lower-case letters, digits, `-` or `.`, and for a namespaced resource with no namespace; nothing is sent in that case.

## Client

| Proc | Result |
|---|---|
| `newClient(cfg)` / `newClient(apiBase, transport)` | A client. The second form is for tests. |
| `listAll(r, onItem, namespace = "", labelSelector = "", fieldSelector = "", pageSize = 200)` | `ListResult{ok, objects, error}`. `namespace` "" lists all namespaces. The `JsonVal` in `onItem` is valid only during the call. |
| `getObject(r, namespace, name)` | `GetResult{found, body, error}`. 404 is `found = false` with no error. |
| `create(r, namespace, json)` | `WriteResult{outcome, code, detail, reason}`: `oCreated` (200, 201, 202), `oExists` (409), else `oFailed`. |
| `replace(r, namespace, name, json)` | PUT of the whole object. `oReplaced` (200, 201), `oConflict` (409: the `resourceVersion` in `json` is old; reread and try again, nothing is retried here), `oAbsent` (404), else `oFailed`. |
| `remove(r, namespace, name, gracePeriodSeconds = -1, propagationPolicy = "")` | `oDeleted` (200, 202), `oAbsent` (404), else `oFailed`. `gracePeriodSeconds` -1 leaves the default of the object, 0 is at once. `propagationPolicy` is "", `Background`, `Foreground` or `Orphan`. With `Foreground` the object stays, with a finalizer, until the garbage collector has removed it, so a second `remove` right after answers `oDeleted` again. |
| `podLog(namespace, name, container = "", tailLines = 40, limitBytes = 0, previous = false, timestamps = false)` | `GetResult` with the log as text in `body`. `tailLines` -1 asks for the whole log, 0 for no line. A Pod with more than one container needs `container` (the server answers 400 and `reason` is `BadRequest`). 404 is `found = false`. |
| `statusInfo(body, code)` | `StatusInfo{code, reason, message}` of a Status object; `reason` is "" when the answer is not one. |
| `statusMessage(body, code)` | The `message` of `statusInfo`. |

Every result has `reason`, the `reason` of the Status the server sent: `AlreadyExists`, `NotFound`, `Forbidden`, `Unauthorized`, `Conflict`, `Invalid`, `BadRequest`, `Timeout`, ... Decide on it, not on the text of the message.

`getObject`, `create`, `remove`, `replace` and `podLog` raise `ValueError` for a bad name, namespace, container or number, and send nothing (until 0.2.0 they answered with an error result for a bad name).

A transport that raises is reported as an error (`error` or `oFailed`), never as an exception. That holds for the `IndexDefect` of `std/httpclient` too (an answer cut short): it is turned into an `IOError`, and the request is sent once more.

`tlsContextsInUse()` is the number of TLS contexts that transports made and that are still alive; a client holds one, and it is destroyed when the client is dropped. It is for tests.

## Defaults

| Setting | Default | Note |
|---|---|---|
| page size | 200 | No limit on the number of pages. |
| timeout | 30000 ms | Per request. |
| TLS | verify peer | Always on for `https`; there is no switch to turn it off. One context for each client, destroyed with it. |
| connection | one per request | No keep-alive: see [how-it-works](how-it-works.md). |
| retry | one more attempt | After an exception only, not after an HTTP error code. |
