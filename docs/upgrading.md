# Upgrading

How to move a program from one version of this package to the next. What changed is in [CHANGELOG.md](../CHANGELOG.md); the calls are in [reference.md](reference.md).

The package is `0.x`: a minor version (`0.4`, `0.5`) may change a call. Pin a tag or a full commit, never a branch, and read the changelog before you move.

## To 0.5

- **`Outcome` has two new values** (`oPatched`, `oApplied`). A `case` over `Outcome` that has no `else` stops compiling until it handles them.
- **`Client` holds a `TypedTransport`** (method, URL, body, content type). A test that put its own `Transport` into `newClient(apiBase, transport)` still works: it is wrapped. The field that held the `Transport` now holds a `TypedTransport`.
- **A kubeconfig deeper than 64 levels** is refused (it overflowed the stack before); a real kubeconfig has about six.
- **A status line that is not 100 to 599** is refused by the reader of the answer (before, `HTTP/1.1 000 OK` was taken for an answer).

## To 0.4

- A kubeconfig is read by `kubeconfigConfig(path, context)`. A program that built a `ClusterConfig` by hand needs no change; the new fields (`clientCertFile`, `clientKeyFile`, `clientCertPem`, `clientKeyPem`) are empty by default.
- A client key that is Ed25519 is refused by `newClient` with a `KubeError`.

## To 0.3

- TLS is BearSSL (`bearssl_tls`), not OpenSSL: build without `-d:ssl` and `libssl` is not needed. Build with `--threads:on`. `bearssl_tls` is pinned to a commit; a program that also uses nimgrpc must use the same commit.

## How to move

1. Read the changelog from your version to the new one.
2. Change the tag or commit in your `.nimble` (`requires "https://github.com/zystem/nim-kubeclient#<tag or commit>"`).
3. `nimble install --depsOnly`, build, run your tests.
4. If a call or an outcome is gone or new, the compiler says where.
