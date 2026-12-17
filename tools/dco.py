#!/usr/bin/env python3
"""Developer Certificate of Origin check: every commit of a pull request carries a sign-off.

usage: dco.py BASE HEAD     the commits in BASE..HEAD (merge commits left out)

A commit passes when its message has a line `Signed-off-by: Name <email>` whose email is the
author's or the committer's (`git commit -s` writes it). A commit made by a bot (the author name
ends in `[bot]`) is exempt. Prints the commits that fail and exits 1; the text of DCO.md is what
the sign-off certifies. Nothing runs through a shell; git gets an argument list.
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SIGNOFF = re.compile(r"^Signed-off-by: .+ <([^<>\s]+)>\s*$", re.M)


def git(*args, root=ROOT):
    done = subprocess.run(["git", "-C", str(root)] + list(args), capture_output=True, text=True)
    if done.returncode != 0:
        raise SystemExit("git %s failed: %s" % (" ".join(args), done.stderr.strip()))
    return done.stdout


def failures(base, head, root=ROOT):
    """The commits in base..head without a valid sign-off: [(short hash, subject, why)]."""
    bad = []
    for sha in git("rev-list", "--no-merges", base + ".." + head, root=root).split():
        # fields are separated by a unit separator, the message is the last one
        author_name, author_email, committer_email, subject, body = git(
            "log", "-1", "--format=%an\x1f%ae\x1f%ce\x1f%s\x1f%B", sha, root=root).split("\x1f", 4)
        if author_name.endswith("[bot]"):
            continue
        emails = {e.lower() for e in SIGNOFF.findall(body)}
        if not emails:
            bad.append((sha[:10], subject, "no Signed-off-by line (git commit -s)"))
        elif author_email.lower() not in emails and committer_email.lower() not in emails:
            bad.append((sha[:10], subject, "the Signed-off-by email is neither the author's nor the committer's"))
    return bad


def main(argv):
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    bad = failures(argv[1], argv[2])
    for sha, subject, why in bad:
        print("DCO: %s %s: %s" % (sha, subject, why), file=sys.stderr)
    print("%d commit(s) without a valid sign-off" % len(bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
