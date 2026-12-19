#!/usr/bin/env python3
"""Builds the fuzz targets of fuzz/ for ClusterFuzzLite (the same targets `tools/fuzz.py` runs by itself).

usage: clusterfuzzlite.py build

It runs inside the image of .clusterfuzzlite/Dockerfile and reads what ClusterFuzzLite sets:
OUT (where the targets go), SANITIZER (address or undefined), CC, CFLAGS, LIB_FUZZING_ENGINE.
For each target fuzz/fuzz_<name>.nim it writes to OUT:
  fuzz_<name>                    the libFuzzer binary
  fuzz_<name>_seed_corpus.zip    fuzz/regress/<name>/ and fuzz/corpus/<name>/
  fuzz_<name>.dict               the target's dictionary, if there is one
  fuzz_<name>.options            max_len, as `tools/fuzz.py` uses
Nothing runs through a shell; the compiler gets an argument list.
"""
import os
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FUZZ = ROOT / "fuzz"
SANITIZERS = {"address": "address", "undefined": "undefined"}


def targets():
    return sorted(p.stem[len("fuzz_"):] for p in FUZZ.glob("fuzz_*.nim"))


def sanitizer_flag(sanitizer):
    """The -fsanitize value for ClusterFuzzLite's SANITIZER; others (memory) are refused."""
    if sanitizer not in SANITIZERS:
        raise ValueError("the sanitizer %r is not supported: use address or undefined" % sanitizer)
    return SANITIZERS[sanitizer]


def dictionary(name):
    """The dictionary of a target: fuzz/<name>.dict, and the YAML one for the kubeconfig target."""
    for d in (name, "yaml" if name == "kubeconfig" else name):
        if (FUZZ / (d + ".dict")).is_file():
            return FUZZ / (d + ".dict")
    return None


def nim_command(name, env, out, nimcache):
    san = sanitizer_flag(env.get("SANITIZER", "address"))
    cc = env.get("CC", "clang")
    cflags = env.get("CFLAGS", "")
    link = env.get("LIB_FUZZING_ENGINE", "-fsanitize=fuzzer")
    passc = cflags + " -fsanitize=" + san + (" -fno-sanitize-recover=undefined" if san == "undefined" else "")
    return ["nim", "c", "--cc:clang", "--clang.exe:" + cc, "--clang.linkerexe:" + cc,
            "--noMain:on", "--mm:orc", "--threads:on", "-d:useMalloc", "-d:release",
            "-d:noSignalHandler", "--debugger:native", "--path:" + str(ROOT / "src"),
            "--nimcache:" + str(nimcache), "--hints:off", "--verbosity:0",
            "--passC:" + passc, "--passL:" + link + " -fsanitize=" + san,
            "--out:" + str(out / ("fuzz_" + name)), str(FUZZ / ("fuzz_" + name + ".nim"))]


def seed_zip(name, out):
    """Writes OUT/fuzz_<name>_seed_corpus.zip; returns how many files it holds."""
    n = 0
    path = out / ("fuzz_" + name + "_seed_corpus.zip")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for sub in ("regress", "corpus"):
            d = FUZZ / sub / name
            if d.is_dir():
                for f in sorted(d.iterdir()):
                    if f.is_file():
                        z.write(f, sub + "-" + f.name)
                        n += 1
    return n


def build(env):
    out = Path(env["OUT"])
    out.mkdir(parents=True, exist_ok=True)
    work = Path(env.get("WORK", "/tmp"))
    names = targets()
    if not names:
        print("no fuzz/fuzz_*.nim", file=sys.stderr)
        return 2
    dep = subprocess.run(["nimble", "install", "--depsOnly", "-y"], cwd=ROOT)
    if dep.returncode != 0:
        print("nimble install --depsOnly failed", file=sys.stderr)
        return 1
    for name in names:
        done = subprocess.run(nim_command(name, env, out, work / "nimcache" / name), cwd=ROOT)
        if done.returncode != 0:
            print("build of fuzz_%s failed" % name, file=sys.stderr)
            return 1
        n = seed_zip(name, out)
        d = dictionary(name)
        if d is not None:
            (out / ("fuzz_" + name + ".dict")).write_bytes(d.read_bytes())
        (out / ("fuzz_" + name + ".options")).write_text("[libfuzzer]\nmax_len = 65536\n")
        print("fuzz_%s: built, %d seed file(s)%s" % (name, n, ", with a dictionary" if d else ""))
    return 0


def main(argv):
    if len(argv) != 2 or argv[1] != "build":
        print(__doc__, file=sys.stderr)
        return 2
    if not os.environ.get("OUT"):
        print("OUT is not set: this runs inside the ClusterFuzzLite image", file=sys.stderr)
        return 2
    return build(os.environ)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
