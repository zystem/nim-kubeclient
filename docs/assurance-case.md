# Assurance case

An argument that this package meets [the requirements of security](security-requirements.md): the threats, how the design answers them, and what is left. It is written by the maintainer; nobody else has audited it ([status.md](status.md) says what was run).

## The system and who attacks it

A Nim library, linked into a program that talks to a Kubernetes API server. It holds a token or a client key, a CA, and reads two things from outside: a kubeconfig file and the server's HTTP answers. It has no listener and writes only to the server it was told about.

| Attacker | Wants | Can |
|---|---|---|
| a machine on the network path | the token; to change an answer | read and change bytes between the program and the server |
| a server that is not the API server (a wrong address, a hijacked name) | the token; to feed bad data | answer on the address that the program connects to |
| the author of a kubeconfig that the user is given | to run a program, read a file, skip a check, crash the program | write any bytes into a file that the user may open with the program |
| a server that answers wrongly or hostilely | to crash the program, make it read endlessly or use all memory | send any bytes, any length, in any pieces |

## Trust boundaries

| Boundary | Inside (trusted) | Outside (not trusted) |
|---|---|---|
| the program's own code and its call of this package | the arguments the caller gives (a `ClusterConfig`, a resource, a name, an object) | nothing: but a name and a namespace are still checked, because a caller may pass what a user typed |
| the kubeconfig file | nothing in it | every byte: it is read by the strict reader, and every key is checked against what can be honoured |
| the network to the API server | the server whose certificate chains to the named CA and names the host or IP address | every byte on the wire before the handshake is verified, and every HTTP byte after it (the server may be hostile or broken) |
| the files the config names (token, CA, client key) | the content, once read: it is the caller's secret | the path: it is only a path the kubeconfig names, relative to its directory |
| BearSSL | TLS itself | not fuzzed or audited here |

## How the design answers them

| Threat | Answer | Evidence |
|---|---|---|
| Reading or changing traffic | TLS 1.3 or 1.2 with a certificate check that cannot be disabled; the check covers the chain and the name or IP address | `tests/t_tls.nim` (what must fail) |
| A wrong server gets the token | the name of the URL must be in the certificate; an IP address works through the iPAddress entries; the CA must be the named one | `tests/t_tls.nim` |
| A kubeconfig that runs a program or reads what it did not name | `exec` and `auth-provider` are refused; paths are only those the kubeconfig names, relative to its directory; every unknown key is refused | `tests/t_kubeconfig.nim`, `fuzz/fuzz_kubeconfig.nim` |
| A kubeconfig that weakens a check | `insecure-skip-tls-verify: true`, `proxy-url`, `tls-server-name`, impersonation are refused, not ignored | `tests/t_kubeconfig.nim` |
| A hostile YAML | a strict reader of the subset that `kubectl` writes; nesting over 64 levels, anchors, tags, block scalars, a repeated key are refused with the line number | `tests/t_kubeconfig.nim`; the fuzz target found a stack overflow here and it was mended (0.5.1) |
| A hostile or broken answer | the reader of an HTTP answer is bounded (a line at most 64 KiB; a body only as long as its length or its chunks say) and gives the same result however the bytes arrive | `tests/t_httpread.nim`, `fuzz/fuzz_http.nim`; the fuzz target found a status `000` that was accepted and it was mended |
| A short answer taken for a whole one | a cut header or body is an error; a list reports `ok` | `tests/t_http.nim`, `tests/t_tls.nim` |
| A stale or rotated token | read again for every request | `tests/t_http.nim` |

## Common implementation weaknesses, and how each is countered

| Weakness (CWE) | Counter | Evidence |
|---|---|---|
| Buffer overflow, out-of-bounds read (CWE-119, CWE-125) | Nim checks bounds at run time; the readers are fuzzed under AddressSanitizer | `fuzz/`, `nimble asan` |
| Integer overflow (CWE-190) | Nim checks overflow at run time; a Content-Length or chunk size is parsed with a length limit and refused when it does not fit | `tests/t_httpread.nim` |
| Uncontrolled recursion or resource use (CWE-674, CWE-400) | YAML nesting is limited to 64 levels, a line of an answer to 64 KiB; every wait on the network has a timeout | `tests/t_kubeconfig.nim`, `tests/t_httpread.nim`, `tests/t_tls.nim` ("the timeout holds") |
| Path traversal (CWE-22) | a name or namespace is an allowlist (lower-case letters, digits, `-`, `.`, starting and ending with a letter or digit), so `..` and `/` never reach a path; found and mended in 0.5.1 (`.` and `..` were accepted) | `tests/t_paths.nim` |
| Injection into the request (CWE-93, CWE-74) | the same allowlist; query values are URL-encoded; the field manager is refused if it has a control character | `tests/t_paths.nim`, `tests/t_client.nim` |
| Improper certificate validation (CWE-295) | the check cannot be switched off; `insecure-skip-tls-verify: true` is refused | `tests/t_tls.nim`, `tests/t_kubeconfig.nim` |
| Cleartext transmission of a secret (CWE-319) | **warned about, not refused, when the URL is `http`** and not on loopback: see "What is left" | `tests/t_config.nim` |
| Insertion of a secret into a log or message (CWE-532) | errors name a key, a file and a line, never a value (a review rule, not a test) | [CONTRIBUTING.md](../CONTRIBUTING.md) |
| Use of a hard-coded credential (CWE-798) | none; tests make throw-away keys; secret scanning with push protection is on | `tests/make_certs.py` |
| Unchecked return value, unhandled error (CWE-252) | every failure is an exception or an `Outcome` the caller must read; a list says `ok = false` when incomplete | `tests/t_client.nim` |
| Race condition (CWE-362) | one client for a thread; ThreadSanitizer on every pull request | `tests/t_threads.nim`, `nimble tsan` |

## Secure design principles that it follows

- **Least privilege and small surface**: no listener, no files written, no program run, no plugin; only the keys that it can honour are read from a kubeconfig.
- **Fail closed**: whatever is not understood is an error that names it, never a default that is weaker.
- **Keep the part that holds secrets small**: a strict reader of YAML of its own (about 240 lines) instead of a general one; HTTP/1.1 of the one shape that the client needs.
- **Check input at the border**: both readers of outside bytes are fuzzed (libFuzzer with AddressSanitizer and UndefinedBehaviorSanitizer) and have regression inputs in `fuzz/regress/`.

## Hardening

The tests also run under AddressSanitizer, UndefinedBehaviorSanitizer, LeakSanitizer and ThreadSanitizer (`nimble asan`, `nimble tsan`), on every pull request. The build uses Nim's memory-safe defaults (`--mm:orc`, bounds and overflow checks; the release flags of the user's program decide whether they stay on). `bearssl_tls` is pinned to a commit.

## What is left (known weaknesses)

1. **A token over `http`.** The package sends it when the URL is `http`; `devConfig` exists for that, a kubeconfig may name an `http` server. It was decided (2026-12-17) to keep this and to warn: `newClient` writes a warning to stderr when the server is not on loopback. The warning is not a refusal: a program that ignores stderr still sends the token in clear text.
2. **TLS is BearSSL's.** It is not fuzzed or audited here.
3. **Single maintainer.** No second person reviews a change; the checks are the gate ([GOVERNANCE.md](../GOVERNANCE.md)).
4. **Not run**: an independent security review; a fuzz run of hours on a stored corpus (the weekly run is on CiNim, where it passed on 2026-12-26 (3 targets, 0 failures, as reported by CiNim; its JUnit was not read here), and before on Buildbot, whose first run, 3611 s, passed on 2026-12-20, see [status.md](status.md)); arm64.
