# Governance

nim-kubeclient is a small project with **one active maintainer** and a second person with write access. This file says how it is run, so that a contributor knows what to expect, and says plainly what happens if the owner cannot go on. It does not claim a safeguard that does not exist.

## Members and roles

| Member | Role | Access to sensitive resources |
|---|---|---|
| `zystem` (the owner of the repository) | maintainer: decides, reviews and merges, makes releases (a signed tag), answers security reports, holds the settings of the repository (rulesets, security settings, private vulnerability reporting) and the badge entry | admin of the repository and of its settings; the CI has no long-lived secrets (see [CONTRIBUTING.md](CONTRIBUTING.md)) |
| `Juliesergienko` | second maintainer (named by the owner on 2026-12-20): can triage issues, review and merge pull requests whose checks pass, and push a release tag | write access to the repository; no access to its settings, rulesets or private vulnerability reports |
| contributors | anyone who sends a pull request or an issue | none |

This is the complete list of members with access to sensitive resources. It is changed in this file when a permission is granted or removed. Nobody else has write access (`gh api repos/zystem/nim-kubeclient/collaborators` lists the two accounts).

## How the project is run

- **Decisions** are made by the maintainer, in the open: in issues and pull requests, with the reasons in the commit message or in `docs/`.
- **Contributions** come as pull requests and follow [CONTRIBUTING.md](CONTRIBUTING.md). Escalated permissions (write access, the right to make a release) go only to a person who has contributed accepted changes over time, whose identity is known to the owner, and who uses two-factor authentication; the list above says who has them.
- **Review of changes**: every change to `main` is a pull request, and ten automatic checks must pass before it merges (tests on two Nim versions, the sanitizers, a short fuzz run, lint, coverage, the sign-off of every commit, and CodeQL on the Python tools and the workflows). An approval by a second person is **not** required: there is one active author, so a required approval would stop every merge. The checks are the gate.
- **Releases** are a tag signed with the maintainer's SSH key and nothing else ([docs/releasing.md](docs/releasing.md), [docs/verifying-releases.md](docs/verifying-releases.md)).
- **Security reports** go as in [SECURITY.md](SECURITY.md).

## If one maintainer cannot go on

The project must be able to close issues, accept changes and release a version within a week of the loss of either person. What each task needs, and who can do it:

| Task | What it needs | Who can do it |
|---|---|---|
| create and close issues, label and answer | write access | either |
| review and merge a pull request | write access; the ten checks pass (the ruleset on `main`) | either |
| make a release | write access to push a tag; the steps in [docs/releasing.md](docs/releasing.md); a release is only the signed tag, so no secret of a person is needed | either; the tag is signed with the key of whoever makes it, and that key is added to [docs/verifying-releases.md](docs/verifying-releases.md) |
| update the dependencies | Renovate opens the pull requests; merge them | either |
| change the settings of the repository, the rulesets, the security settings, give or take access, edit the badge entry | admin | the owner only (a personal repository has no role between write and owner) |
| read private vulnerability reports | admin or security manager | the owner only; see [SECURITY.md](SECURITY.md) |

Nothing else is needed: the CI keeps no secret that a person could lose, the project has no domain name, and the licence (MIT) lets anyone who has the repository carry on. The test results and what was run are in [docs/status.md](docs/status.md), so a successor does not start blind.

If the **owner** is the one who cannot go on, the second maintainer carries on with write access as above, but cannot change the settings, read a private vulnerability report or edit the badge entry: that needs the owner's account to be handed over or the repository to be transferred (Settings → Transfer ownership). Moving the project to an organisation with two owners removes this single point; it is on the [roadmap](docs/roadmap.md).

**Bus factor.** Nearly all the code is written by one person, so the bus-factor criterion of OpenSSF stays "Unmet": a second person with write access is a way to keep the project going, not a second author.
