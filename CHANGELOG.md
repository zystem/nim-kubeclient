# Changelog

## 0.5.3 - 2026-12-30

Changed:
- `unittest2` is pinned to 0.3.1 (it was 0.3.0), for tests only. A program that has this package and also needs `unittest2` 0.3.1 no longer gets a conflict in nimble's solver.
- Reading the JSON of an HTTP error answer now catches `JsonError` only (it caught every `CatchableError` and dropped it); an answer that is not JSON still gives the plain message `HTTP <code>`.
- Sending the TLS close-notify at the end of a request now catches only `IOError`, `OSError` and `TlsError` (it caught every `CatchableError` and dropped it). Another error reaches the caller instead of being lost. Both changes were found by nim-analyzer (rule NA008), 2026-12-27.

Not changed: `bearssl_tls` v0.3.23 and `yyjson` 1.0.1. The public API is the same.

## 0.5.2 - 2026-12-24

Changed:
- `yyjson` is pinned to 1.0.1 (it was 1.0.0): only the version and a basic-test step of its nimble task changed.
- `bearssl_tls` is pinned to the tag v0.3.23 (it was the commit 411348f, 0.1.3). A program that uses this package and nimgrpc needs the same `bearssl_tls` in both.
- A client key that does not belong to the client certificate is now a `KubeError` from `newClient` (`bearssl_tls` v0.3.23 compares them); with 0.1.3 it failed only in the handshake.

No change in `src/`.

## 0.5.1 - 2026-12-17

Fixed:
- A name or namespace of `.` or `..` was accepted and put into the path (`/pods/..` points at the namespace, not at a Pod). A name must now start and end with a lower-case letter or a digit, as Kubernetes requires of a DNS name; `ValueError` otherwise. Found while writing the assurance case, 2026-12-17.
- The reader of an HTTP answer took a status line such as `HTTP/1.1 000 OK`, `+20` or `2_0` for an answer. It now accepts only 100 to 599 in three digits. Found by the fuzz target, 2026-12-16.
- A header line longer than 64 KiB was refused only when it arrived in pieces; one that arrived in one read was accepted. The limit now holds however the bytes arrive.
- The kubeconfig reader ended the program with a stack overflow for a text of thousands of nested lines (`- - - ...`, or a mapping in a mapping). It now refuses lists and mappings nested more than 64 levels deep with a `YamlError` (and `KubeError` from `kubeconfigConfig`) that names the line. A kubeconfig has about six levels. Found by the fuzz target, 2026-12-16.

Added:
- `cleartextTokenWarning(cfg)`: a warning when a config sends a token to an `http` server that is not on this machine (the token crosses the network in clear text). `newClient` writes it to stderr and goes on; `http` stays possible, for `kubectl proxy` and tests, which are on loopback and get no warning.
- `kubeconfigFromText(text, file, context = "")`: `kubeconfigConfig` for a text that is already read.
- Fuzz targets for the YAML reader and for the whole of `kubeconfigFromText` (`fuzz/`, clang and libFuzzer with ASan and UBSan), a seed corpus, `fuzz/regress/` (inputs of faults that were found), `tools/fuzz.py` and `nimble fuzz`, which write JUnit XML. The reader of an HTTP answer moved out of `transport` into `kubeclient/httpread` (it reads from any source of bytes) with a fuzz target, `fuzz/fuzz_http.nim`, that checks that pieces of 1, 13 and 1000 bytes give the same result as all at once, and `tests/t_httpread.nim`. `.github/workflows/fuzz.yml` runs the targets in CI: 120 s per target on every pull request, 1 hour per target weekly; the log says how many hours really ran.

## 0.5.0 - not yet released

Added:
- `patch(r, namespace, name, json)`: a JSON merge patch (`application/merge-patch+json`), outcome `oPatched`.
- `apply(r, namespace, name, json, fieldManager, force = false)`: server-side apply (`application/apply-patch+yaml`), outcome `oApplied` (`code` 201 when the object was made, 200 when changed). A field that another manager owns is `oConflict` with the fields in `detail`; `force = true` takes them over.
- `TypedTransport`, `newTypedTransport(cfg)` and `newClient(apiBase, TypedTransport)`: a transport that is given the Content-Type of the body. `Transport` and `newTransport` are unchanged (every body is `application/json`).
- Tests: `patch` and `apply` against the fake server (the Content-Type, the path, the body and the query that reach it; the outcomes) and against a fake transport.

Changed:
- `Outcome` has two new values (`oPatched`, `oApplied`), so a `case` over it that has no `else` must handle them.

## 0.4.0 - not yet released

