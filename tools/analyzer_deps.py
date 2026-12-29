#!/usr/bin/env python3
"""Puts the nimble packages of kubeclient where nim-analyzer looks for them.

Called by the shared workflow nim-analyzer.yml of zystem/ci (input `deps-script`). The folder is
$NIM_ANALYZER_DEPS; each package goes into a folder of its own there. The packages are the ones
of kubeclient.nimble (pinned there), fetched by `nimble install --depsOnly` into a temporary
nimble folder, so nothing is written to ~/.nimble. The runner of the shared workflow has no Nim: when
`nimble` is not on the PATH, Nim 2.4.0 is copied from the mirror image by tools/install_nim.py into a
temporary folder and its bin/ is put on the PATH of nimble only. Nothing runs through a shell.

Run by hand:  NIM_ANALYZER_DEPS=/some/empty/folder python3 -I tools/analyzer_deps.py
"""
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parent.parent


def load_install_nim():
    spec = importlib.util.spec_from_file_location("install_nim", ROOT / "tools" / "install_nim.py")
    if spec is None or spec.loader is None:
        sys.exit("analyzer_deps: cannot load tools/install_nim.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def nim_environment(work: Path) -> dict:
    """The environment for nimble: the PATH has Nim, from the mirror image when the runner has none."""
    env = dict(os.environ)
    if shutil.which("nimble"):
        return env
    mod = load_install_nim()
    path_file = work / "github_path"
    path_file.write_text("", encoding="utf-8")
    if mod.install(str(work), str(path_file)) != 0:
        sys.exit("analyzer_deps: Nim could not be installed from the mirror image")
    bindir = path_file.read_text(encoding="utf-8").strip()
    env["PATH"] = bindir + os.pathsep + env.get("PATH", "")
    return env


def main() -> int:
    target = os.environ.get("NIM_ANALYZER_DEPS", "")
    if not target:
        sys.exit("analyzer_deps: NIM_ANALYZER_DEPS is not set")
    dest = Path(target)
    dest.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp, tempfile.TemporaryDirectory() as work:
        env = nim_environment(Path(work))
        done = subprocess.run(["nimble", "install", "--depsOnly", "-y", "--nimbleDir:" + tmp],
                              cwd=ROOT, env=env, check=False)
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
