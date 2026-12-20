#!/usr/bin/env python3
"""The steps of a release of this package, as one tool that the release workflow and a person both run.

usage: release.py check TAG [--main]   the tag, kubeclient.nimble and CHANGELOG.md agree; the tree is clean;
                                       HEAD is the tag's commit; with --main, HEAD is on origin/main
       release.py verify TAG           the tag is signed by a key of docs/allowed_signers (`git tag -v`)

A release is a tag signed with the maintainer's SSH key and nothing else: the package is a library
that nimble takes from git, so there is no file to build, sign or attach. Nothing runs through a
shell; git gets an argument list.
"""
import re
import subprocess
import sys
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


def verify(tag, root=ROOT, signers=None):
    """`git tag -v` with the allowed signers of the repository; returns what git prints."""
    signers = Path(signers) if signers else root / "docs" / "allowed_signers"
    if not signers.is_file():
        raise ReleaseError("no file of allowed signers: %s" % signers)
    done = subprocess.run(["git", "-C", str(root), "-c", "gpg.ssh.allowedSignersFile=" + str(signers),
                           "tag", "-v", "--", tag], capture_output=True, text=True)
    if done.returncode != 0:
        raise ReleaseError("the signature of %s is not good: %s" % (tag, (done.stderr + done.stdout).strip()))
    return (done.stderr + done.stdout).strip()


def main(argv):
    try:
        if len(argv) >= 3 and argv[1] == "check":
            check(argv[2], on_main="--main" in argv)
            print("ok: %s matches kubeclient.nimble and CHANGELOG.md, the tree is clean" % argv[2])
        elif len(argv) == 3 and argv[1] == "verify":
            print(verify(argv[2]))
        else:
            print(__doc__, file=sys.stderr)
            return 2
    except ReleaseError as e:
        print("release: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
