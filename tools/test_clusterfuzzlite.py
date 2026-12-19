#!/usr/bin/env python3
"""Tests of tools/clusterfuzzlite.py (the exit code is the verdict, as for the other tests of tools/)."""
import importlib.util
import os
import sys
import tempfile
import unittest
import unittest.mock
import zipfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("cfl", Path(__file__).resolve().parent / "clusterfuzzlite.py")
cfl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cfl)


class T(unittest.TestCase):
    def test_targets_are_the_files_of_fuzz(self):
        self.assertEqual(cfl.targets(), ["http", "kubeconfig", "yaml"])

    def test_sanitizers(self):
        self.assertEqual(cfl.sanitizer_flag("address"), "address")
        self.assertEqual(cfl.sanitizer_flag("undefined"), "undefined")
        with self.assertRaises(ValueError):
            cfl.sanitizer_flag("memory")

    def test_command_uses_the_environment_of_clusterfuzzlite(self):
        env = {"SANITIZER": "undefined", "CC": "/usr/local/bin/clang", "CFLAGS": "-O1 -fsanitize=fuzzer-no-link",
               "LIB_FUZZING_ENGINE": "-fsanitize=fuzzer"}
        cmd = cfl.nim_command("http", env, Path("/out"), Path("/work/nc"))
        self.assertIn("--clang.exe:/usr/local/bin/clang", cmd)
        self.assertIn("--passC:-O1 -fsanitize=fuzzer-no-link -fsanitize=undefined -fno-sanitize-recover=undefined", cmd)
        self.assertIn("--passL:-fsanitize=fuzzer -fsanitize=undefined", cmd)
        self.assertIn("--out:/out/fuzz_http", cmd)
        self.assertEqual(cmd[-1], str(cfl.FUZZ / "fuzz_http.nim"))

    def test_address_has_no_recover_flag(self):
        cmd = cfl.nim_command("yaml", {"SANITIZER": "address"}, Path("/out"), Path("/work"))
        self.assertFalse(any("recover" in a for a in cmd))

    def test_dictionaries(self):
        self.assertEqual(cfl.dictionary("http").name, "http.dict")
        self.assertEqual(cfl.dictionary("kubeconfig").name, "yaml.dict")

    def test_seed_zip_holds_corpus_and_regress(self):
        with tempfile.TemporaryDirectory() as d:
            n = cfl.seed_zip("http", Path(d))
            with zipfile.ZipFile(Path(d) / "fuzz_http_seed_corpus.zip") as z:
                names = z.namelist()
            self.assertEqual(n, len(names))
            self.assertTrue(any(x.startswith("regress-") for x in names))
            self.assertTrue(any(x.startswith("corpus-") for x in names))

    def test_build_refuses_without_out(self):
        with unittest.mock.patch.dict(os.environ, clear=True):
            self.assertEqual(cfl.main(["clusterfuzzlite.py", "build"]), 2)


if __name__ == "__main__":
    unittest.main()
