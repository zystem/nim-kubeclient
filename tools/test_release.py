#!/usr/bin/env python3
"""Tests of tools/release.py on a throw-away git repository."""
import gzip
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import release  # noqa: E402


def run(root, *args):
    subprocess.run(["git", "-C", str(root)] + list(args), check=True, capture_output=True)


def make_repo(version="1.2.3", date="2026-12-17"):
    d = Path(tempfile.mkdtemp())
    run(d, "init", "-q", "-b", "main")
    run(d, "config", "user.email", "t@example.invalid")
    run(d, "config", "user.name", "t")
    run(d, "config", "commit.gpgsign", "false")
    run(d, "config", "tag.gpgsign", "false")
    (d / "kubeclient.nimble").write_text('version = "%s"\n' % version)
    (d / "CHANGELOG.md").write_text("# Changelog\n\n## %s - %s\n\nAdded:\n- a thing\n\n## 1.0.0 - 2026-01-01\n\nold\n" % (version, date))
    (d / "src").mkdir()
    (d / "src" / "a.nim").write_text("echo 1\n")
    run(d, "add", "-A")
    run(d, "commit", "-q", "-m", "x")
    run(d, "tag", "v" + version)
    return d


class Release(unittest.TestCase):
    def test_check_passes(self):
        release.check("v1.2.3", make_repo())

    def test_tag_must_be_a_version(self):
        with self.assertRaises(release.ReleaseError):
            release.check("v1.2", make_repo())

    def test_nimble_version_must_match(self):
        d = make_repo()
        (d / "kubeclient.nimble").write_text('version = "1.2.4"\n')
        run(d, "commit", "-q", "-am", "y")
        run(d, "tag", "v1.2.3-wrong", "HEAD")
        with self.assertRaises(release.ReleaseError):
            release.check("v1.2.3", d)

    def test_changelog_must_be_dated(self):
        with self.assertRaises(release.ReleaseError):
            release.check("v1.2.3", make_repo(date="not yet released"))

    def test_dirty_tree_is_refused(self):
        d = make_repo()
        (d / "stray.txt").write_text("x")
        with self.assertRaises(release.ReleaseError) as e:
            release.check("v1.2.3", d)
        self.assertIn("not clean", str(e.exception))

    def test_head_must_be_the_tag(self):
        d = make_repo()
        (d / "src" / "a.nim").write_text("echo 2\n")
        run(d, "commit", "-q", "-am", "later")
        with self.assertRaises(release.ReleaseError) as e:
            release.check("v1.2.3", d)
        self.assertIn("HEAD is", str(e.exception))

    def test_build_is_a_function_of_the_commit(self):
        d = make_repo()
        self.assertEqual(release.same("v1.2.3", d), release.same("v1.2.3", d))
        with tempfile.TemporaryDirectory() as out:
            archive, digest = release.build("v1.2.3", out, d)
            with tarfile.open(archive) as t:
                self.assertEqual(sorted(m.name for m in t.getmembers() if m.isfile()),
                                 ["nim-kubeclient-1.2.3/CHANGELOG.md", "nim-kubeclient-1.2.3/kubeclient.nimble",
                                  "nim-kubeclient-1.2.3/src/a.nim"])
            with gzip.GzipFile(archive) as g:
                g.read()
                self.assertEqual(g.mtime, 0)
            self.assertIn(digest, (Path(out) / "nim-kubeclient-1.2.3.tar.gz.sha256").read_text())
            self.assertEqual((Path(out) / "notes.md").read_text(), "Added:\n- a thing\n")


if __name__ == "__main__":
    unittest.main()
