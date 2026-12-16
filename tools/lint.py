#!/usr/bin/env python3
"""Static checks of the Nim code: the compiler's own analysis with the useful warnings as errors,
and the style check (a name must be written as it is declared). One `nim check` for each file of
src/, tests/, fuzz/ and examples/ that is a program or the package's entry point.

usage: lint.py        writes build/lint-results/lint.xml (JUnit); exit code 1 when a file fails

A file that fails shows the compiler's own text. Nothing runs through a shell.
"""
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESULTS = ROOT / "build" / "lint-results"
# warnings that are mistakes, not taste; a new one is added here with the change that needs it
WARNINGS = ["Deprecated", "UnusedImport", "UnreachableCode", "ProveInit", "Uninit", "GcUnsafe", "GcUnsafe2",
            "ResultShadowed", "CStringConv", "ImplicitDefaultValue", "BareExcept", "UnsafeSetLen", "UnsafeDefault"]


def flags():
    out = ["--threads:on", "--mm:orc", "--path:" + str(ROOT / "src"), "--styleCheck:error",
           "--hints:on", "--hintAsError:XDeclaredButNotUsed:on"]   # `--hints:off` would hide the note before it becomes an error
    out += ["--warningAsError:%s:on" % w for w in WARNINGS]
    return out


def files():
    found = [ROOT / "src" / "kubeclient.nim"]
    for d, pattern in (("tests", "t_*.nim"), ("fuzz", "fuzz_*.nim"), ("examples", "*.nim")):
        found += sorted((ROOT / d).glob(pattern))
    return found


def main(argv):
    RESULTS.mkdir(parents=True, exist_ok=True)
    cases = []
    for f in files():
        t = time.time()
        done = subprocess.run(["nim", "check"] + flags() + [str(f)], capture_output=True, text=True)
        cases.append((str(f.relative_to(ROOT)), time.time() - t, done.returncode, (done.stdout + done.stderr)[-3000:]))
    suite = ET.Element("testsuite", name="lint", tests=str(len(cases)), failures=str(sum(1 for c in cases if c[2] != 0)),
                       errors="0", skipped="0")
    for name, took, code, text in cases:
        case = ET.SubElement(suite, "testcase", name="nim check " + name, time="%.3f" % took)
        if code != 0:
            ET.SubElement(case, "failure", message="exit code %d" % code).text = text
            print("FAIL %s\n%s" % (name, text), file=sys.stderr)
    root = ET.Element("testsuites")
    root.append(suite)
    ET.ElementTree(root).write(RESULTS / "lint.xml", encoding="utf-8", xml_declaration=True)
    print("%d files checked, %d failed" % (len(cases), sum(1 for c in cases if c[2] != 0)))
    return 0 if all(c[2] == 0 for c in cases) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
