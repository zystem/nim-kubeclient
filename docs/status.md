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

Run on 2026-12-08 for 0.3.0 (BearSSL through `bearssl_tls` in place of OpenSSL), Linux. `bearssl_tls` was first a local checkout of commit cbb35c0 with the fix for `-std=c99` (see below), given with `--path`; the tests were run again with the pinned commit 8cbe149 that has the fix (see the last item):

- All test programs, built as `nimble test` builds them, on Nim 2.4.0 (Ubuntu 24.04, glibc) and in the CI image `ghcr.io/zystem/nim:2.2.12-alpine` (musl): 60 tests in 5 programs, 0 failures on each (read from the JUnit XML with `tools/junit_check.py`). `t_tls` runs against `tests/fake_apiserver.py` with TLS (Python's `ssl`, OpenSSL 3.0) and certificates from `tests/make_certs.py`: TLS 1.3 with resumption, TLS 1.2, IPv6 in both places.
- The test of an IP address that the certificate does not name was checked to fail with the comparison of iPAddress entries taken out of `bearssl_tls`'s `gtls.c`.
- The test binaries hold no OpenSSL: `ldd` shows no `libssl`/`libcrypto`, and the strings of the binary have no name of an OpenSSL library to load.
- Against a real API server, k3s v1.31.4 in Docker (Go's TLS), https with the cluster's CA and a ServiceAccount token (role `edit` in `default`): `examples/api_demo.nim` with `https://127.0.0.1:16443` (the IP path) and `https://localhost:16443` (the name path), every call as in the 0.2.0 run; `listAll` of 451 ConfigMaps in pages of 100; the CA of another authority refused ("certificate not signed by a trusted CA"). A probe on `bearssl_tls` with the same settings saw TLS 1.3 and the 2nd and 3rd connections resumed.
- In a Pod of that cluster (a static binary built in the Alpine image, run in `busybox:1.37` with the mounted ServiceAccount): `inClusterConfig` gave `https://10.43.0.1:443`, and `listAll` of the namespace's 451 ConfigMaps was `ok`. This is the first run of `inClusterConfig` in a Pod.
- 3 000 `getObject` calls over TLS to that server, each with a new client (so new trust anchors too): resident memory 2 800 KiB at the 200th, 2 812 KiB at the 1 000th, 2 816 KiB at the 3 000th; 10 s in all.
- The README try-it: the output shown there.

Found on the way: `yyjson` puts `-std=c99` on every C file of the program, and under it `gtls.c` of `bearssl_tls` (and of nimgrpc) had `strdup` without a declaration: the pointer was cut to 32 bits and `addTrustedCa` crashed. The fix (`_POSIX_C_SOURCE` in `gtls.c`) is commit 8cbe149 of nim-bearssl-tls (branch `fix/posix-under-c99`), which is pinned here. CiNim did not crash because its `config.nims` puts `-std=gnu99` after yyjson's flag.

Run on 2026-12-08 for 0.3.0 (main a97e0f7), Ubuntu 24.04, gcc 13.3, Nim 2.4.0, `vm.mmap_rnd_bits` = 28 (read by the owner with `sudo sysctl`): all five test programs built with `-d:useMalloc --debugger:native` and `-fsanitize=address,undefined -fno-sanitize-recover=undefined`, run with `detect_leaks=1`: 60 tests, 0 failures (JUnit XML), no report of AddressSanitizer, LeakSanitizer or UndefinedBehaviorSanitizer, and no start crashed. LeakSanitizer was checked to be on with the same flags: a program that drops a 4 096-byte `malloc` gets its report.

Run on 2026-12-12 for the tag v0.3.0 (commit 4680565, pins `bearssl_tls` 411348f 0.1.3 and nim-bearssl ce8ff94 0.3.1.4), against a real API server: k3s v1.31.4 in Docker (Go's TLS), https with the cluster's CA, a ServiceAccount token (role `edit` in `default`), 452 ConfigMaps and a running Pod. The tag was exported with `git archive` and its dependencies installed into an empty `NIMBLE_DIR`; Nim 2.4.0, Ubuntu 24.04 (glibc), debug builds, no sanitizers:

- `examples/api_demo.nim` with `https://127.0.0.1:16443` (the IP path) and `https://localhost:16443` (the name path): the same output and exit code 0 both times; every call as in the 0.2.0 run (`oCreated`, `oExists`, `oReplaced`, `oConflict`, `oAbsent`, the tail and `limitBytes` of a Pod's log, `NotFound` of a missing Pod, `oDeleted` with grace 0 and `Foreground`). The last line of the demo reads `NotFound`, not `Forbidden`, because the role `edit` may read.
- In a Pod of that cluster (a static binary of `api_demo` built in `ghcr.io/zystem/nim:2.2.12-alpine`, run in `busybox:1.37` with the mounted ServiceAccount): `KUBERNETES_SERVICE_HOST` was `10.43.0.1`, `inClusterConfig` worked, and the same calls gave the same results.
- `listAll` of the namespace's ConfigMaps with a page size of 100: `ok`, 452 objects seen.
- The CA of another authority: `TLS: certificate not signed by a trusted CA`. A ServiceAccount without a role: `Forbidden` for `getObject` and for `create`, with the server's message.
- 3 000 `getObject` calls, each with a new client: 0 failed, 16.9 s, resident memory 3 052 KiB at the 200th call, 3 068 KiB at the 1 000th, 3 072 KiB at the 3 000th.
- The binaries hold no OpenSSL: `ldd` of the demo shows no `libssl`/`libcrypto`.

Run on 2026-12-12 on GitHub (the job `sanitizers (ASan, UBSan, LSan)` of `ci.yml`, `ubuntu-24.04`, Nim 2.4.0, run 48969103621): `vm.mmap_rnd_bits` set to 28 and read back as 28 by `tools/check_mmap_rnd.py`, then `nimble asan`: 60 tests, 0 failures (JUnit XML, `tools/junit_check.py`), no report of a sanitizer. Since 2026-12-12 the job is a required check of the ruleset `main`, with the two `test` jobs.

Run on 2026-12-12 on this machine (Nim 2.4.0, gcc 13.3, Linux 6.8) for the change that adds the test of threads: `nimble tsan` (ThreadSanitizer, `halt_on_error=1`), 62 tests in 6 programs, 0 failures (JUnit XML, `tools/junit_check.py`), no report of the sanitizer; `nimble test` and `nimble asan` give the same 62 tests, 0 failures, no report. The new `tests/t_threads.nim` has 4 threads, each with a client of its own, 15 rounds of `listAll` and `getObject` over TLS 1.3 and over TLS 1.2 to the fake server, and checks that no context is left. ThreadSanitizer was checked to see a race at all: a program with a deliberate race in the same build flags is reported. Run on 2026-12-12 on GitHub (PR 14, run 49030544584): the job `sanitizers (TSan)` (`ubuntu-24.04`, Nim 2.4.0) passed in 1 min 21 s, and the two `test` jobs on Alpine (musl) passed with `t_threads` in them. Since 2026-12-13 the job is a required check of the ruleset `main`, with the two `test` jobs and the ASan job. Not run: one client shared by several threads (a `ref` under `--mm:orc` is not safe to share, so it is not a supported use); ThreadSanitizer against a real API server.

Run on 2026-12-13 against a real k3s v1.31.4 (Docker, `rancher/k3s:v1.31.4-k3s1`, 452 ConfigMaps, a Pod that writes a log, a ServiceAccount with the `edit` role), over https with the server's CA, on this machine (Nim 2.4.0, gcc 13.3), with the programs built under the sanitizers (`-d:useMalloc`, `--debugger:native`): `examples/api_demo.nim` under AddressSanitizer, UBSan and LeakSanitizer and under ThreadSanitizer, each exit 0 and the same output as without them (create, 409, replace, conflict, 404, log tail and limit, remove), no report. A program that does paged lists of the 452 ConfigMaps and a get (`stress.nim`, kept out of the repository), a client for each thread: 1 thread with 30 rounds (13 560 objects) and 4 threads with 15 rounds each (27 120 objects), under ASan+UBSan+LSan and under TSan, 0 failures, 0 contexts left, no report, exit 0 in each of the four. Not read in this run: the TLS version and whether a session was resumed.

Not run for 0.3.0: IPv6 against a real server; TLS 1.2 against a real server (k3s chose 1.3 in the probe of 2026-12-08; the run of 2026-12-12 did not read the version or whether a session was resumed).

Not run:

- `podLog` of a Pod with more than one container, `previous=true`, and a Pod that has not started, against a real server (the fake server covers the 400).
- `replace` of a Secret (a ConfigMap was used).
- A token that the kubelet rotates (the run above only replaced the file).
- Large lists, and a 410 on a continue token from a real server (tested with a fake answer only).
