# Security requirements

What a program that uses this package may rely on, and what it may not. This is a reference page; why the design is so is in [how-it-works.md](how-it-works.md), and the argument that it holds is in [assurance-case.md](assurance-case.md).

## What the package promises

| # | Requirement | Where it is tested |
|---|---|---|
| 1 | With an `https` server the connection is TLS 1.3 or 1.2, and the server is trusted only if its certificate chains to the CA that the config names (or the system's bundle when none is named) **and** names the host or IP address of the URL. There is no way to switch the check off. | `tests/t_tls.nim`, suite "TLS: what must fail" (another CA, a name that the certificate does not carry, an expired certificate) |
| 2 | A kubeconfig that asks for something the package cannot do is refused with a `KubeError` that names the key; it is never read as one that asks for less (no fallback to no authentication, no skipped TLS check, no plugin run). | `tests/t_kubeconfig.nim` |
| 3 | The ServiceAccount token is read again for every request, so a rotated token is used. | `tests/t_http.nim` |
| 4 | A client key or certificate that cannot be used (Ed25519, a missing file, text and file for one thing) is refused when the client is made, with a message that says why, not later at a handshake. | `tests/t_tls.nim`, suite "a client certificate: what is refused at newClient" |
| 5 | Every reader of bytes that come from outside (a kubeconfig, an HTTP answer) refuses what is wrong with an error that names it, and does not crash, hang or use memory out of proportion to its input (the YAML reader refuses more than 64 levels of nesting; a line of an answer is at most 64 KiB). | `tests/t_kubeconfig.nim`, `tests/t_httpread.nim`, and the fuzz targets in `fuzz/` |
| 6 | An answer that is cut short (in the header, or in the body) is an error, never a shorter successful answer; a list that was not read to its end says so (`ok = false`). | `tests/t_http.nim`, `tests/t_httpread.nim`, `tests/t_tls.nim` |

## What it does not promise

- **The secrecy of a token over `http`.** With an `http://` `apiBase` (`devConfig` for `kubectl proxy`, or a kubeconfig whose server is `http://`) the Bearer token goes in clear text. `newClient` writes a warning to stderr when the server is not on loopback (`cleartextTokenWarning`), and goes on. Use `https` for any server that is not on the same machine.
- **A trustworthy CA file.** The package trusts the CA that it is given; a wrong or planted CA file is the caller's fault.
- **Protection of the process.** A token or a key that the caller holds in memory or in a file is as safe as the process and the file permissions make it.
- **The security of TLS itself.** That is BearSSL's and [bearssl_tls](https://github.com/zystem/nim-bearssl-tls)'s; it is not fuzzed here. A fault there is reported to that project ([SECURITY.md](../SECURITY.md)).
- **Authorization.** What a token may do is the cluster's RBAC, not this package's.

## The data that must not leak

A token, a private key and a kubeconfig's contents are not written to a log or put into an error message by this package. Errors name a key or a file and a line, never its value. This is a review rule, not a test: no test checks that a secret is absent from every message, and it is stated here so that it is not taken for more.
