"""The cleanup pass after transcription: its install, and the real model when present.

Set SOFTLY_CLEANUP_MODEL to an unpacked HexCleanupTagger-3 folder (and have
`npm ci` run in plugin/speech) to run the model checks.
"""
import importlib.machinery
import importlib.util
import io
import json
import os
import shutil
import subprocess
import tempfile
import unittest
import zipfile
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
SPEECH = os.path.join(HERE, "..", "plugin", "speech")
loader = importlib.machinery.SourceFileLoader("softly_control_cleanup", os.path.join(HERE, "..", "plugin", "helpers", "control.py"))
spec = importlib.util.spec_from_loader("softly_control_cleanup", loader)
control = importlib.util.module_from_spec(spec)
loader.exec_module(control)


def bundle(path, entries):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in entries.items():
            z.writestr(name, data)


GOOD = {"cleanup-v3/": "", "cleanup-v3/runtime.json": "{}", "cleanup-v3/tokenizer.json": "{}",
        "cleanup-v3/cleanup_tagger_v3.int8.onnx": "onnx"}


class Unpack(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.zip = os.path.join(self.dir.name, "b.zip")
        self.out = os.path.join(self.dir.name, "out")

    def test_the_known_files_are_taken(self):
        bundle(self.zip, GOOD)
        self.assertEqual(control.unpack_cleanup(self.zip, self.out), "")
        self.assertEqual(sorted(os.listdir(self.out)), sorted(control.CLEANUP_FILES))

    def test_paths_out_of_the_folder_are_refused(self):
        bundle(self.zip, {**GOOD, "../../evil.json": "x"})
        self.assertTrue(control.unpack_cleanup(self.zip, self.out))

    def test_deep_or_unknown_files_are_refused(self):
        for extra in ({"a/b/runtime.json": "{}"}, {"cleanup-v3/run.sh": "x"}):
            with self.subTest(extra=extra):
                shutil.rmtree(self.out, ignore_errors=True)
                bundle(self.zip, {**GOOD, **extra})
                self.assertTrue(control.unpack_cleanup(self.zip, self.out))

    def test_a_missing_file_is_refused(self):
        bundle(self.zip, {k: v for k, v in GOOD.items() if not k.endswith(".onnx")})
        self.assertTrue(control.unpack_cleanup(self.zip, self.out))

    def test_an_oversized_file_is_refused(self):
        with mock.patch.dict(control.CLEANUP_FILES, {"runtime.json": 1}):
            bundle(self.zip, GOOD)
            self.assertTrue(control.unpack_cleanup(self.zip, self.out))


class Install(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        for name, value in (("SPEECH_MODELS", self.dir.name),):
            p = mock.patch.object(control, name, value)
            p.start()
            self.addCleanup(p.stop)

    def fake_fetch(self, entries):
        def fetch(url, sha256, dest, progress):
            bundle(dest, entries)
            return ""
        return fetch

    def test_installs_once_and_pins_the_bundle(self):
        with mock.patch.object(control, "fetch_verified", self.fake_fetch(GOOD)), \
             mock.patch.dict(control.CLEANUP, {"bytes": -1}):
            self.assertTrue(control.install_cleanup())  # size does not match: refused
        self.assertFalse(control.cleanup_installed())
        size = []
        def fetch(url, sha256, dest, progress):
            bundle(dest, GOOD)
            size.append(os.path.getsize(dest))
            return ""
        with mock.patch.object(control, "fetch_verified", fetch):
            with mock.patch.dict(control.CLEANUP, {"bytes": 0}):
                bundle(os.path.join(self.dir.name, "probe.zip"), GOOD)
                control.CLEANUP["bytes"] = os.path.getsize(os.path.join(self.dir.name, "probe.zip"))
                self.assertEqual(control.install_cleanup(), "")
                self.assertTrue(control.cleanup_installed())
                self.assertEqual(control.install_cleanup(), "")  # already in place: no download
        self.assertEqual(len(size), 1)
        self.assertEqual([n for n in os.listdir(self.dir.name) if n.startswith(".cleanup-")], [])

    def test_a_failed_download_leaves_nothing(self):
        with mock.patch.object(control, "fetch_verified", lambda *a: "offline"):
            self.assertEqual(control.install_cleanup(), "offline")
        self.assertEqual([n for n in os.listdir(self.dir.name) if n != "probe.zip"], [])

    def test_refresh_does_nothing_unless_instant_is_on(self):
        with mock.patch.object(control, "engine", lambda: "voxtype"), \
             mock.patch.object(control, "install_speech", side_effect=AssertionError("installed")), \
             mock.patch.object(control, "run", side_effect=AssertionError("ran")):
            self.assertEqual(control.refresh_engine(), [])

    def test_refresh_is_quiet_when_current(self):
        with mock.patch.object(control, "engine", lambda: "softly"), \
             mock.patch.object(control, "speech_installed", lambda: True), \
             mock.patch.object(control, "cleanup_installed", lambda: True), \
             mock.patch.object(control, "run", side_effect=AssertionError("restarted")):
            self.assertEqual(control.refresh_engine(), [])

    def test_refresh_reinstalls_changed_code_and_restarts(self):
        calls = []
        with mock.patch.object(control, "engine", lambda: "softly"), \
             mock.patch.object(control, "speech_installed", lambda: False), \
             mock.patch.object(control, "install_speech", lambda: calls.append("install") or []), \
             mock.patch.object(control, "run", lambda cmd, **k: calls.append(cmd[-1]) or (0, "", "")):
            self.assertEqual(control.refresh_engine(), [])
        self.assertEqual(calls, ["install", "softly-speech"])

    def test_other_platforms_are_pruned(self):
        home = os.path.join(self.dir.name, "home")
        root = os.path.join(home, "node_modules", "onnxruntime-node", "bin", "napi-v6")
        for d in ("darwin/arm64", "win32/x64", "linux/x64", "linux/arm64"):
            os.makedirs(os.path.join(root, d))
        with mock.patch.object(control, "SPEECH_HOME", home), mock.patch("platform.machine", lambda: "x86_64"):
            control.prune_onnxruntime()
        self.assertEqual(os.listdir(root), ["linux"])
        self.assertEqual(os.listdir(os.path.join(root, "linux")), ["x64"])


MODEL = os.environ.get("SOFTLY_CLEANUP_MODEL", "")


@unittest.skipUnless(MODEL and shutil.which("node") and os.path.isdir(os.path.join(SPEECH, "node_modules", "onnxruntime-node")),
                     "needs SOFTLY_CLEANUP_MODEL and npm ci in plugin/speech")
class RealModel(unittest.TestCase):
    def test_spoken_mess_comes_out_written(self):
        cases = {
            "um so I think we should uh ship it on tuesday no wait wednesday": "So, I think we should ship it on wednesday.",
            "hey Sarah I wanted to ask you you know whether the deploy went out": "Hey Sarah, I wanted to ask you whether the deploy went out.",
        }
        code = ("import { loadCleanupTagger } from './cleanup/runtime.mjs';"
                "const t = await loadCleanupTagger(%s, import.meta.url);"
                "const out = [];"
                "for (const s of %s) out.push(await t.clean(s, { asr: 'parakeet', terms: [] }));"
                "console.log(JSON.stringify(out)); await t.dispose();" % (json.dumps(MODEL), json.dumps(list(cases))))
        result = subprocess.run(["node", "--input-type=module", "-e", code], cwd=SPEECH, capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout.strip().splitlines()[-1]), list(cases.values()))


if __name__ == "__main__":
    unittest.main()
