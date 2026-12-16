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
   It should end with `✓ Verification succeeded!` and name the workflow `.github/workflows/release.yml` and the tag. Without network, use the bundle from the release: add `--bundle nim-kubeclient-X.Y.Z.tar.gz.intoto.jsonl`.
3. **The tag's signature**, if you want to check who made the tag (needs the maintainer's public key; ask in an issue or see the key list below):
   ```bash
   git tag -v vX.Y.Z
   ```

## The maintainer's tag-signing keys

None are published yet. The first signed tag will add its public key here.

## What was run

Not run: no release has been made by the workflow yet, so none of the commands above has been run on a real release, and the output shown is what the tools document, not what they printed here (2026-12-17).
