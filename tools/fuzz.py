#!/usr/bin/env python3
"""Builds and runs the fuzz targets of fuzz/ (clang and libFuzzer), and writes JUnit XML.

usage: fuzz.py build
       fuzz.py run [--seconds N]     build first; N seconds of fuzzing for each target (default 60)

For each target (fuzz/fuzz_<name>.nim) `run` does two things, in this order:
  1. replays every file of fuzz/regress/<name>/ (what a fault once was) and of fuzz/corpus/<name>/:
     no fuzzing, a failure here is a fault that came back;
  2. fuzzes for N seconds, starting from the corpus; a crash is kept in build/fuzz/crashes/ and the
     new corpus in build/fuzz/corpus/<name>/ (a CI job keeps both as artifacts).
The verdict is build/fuzz-results/fuzz.xml (one test case for each target and step) and the exit
code. Nothing runs through a shell; the compiler and the targets get an argument list.
"""
import os
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FUZZ = ROOT / "fuzz"
OUT = ROOT / "build" / "fuzz"
RESULTS = ROOT / "build" / "fuzz-results"
SANITIZE = "address,undefined"
ENV = dict(os.environ,
           ASAN_OPTIONS="detect_leaks=1:strict_string_checks=1:halt_on_error=1",
           UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1")


def targets():
    return sorted(p.stem[len("fuzz_"):] for p in FUZZ.glob("fuzz_*.nim"))


def build(name):
    OUT.mkdir(parents=True, exist_ok=True)
    cmd = ["nim", "c", "--cc:clang", "--noMain:on", "--mm:orc", "--threads:on", "-d:useMalloc", "-d:release",
           "-d:noSignalHandler", "--debugger:native", "--path:" + str(ROOT / "src"),
           "--nimcache:" + str(OUT / "nimcache" / name), "--hints:off", "--verbosity:0",
           "--passC:-fsanitize=fuzzer-no-link," + SANITIZE + " -fno-sanitize-recover=undefined",
           "--passL:-fsanitize=fuzzer," + SANITIZE,
           "--out:" + str(OUT / ("fuzz_" + name)), str(FUZZ / ("fuzz_" + name + ".nim"))]
    done = subprocess.run(cmd, capture_output=True, text=True)
    return done.returncode, done.stdout + done.stderr


def files_of(*dirs):
    return sorted(str(f) for d in dirs if d.is_dir() for f in d.iterdir() if f.is_file())


def replay(name):
    inputs = files_of(FUZZ / "regress" / name, FUZZ / "corpus" / name)
    done = subprocess.run([str(OUT / ("fuzz_" + name)), "-runs=1"] + inputs, capture_output=True, text=True, env=ENV)
    return done.returncode, "%d input(s)\n" % len(inputs) + (done.stdout + done.stderr)[-3000:]


def fuzz(name, seconds):
    corpus = OUT / "corpus" / name
    crashes = OUT / "crashes"
    corpus.mkdir(parents=True, exist_ok=True)
    crashes.mkdir(parents=True, exist_ok=True)
    cmd = [str(OUT / ("fuzz_" + name)), "-max_total_time=%d" % seconds, "-max_len=65536",
           "-artifact_prefix=%s/%s-" % (crashes, name)]
    # a dictionary of the target's own (fuzz/<name>.dict); the kubeconfig target uses the YAML one
    for d in (name, "yaml" if name == "kubeconfig" else name):
        if (FUZZ / (d + ".dict")).is_file():
            cmd.append("-dict=" + str(FUZZ / (d + ".dict")))
            break
    # the new corpus first (where libFuzzer writes), then the committed seeds (read only)
    cmd += [str(corpus), str(FUZZ / "corpus" / name)]
    done = subprocess.run(cmd, capture_output=True, text=True, env=ENV)
    out = done.stdout + done.stderr
    runs = [l for l in out.splitlines() if l.startswith("Done ")]
    return done.returncode, (runs[-1] + "\n" if runs else "") + out[-3000:]


def write_xml(cases):
    RESULTS.mkdir(parents=True, exist_ok=True)
    suite = ET.Element("testsuite", name="fuzz", tests=str(len(cases)),
                       failures=str(sum(1 for c in cases if c[2] != 0)), errors="0", skipped="0")
    for name, took, code, text in cases:
        case = ET.SubElement(suite, "testcase", name=name, time="%.3f" % took)
        if code != 0:
            ET.SubElement(case, "failure", message="exit code %d" % code).text = text
        else:
            ET.SubElement(case, "system-out").text = text.splitlines()[0] if text else ""
    root = ET.Element("testsuites")
    root.append(suite)
    ET.ElementTree(root).write(RESULTS / "fuzz.xml", encoding="utf-8", xml_declaration=True)


def main(argv):
    if len(argv) < 2 or argv[1] not in ("build", "run"):
        print(__doc__, file=sys.stderr)
        return 2
    seconds = 60
    if "--seconds" in argv:
        seconds = int(argv[argv.index("--seconds") + 1])
        if seconds < 1:
            print("--seconds must be 1 or more", file=sys.stderr)
            return 2
    names = targets()
    if not names:
        print("no fuzz/fuzz_*.nim", file=sys.stderr)
        return 2
    cases = []
    for name in names:
        t = time.time()
        code, text = build(name)
        cases.append(("build " + name, time.time() - t, code, text[-3000:]))
        if code != 0:
            print("build %s failed:\n%s" % (name, text[-3000:]), file=sys.stderr)
    if argv[1] == "run" and all(c[2] == 0 for c in cases):
        for name in names:
            t = time.time()
            code, text = replay(name)
            cases.append(("replay " + name, time.time() - t, code, text))
            if code != 0:
                print("replay %s failed:\n%s" % (name, text), file=sys.stderr)
                continue
            t = time.time()
            code, text = fuzz(name, seconds)
            cases.append(("fuzz %s (%d s)" % (name, seconds), time.time() - t, code, text))
            if code != 0:
                print("fuzz %s found a fault:\n%s" % (name, text), file=sys.stderr)
    write_xml(cases)
    for name, took, code, text in cases:
        print("%-28s %s  %6.1f s" % (name, "ok  " if code == 0 else "FAIL", took))
    # measured by the run itself, not the wall clock of a deadline: only the fuzz cases count
    fuzzed = sum(c[1] for c in cases if c[0].startswith("fuzz "))
    print("fuzzing that really ran: %.2f hours (%.0f s)" % (fuzzed / 3600, fuzzed))
    return 0 if all(c[2] == 0 for c in cases) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
