# Security policies of the project

The rules the project holds itself to, and which part of each is automatic. This is a reference page. One person runs the project ([GOVERNANCE.md](../GOVERNANCE.md)); the rules are that person's promise to the users, and where no tool can enforce one, it says so.

## Findings in dependencies and licences (software composition analysis)

**No tool for Nim.** No scanner reports advisories for nimble packages, so a pull request is **not** checked automatically against known vulnerabilities of its dependencies. What is done instead: a manual look before each release ([dependencies.md](dependencies.md), [releasing.md](releasing.md) step 0), and Renovate for the Actions and images.

Threshold for a finding about a vulnerability in a dependency that the package uses:

| Severity | A fix exists | No fix exists |
|---|---|---|
| Critical or High | fixed before the next release, at once if the vulnerable code is reached by this package | the finding is written in the changelog with the reason it is not reachable, or the dependency is replaced |
| Medium | within 30 days | written down |
| Low | at the next routine update | none |

Licences: a dependency must be permissive (MIT, BSD, Apache-2.0, ISC, MPL-2.0). A copyleft licence is refused.

**Before a release**: no Critical or High finding with a fix is open. A finding that is accepted instead of fixed is written in the changelog with its reason. A vulnerability in a component that does not affect this package (not reachable) is recorded in the changelog the same way; there is no separate VEX document, because there is no such finding so far.

## Findings of static analysis (SAST)

**No SAST tool for Nim.** CodeQL (`.github/workflows/codeql.yml`, on every pull request, on `main` and weekly) reads the Python tools and the workflows, not the Nim code. For the Nim code the analysis that exists is the compiler's own: `tools/lint.py` (`nim check` with the useful warnings and the unused-declaration hint as errors, and `--styleCheck:error`), and dynamic analysis: the tests under AddressSanitizer, UndefinedBehaviorSanitizer, LeakSanitizer and ThreadSanitizer, and the fuzz targets.

Threshold: a finding of any of them, of any severity, is fixed before the change is merged. There is no suppression of a sanitizer or a fuzz finding; a lint warning that is a mistake in the tool's list is fixed, never switched off. The checks `static analysis (nim check)`, `coverage (lines of src/)`, the sanitizers, `fuzz (short)`, `CodeQL (python)` and `CodeQL (actions)` are required checks of the ruleset `main`, so a change with a finding cannot be merged. A finding that the weekly long fuzz run makes after a merge is fixed within 14 days for a crash, and its input goes into `fuzz/regress/`.

## Secrets and credentials

- No secret is in the repository: GitHub secret scanning and push protection are on; the tests make their own throw-away keys (`tests/make_certs.py`).
- The CI uses no long-lived secret. The release workflow uses the short-lived token of the run and the identity of the workflow for the attestation. A new secret in the CI needs a reason in the pull request and is limited to the job that needs it.
- The package itself holds the token, key and CA of its caller only in memory and reads the token file again for every request; it writes no secret to a log or an error message ([security-requirements.md](security-requirements.md)).
- The maintainer's own keys (the key that signs a tag, the account) are the maintainer's: two-factor authentication on the account, a passphrase on the signing key, and the key is replaced and its old public key marked as retired in [verifying-releases.md](verifying-releases.md) when it may have been seen.
- Rotation: a secret that may have been seen is replaced at once and the places that held it are read for its use; a CI secret, if one ever exists, is replaced at least once a year.

## Disclosure of a vulnerability

See [SECURITY.md](../SECURITY.md): a private report, an answer within 14 days, and a fix in a new release.
