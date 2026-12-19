# Verifying a release

How to check that a release of nim-kubeclient is what the repository built. This is a how-to page for a user; the maintainer's side is [releasing.md](releasing.md).

You need the archive `nim-kubeclient-X.Y.Z.tar.gz` and its `.sha256` from the release page, and `gh` (GitHub's command-line tool, version 2.49 or newer).

1. **The checksum**:
   ```bash
   sha256sum -c nim-kubeclient-X.Y.Z.tar.gz.sha256
   ```
   It should print `nim-kubeclient-X.Y.Z.tar.gz: OK`.
2. **The provenance** (the signed statement that this repository's release workflow built the file):
   ```bash
   gh attestation verify nim-kubeclient-X.Y.Z.tar.gz --repo zystem/nim-kubeclient
   ```
   In a terminal it prints the checks it made and ends with `✓ Verification succeeded!` (not seen here: see "What was run"); it names the workflow `.github/workflows/release.yml` and the tag. Without network, use the bundle from the release: add `--bundle nim-kubeclient-X.Y.Z.tar.gz.intoto.jsonl`.
3. **The tag's signature**, if you want to check who made the tag. Put the key from the list below into a file of allowed signers (`echo 'azystem@gmail.com ssh-ed25519 AAAA...' > allowed_signers`) and:
   ```bash
   git -c gpg.ssh.allowedSignersFile=allowed_signers tag -v vX.Y.Z
   ```
   It should print `Good "git" signature for azystem@gmail.com with ED25519 key SHA256:lW4afK66UsIcTD4xXiwz2vutEsLvEYqYk+pTx+MuPHo`.

## The maintainer's tag-signing keys

One, an SSH key (ed25519), used for `v0.5.1`:

```
azystem@gmail.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHPp5WWSw0xFjlzPEtln90NY8dc7MUvkun/14yTINPM/
```

Its fingerprint is `SHA256:lW4afK66UsIcTD4xXiwz2vutEsLvEYqYk+pTx+MuPHo`. GitHub has it as a signing key: its API reports the tag object `8f7201a` as `verified: true`, reason `valid` (read on 2026-12-19, `gh api repos/zystem/nim-kubeclient/git/tags/<sha>`).

## What was run

Run on 2026-12-19 on `v0.5.1` (tag object 8f7201a, commit 6abba8a): the release workflow `release.yml` finished with success and made `nim-kubeclient-0.5.1.tar.gz` (94618 bytes), its `.sha256` and its `.intoto.jsonl`. `sha256sum -c` of the downloaded archive: OK. `gh attestation verify ... --repo zystem/nim-kubeclient`: exit code 0, with and without `--bundle`; with `--format json` the certificate names `https://github.com/zystem/nim-kubeclient/.github/workflows/release.yml@refs/tags/v0.5.1` and the commit 6abba8a. `git tag -v` with the allowed-signers file above: `Good "git" signature`.

Not run: the text that `gh attestation verify` prints in a terminal (the exit code was read with the output going to a file, where it printed nothing, so the `✓ Verification succeeded!` line above is what the tool documents); a check on another machine than the maintainer's; the "Verified" mark as it looks on the web page of the tag (the API value was read).
