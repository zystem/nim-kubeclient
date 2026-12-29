#!/usr/bin/env python3
"""Builds and runs the fuzz targets of fuzz/ (clang and libFuzzer), and writes JUnit XML.

usage: fuzz.py --seconds N --corpus DIR --crashes DIR --junit FILE [--cache DIR]

The same four flags in every repository (the one entry point that a runner calls: GitHub on a pull
request, CiNim; Buildbot until 2026-12-27). N seconds are divided among the targets (fuzz/fuzz_<name>.nim).
For each target, in this order:
  1. builds it (clang, libFuzzer, AddressSanitizer, UndefinedBehaviorSanitizer) in a temporary folder;
  2. replays every file of fuzz/regress/<name>/, of fuzz/corpus/<name>/ and of CRASHES/<name>/ (the
     crashes that an earlier run saved), without fuzzing: a failure here is a fault that came back;
  3. when CORPUS/<name>/ is empty, copies fuzz/corpus/<name>/ into it (the seed);
  4. fuzzes for its share of the seconds, starting from CORPUS/<name>/; a crash is written to
     CRASHES/<name>/;
  5. merges the corpus (libFuzzer -merge=1) so that it does not grow without end.
CORPUS outlives the run. With --cache DIR (it outlives the run but may be wiped at any time) the nimble
packages (DIR/nimble) and the Nim compiler's C cache (DIR/nimcache) go there and nowhere else, so that the
next run does not fetch and compile everything again; without it they are in the default places
(~/.nimble) and in the temporary folder. Nothing else is kept outside the given folders (the build is in a temporary
folder), nothing uses the network while it fuzzes (the packages of kubeclient.nimble are fetched first
with `nimble install --depsOnly -y`), no secret is read. Nothing runs through a shell.

The JUnit file has one test case for each target, with the properties seconds_requested,
seconds_measured (the time the fuzzer really ran, measured here), execs and corpus_files. A crash or a
failed replay is a failure; a target that did not build or did not run is an error. Exit code 0 only
when no target failed and each one measured at least 90 % of its seconds.
vm.mmap_rnd_bits above 28 stops the run before the build (see tools/check_mmap_rnd.py); a value that
cannot be read (not root) is written to stderr and into the property mmap_rnd_bits, and the run goes on.
"""
import argparse
import importlib.util
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FUZZ = ROOT / "fuzz"
SANITIZE = "address,undefined"
MIN_SHARE = 0.9
ENV = dict(os.environ,
           ASAN_OPTIONS="detect_leaks=1:strict_string_checks=1:halt_on_error=1",
           UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1")


def targets():
    return sorted(p.stem[len("fuzz_"):] for p in FUZZ.glob("fuzz_*.nim"))


def split_seconds(total, count):
    """The seconds of each of `count` targets; the sum is `total` (the first ones get the remainder)."""
    base, extra = divmod(total, count)
    return [base + (1 if i < extra else 0) for i in range(count)]


def parse_execs(text):
    """The number of runs in the last `Done N runs in S second(s)` line of libFuzzer; 0 when there is none."""
    found = re.findall(r"^Done (\d+) runs in \d+ second", text, re.M)
    return int(found[-1]) if found else 0


def files_of(*dirs):
    return sorted(str(f) for d in dirs if d.is_dir() for f in d.iterdir() if f.is_file())


def seed(corpus, repo_seed):
    """Copies the repository's seed corpus into an empty `corpus`; returns how many files were copied."""
    corpus.mkdir(parents=True, exist_ok=True)
    if any(corpus.iterdir()):
        return 0
    n = 0
    if repo_seed.is_dir():
        for f in repo_seed.iterdir():
            if f.is_file():
                shutil.copy2(f, corpus / f.name)
                n += 1
    return n


def mmap_rnd_bits():
    """(stop, text): stop is True when the value is above 28; text goes into the property."""
    spec = importlib.util.spec_from_file_location("check_mmap_rnd", ROOT / "tools" / "check_mmap_rnd.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    try:
        value = int(Path(mod.PATH).read_text().strip())
    except (OSError, ValueError) as e:
        return False, "unreadable (%s)" % e.__class__.__name__
    ok, message = mod.check()
    if not ok:
        print(message, file=sys.stderr)
    return not ok, str(value)


def nimble_dir(cache):
    return ["--nimbleDir:" + str(cache / "nimble")] if cache else []


def nim_packages(cache):
    """The packages that nimble put in the cache are given to the compiler by their folder."""
    return ["--nimblePath:" + str(cache / "nimble" / "pkgs2")] if cache else []


def git_env(cache, environ=None):
    """The environment for nimble: git may use the clones in the cache although another user made them.

    The cache comes back from a CI cache with the owner of the runner, and the fuzzing runs in a
    container as another user: git then stops with "detected dubious ownership" (exit code 128) when
    nimble fetches the tags of a package, so a new version of a dependency could never be taken. Each
    clone that is already there is named as safe (GIT_CONFIG_COUNT, no file is written); no other
    folder is, and nothing is switched off.
    """
    env = dict(os.environ if environ is None else environ)
    folders = sorted(d for d in (cache / "nimble" / "pkgcache").iterdir() if d.is_dir()) \
        if cache and (cache / "nimble" / "pkgcache").is_dir() else []
    if not folders:
        return env
    first = int(env.get("GIT_CONFIG_COUNT", "0"))
    for i, d in enumerate(folders):
        env["GIT_CONFIG_KEY_%d" % (first + i)] = "safe.directory"
        env["GIT_CONFIG_VALUE_%d" % (first + i)] = str(d)
    env["GIT_CONFIG_COUNT"] = str(first + len(folders))
    return env


def install_dependencies(cache=None):
    """The packages of kubeclient.nimble, fetched before any fuzzing starts (the runner has no step for it)."""
    if cache:
        (cache / "nimble").mkdir(parents=True, exist_ok=True)
    done = subprocess.run(["nimble", "install", "--depsOnly", "-y"] + nimble_dir(cache), cwd=ROOT,
                          capture_output=True, text=True, env=git_env(cache))
    return done.returncode, (done.stdout + done.stderr)[-3000:]


def build(name, work, cache=None):
    nimcache = (cache / "nimcache" if cache else work / "nimcache") / name
    cmd = ["nim", "c", "--cc:clang", "--noMain:on", "--mm:orc", "--threads:on", "-d:useMalloc", "-d:release",
           "-d:noSignalHandler", "--debugger:native", "--path:" + str(ROOT / "src"),
           "--nimcache:" + str(nimcache), "--hints:off", "--verbosity:0"] + nim_packages(cache) + [
           "--passC:-fsanitize=fuzzer-no-link," + SANITIZE + " -fno-sanitize-recover=undefined",
           "--passL:-fsanitize=fuzzer," + SANITIZE,
           "--out:" + str(work / ("fuzz_" + name)), str(FUZZ / ("fuzz_" + name + ".nim"))]
    done = subprocess.run(cmd, capture_output=True, text=True)
    return done.returncode, (done.stdout + done.stderr)[-3000:]


def replay(binary, name, crashes):
    inputs = files_of(FUZZ / "regress" / name, FUZZ / "corpus" / name, crashes)
    if not inputs:
        return 0, "0 input(s)"
    done = subprocess.run([str(binary), "-runs=1"] + inputs, capture_output=True, text=True, env=ENV)
    return done.returncode, "%d input(s)\n%s" % (len(inputs), (done.stdout + done.stderr)[-3000:])


def dictionary(name):
    # a dictionary of the target's own (fuzz/<name>.dict); the kubeconfig target uses the YAML one
    for d in (name, "yaml" if name == "kubeconfig" else name):
        if (FUZZ / (d + ".dict")).is_file():
            return ["-dict=" + str(FUZZ / (d + ".dict"))]
    return []


def fuzz(binary, name, seconds, corpus, crashes):
    cmd = [str(binary), "-max_total_time=%d" % seconds, "-max_len=65536",
           "-artifact_prefix=%s/" % crashes] + dictionary(name) + [str(corpus)]
    t = time.monotonic()
    done = subprocess.run(cmd, capture_output=True, text=True, env=ENV)
    measured = time.monotonic() - t
    text = done.stdout + done.stderr
    return done.returncode, measured, parse_execs(text), text[-3000:]


def merge(binary, corpus, work):
    """Keeps in `corpus` only the inputs that add coverage. Returns (code, text)."""
    merged = work / "merged"
    merged.mkdir()
    done = subprocess.run([str(binary), "-merge=1", str(merged), str(corpus)],
                          capture_output=True, text=True, env=ENV)
    if done.returncode != 0:
        return done.returncode, (done.stdout + done.stderr)[-3000:]
    kept = [f for f in merged.iterdir() if f.is_file()]
    if kept:
        for f in files_of(corpus):
            os.unlink(f)
        for f in kept:
            shutil.move(str(f), str(corpus / f.name))
    return 0, "%d file(s) kept" % len(kept)


def run_target(name, seconds, corpus_dir, crashes_dir, work, cache=None):
    """One target: returns a dict with the verdict and the properties."""
    r = {"name": name, "requested": seconds, "measured": 0.0, "execs": 0, "corpus_files": 0,
         "kind": None, "text": ""}
    code, text = build(name, work, cache)
    if code != 0:
        r.update(kind="error", text="build failed:\n" + text)
        return r
    binary = work / ("fuzz_" + name)
    corpus = corpus_dir / name
    crashes = crashes_dir / name
    crashes.mkdir(parents=True, exist_ok=True)
    code, text = replay(binary, name, crashes)
    if code != 0:
        r.update(kind="failure", text="replay failed:\n" + text)
        return r
    seed(corpus, FUZZ / "corpus" / name)
    code, measured, execs, text = fuzz(binary, name, seconds, corpus, crashes)
    r.update(measured=measured, execs=execs, text=text)
    if code != 0:
        r.update(kind="failure", text="the fuzzer stopped with exit code %d (a crash is in %s):\n%s" % (code, crashes, text))
    elif measured < MIN_SHARE * seconds:
        r.update(kind="failure", text="measured %.1f s of %d s requested (under %d %%):\n%s"
                 % (measured, seconds, MIN_SHARE * 100, text))
    mcode, mtext = merge(binary, corpus, work)
    r["corpus_files"] = len(files_of(corpus))
    if mcode != 0 and r["kind"] is None:
        r.update(kind="error", text="merge failed:\n" + mtext)
    return r


def write_junit(path, results, rnd_bits):
    suite = ET.Element("testsuite", name="fuzz", tests=str(len(results)),
                       failures=str(sum(1 for r in results if r["kind"] == "failure")),
                       errors=str(sum(1 for r in results if r["kind"] == "error")), skipped="0")
    props = ET.SubElement(suite, "properties")
    ET.SubElement(props, "property", name="mmap_rnd_bits", value=rnd_bits)
    for r in results:
        case = ET.SubElement(suite, "testcase", classname="fuzz", name=r["name"], time="%.3f" % r["measured"])
        p = ET.SubElement(case, "properties")
        for key, value in (("seconds_requested", str(r["requested"])), ("seconds_measured", "%.1f" % r["measured"]),
                           ("execs", str(r["execs"])), ("corpus_files", str(r["corpus_files"]))):
            ET.SubElement(p, "property", name=key, value=value)
        if r["kind"]:
            ET.SubElement(case, r["kind"], message=r["text"].splitlines()[0] if r["text"] else r["kind"]).text = r["text"]
        else:
            ET.SubElement(case, "system-out").text = r["text"].splitlines()[-1] if r["text"] else ""
    root = ET.Element("testsuites")
    root.append(suite)
    path.parent.mkdir(parents=True, exist_ok=True)
    ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)


def main(argv):
    ap = argparse.ArgumentParser(prog="fuzz.py", description="Fuzzes the targets of fuzz/ (see the top of this file).")
    ap.add_argument("--seconds", type=int, required=True, help="seconds of fuzzing in all, divided among the targets")
    ap.add_argument("--corpus", type=Path, required=True, help="folder that outlives the run: <DIR>/<target>/")
    ap.add_argument("--crashes", type=Path, required=True, help="folder for the failing inputs: <DIR>/<target>/")
    ap.add_argument("--junit", type=Path, required=True, help="the JUnit XML file to write")
    ap.add_argument("--cache", type=Path, default=None,
                    help="folder for the fetched packages and the compiler cache; may be wiped at any time")
    args = ap.parse_args(argv[1:])
    names = targets()
    if not names:
        print("no fuzz/fuzz_*.nim", file=sys.stderr)
        return 2
    if args.seconds < len(names):
        print("--seconds must be %d or more (one second for each of the %d targets)" % (len(names), len(names)),
              file=sys.stderr)
        return 2
    stop, rnd_bits = mmap_rnd_bits()
    if stop:
        return 1
    if rnd_bits.startswith("unreadable"):
        print("vm.mmap_rnd_bits could not be read (not root): not checked", file=sys.stderr)
    code, text = install_dependencies(args.cache)
    if code != 0:
        print("nimble install --depsOnly failed:\n" + text, file=sys.stderr)
        return 1
    args.corpus.mkdir(parents=True, exist_ok=True)
    args.crashes.mkdir(parents=True, exist_ok=True)
    results = []
    with tempfile.TemporaryDirectory(prefix="fuzz-") as tmp:
        for name, seconds in zip(names, split_seconds(args.seconds, len(names))):
            work = Path(tmp) / name
            work.mkdir()
            r = run_target(name, seconds, args.corpus, args.crashes, work, args.cache)
            results.append(r)
            print("%-12s %-8s requested %5d s  measured %7.1f s  execs %10d  corpus %5d" % (
                name, r["kind"] or "ok", r["requested"], r["measured"], r["execs"], r["corpus_files"]))
            if r["kind"]:
                print(r["text"], file=sys.stderr)
    write_junit(args.junit, results, rnd_bits)
    ran = sum(r["measured"] for r in results)
    print("fuzzing that really ran: %.2f hours (%.0f s)" % (ran / 3600, ran))
    return 0 if all(r["kind"] is None for r in results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
