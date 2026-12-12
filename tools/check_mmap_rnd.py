#!/usr/bin/env python3
"""Stops with an error when vm.mmap_rnd_bits is above 28.

An AddressSanitizer binary built with an old libasan then crashes at start now and then and
prints AddressSanitizer:DEADLYSIGNAL; a run that counts such a start proves nothing. The cure is
`sysctl vm.mmap_rnd_bits=28` as root (in CI a step of the job does it; on a machine the owner does).

usage: check_mmap_rnd.py   (exit code 0: 28 or lower; 1: above 28 or unreadable)
"""
import sys
from pathlib import Path

LIMIT = 28
PATH = "/proc/sys/vm/mmap_rnd_bits"


def check(path=PATH):
    """Returns (ok, message)."""
    try:
        value = int(Path(path).read_text().strip())
    except (OSError, ValueError) as e:
        return False, "cannot read %s: %s" % (path, e)
    if value > LIMIT:
        return False, ("vm.mmap_rnd_bits is %d, above %d: an AddressSanitizer binary crashes at start now and then; "
                       "run `sysctl vm.mmap_rnd_bits=%d` as root" % (value, LIMIT, LIMIT))
    return True, "vm.mmap_rnd_bits is %d" % value


def main():
    ok, message = check()
    print(message, file=sys.stderr if not ok else sys.stdout)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
