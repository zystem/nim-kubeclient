# Security policy

## Supported versions

Only the newest release, and `main`, get fixes. There is one maintainer; an older version is not patched, update to the newest one (see [CHANGELOG.md](CHANGELOG.md)).

## Report a vulnerability

Use GitHub's private report: on the repository's page open **Security**, then **Report a vulnerability**. Do not open a public issue or pull request that shows the fault until it is mended.

Say what you can of this: the version (or commit), what you did, what you expected and what happened, and an input that shows it (a kubeconfig or an HTTP answer with the secrets taken out). A crash found by a fuzzer is welcome with the input file.

What happens next: the maintainer reads it, tells you whether it is a fault of this package, and if it is, mends it in a new release and names you in the CHANGELOG if you wish. You get an answer within 14 days that says whether it is a fault of this package. If it is, the fix goes into a new release, and the date of that release is given in the answer, because it depends on the fault; the report becomes public with the fix (a GitHub security advisory and the CHANGELOG). This is one person's work, not a service: if the maintainer is away, the answer can be late, and [GOVERNANCE.md](GOVERNANCE.md) says what happens then.

## What counts

- The check of the server's certificate or of its name is skipped, weakened or can be bypassed.
- A token, a key or a client certificate is sent to a server that was not meant, or shows up in an error message or a log.
- A kubeconfig or an answer of the API server makes the program crash, hang, run a program, read a file that the kubeconfig did not name, or use more memory than the size of the input explains. (The kubeconfig readers and the reader of an HTTP answer are fuzzed; TLS is BearSSL's, not fuzzed here; see [docs/status.md](docs/status.md).)
- A kubeconfig that asks for something this package cannot do (for example `insecure-skip-tls-verify: true`, an `exec` plugin) is read as one that asks for less.

## What does not count here

- A fault in TLS itself: that is in [bearssl_tls](https://github.com/zystem/nim-bearssl-tls) and in the BearSSL it uses; report it to that project.
- A server that is not trusted, which the program was told to trust (a wrong CA file): the package does what it was given.
- The features that are refused on purpose (see "Do not use it" in the [README](README.md)).
