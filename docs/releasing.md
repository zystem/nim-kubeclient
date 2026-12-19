# Releasing

How the maintainer makes a release. This is a how-to page; how a user checks one is in [verifying-releases.md](verifying-releases.md).

A release is a tag `vX.Y.Z` on a commit of `main`. The package is a library that nimble takes from git, so the released file is the **source archive of the tag** (`nim-kubeclient-X.Y.Z.tar.gz`), with its SHA-256 and a signed provenance.

## Steps

0. **Check the dependencies.** The package has three: `bearssl_tls` (and the `bearssl` it brings; both the maintainer's own), `yyjson`, and `unittest2` (tests only). No tool reports advisories for Nim packages, so look by hand: the Security tab and the releases of each repository, and the pinned commit in `kubeclient.nimble` against its newest release. Write the result in the pull request that sets the date in the changelog. Renovate watches the GitHub Actions and base images.
1. **Everything is merged and green.** The eight required checks pass on the commit that will be tagged.
2. **`kubeclient.nimble` has the version** `X.Y.Z`, and **`CHANGELOG.md` has a section `## X.Y.Z - YYYY-MM-DD`** with a real date (`not yet released` is refused). Move the date in a pull request, merge it.
3. **Make a signed tag** on `main`, with your own key (not pushed yet):
   ```bash
   git checkout main && git pull --ff-only
   git tag -s vX.Y.Z -m "vX.Y.Z"
   ```
   `-s` signs with the key that git is set to use (an SSH key or a GPG key). An unsigned tag still releases; the signature is for people who check it ([verifying-releases.md](verifying-releases.md)).
4. **Check locally** (the command the workflow runs first), then push the tag:
   ```bash
   python3 -I tools/release.py check vX.Y.Z --main
   git push origin vX.Y.Z
   ```
   The check stops when the tree is not clean, HEAD is not the tag, the nimble version or the CHANGELOG disagree with the tag, or the commit is not on `origin/main`. If it stops, `git tag -d vX.Y.Z`, mend, and tag again before the push.
5. **The workflow `release.yml` does the rest** (`.github/workflows/release.yml`): it runs the same check, builds the archive twice and fails if the two differ, makes the attestation, verifies it with `gh attestation verify`, and creates the GitHub release with the archive, `nim-kubeclient-X.Y.Z.tar.gz.sha256`, `nim-kubeclient-X.Y.Z.tar.gz.intoto.jsonl` (the attestation bundle) and the CHANGELOG section as the notes.
6. **Look at the release**: the three files are there, and the verify command of [verifying-releases.md](verifying-releases.md) works on the archive you download.

## What the workflow guarantees, and what not

- The files are made from a clean tree of the tag; nothing is written into the tree before the check.
- The archive is a function of the commit: `git archive` and a gzip with no timestamp. Two builds on the runner must give one SHA-256; the build on another machine with a different zlib may differ in the gzip bytes, not in the files inside.
- The provenance is a signed statement by GitHub that the workflow `release.yml` of this repository built the file from this commit. It is SLSA **Build L2** at most: the build runs in a workflow of this repository that the project's own steps could change, so L3 is not claimed.
- It does not run the tests: they ran on the commit before the merge (step 1). It does not publish to the nimble list; that is by tag of the repository.

## If it fails

The tag is already pushed. Delete the tag and the failed release (if any), mend the cause in a pull request, and tag again with a new commit; never move a tag that someone may have used.

## Status

Run on 2026-12-19: the workflow ran on GitHub once, for `v0.5.1` (run 50497035422, success): check, two builds with one SHA-256, attestation, `gh attestation verify`, release with three files. What was read afterwards is in [verifying-releases.md](verifying-releases.md). The tag was signed with an SSH key (`git -c gpg.format=ssh -c user.signingkey=<key>.pub tag -s`), because no GPG key was set up.

Not run: a failed release (the "If it fails" steps), a release from another machine, `tools/release.py` against a real second release.
