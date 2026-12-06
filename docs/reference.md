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
| `create(r, namespace, json)` | `WriteResult{outcome, code, detail}`: `oCreated` (200, 201, 202), `oExists` (409), else `oFailed`. |
| `remove(r, namespace, name)` | `oDeleted` (200, 202), `oAbsent` (404), else `oFailed`. |
| `statusMessage(body, code)` | The `message` of a Status object, or `HTTP <code>`. |

A transport that raises is reported as an error (`error` or `oFailed`), never as an exception.

## Defaults

| Setting | Default | Note |
|---|---|---|
| page size | 200 | No limit on the number of pages. |
| timeout | 30000 ms | Per request. |
| TLS | verify peer | Always on for `https`; there is no switch to turn it off. |
| connection | one per request | No keep-alive: see [how-it-works](how-it-works.md). |
| retry | one more attempt | After an exception only, not after an HTTP error code. |