Added:
- `kubeconfigConfig(path = "", context = "")`: the server, the CA, the client certificate and key, the token of a kubeconfig, for a program outside a cluster (a Talos or kind kubeconfig has a client certificate and no token). It reads the YAML that `kubectl` writes with a reader of its own (`kubeclient/kubeyaml`, no new dependency) and refuses with a `KubeError`, naming the key: `exec` and `auth-provider`, name and password, impersonation, `insecure-skip-tls-verify: true`, `proxy-url`, `tls-server-name`, other keys, several files in `KUBECONFIG`, YAML beyond what `kubectl` writes. See reference.md.
- Mutual TLS: `ClusterConfig` has `clientCertFile`/`clientCertPem` and `clientKeyFile`/`clientKeyPem`, and `caPem` (the CA as text) and `token` (a token as text). RSA and ECDSA keys, TLS 1.3 and 1.2. An Ed25519 key is a `KubeError` that says it is not supported (BearSSL has no Ed25519).
- `nimble tsan` runs the tests under ThreadSanitizer, and the CI job `sanitizers (TSan)` runs it. `tests/t_threads.nim` has several threads, each with a client of its own, over TLS 1.3 and 1.2.
- Tests: `tests/t_kubeconfig.nim` (the reader and `kubeconfigConfig`: what is read and what is refused), and in `tests/t_tls.nim` a fake server that requires a client certificate (EC, RSA, a certificate of another CA, none, an Ed25519 key, a pair that does not match) and a kubeconfig end to end, each in TLS 1.3 and 1.2.

Changed:
- `newClient` raises `KubeError` also for a client certificate without a key (or the reverse), for text and a file given for the same thing, and for a client certificate with an `http` server.

Known: `bearssl_tls` 0.1.3 does not compare a client key with its certificate (its documentation says it does); a pair that does not belong together fails in the handshake, with the server's alert.

## 0.3.0 - 2026-12-10

Changed:
- TLS is BearSSL instead of OpenSSL, through the `bearssl_tls` package (github.com/zystem/nim-bearssl-tls 0.1.3, pinned to its commit 411348f, the one nimgrpc 0.10.0 pins too; it brings the `bearssl` package of the zystem/nim-bearssl fork). It is compiled into the program; `-d:ssl` is no longer needed and no TLS library is loaded at run time. `std/httpclient` is gone: the transport speaks HTTP/1.1 itself (`Connection: close`, `Content-Length` or chunked answers).
- TLS 1.3 and 1.2, with ECDHE and AES-GCM or ChaCha20-Poly1305. The next connection of a client resumes the last session (TLS 1.3 tickets), so a connection per request skips the public-key work.
- A program that uses the `bearssl` package of status-im (nimgrpc before 0.10.0) cannot use this version too: both are the package `bearssl`.
- An IP address in `apiBase` is checked against the iPAddress entries of the server's certificate; a name against its dNSName entries. No SNI is sent for an IP address.
- `newClient` reads the CA file for an `https` server and raises `KubeError` when it is missing, unreadable or holds no certificate (OpenSSL reported it at the first request). An `http` client makes no TLS context.
- `caFile` "" reads `SSL_CERT_FILE` or the first system bundle that exists (`systemBundles`).
- Requires Nim 2.2.12 or newer (the floor of `bearssl_tls`; CI already ran on 2.2.12).

Added:
- The connect has the timeout too (`timeoutMs`), not only the reads.
- `tests/t_tls.nim`: TLS against the fake server with certificates made by `tests/make_certs.py` (EC and RSA keys, IP and name, IPv6, chunked, another CA, a certificate without the IP, an expired one, TLS 1.3 with resumption, a TLS 1.3-only and a TLS 1.2-only server, an answer cut short without a TLS close, a timeout, bad CA files).

## 0.2.1 - 2026-12-07

Fixed:
- The TLS context of a client is destroyed with the client. `std/net` gives a `ref` that nothing frees, so every client that was made and dropped kept a context (17 KB and more in OpenSSL) for the life of the program; LeakSanitizer reports it. Found when the CiNim core and job controller moved to this package.
- An answer that is cut short (a status line with no code, from a server or a proxy that drops the connection in the middle of it) is a failed request that is sent once more, and an error in the result if it fails again. `std/httpclient` indexes the parts of the status line and raised an `IndexDefect`, which is not a `CatchableError`: it went through the transport and the client and ended the program of the caller, against the rule that a transport that raises is reported as an error.

Added:
- `tlsContextsInUse()`: how many contexts that transports made are alive, for a test that drops a client.

## 0.2.0 - 2026-12-06

Added:
- `replace` (PUT) with the outcomes `oReplaced` and `oConflict`.
- `podLog`: the log of a Pod as text (`tailLines`, `limitBytes`, `container`, `previous`, `timestamps`).
- `remove` takes `gracePeriodSeconds` and `propagationPolicy`.
- `statusInfo` and the field `reason` on `ListResult`, `GetResult` and `WriteResult`.
- `examples/api_demo.nim`: every call against a server.

Changed:
- `getObject`, `create` and `remove` raise `ValueError` for a bad name or namespace instead of answering with an error result; nothing is sent.
- The `Accept` header of a request is `application/json, text/plain;q=0.9, */*;q=0.8` (it was `application/json`), for the log.
- `Outcome` has two new values (`oReplaced`, `oConflict`), so a `case` over it that has no `else` must handle them.

## 0.1.1 - 2026-12-06

- Every request has a connection of its own: on Nim 2.2 `std/net` `send` loops for ever when it writes the body of a request to a connection that the server closed.
- GitHub workflows: CI on Nim 2.4.2 and 2.2.12, the OpenSSF Scorecard.

## 0.1.0 - 2026-12-06

- First version: in-cluster config, a transport that rereads the token, resource paths, paged `listAll`, `getObject`, `create`, `remove`.
