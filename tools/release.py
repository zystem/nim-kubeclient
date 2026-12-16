#!/usr/bin/env python3
"""The steps of a release of this package, as one tool that the release workflow and a person both run.

usage: release.py check TAG [--main]   the tag, kubeclient.nimble and CHANGELOG.md agree; the tree is clean;
                                       HEAD is the tag's commit; with --main, HEAD is on origin/main
       release.py same TAG             build the source archive twice: the two files must be identical
       release.py build TAG OUTDIR     write OUTDIR/nim-kubeclient-X.Y.Z.tar.gz, its .sha256 and notes.md
       release.py bundle ARCHIVE BUNDLE  copy the attestation BUNDLE next to ARCHIVE as ARCHIVE.intoto.jsonl

A release is the source archive of the tag (`git archive`, gzip with no timestamp), because the
package is a library that nimble takes from git: there is no binary. The archive is a function of the
commit alone, so the same tag gives the same SHA-256 on any machine that has the same zlib. Nothing
runs through a shell; git gets an argument list.
"""
import gzip
import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NAME = "nim-kubeclient"
TAG_RE = re.compile(r"^v(\d+\.\d+\.\d+)$")


class ReleaseError(Exception):
    pass


def git(*args, root=ROOT, binary=False):
    done = subprocess.run(["git", "-C", str(root)] + list(args), capture_output=True)
    if done.returncode != 0:
        raise ReleaseError("git %s failed: %s" % (" ".join(args), done.stderr.decode(errors="replace").strip()))
    return done.stdout if binary else done.stdout.decode()


def version_of(tag):
    m = TAG_RE.match(tag)
    if not m:
        raise ReleaseError("the tag %r is not vX.Y.Z" % tag)
    return m.group(1)


def nimble_version(root):
    m = re.search(r'^version\s*=\s*"([^"]+)"', (root / "kubeclient.nimble").read_text(), re.M)
    if not m:
        raise ReleaseError("kubeclient.nimble has no version")
    return m.group(1)


def changelog_section(root, version):
    """The text under `## VERSION - DATE`; the date must be a date, not 'not yet released'."""
    text = (root / "CHANGELOG.md").read_text()
    m = re.search(r"^## %s - (\S.*)$" % re.escape(version), text, re.M)
    if not m:
        raise ReleaseError("CHANGELOG.md has no section for %s" % version)
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", m.group(1).strip()):
        raise ReleaseError("the CHANGELOG section of %s is dated %r, not a date" % (version, m.group(1)))
    rest = text[m.end():]
    nxt = re.search(r"^## ", rest, re.M)
    return rest[:nxt.start()].strip() + "\n" if nxt else rest.strip() + "\n"


def check(tag, root=ROOT, on_main=False):
    version = version_of(tag)
    if nimble_version(root) != version:
        raise ReleaseError("kubeclient.nimble says %s, the tag says %s" % (nimble_version(root), version))
    changelog_section(root, version)
    dirty = git("status", "--porcelain", "--untracked-files=all", root=root)
    if dirty.strip():
        raise ReleaseError("the tree is not clean:\n" + dirty)
    head = git("rev-parse", "HEAD", root=root).strip()
    tagged = git("rev-parse", tag + "^{commit}", root=root).strip()
    if head != tagged:
        raise ReleaseError("HEAD is %s, the tag %s is %s" % (head, tag, tagged))
    if on_main:
        git("merge-base", "--is-ancestor", head, "origin/main", root=root)


def build(tag, out, root=ROOT):
    version = version_of(tag)
    base = "%s-%s" % (NAME, version)
    tar = git("archive", "--format=tar", "--prefix=%s/" % base, tag, root=root, binary=True)
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    archive = out / (base + ".tar.gz")
    archive.write_bytes(gzip.compress(tar, compresslevel=9, mtime=0))
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    (out / (base + ".tar.gz.sha256")).write_text("%s  %s\n" % (digest, archive.name))
    (out / "notes.md").write_text(changelog_section(root, version))
    return archive, digest


def same(tag, root=ROOT):
    with tempfile.TemporaryDirectory() as a, tempfile.TemporaryDirectory() as b:
        _, d1 = build(tag, a, root)
        _, d2 = build(tag, b, root)
    if d1 != d2:
        raise ReleaseError("two builds of %s differ: %s and %s" % (tag, d1, d2))
    return d1


def main(argv):
    try:
        if len(argv) >= 3 and argv[1] == "check":
            check(argv[2], on_main="--main" in argv)
            print("ok: %s matches kubeclient.nimble and CHANGELOG.md, the tree is clean" % argv[2])
        elif len(argv) == 3 and argv[1] == "same":
            print("two builds are identical: sha256 %s" % same(argv[2]))
        elif len(argv) == 4 and argv[1] == "build":
            archive, digest = build(argv[2], argv[3])
            print("%s sha256 %s" % (archive, digest))
        elif len(argv) == 4 and argv[1] == "bundle":
            dst = Path(argv[2] + ".intoto.jsonl")
            shutil.copyfile(argv[3], dst)
            print(dst)
        else:
            print(__doc__, file=sys.stderr)
            return 2
    except ReleaseError as e:
        print("release: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
