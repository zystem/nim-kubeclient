# Contributing

Thank you for a bug report, a test, a fix or a document. By sending a change you agree that it is under the [MIT license](LICENSE) of the repository, and you sign it off ([DCO](#sign-your-commits-dco)).

## Before you start

- **A bug**: open an issue with the version, what you did, what you expected and what happened. For a kubeconfig, take the keys, tokens and certificates out first. A fault that could be used against a user is not an issue: see [SECURITY.md](SECURITY.md).
- **A new feature**: open an issue first and say what program needs it. This is a small client (see "Do not use it" in the [README](README.md)); watch, informers and typed resources are not goals.

## Build and test

You need Nim 2.2 or newer (the CI runs 2.2.14, 2.4.2 and 2.4.4), `nimble`, and `python3` (the fake API server and the tools are Python).

```bash
nimble install --depsOnly
nimble test
```

| Task | What it runs |
|---|---|
| `nimble test` | every test program of `tests/`; JUnit XML in `build/test-results/` |
| `nimble asan` | the same under AddressSanitizer, UndefinedBehaviorSanitizer and LeakSanitizer (`vm.mmap_rnd_bits` must be 28 or lower: `python3 -I tools/check_mmap_rnd.py`) |
| `nimble tsan` | the same under ThreadSanitizer |
| `nimble lint` | `nim check` of every program with the useful warnings as errors and the style check (`tools/lint.py`) |
| `nimble coverage` | the lines of `src/` that the tests run; it fails below 80 % (`tools/coverage.py`, gcc; the last run was 94.7 %) |
| `nimble fuzz` | the fuzz targets of `fuzz/` for 60 seconds each; needs `clang` |

The same targets are also built by ClusterFuzzLite (`.github/workflows/cflite.yml`, `.clusterfuzzlite/`, `tools/clusterfuzzlite.py`) with the address and undefined sanitizers, 120 s on a pull request that touches `src/` or `fuzz/` and 600 s on Thursdays; it is not a required check, and it keeps no corpus. The CI (`.github/workflows/fuzz.yml`) fuzzes 120 s per target on every pull request and push to `main`, and 1 hour per target every Monday; a crash input is kept as the artifact `fuzz-crashes`. `fuzz (short)` is a required check of `main`, like the other four.

A release is made as in [docs/releasing.md](docs/releasing.md); `python3 -I tools/test_release.py` tests its check and the check of the tag's signature.

A change is ready when `test`, `asan`, `tsan` and `lint` pass; the CI runs them on every pull request and all eleven required checks must be green (`test` on two Nim versions, `sanitizers` twice, `fuzz (short)`, `static analysis (nim check)`, `nim-analyzer`, `coverage`, `dco`, `CodeQL` for Python and for the workflows) before a merge. Read the result files, not only the exit code: `python3 -I tools/junit_check.py build/test-results t_paths t_client t_config t_http t_tls t_kubeconfig t_httpread t_threads`.

## Rules for a change

- **A test with it.** A fix has a test that fails without it; a new call has tests for each outcome. Do not skip a test, raise a time limit or weaken an assertion to make it pass, and do not switch a sanitizer option off: mend the cause. A fault found by the fuzzer keeps its input in `fuzz/regress/`.
- **The documents in the same change.** A new call, setting, error or outcome has its line in [docs/reference.md](docs/reference.md); a change that a user sees is in the [CHANGELOG](CHANGELOG.md); what was run (and what was not, with the date) goes into [docs/status.md](docs/status.md). Do not write that something works if it was not run: write "not run".
- **Style.** Nim code follows the [Nim style guide (NEP-1)](https://nim-lang.org/docs/nep1.html). The part that a tool can check is checked: `nimble lint` compiles with `--styleCheck:error` (a name is written as it is declared, in the style of the guide) and with the useful warnings as errors, and the CI fails a pull request that does not pass. Python tools follow PEP 8.
- **Scripts** are written in Python or Nim, or in `ysh` when they are simple; a shell script only as short glue, quoted and checked. Programs are started with an argument list, never through a shell string (`shell=True`, `os.system`, `execCmd`).
- **Test results are XML** (JUnit): whatever decides from them reads the XML, not the text of the console.
- **Ports** that a test chooses are below 32768, or bound as port 0 (the range the kernel gives to connections is above that).
- **Small changes.** One thing for each pull request, with the reason in its text and what was run.

## Sign your commits (DCO)

Every commit of a pull request carries a `Signed-off-by:` line, which says that you may send the change under the MIT licence ([DCO.md](DCO.md), the Developer Certificate of Origin). Add it with `git commit -s`; the check `dco` fails a pull request that has a commit without one (a commit by a bot is exempt). To add it to commits that are made: `git rebase --signoff main`.

## Pull requests

Branch from an up-to-date `main`, push the branch to your fork (or here, if you have write access) and open a pull request. The branch is deleted after the merge. The maintainer is one person; changes are merged when the checks are green and the maintainer has read them. A required second approval is not used for that reason.
