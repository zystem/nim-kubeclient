#!/usr/bin/env python3
"""Tests of tools/dco.py on a throw-away git repository."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import dco  # noqa: E402


def run(root, *args, env=None):
    subprocess.run(["git", "-C", str(root)] + list(args), check=True, capture_output=True, env=env)


class Dco(unittest.TestCase):
    def setUp(self):
        self.d = Path(tempfile.mkdtemp())
        run(self.d, "init", "-q", "-b", "main")
        run(self.d, "config", "user.name", "Ann Author")
        run(self.d, "config", "user.email", "ann@example.invalid")
        run(self.d, "config", "commit.gpgsign", "false")
        (self.d / "f").write_text("0")
        run(self.d, "add", "-A")
        run(self.d, "commit", "-q", "-m", "base")
        self.base = subprocess.run(["git", "-C", str(self.d), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()

    def commit(self, message, author=None):
        (self.d / "f").write_text(message)
        run(self.d, "add", "-A")
        args = ["commit", "-q", "-m", message]
        if author:
            args += ["--author", author]
        run(self.d, *args)

    def bad(self):
        return dco.failures(self.base, "HEAD", self.d)

    def test_signed_commit_passes(self):
        self.commit("a thing\n\nSigned-off-by: Ann Author <ann@example.invalid>")
        self.assertEqual(self.bad(), [])

    def test_missing_signoff_fails(self):
        self.commit("a thing")
        self.assertEqual(len(self.bad()), 1)
        self.assertIn("no Signed-off-by", self.bad()[0][2])

    def test_signoff_of_someone_else_fails(self):
        self.commit("a thing\n\nSigned-off-by: Bob <bob@example.invalid>")
        self.assertIn("neither", self.bad()[0][2])

    def test_a_bot_is_exempt(self):
        self.commit("update", author="renovate[bot] <bot@example.invalid>")
        self.assertEqual(self.bad(), [])

    def test_each_commit_is_checked(self):
        self.commit("one\n\nSigned-off-by: Ann Author <ann@example.invalid>")
        self.commit("two")
        self.assertEqual([b[1] for b in self.bad()], ["two"])

    def test_merge_commit_is_left_out(self):
        run(self.d, "checkout", "-q", "-b", "side")
        self.commit("side\n\nSigned-off-by: Ann Author <ann@example.invalid>")
        run(self.d, "checkout", "-q", "main")
        (self.d / "g").write_text("g")
        run(self.d, "add", "-A")
        run(self.d, "commit", "-q", "-m", "on main\n\nSigned-off-by: Ann Author <ann@example.invalid>")
        run(self.d, "merge", "-q", "--no-ff", "-m", "Merge side", "side")
        self.assertEqual(self.bad(), [])


if __name__ == "__main__":
    unittest.main()
