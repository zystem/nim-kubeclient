#!/usr/bin/env python3
"""Tests of tools/lint.py: the flags must refuse code that has a mistake in it, and take clean code."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lint  # noqa: E402


def check(source):
    with tempfile.TemporaryDirectory() as d:
        f = Path(d) / "case.nim"
        f.write_text(source)
        return subprocess.run(["nim", "check"] + lint.flags() + [str(f)], capture_output=True, text=True).returncode


class LintFlags(unittest.TestCase):
    def test_clean_code_passes(self):
        self.assertEqual(check("proc f(): int = 1\ndoAssert f() == 1\n"), 0)

    def test_unused_import_fails(self):
        self.assertNotEqual(check("import std/os\ndoAssert true\n"), 0)

    def test_unused_variable_fails(self):
        self.assertNotEqual(check("proc f() =\n  let unusedVar = 1\nf()\n"), 0)

    def test_style_fails(self):
        self.assertNotEqual(check("proc fooBar() = discard\nfoo_bar()\n"), 0)

    def test_every_listed_warning_exists(self):
        # an unknown warning name is only a warning of the compiler, which would hide a typo here
        done = subprocess.run(["nim", "check"] + lint.flags() + ["--warningAsError:UnknownNotes:on", "-"],
                              input="doAssert true\n", capture_output=True, text=True)
        self.assertNotIn("unknown warning", done.stdout + done.stderr)


if __name__ == "__main__":
    unittest.main()
