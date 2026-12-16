#!/usr/bin/env python3
"""Measures how much of src/ the tests run, and fails below a minimum.

usage: coverage.py run [--min PERCENT]     (default 80)

Builds each test program of tests/ with gcc's coverage flags, runs it, reads the counters with
`gcov --json-format`, and joins them: a line of src/ counts as covered when any test program ran it.
The unit is a line that holds code (`--lineDir:on` maps the C code back to the Nim line), which is
the nearest thing to statement coverage that the C backend gives; it is not branch coverage.
The verdict is build/coverage-results/coverage.xml (JUnit), build/coverage/summary.json, and the
exit code. Nothing runs through a shell.
"""
import json
import os
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "build" / "coverage"
RESULTS = ROOT / "build" / "coverage-results"
TESTS = ["t_paths", "t_client", "t_config", "t_http", "t_tls", "t_kubeconfig", "t_httpread", "t_threads"]


def build_and_run(name):
    nc = OUT / "nimcache" / name
    exe = OUT / name
    cmd = ["nim", "c", "--threads:on", "--mm:orc", "--path:" + str(ROOT / "src"), "--lineDir:on",
           "--passC:--coverage", "--passL:--coverage", "--hints:off", "--verbosity:0",
           "--nimcache:" + str(nc), "--out:" + str(exe), str(ROOT / "tests" / (name + ".nim"))]
    done = subprocess.run(cmd, capture_output=True, text=True)
    if done.returncode != 0:
        return done.returncode, "build failed:\n" + (done.stdout + done.stderr)[-3000:]
    done = subprocess.run([str(exe), "--xml:" + str(OUT / (name + ".xml"))], capture_output=True, text=True, cwd=ROOT)
    return done.returncode, (done.stdout + done.stderr)[-3000:]


def counters(name, lines):
    """Add the counters of one test program to `lines`: {(file, line): count}."""
    nc = OUT / "nimcache" / name
    for gcda in sorted(nc.glob("*.gcda")):
        done = subprocess.run(["gcov", "--json-format", "--stdout", str(gcda)], capture_output=True, text=True, cwd=nc)
        dec = json.JSONDecoder()
        text, i = done.stdout, 0
        while i < len(text):
            while i < len(text) and text[i].isspace():
                i += 1
            if i >= len(text):
                break
            obj, i = dec.raw_decode(text, i)
            for f in obj.get("files", []):
                path = Path(f["file"])
                if not path.is_absolute():
                    path = nc / path
                try:
                    rel = path.resolve().relative_to(ROOT / "src")
                except ValueError:
                    continue
                for ln in f.get("lines", []):
                    key = (str(rel), ln["line_number"])
                    lines[key] = lines.get(key, 0) + ln["count"]


def main(argv):
    if len(argv) < 2 or argv[1] != "run":
        print(__doc__, file=sys.stderr)
        return 2
    minimum = 80.0
    if "--min" in argv:
        minimum = float(argv[argv.index("--min") + 1])
    OUT.mkdir(parents=True, exist_ok=True)
    RESULTS.mkdir(parents=True, exist_ok=True)
    cases, lines = [], {}
    for name in TESTS:
        code, text = build_and_run(name)
        cases.append(("run " + name, code, text))
        if code != 0:
            print("%s failed:\n%s" % (name, text), file=sys.stderr)
        counters(name, lines)
    per = {}
    for (rel, _), count in lines.items():
        total, hit = per.get(rel, (0, 0))
        per[rel] = (total + 1, hit + (1 if count > 0 else 0))
    total = sum(t for t, _ in per.values())
    hit = sum(h for _, h in per.values())
    pct = 100.0 * hit / total if total else 0.0
    for rel in sorted(per):
        t, h = per[rel]
        print("%-28s %4d of %4d lines  %5.1f %%" % (rel, h, t, 100.0 * h / t))
    print("%-28s %4d of %4d lines  %5.1f %%  (minimum %.1f %%)" % ("src/ in all", hit, total, pct, minimum))
    json.dump({"lines": total, "covered": hit, "percent": round(pct, 2), "minimum": minimum,
               "files": {rel: {"lines": t, "covered": h} for rel, (t, h) in sorted(per.items())}},
              open(OUT / "summary.json", "w"), indent=1)
    enough = total > 0 and pct >= minimum
    suite = ET.Element("testsuite", name="coverage", tests=str(len(cases) + 1),
                       failures=str(sum(1 for c in cases if c[1] != 0) + (0 if enough else 1)), errors="0", skipped="0")
    for name, code, text in cases:
        case = ET.SubElement(suite, "testcase", name=name)
        if code != 0:
            ET.SubElement(case, "failure", message="exit code %d" % code).text = text
    case = ET.SubElement(suite, "testcase", name="line coverage of src/ is %.1f %% (minimum %.1f %%)" % (pct, minimum))
    if not enough:
        ET.SubElement(case, "failure", message="%.1f %% is below %.1f %%" % (pct, minimum))
    root = ET.Element("testsuites")
    root.append(suite)
    ET.ElementTree(root).write(RESULTS / "coverage.xml", encoding="utf-8", xml_declaration=True)
    return 0 if enough and all(c[1] == 0 for c in cases) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
