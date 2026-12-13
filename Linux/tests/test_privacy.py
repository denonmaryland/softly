"""Privacy fixes from the marketplace review: rewritten config keeps its
permissions, and copying a dictation never puts the text on a command line.
Run: python3 -m unittest discover Linux/tests"""
import importlib.machinery
import importlib.util
import os
import stat
import sys
import tempfile
import unittest
import unittest.mock

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN = os.path.join(HERE, "..", "plugin")
loader = importlib.machinery.SourceFileLoader("softly_control_privacy", os.path.join(PLUGIN, "helpers", "control.py"))
spec = importlib.util.spec_from_loader("softly_control_privacy", loader)
control = importlib.util.module_from_spec(spec)
loader.exec_module(control)


class AtomicWrite(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.path = os.path.join(self.dir.name, "hyprland.lua")

    def mode(self):
        return stat.S_IMODE(os.stat(self.path).st_mode)

    def test_private_file_stays_private(self):
        with open(self.path, "w") as f:
            f.write("old\n")
        os.chmod(self.path, 0o600)
        control.atomic_write(self.path, "new\n")
        self.assertEqual(self.mode(), 0o600)
        with open(self.path) as f:
            self.assertEqual(f.read(), "new\n")

    def test_new_file_uses_requested_mode(self):
        control.atomic_write(self.path, "x\n")
        self.assertEqual(self.mode(), 0o644)

    def test_no_temporary_files_left(self):
        control.atomic_write(self.path, "x\n")
        self.assertEqual(os.listdir(self.dir.name), ["hyprland.lua"])


class CopyText(unittest.TestCase):
    def test_copy_does_not_pass_text_in_argv(self):
        with open(os.path.join(PLUGIN, "Panel.qml")) as f:
            qml = f.read()
        self.assertNotIn('execDetached(["wl-copy"', qml)
        self.assertIn('command: ["wl-copy"]', qml)
        self.assertIn("stdinEnabled: true", qml)


class Backups(unittest.TestCase):
    """omacom/omarchy-plugin-marketplace#13604: a backup of a private (0600)
    config must never be readable by others, not even before its final
    permissions are set."""

    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.path = os.path.join(self.dir.name, "hyprland.lua")
        old = os.umask(0o022)
        self.addCleanup(os.umask, old)

    def make(self, mode, text="secret\n"):
        with open(self.path, "w") as f:
            f.write(text)
        os.chmod(self.path, mode)

    def backups(self):
        return sorted(f for f in os.listdir(self.dir.name) if f.endswith("-softly"))

    def test_private_while_filled_and_after(self):
        self.make(0o600)
        seen = []
        real = control.shutil.copystat

        def spy(src, dst, **kw):
            # The moment the contents are in, just before the final permissions.
            seen.append(stat.S_IMODE(os.stat(dst).st_mode))
            return real(src, dst, **kw)

        with unittest.mock.patch.object(control.shutil, "copystat", spy):
            control.backup(self.path)
        self.assertEqual(seen, [0o600])
        (name,) = self.backups()
        dest = os.path.join(self.dir.name, name)
        self.assertEqual(stat.S_IMODE(os.stat(dest).st_mode), 0o600)
        with open(dest) as f:
            self.assertEqual(f.read(), "secret\n")

    def test_keeps_the_originals_permissions(self):
        self.make(0o644)
        control.backup(self.path)
        (name,) = self.backups()
        self.assertEqual(stat.S_IMODE(os.stat(os.path.join(self.dir.name, name)).st_mode), 0o644)

    def test_two_backups_in_one_second_both_kept(self):
        self.make(0o600, "one\n")
        with unittest.mock.patch.object(control.time, "strftime", lambda fmt: "20261202-000000"):
            control.backup(self.path)
            self.make(0o600, "two\n")
            control.backup(self.path)
        names = self.backups()
        self.assertEqual(len(names), 2)
        texts = sorted(open(os.path.join(self.dir.name, n)).read() for n in names)
        self.assertEqual(texts, ["one\n", "two\n"])

    def test_missing_file_makes_no_backup(self):
        control.backup(self.path)
        self.assertEqual(self.backups(), [])


if __name__ == "__main__":
    unittest.main()
