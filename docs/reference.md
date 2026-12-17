# Reference

Import `kubeclient`. Build with `--threads:on`; `-d:ssl` is not needed (TLS is BearSSL, compiled in through the `bearssl_tls` package). Run in a k3s cluster; see [status.md](status.md) for what was run.

## Config

| Proc | Does |
|---|---|
| `inClusterConfig(saDir = "/var/run/secrets/kubernetes.io/serviceaccount")` | Reads `KUBERNETES_SERVICE_HOST` and `KUBERNETES_SERVICE_PORT` (default 443; an IPv6 host is put in brackets) and needs `token` and `ca.crt` in `saDir`. Raises `KubeError` when one is missing. |
| `devConfig(apiBase, tokenFile = "")` | For `kubectl proxy` or a fake server. Plain HTTP is allowed. An empty `tokenFile` sends no token. |
| `cleartextTokenWarning(cfg)` | "" or a warning text: the config sends a token to an `http` server that is not on loopback (the token crosses the network in clear text). `newClient` writes it to stderr, once, and goes on. `127.x`, `::1` and `localhost` get none. |
| `ownNamespace(saDir)` | The namespace of this Pod, "" outside a cluster. |
| `kubeconfigConfig(path = "", context = "")` | The cluster of a kubeconfig file, for a program outside a cluster. See [Kubeconfig](#kubeconfig). |
| `kubeconfigFromText(text, file, context = "")` | The same for a text that is already read; `file` is the name in the messages and the directory that relative paths are taken from. It is what the fuzz target calls. |

### The fields of `ClusterConfig`

| Field | Meaning | Default |
|---|---|---|
| `apiBase` | `https://host:port`, no trailing slash. | required |
| `tokenFile` | A token file, read again for every request. | "": no token (unless `token`) |
| `token` | A token as text, sent when `tokenFile` is "". | "": none |
| `caFile` / `caPem` | The CA certificate(s): a PEM file, or PEM text. Both set is a `KubeError`. | both "": the system's bundle |
| `clientCertFile` / `clientCertPem` | The client certificate (the chain, leaf first) for mutual TLS: a file or text. Both set is a `KubeError`. | "": no client certificate |
| `clientKeyFile` / `clientKeyPem` | Its private key: RSA or ECDSA, unencrypted, PKCS#1, SEC1 or PKCS#8. Ed25519 is refused. A certificate needs its key and the key its certificate. | "" |
| `timeoutMs` | Per request. | 0: 30000 |

All of it is read once, by `newClient`, and a change needs a new client. A client certificate is for an `https` server (an `http` `apiBase` with one is a `KubeError`). With a certificate and no token the server knows the client by its certificate; both may be given. `newClient` does not compare the key with the certificate: a pair that does not belong together fails in the handshake (OpenSSL's server answered with `peer sent fatal alert 47`).

### Kubeconfig

`kubeconfigConfig(path = "", context = "")` returns a `ClusterConfig` and raises `KubeError`. `path` "" is the file in `KUBECONFIG` (one file: a value with several, separated by `:`, is refused, because merging them is not done), else `~/.kube/config`. `context` "" is the `current-context` of the file; a name is matched exactly (`admin@home` is a name).

| Read | Into |
|---|---|
| cluster `server` (a trailing `/` is cut) | `apiBase` |
| cluster `certificate-authority-data` (base64 of PEM) / `certificate-authority` (a path) | `caPem` / `caFile` |
| user `client-certificate-data` / `client-certificate`, `client-key-data` / `client-key` | `clientCertPem` / `clientCertFile`, `clientKeyPem` / `clientKeyFile` |
| user `token` / `tokenFile` | `token` / `tokenFile` |

A path that is not absolute is taken from the directory of the kubeconfig. A field given both as data and as a path is refused, as `kubectl` does. `extensions`, `namespace` and `disable-compression` are accepted and not used.

Refused, each with a `KubeError` that names the key and the line: the user's `exec` (a credential plugin runs a program), `auth-provider`, `username` and `password`, impersonation (`as`, `as-groups`, `as-uid`, `as-user-extra`); the cluster's `insecure-skip-tls-verify: true` (`false` is fine), `proxy-url`, `tls-server-name`; any other key; YAML that `kubeclient/kubeyaml` does not read (flow style other than an empty `[]` or `{}`, anchors, aliases, tags, block scalars `|` and `>`, a value over several lines, a tab in the indent, a repeated key, more than one document, lists and mappings nested more than 64 levels deep: a hostile file would otherwise end the program with a stack overflow). Some tools write a context as `{cluster: a, user: b}`; that is flow style and is refused with a `KubeError` that names the line (the words differ with the shape of the line, e.g. "a colon inside a plain value: quote it"). `kubectl config view --raw --flatten` rewrites the file in block style.

`ClusterConfig.timeoutMs` 0 means 30000 ms. `caFile` empty means the system's CA bundle: the file in `SSL_CERT_FILE`, else the first of `/etc/ssl/certs/ca-certificates.crt`, `/etc/pki/tls/certs/ca-bundle.crt`, `/etc/ssl/ca-bundle.pem`, `/etc/ssl/cert.pem` that exists (`systemBundles`). `caFile` is read once, by `newClient`; a CA that is renewed needs a new client.

## Resources

Ready: `Namespaces`, `Pods`, `Secrets`, `ConfigMaps`, `ServiceAccounts`, `Deployments`, `StatefulSets`, `DaemonSets`, `ReplicaSets`, `Jobs`, `CronJobs`. Another one: `resource(group, version, plural, namespaced = true)`.

`collectionPath` and `objectPath` raise `ValueError` for a name or namespace that is not lower-case letters, digits, `-` or `.`, and for a namespaced resource with no namespace; nothing is sent in that case.

## Client

| Proc | Result |
|---|---|
| `newClient(cfg)` / `newClient(apiBase, transport)` | A client. The second form is for tests; `transport` is a `Transport` or, to see the Content-Type of `patch` and `apply`, a `TypedTransport` (the same with a `contentType` argument). For an `https` `apiBase` the first form reads the CA file and raises `KubeError` when it cannot be read or holds no certificate (other PEM objects in it are skipped). |
| `listAll(r, onItem, namespace = "", labelSelector = "", fieldSelector = "", pageSize = 200)` | `ListResult{ok, objects, error}`. `namespace` "" lists all namespaces. The `JsonVal` in `onItem` is valid only during the call. |
| `getObject(r, namespace, name)` | `GetResult{found, body, error}`. 404 is `found = false` with no error. |
| `create(r, namespace, json)` | `WriteResult{outcome, code, detail, reason}`: `oCreated` (200, 201, 202), `oExists` (409), else `oFailed`. |
| `replace(r, namespace, name, json)` | PUT of the whole object. `oReplaced` (200, 201), `oConflict` (409: the `resourceVersion` in `json` is old; reread and try again, nothing is retried here), `oAbsent` (404), else `oFailed`. |
| `patch(r, namespace, name, json)` | A JSON merge patch (`application/merge-patch+json`, RFC 7386): `json` holds only what changes; `null` removes a key, a list is replaced whole. `oPatched` (200, 201), `oConflict` (409: `json` holds a `resourceVersion` and it is old), `oAbsent` (404), else `oFailed` (422 `Invalid`; 415 for a resource that takes no merge patch). Sent once more after a failure of the connection: the same patch twice sets the same values. A list of containers in a Pod spec is replaced, not merged: use `apply` for that. |
| `apply(r, namespace, name, json, fieldManager, force = false)` | Server-side apply (`application/apply-patch+yaml`; JSON is YAML). `json` is the whole object you want to own, with `apiVersion`, `kind` and `metadata.name` (and `namespace`); no `resourceVersion`, no `managedFields`. `fieldManager` is required, 1 to 128 characters, the same one in every call of the program (it names the owner of the fields). `oApplied` (`code` 201 made, 200 changed), `oConflict` (409: another manager owns a field you set differently; `detail` lists the fields; `force = true` takes them over: dangerous, the other manager's value is lost), `oAbsent` (404), else `oFailed` (403 `Forbidden` when the token may not patch there). |
| `remove(r, namespace, name, gracePeriodSeconds = -1, propagationPolicy = "")` | `oDeleted` (200, 202), `oAbsent` (404), else `oFailed`. `gracePeriodSeconds` -1 leaves the default of the object, 0 is at once. `propagationPolicy` is "", `Background`, `Foreground` or `Orphan`. With `Foreground` the object stays, with a finalizer, until the garbage collector has removed it, so a second `remove` right after answers `oDeleted` again. |
| `podLog(namespace, name, container = "", tailLines = 40, limitBytes = 0, previous = false, timestamps = false)` | `GetResult` with the log as text in `body`. `tailLines` -1 asks for the whole log, 0 for no line. A Pod with more than one container needs `container` (the server answers 400 and `reason` is `BadRequest`). 404 is `found = false`. |
| `statusInfo(body, code)` | `StatusInfo{code, reason, message}` of a Status object; `reason` is "" when the answer is not one. |
| `statusMessage(body, code)` | The `message` of `statusInfo`. |

Every result has `reason`, the `reason` of the Status the server sent: `AlreadyExists`, `NotFound`, `Forbidden`, `Unauthorized`, `Conflict`, `Invalid`, `BadRequest`, `Timeout`, ... Decide on it, not on the text of the message.

`getObject`, `create`, `remove`, `replace`, `patch`, `apply` and `podLog` raise `ValueError` for a bad name, namespace, container or number, and send nothing (until 0.2.0 they answered with an error result for a bad name).

A transport that raises is reported as an error (`error` or `oFailed`), never as an exception, and the request is sent once more first. An answer cut short (a status line, header or body that ends early, or a TLS stream that stops without a TLS close) is such an error; its text has "cut short".

`tlsContextsInUse()` is the number of TLS contexts that transports made and that are still alive; an `https` client holds one, and it is destroyed when the client is dropped (an `http` client has none). It is for tests.

## TLS errors

The `error` (or `detail`) of a call that failed in TLS. The words of the TLS errors are those of `bearssl_tls`.

| Text has | Means | Do |
|---|---|---|
| `not signed by a trusted CA` | The server's chain does not lead to a certificate in the CA file. | Give the CA that signed the API server (`ca.crt` of the ServiceAccount). |
| `server name does not match the certificate` | The certificate does not name the host or IP address of `apiBase`. An IP address must be an iPAddress entry of subjectAltName; a name, a dNSName entry. | Use a name or address that the certificate has (`openssl x509 -noout -ext subjectAltName`). |
| `expired or not yet valid` | Outside the dates of a certificate of the chain, or the clock is wrong. | Renew it, or fix the clock. |
| `unsupported protocol version` | The server speaks neither TLS 1.2 nor 1.3. | Allow one of them on the server. |
| `peer sent fatal alert N` | The server refused the handshake; N is the TLS alert number (40: no cipher suite or group in common, 70: no version in common). | Read the server's log. The client offers ECDHE with AES-128/256-GCM or ChaCha20-Poly1305. |
| `without a TLS close` / `cut short` | The connection ended before the answer was whole. | Sent once more already; check the server or a proxy in between. |
| `timed out after N ms` | No byte for `timeoutMs` while connecting, in the handshake, or while reading. | Check the network; raise `timeoutMs` if the server is slow. |

## Defaults

| Setting | Default | Note |
|---|---|---|
| page size | 200 | No limit on the number of pages. |
| timeout | 30000 ms | Per request. |
| TLS | verify peer | Always on for `https`; there is no switch to turn it off. TLS 1.3 or 1.2 (the higher one the server has), ECDHE with AES-128/256-GCM or ChaCha20-Poly1305, by BearSSL through `bearssl_tls`. No ALPN is offered. The certificate must chain to the CA file and name the host (dNSName) or IP address (iPAddress). No SNI is sent for an IP address. One context for each `https` client, destroyed with it; it keeps the last session, which the next connection resumes for up to 10 minutes. |
| connection | one per request | HTTP/1.1 with `Connection: close`; no keep-alive: see [how-it-works](how-it-works.md). The connect tries IPv4, then IPv6, for a name. |
| retry | one more attempt | After an exception only, not after an HTTP error code. |
