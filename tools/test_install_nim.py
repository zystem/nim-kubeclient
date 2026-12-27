"""Tests of install_nim.py, with a fake docker: python3 -I tools/test_install_nim.py"""
import importlib.util
import tempfile
import unittest
from pathlib import Path

# python3 -I does not put this directory on sys.path: load the tool by its file name
_spec = importlib.util.spec_from_file_location("install_nim", Path(__file__).with_name("install_nim.py"))
install_nim = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(install_nim)


class FakeDocker:
    def __init__(self, tools=("nim", "nimble")):
        self.calls = []
        self.tools = tools

    def __call__(self, *args):
        self.calls.append(args)
        if args[0] == "create":
            return "abc123"
        if args[0] == "cp":
            target = Path(args[2])
            (target / "bin").mkdir(parents=True)
            for tool in self.tools:
                (target / "bin" / tool).write_text("")
        return ""


class InstallTest(unittest.TestCase):
    def run_install(self, docker, said="Nim Compiler Version 2.4.0 [Linux: amd64]\n"):
        with tempfile.TemporaryDirectory() as d:
            path_file = Path(d) / "github_path"
            code = install_nim.install(d, str(path_file), run=docker, version_banner=lambda nim: said)
            added = path_file.read_text() if path_file.exists() else ""
            return code, added, d

    def test_image_is_pinned_by_digest(self):
        self.assertRegex(install_nim.IMAGE, r"@sha256:[0-9a-f]{64}$")
        self.assertNotIn("nim-lang.org", Path(install_nim.__file__).read_text().split('"""')[2])

    def test_copies_the_image_checks_it_and_puts_bin_on_the_path(self):
        docker = FakeDocker()
        code, added, d = self.run_install(docker)
        self.assertEqual(code, 0)
        self.assertEqual(added, "%s/nim-2.4.0/bin\n" % d)
        self.assertEqual([c[0] for c in docker.calls], ["pull", "create", "cp", "rm"])
        self.assertIn(install_nim.IMAGE, docker.calls[0])
        self.assertEqual(docker.calls[3], ("rm", "abc123"))

    def test_a_missing_tool_fails_and_the_path_is_untouched(self):
        code, added, _ = self.run_install(FakeDocker(tools=("nim",)))
        self.assertEqual(code, 1)
        self.assertEqual(added, "")

    def test_another_version_fails(self):
        code, added, _ = self.run_install(FakeDocker(), said="Nim Compiler Version 2.2.12 [Linux: amd64]\n")
        self.assertEqual(code, 1)
        self.assertEqual(added, "")

    def test_the_container_is_removed_when_the_copy_fails(self):
        class Broken(FakeDocker):
            def __call__(self, *args):
                super().__call__(*args)
                if args[0] == "cp":
                    raise RuntimeError("cp failed")
                return "abc123" if args[0] == "create" else ""
        docker = Broken()
        with self.assertRaises(RuntimeError):
            self.run_install(docker)
        self.assertEqual(docker.calls[-1], ("rm", "abc123"))


if __name__ == "__main__":
    unittest.main()
