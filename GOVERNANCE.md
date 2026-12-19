# Governance

nim-kubeclient is a small project with **one maintainer**. This file says how it is run, so that a contributor knows what to expect, and says plainly what happens if that one person cannot go on. It does not claim a safeguard that does not exist.

## Members and roles

| Member | Role | Access to sensitive resources |
|---|---|---|
| `zystem` (the owner of the repository) | maintainer: decides, reviews and merges, makes releases (a signed tag), answers security reports, holds the settings of the repository (rulesets, security settings, private vulnerability reporting) and the badge entry | admin of the repository and of its settings; the CI has no long-lived secrets (see [CONTRIBUTING.md](CONTRIBUTING.md)) |
| contributors | anyone who sends a pull request or an issue | none |

This is the complete list of members with access to sensitive resources. It is changed in this file when a permission is granted or removed. Nobody else has write access.

## How the project is run

- **Decisions** are made by the maintainer, in the open: in issues and pull requests, with the reasons in the commit message or in `docs/`.
- **Contributions** come as pull requests and follow [CONTRIBUTING.md](CONTRIBUTING.md). Escalated permissions (write access, the right to make a release) go only to a person who has contributed accepted changes over time, whose identity is known to the owner, and who uses two-factor authentication; the list above says who has them.
- **Review of changes**: every change to `main` is a pull request, and ten automatic checks must pass before it merges (tests on two Nim versions, the sanitizers, a short fuzz run, lint, coverage, the sign-off of every commit, and CodeQL on the Python tools and the workflows). An approval by a second person is **not** required: there is one active author, so a required approval would stop every merge. The checks are the gate.
- **Releases** are a tag made by the maintainer; see the [roadmap](docs/roadmap.md) for the release workflow that is planned.
- **Security reports** go as in [SECURITY.md](SECURITY.md).

## If the maintainer cannot go on

There is no second maintainer today, so **the project cannot promise to go on without interruption** if the owner is lost: nobody else can merge, release, read a private vulnerability report or change a setting. What stands between that and a dead project:

- The licence (MIT) lets anyone fork the repository and carry on; the whole history, the tests and the documents are in it.
- The CI holds no secret that a person could lose: it signs and publishes nothing yet, and every check runs from the repository alone.
- The test results and what was run are recorded in [docs/status.md](docs/status.md), so a successor does not start blind.

Naming a second maintainer with write access (and, for the settings, a second owner of an organisation that holds the repository) is the step that would remove this single point; it is on the [roadmap](docs/roadmap.md) and depends on a person who wants it. Until then the OpenSSF criteria about continuity of access and the bus factor are answered "Unmet", with this text as the reason.
