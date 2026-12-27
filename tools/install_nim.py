#!/usr/bin/env python3
"""Installs Nim 2.4.0 for linux amd64 on a CI runner from the owner's mirror image: python3 -I tools/install_nim.py

The image is ghcr.io/zystem/nim-upstream (github.com/zystem/nim-pkg), pinned by digest below: the digest
fixes the bytes, and nothing is fetched from nim-lang.org, whose outage (HTTP 522, 2026-12-25) failed the
checks that downloaded Nim from it. The Nim in the image is the official 2.4.0 build, in /opt/nim. It is
copied out of a container that is never started, and its bin/ directory is put on the PATH of the later
steps of the job (GITHUB_PATH).

Only what Python cannot do runs as a program: docker, with an argument list and no shell. Docker comes
with the GitHub runners.
"""
import os
import subprocess
import sys
from pathlib import Path

VERSION = "2.4.0"
IMAGE = ("ghcr.io/zystem/nim-upstream:2.4.0@"
         "sha256:90010b41fe07ef09c9f489062cf04e5b7cbbeeafb03d90058588deab46f2798c")


def docker(*args: str) -> str:
    done = subprocess.run(["docker", *args], check=True, capture_output=True, text=True)
    return done.stdout.strip()


def banner(nim: Path) -> str:
    return subprocess.run([str(nim), "--version"], check=True, capture_output=True, text=True).stdout


def install(temp: str, github_path: str, run=docker, version_banner=banner) -> int:
    """Copies /opt/nim of the image to <temp>/nim-<version>, checks it and adds its bin/ to GITHUB_PATH."""
    target = Path(temp) / ("nim-" + VERSION)
    if target.exists():
        print("install_nim: %s exists already" % target, file=sys.stderr)
        return 2
    run("pull", "--quiet", IMAGE)
    container = run("create", IMAGE)
    try:
        run("cp", container + ":/opt/nim", str(target))
    finally:
        run("rm", container)
    bindir = target / "bin"
    for tool in ("nim", "nimble"):
        if not (bindir / tool).is_file():
            print("install_nim: %s is missing" % (bindir / tool), file=sys.stderr)
            return 1
    said = version_banner(bindir / "nim")
    if "Version %s " % VERSION not in said:
        print("install_nim: nim says %r, expected %s" % (said.splitlines()[0] if said else "", VERSION),
              file=sys.stderr)
        return 1
    with open(github_path, "a", encoding="utf-8") as f:
        f.write("%s\n" % bindir)
    print("install_nim: Nim %s in %s" % (VERSION, bindir))
    return 0


def main() -> int:
    temp = os.environ.get("RUNNER_TEMP")
    github_path = os.environ.get("GITHUB_PATH")
    if not temp or not github_path:
        print("install_nim: RUNNER_TEMP and GITHUB_PATH must be set (this runs in CI)", file=sys.stderr)
        return 2
    return install(temp, github_path)


if __name__ == "__main__":
    sys.exit(main())
