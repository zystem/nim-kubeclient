# Releasing

How the maintainer makes a release. This is a how-to page; how a user checks one is in [verifying-releases.md](verifying-releases.md).

A release is a tag `vX.Y.Z` on a commit of `main`. The package is a library that nimble takes from git, so the release is **the signed tag and nothing else**: no archive, no checksum file, no attached binary. The workflow `release.yml` (the shared `release-library.yml` of [zystem/ci](https://github.com/zystem/ci), pinned by commit hash) checks the pushed tag again and makes the GitHub release page with the notes and no files.

## Steps

0. **Check the dependencies.** The package has three: `bearssl_tls` (and the `bearssl` it brings; both the maintainer's own), `yyjson`, and `unittest2` (tests only). No tool reports advisories for Nim packages, so look by hand: the Security tab and the releases of each repository, and the pinned commit in `kubeclient.nimble` against its newest release. Write the result in the pull request that sets the date in the changelog. Renovate watches the GitHub Actions and base images.
1. **Everything is merged and green.** The eleven required checks pass on the commit that will be tagged.
2. **`kubeclient.nimble` has the version** `X.Y.Z`, and **`CHANGELOG.md` has a section `## X.Y.Z - YYYY-MM-DD`** with a real date (`not yet released` is refused). Move the date in a pull request, merge it.
3. **Make a signed tag** on `main`, with your own key (not pushed yet):
   ```bash
   git checkout main && git pull --ff-only
   git -c gpg.format=ssh -c user.signingkey=<key>.pub tag -s vX.Y.Z -m "vX.Y.Z"
   ```
   (Plain `git tag -s` does it when git is already set to sign with your key.) A second maintainer adds the public key to [allowed_signers](allowed_signers) and to [verifying-releases.md](verifying-releases.md) in a pull request before the first tag signed with it.
4. **Check locally, then push the tag**:
   ```bash
   python3 -I tools/release.py check vX.Y.Z --main
   python3 -I tools/release.py verify vX.Y.Z
   git push origin vX.Y.Z
   ```
   `check` stops when the tree is not clean, HEAD is not the tag, the nimble version or the CHANGELOG disagree with the tag, or the commit is not on `origin/main`. `verify` stops when the signature is not by a key of `allowed_signers`. If either stops, `git tag -d vX.Y.Z`, mend, and tag again before the push.
5. **Look at the release on GitHub**: the tag shows "Verified", and `release.yml` made the release page with the section of `CHANGELOG.md` as its notes (it fails when the tag is not annotated, not signed by a key of `allowed_signers`, or not on `main`).

## If it fails

The tag is already pushed. Delete the tag, mend the cause in a pull request, and tag again with a new commit; never move a tag that someone may have used.

## Status

`v0.5.1` was made with an earlier workflow of this repository (2026-12-19, run 50497035422, success). That workflow was removed on 2026-12-20, and `tools/release.py` lost its `same`, `build` and `bundle` commands.

`v0.5.2` is the first release made by the steps above: tagged on 2026-12-24 (commit b9fec11) with the maintainer's key, `tools/release.py check v0.5.2 --main` and `verify v0.5.2` passed before the push, and `release.yml` (run 51649526301, `release-library.yml` of zystem/ci v0.1.2) ended with success: the six test jobs and the release job. The release page has the CHANGELOG section as its notes and no files; GitHub reports the tag object as `verified: true`, reason `valid`. Not run: a release whose tag is signed by a second maintainer; the failure path of the workflow (a tag that is not signed or not on `main`).

`v0.5.3` (2026-12-30, commit 8aede4f, pull request 75) was made by the same steps: the tag was signed with the key of `~/.ssh/zystem.pub`, `check` and `verify` passed before the push, `release.yml` (run 52844582089, `release-library.yml` of zystem/ci v0.1.5) ended with success, and GitHub reports the tag as `verified: true`, reason `valid`; the release page has the CHANGELOG section and no files. Not run: a release whose tag is signed by a second maintainer.
