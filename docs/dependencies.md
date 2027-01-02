# Dependencies

How the project chooses, obtains and tracks what it depends on. This is an explanation page; the thresholds for fixing a finding are in [security-policies.md](security-policies.md), and the list of dependencies is `requires` in [kubeclient.nimble](../kubeclient.nimble).

## What there is

| Dependency | For | How it is held |
|---|---|---|
| `bearssl_tls` (brings the `bearssl` fork with TLS 1.3) | TLS 1.3 and 1.2 | pinned to a tag (`#v0.3.23`) in `kubeclient.nimble`; the maintainer's own package |
| `yyjson` | JSON | `== 1.0.1` |
| `unittest2` | the tests only | `>= 0.3.1`, a range: a package that depends on kubeclient keeps its own exact pin. The CI tests the newest (the `test` jobs) and the lowest, 0.3.1 (job `test (unittest2 0.3.1)`, which checks with `tools/check_pkg_version.py` that only that version was installed) |

The CI also uses GitHub Actions (pinned by commit hash), base images (by digest) and the Nim toolchain. The Nim compiler comes from the maintainer's mirror of the official Debian image, `ghcr.io/zystem/nim-upstream`, pinned by digest (the one line `COPY --from=ghcr.io/zystem/nim-upstream:<version>@sha256:<digest>` of `.clusterfuzzlite/Dockerfile` names it; the fuzz image uses it, and `tools/install_nim.py` reads the same line for the CI jobs on the runner), and from `ghcr.io/zystem/nim` for the `test` matrix; nothing is downloaded from nim-lang.org. Renovate updates that line, so a new Nim is one pull request (not run: Renovate's first pull request for it, #69, is the first test).

## How a dependency is chosen

A new dependency needs a reason in the pull request that adds it: what the code would be without it, its licence (a permissive one: MIT, BSD, Apache-2.0, ISC, MPL-2.0; no copyleft), who maintains it, and how much code it brings into every program that uses this package. The package stays small on purpose: a YAML reader of its own (`kubeclient/kubeyaml`) instead of a general YAML library, and HTTP/1.1 of the one shape it needs, were chosen so that a program does not carry a large dependency for a kubeconfig ([how-it-works.md](how-it-works.md)).

## How it is obtained

By nimble, from the package list or from a git URL pinned to a version or a commit (`requires "https://github.com/zystem/nim-bearssl-tls#<tag or commit>"`). A commit pin is used when the package is not in the list or when programs that share it must hold one commit (a program cannot hold two commits of one package). Nothing is copied into this repository.

## How it is tracked

- The versions are in `kubeclient.nimble`; a change of one is a pull request that says why.
- Before each release the maintainer looks at the three packages by hand (their Security tab, their releases, the pinned commit against the newest release) and writes the result in the pull request that sets the date in the changelog ([releasing.md](releasing.md), step 0). No tool reports advisories for Nim packages, so this is manual, and it is the weak point of the process.
- Renovate keeps the GitHub Actions and the base images up to date; the pinned hashes make a change a visible pull request.
- The Renovate configuration is the shared Nim preset of the maintainer's `zystem/renovatebot` (`renovate.json`), run by the maintainer's own Renovate; it also tracks a `requires` pin of a package by name or by `URL#tag`, keeps the runner label, and does not touch a minimum (`>=`). The pin of `bearssl_tls` is a tag, so it should follow it (not run). Not run for this repository yet: the first run after the repository is added to the preset's list is the first test.
- A finding is dealt with by the thresholds in [security-policies.md](security-policies.md).
