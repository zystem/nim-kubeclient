#!/usr/bin/env python3
"""Fails unless exactly one version of a nimble package is installed, and it is the given one.

usage: check_pkg_version.py NAME VERSION [PKGS2_DIR]   (PKGS2_DIR defaults to ~/.nimble/pkgs2)

The CI job that tests the lowest version of a dependency installs it first, because nimble takes
the newest one by itself; this proves that the tests then ran against that version only.
"""
import re
import sys
from pathlib import Path


def installed(name: str, pkgs2: Path):
    """The versions of the package in a pkgs2 folder: folders are <name>-<version>-<hash>."""
    pattern = re.compile(r"^%s-([0-9][^-]*)-[0-9a-f]{40}$" % re.escape(name))
    return sorted(m.group(1) for m in (pattern.match(p.name) for p in pkgs2.iterdir()) if m)


def main(argv) -> int:
    if len(argv) not in (3, 4):
        print(__doc__, file=sys.stderr)
        return 2
    name, version = argv[1], argv[2]
    pkgs2 = Path(argv[3]) if len(argv) == 4 else Path.home() / ".nimble" / "pkgs2"
    found = installed(name, pkgs2)
    if found != [version]:
        print("check_pkg_version: %s: wanted only %s, found %s in %s" % (name, version, found or "none", pkgs2),
              file=sys.stderr)
        return 1
    print("check_pkg_version: %s %s only" % (name, version))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
