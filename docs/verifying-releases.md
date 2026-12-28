# Verifying a release

How to check that a release of nim-kubeclient was made by the maintainer. This is a how-to page for a user; the maintainer's side is [releasing.md](releasing.md).

A release is a **tag `vX.Y.Z` signed with the maintainer's SSH key**, and nothing else: the package is a library that nimble takes from git, so there is no archive, no checksum file and no binary to attach. (`v0.5.1` was made differently, `v0.5.2` and the releases after it are only the tag: its release page has an archive, a checksum and a signed provenance; see "What was run".)

1. **Get the tag and check it against the file of allowed signers** (it holds the key listed below, [allowed_signers](allowed_signers)):
   ```bash
   git clone https://github.com/zystem/nim-kubeclient && cd nim-kubeclient
   git -c gpg.ssh.allowedSignersFile=docs/allowed_signers tag -v vX.Y.Z
   ```
   It should print `Good "git" signature for azystem@gmail.com with ED25519 key SHA256:lW4afK66UsIcTD4xXiwz2vutEsLvEYqYk+pTx+MuPHo`.
2. **Compare the fingerprint** with the one on the maintainer's GitHub profile (Settings → SSH and GPG keys, as a signing key): the file in the repository is only as trustworthy as the repository. GitHub also shows the tag as "Verified".
3. **Take the source by the tag** in your `.nimble`: `requires "https://github.com/zystem/nim-kubeclient#vX.Y.Z"` (a tag, never a branch).

## The maintainers' tag-signing keys

Two SSH keys (ed25519), one for each maintainer.

The owner's key, used for `v0.5.1` and `v0.5.2`:

```
azystem@gmail.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHPp5WWSw0xFjlzPEtln90NY8dc7MUvkun/14yTINPM/
```

Its fingerprint is `SHA256:lW4afK66UsIcTD4xXiwz2vutEsLvEYqYk+pTx+MuPHo`. GitHub has it as a signing key: its API reports the tag object `8f7201a` as `verified: true`, reason `valid` (read on 2026-12-19, `gh api repos/zystem/nim-kubeclient/git/tags/<sha>`).

The key of the second maintainer, `Juliesergienko`, added on 2026-12-28 by the owner's decision. Its principal is `*`, so the key is accepted whatever e-mail the tagger gave, and `namespaces="git"` limits it to signatures made for git (not for any other use of the key):

```
* namespaces="git" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIB7KC9/qbsWxk9Uhvxkzbp0bP8tr60UZM7a+DdjtddsN
```

Its fingerprint is `SHA256:CJ6sDaGpNVxXxgfEprcfe2dzmDGtEaJmmhc2vsnVSgU`. No tag has been signed with it yet. The first one that is must print `Good "git" signature` with this fingerprint under `git tag -v`, and is checked that way before it is relied on.

## What was run

Run on 2026-12-19 on `v0.5.1` (tag object 8f7201a, commit 6abba8a): `git tag -v` with the allowed-signers file printed `Good "git" signature`; GitHub's API reports the tag object as `verified: true`, reason `valid`. On 2026-12-20 `python3 -I tools/release.py verify v0.5.1` printed the same line.

`v0.5.1` also has `nim-kubeclient-0.5.1.tar.gz`, its `.sha256` and its `.intoto.jsonl` on the release page (made by a workflow that has since been removed): `sha256sum -c` OK and `gh attestation verify ... --repo zystem/nim-kubeclient` exit code 0 were checked on 2026-12-19. These files are not made for later releases.

Run on 2026-12-24 on `v0.5.2` (commit b9fec11, the first release that is only a tag): `git tag -v` with the allowed-signers file and `python3 -I tools/release.py verify v0.5.2` printed `Good "git" signature` with the same key; GitHub's API reports the tag object as `verified: true`, reason `valid`; the release page has no files (`gh release view v0.5.2`).

Not run: a check on another machine than the maintainer's; a tag signed by a second maintainer.
