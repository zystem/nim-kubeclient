# Changelog

## Unreleased

Added (tests and CI only; the library is unchanged):
- `nimble tsan` runs the tests under ThreadSanitizer, and the CI job `sanitizers (TSan)` runs it. `tests/t_threads.nim` has several threads, each with a client of its own, over TLS 1.3 and 1.2.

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
