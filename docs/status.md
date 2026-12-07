# Status

Run on 2026-12-06, Nim 2.4.0, Linux:

- `nimble test`: 26 tests in 4 programs, 0 failures (read from the JUnit XML in `build/test-results/`).
- The real transport against `tests/fake_apiserver.py` over plain HTTP: paging, token rotation, 401, 409, 404.
- `examples/list_pods.nim` against the fake server: the output shown in the README.

Run on 2026-12-06 against a real API server (k3s v1.31.4 in a Docker container, TLS with the cluster's own CA, a ServiceAccount token from `kubectl create token`), through imagepin 0.1.0, which uses this package:

- `listAll` over `https` with `caFile` and a token file: 7 resources listed; 231 CronJobs read with the page size of 200, so the `continue` token of a real server works.
- The token file replaced while the program ran: the next request used the new token (the 403 of a token without rights came back as the server's own `forbidden` message in `error`).
- A CA file of another authority: every list ended with `ok = false` and `certificate verify failed`.

Run on 2026-12-06 for the GitHub workflow: the steps of `ci.yml` by hand in `ghcr.io/zystem/nim` 2.4.2 and 2.2.12 (from nim-alpine, pinned by digest), which also covers the Nim 2.2 floor: 27 tests, 0 failures on each. A first try in the official `nimlang/nim:2.2.4-alpine` (that tag holds Nim 2.2.6) found that on Nim 2.2 `std/net` `send` loops for ever when it writes the body of a request to a connection that the server has closed (fixed in 2.4): the transport kept connections, and the new test with a server that closes after every answer hung. Since 0.1.1 every request has a connection of its own. The workflow itself has not run on GitHub yet.

Run on 2026-12-06 for 0.2.0 against a real API server (k3s v1.31.4 in Docker, https with the cluster CA, a ServiceAccount token that may only use configmaps, pods and pods/log in one namespace), with `examples/api_demo.nim`: create (201), create again (`oExists`, reason `AlreadyExists`), replace (`oReplaced`), replace with the old `resourceVersion` (`oConflict`, reason `Conflict`), replace of a missing object (`oAbsent`), the last 3 lines of the log of a running Pod, `limitBytes`, the log of a missing Pod (`NotFound`), `remove` with `gracePeriodSeconds = 0` and `Foreground` (`oDeleted`), and a get that the token may not do (`Forbidden`, with the message of the server). The same calls pass the tests with the fake server on Nim 2.4.2 and 2.2.12.

Run on 2026-12-07 for 0.2.1, Nim 2.4.0 and, in the CI image `ghcr.io/zystem/nim:2.2.12-alpine`, Nim 2.2.12: `nimble test` 41 tests in 4 programs, 0 failures on each (read from the JUnit XML). The two new tests were checked to fail without the fix: with the `IndexDefect` guard taken out the cut-short test fails on its three checks, and with the destructor of the context taken out the test of `tlsContextsInUse` fails. The same fixes were run in the CiNim core and job controller (which carried them in a transport of their own until 0.2.1): a suite of 185 files, AddressSanitizer with LeakSanitizer and ThreadSanitizer on the files that use it, 6 000 requests over TLS to a local server with the memory flat (7 616 KiB at the 200th, 7 628 KiB at the 6 000th). A note on the tests: unittest2 0.3.0 reported a test as passed when an `IndexDefect` ended its body, so `t_http` catches `Defect` and checks that none came.

Not run:

- `podLog` of a Pod with more than one container, `previous=true`, and a Pod that has not started, against a real server (the fake server covers the 400).
- `replace` of a Secret (a ConfigMap was used).
- Running in a Pod with the mounted ServiceAccount (`inClusterConfig`).
- A token that the kubelet rotates (the run above only replaced the file).
- TLS is not covered by a test of this repository: it was run by hand, through imagepin.
- Large lists, and a 410 on a continue token from a real server (tested with a fake answer only).
