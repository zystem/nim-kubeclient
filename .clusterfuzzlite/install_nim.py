#!/usr/bin/env python3
"""Installs a Nim release into a folder: install_nim.py VERSION SHA256 DESTINATION.

The archive is downloaded from nim-lang.org and used only when its SHA-256 is the one given.
"""
import hashlib
import sys
import tarfile
import urllib.request
from pathlib import Path


def main(argv):
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    version, want, dest = argv[1], argv[2].lower(), Path(argv[3])
    url = "https://nim-lang.org/download/nim-%s-linux_x64.tar.xz" % version
    # nim-lang.org answers 403 to the default Python User-Agent
    req = urllib.request.Request(url, headers={"User-Agent": "install_nim.py"})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
    got = hashlib.sha256(data).hexdigest()
    if got != want:
        print("the SHA-256 of %s is %s, not %s" % (url, got, want), file=sys.stderr)
        return 1
    tmp = Path("/tmp/nim.tar.xz")
    tmp.write_bytes(data)
    dest.mkdir(parents=True, exist_ok=True)
    with tarfile.open(tmp) as t:
        t.extractall(dest, filter="data")
    # the archive holds one folder, nim-<version>/
    top = dest / ("nim-" + version)
    for item in top.iterdir():
        item.rename(dest / item.name)
    top.rmdir()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
