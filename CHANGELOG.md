# Changelog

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
