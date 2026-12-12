"""Tests of check_mmap_rnd.py: python3 -I tools/test_check_mmap_rnd.py"""
import importlib.util
import tempfile
import unittest
from pathlib import Path

# python3 -I does not put this directory on sys.path: load the tool by its file name
_spec = importlib.util.spec_from_file_location("check_mmap_rnd", Path(__file__).with_name("check_mmap_rnd.py"))
check_mmap_rnd = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_mmap_rnd)


class CheckTest(unittest.TestCase):
    def value(self, text):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "mmap_rnd_bits"
            p.write_text(text)
            return check_mmap_rnd.check(str(p))

    def test_28_is_fine(self):
        self.assertEqual(self.value("28\n"), (True, "vm.mmap_rnd_bits is 28"))

    def test_lower_is_fine(self):
        self.assertTrue(self.value("18\n")[0])

    def test_above_28_fails_and_says_the_cure(self):
        ok, message = self.value("32\n")
        self.assertFalse(ok)
        self.assertIn("is 32", message)
        self.assertIn("sysctl vm.mmap_rnd_bits=28", message)

    def test_unreadable_fails(self):
        ok, message = check_mmap_rnd.check("/nonexistent/mmap_rnd_bits")
        self.assertFalse(ok)
        self.assertIn("cannot read", message)

    def test_not_a_number_fails(self):
        self.assertFalse(self.value("many\n")[0])


if __name__ == "__main__":
    unittest.main()
