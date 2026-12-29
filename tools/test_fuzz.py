#!/usr/bin/env python3
"""Tests of the parts of tools/fuzz.py that need no compiler. The exit code is the verdict."""
import importlib.util
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

spec = importlib.util.spec_from_file_location("fuzz", Path(__file__).resolve().parent / "fuzz.py")
fuzz = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fuzz)


class FuzzTool(unittest.TestCase):
    def test_targets_are_the_files_of_fuzz(self):
        self.assertEqual(fuzz.targets(), ["http", "kubeconfig", "yaml"])

    def test_seconds_are_divided_and_add_up(self):
        self.assertEqual(fuzz.split_seconds(10, 3), [4, 3, 3])
        self.assertEqual(sum(fuzz.split_seconds(10800, 3)), 10800)
        self.assertEqual(fuzz.split_seconds(3, 3), [1, 1, 1])

    def test_execs_come_from_the_last_done_line(self):
        self.assertEqual(fuzz.parse_execs("x\nDone 123 runs in 5 second(s)\nDone 456 runs in 9 second(s)\n"), 456)
        self.assertEqual(fuzz.parse_execs("no such line"), 0)

    def test_seed_copies_only_into_an_empty_corpus(self):
        with tempfile.TemporaryDirectory() as d:
            repo = Path(d) / "repo"
            repo.mkdir()
            (repo / "a").write_text("1")
            (repo / "b").write_text("2")
            corpus = Path(d) / "c" / "t"
            self.assertEqual(fuzz.seed(corpus, repo), 2)
            (corpus / "a").unlink()
            self.assertEqual(fuzz.seed(corpus, repo), 0)     # not empty: left as it is
            self.assertEqual(sorted(p.name for p in corpus.iterdir()), ["b"])

    def test_junit_has_a_case_with_the_four_properties_for_each_target(self):
        results = [
            {"name": "a", "requested": 10, "measured": 10.2, "execs": 99, "corpus_files": 7, "kind": None, "text": "ok"},
            {"name": "b", "requested": 10, "measured": 3.0, "execs": 5, "corpus_files": 1, "kind": "failure", "text": "boom\nmore"},
            {"name": "c", "requested": 10, "measured": 0.0, "execs": 0, "corpus_files": 0, "kind": "error", "text": "build failed"},
        ]
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "x" / "fuzz.xml"
            fuzz.write_junit(path, results, "28")
            suite = ET.parse(path).getroot().find("testsuite")
        self.assertEqual((suite.get("tests"), suite.get("failures"), suite.get("errors")), ("3", "1", "1"))
        cases = suite.findall("testcase")
        self.assertEqual([c.get("name") for c in cases], ["a", "b", "c"])
        props = {p.get("name"): p.get("value") for p in cases[0].find("properties")}
        self.assertEqual(props, {"seconds_requested": "10", "seconds_measured": "10.2", "execs": "99", "corpus_files": "7"})
        self.assertIsNotNone(cases[1].find("failure"))
        self.assertIsNotNone(cases[2].find("error"))

    def test_git_may_use_the_clones_of_the_cache_that_another_user_made(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = Path(tmp)
            (cache / "nimble" / "pkgcache" / "a").mkdir(parents=True)
            (cache / "nimble" / "pkgcache" / "b").mkdir()
            (cache / "nimble" / "pkgcache" / "a_file").write_text("x")
            env = fuzz.git_env(cache, {"PATH": "/bin"})
            self.assertEqual(env["GIT_CONFIG_COUNT"], "2")
            self.assertEqual([(env["GIT_CONFIG_KEY_%d" % i], env["GIT_CONFIG_VALUE_%d" % i]) for i in range(2)],
                             [("safe.directory", str(cache / "nimble" / "pkgcache" / "a")),
                              ("safe.directory", str(cache / "nimble" / "pkgcache" / "b"))])
            self.assertEqual(env["PATH"], "/bin")

    def test_git_env_adds_to_the_settings_that_are_there_and_names_nothing_without_a_cache(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = Path(tmp)
            (cache / "nimble" / "pkgcache" / "a").mkdir(parents=True)
            env = fuzz.git_env(cache, {"GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "k", "GIT_CONFIG_VALUE_0": "v"})
            self.assertEqual(env["GIT_CONFIG_COUNT"], "2")
            self.assertEqual((env["GIT_CONFIG_KEY_0"], env["GIT_CONFIG_KEY_1"]), ("k", "safe.directory"))
            self.assertNotIn("GIT_CONFIG_COUNT", fuzz.git_env(None, {}))
            self.assertNotIn("GIT_CONFIG_COUNT", fuzz.git_env(Path(tmp) / "empty", {}))

    def test_refuses_fewer_seconds_than_targets(self):
        with tempfile.TemporaryDirectory() as d:
            argv = ["fuzz.py", "--seconds", "2", "--corpus", d + "/c", "--crashes", d + "/k", "--junit", d + "/j.xml"]
            self.assertEqual(fuzz.main(argv), 2)


if __name__ == "__main__":
    unittest.main()
