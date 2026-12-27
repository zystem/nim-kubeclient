#!/usr/bin/env python3
"""Puts the nimble packages of kubeclient where nim-analyzer looks for them.

Called by the shared workflow nim-analyzer.yml of zystem/ci (input `deps-script`). The folder is
$NIM_ANALYZER_DEPS; each package goes into a folder of its own there. The packages are the ones
of kubeclient.nimble (pinned there), fetched by `nimble install --depsOnly` into a temporary
nimble folder, so nothing is written to ~/.nimble. Nothing runs through a shell.

Run by hand:  NIM_ANALYZER_DEPS=/some/empty/folder python3 -I tools/analyzer_deps.py
"""
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    target = os.environ.get("NIM_ANALYZER_DEPS", "")
    if not target:
        sys.exit("analyzer_deps: NIM_ANALYZER_DEPS is not set")
    dest = Path(target)
    dest.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        done = subprocess.run(["nimble", "install", "--depsOnly", "-y", "--nimbleDir:" + tmp],
                              cwd=ROOT, check=False)
        if done.returncode != 0:
            sys.exit("analyzer_deps: nimble install --depsOnly failed (exit code %d)" % done.returncode)
        pkgs = Path(tmp) / "pkgs2"
        if not pkgs.is_dir():
            sys.exit("analyzer_deps: nimble made no pkgs2 folder")
        for d in sorted(pkgs.iterdir()):
            # <name>-<version>-<checksum>: the folder in $NIM_ANALYZER_DEPS is the name and the version
            name = d.name.rsplit("-", 1)[0]
            shutil.copytree(d, dest / name)
            print("analyzer_deps: %s" % name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
