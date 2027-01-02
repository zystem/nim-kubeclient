#!/usr/bin/env python3
"""Tests of tools/check_pkg_version.py: python3 -I tools/test_check_pkg_version.py"""
import importlib.util
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("check_pkg_version", Path(__file__).resolve().parent / "check_pkg_version.py")
cpv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cpv)

H = "c52fa5f811fb1bf9d9522e1ad76867d19afbe9a4"


class CheckPkgVersion(unittest.TestCase):
    def folder(self, *names):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        for n in names:
            (Path(d.name) / n).mkdir()
        return d.name

    def run_main(self, d, version="0.3.1"):
        return cpv.main(["x", "unittest2", version, d])

    def test_only_the_wanted_version(self):
        self.assertEqual(self.run_main(self.folder("unittest2-0.3.1-" + H, "yyjson-1.0.1-" + H)), 0)

    def test_two_versions_fail(self):
        self.assertEqual(self.run_main(self.folder("unittest2-0.3.1-" + H, "unittest2-0.3.2-" + H)), 1)

    def test_other_version_fails(self):
        self.assertEqual(self.run_main(self.folder("unittest2-0.3.2-" + H)), 1)

    def test_missing_fails(self):
        self.assertEqual(self.run_main(self.folder("yyjson-1.0.1-" + H)), 1)

    def test_a_package_with_the_name_as_prefix_is_not_counted(self):
        self.assertEqual(self.run_main(self.folder("unittest2-0.3.1-" + H, "unittest2_extra-0.9.0-" + H)), 0)

    def test_usage(self):
        self.assertEqual(cpv.main(["x"]), 2)


if __name__ == "__main__":
    unittest.main()
