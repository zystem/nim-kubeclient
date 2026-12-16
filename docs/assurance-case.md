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

## Secure design principles that it follows

- **Least privilege and small surface**: no listener, no files written, no program run, no plugin; only the keys that it can honour are read from a kubeconfig.
- **Fail closed**: whatever is not understood is an error that names it, never a default that is weaker.
- **Keep the part that holds secrets small**: a strict reader of YAML of its own (about 240 lines) instead of a general one; HTTP/1.1 of the one shape that the client needs.
- **Check input at the border**: both readers of outside bytes are fuzzed (libFuzzer with AddressSanitizer and UndefinedBehaviorSanitizer) and have regression inputs in `fuzz/regress/`.

## Hardening

The tests also run under AddressSanitizer, UndefinedBehaviorSanitizer, LeakSanitizer and ThreadSanitizer (`nimble asan`, `nimble tsan`), on every pull request. The build uses Nim's memory-safe defaults (`--mm:orc`, bounds and overflow checks; the release flags of the user's program decide whether they stay on). `bearssl_tls` is pinned to a commit.

## What is left (known weaknesses)

1. **A token over `http`.** The package sends it when the URL is `http`; `devConfig` exists for that, a kubeconfig may name an `http` server. Whether a kubeconfig that has a token and an `http` server should be refused is a decision that has not been made.
2. **TLS is BearSSL's.** It is not fuzzed or audited here.
3. **Single maintainer.** No second person reviews a change; the checks are the gate ([GOVERNANCE.md](../GOVERNANCE.md)).
4. **Not run**: an independent security review; a fuzz run of hours (the weekly job of `.github/workflows/fuzz.yml` had not run yet when this was written); arm64.
