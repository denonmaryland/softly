"""Instant: Softly's own speech engine (plugin/speech/softly-speech.mjs) and how
control.py switches between it and Voxtype. Nothing here touches the live
softly.json, systemd, the microphone or the clipboard: settings and folders
are temporary, systemctl is recorded instead of run.

The end-to-end test runs the real daemon with a stand-in recorder on a public
domain clip; it is skipped unless SOFTLY_SPEECH_MODELS points at a folder with
the two Instant model files and SOFTLY_SPEECH_CLIP at a 16 kHz mono float32
file of the JFK "ask not" sentence (whisper.cpp's samples/jfk.wav).
Run: python3 -m unittest discover Linux/tests"""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock
from unittest.mock import patch

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN = os.path.join(HERE, "..", "plugin")
SPEECH = os.path.join(PLUGIN, "speech")
loader = importlib.machinery.SourceFileLoader("softly_control_speech", os.path.join(PLUGIN, "helpers", "control.py"))
spec = importlib.util.spec_from_loader("softly_control_speech", loader)
control = importlib.util.module_from_spec(spec)
loader.exec_module(control)
NODE = shutil.which("node")


def node_eval(code):
    out = subprocess.run([NODE, "--input-type=module", "-e", code], cwd=SPEECH, capture_output=True, text=True, timeout=30)
    if out.returncode:
        raise AssertionError(out.stderr)
    return out.stdout.strip()


@unittest.skipUnless(NODE, "needs node")
class TextTests(unittest.TestCase):
    def call(self, fn, arg):
        return json.loads(node_eval("import * as m from './softly-speech.mjs';"
                                    "console.log(JSON.stringify(m.%s(%s)))" % (fn, json.dumps(arg))))

    def test_fillers_go_and_the_sentence_still_reads(self):
        self.assertEqual(self.call("removeFillers", "um so I think, uh, we should ship it"), "So I think, we should ship it")
        self.assertEqual(self.call("removeFillers", "Hmm. Okay."), "Okay.")

    def test_words_that_contain_fillers_stay(self):
        self.assertEqual(self.call("removeFillers", "The umbrella hums."), "The umbrella hums.")

    def test_open_sentence_is_closed_once(self):
        self.assertEqual(self.call("finishSentence", "Ask what you can do"), "Ask what you can do.")
        self.assertEqual(self.call("finishSentence", "Really?"), "Really?")
        self.assertEqual(self.call("finishSentence", ""), "")

    def tidy(self, raw, tagger, settings=None):
        # A stand-in tagger: the cleanup pass's answer, undefined, or a failure.
        with tempfile.TemporaryDirectory() as config, mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": config}):
            if settings is not None:
                os.makedirs(os.path.join(config, "omarchy"))
                with open(os.path.join(config, "omarchy", "softly.json"), "w") as f:
                    json.dump(settings, f)
            return json.loads(node_eval("import * as m from './softly-speech.mjs';"
                                        "const tagger = %s;"
                                        "console.log(JSON.stringify(await m.tidy(%s, [], tagger)))" % (tagger, json.dumps(raw))))

    def test_cleanup_answer_is_used(self):
        self.assertEqual(self.tidy("um ship it tuesday no wednesday", "{ clean: async () => 'Ship it Wednesday' }"),
                         "Ship it Wednesday.")

    def test_without_an_answer_fillers_come_off_by_word_list(self):
        self.assertEqual(self.tidy("um so we ship it", "{ clean: async () => undefined }"), "So we ship it.")
        self.assertEqual(self.tidy("um so we ship it", "{ clean: async () => { throw new Error('x') } }"), "So we ship it.")
        self.assertEqual(self.tidy("um so we ship it", "undefined"), "So we ship it.")

    def test_scratch_that_cases(self):
        cases = json.load(open(os.path.join(HERE, "scratch_that_cases.json")))
        got = json.loads(node_eval("import * as m from './softly-speech.mjs';"
                                   "const c = %s;"
                                   "console.log(JSON.stringify(c.map(([t]) => [m.scratchThat(t), m.scratchThat(t, { midSentence: false })])))"
                                   % json.dumps(cases)))
        for (text, full, before_model), (a, b) in zip(cases, got):
            self.assertEqual((a, b), (full, before_model), text)

    def test_scratch_that_goes_before_and_after_the_cleanup_model(self):
        echo = "{ clean: async (t) => t }"
        # After a full stop: settled before the model sees the text.
        self.assertEqual(self.tidy("Send it Tuesday. Scratch that. Send it Wednesday.", "{ clean: async (t) => t.includes('cratch') ? 'WRONG' : t }"),
                         "Send it Wednesday.")
        # Mid-sentence: the model reads it in context; if it leaves the cue, the rule backs it up.
        self.assertEqual(self.tidy("The deadline is Friday, scratch that, Monday", echo), "Monday.")
        self.assertEqual(self.tidy("The deadline is Friday, scratch that, Monday", "undefined"), "Monday.")
        self.assertEqual(self.tidy("Send it Tuesday. Scratch that. Send it Wednesday.", echo, {"scratchThat": False}),
                         "Send it Tuesday. Scratch that. Send it Wednesday.")

    def test_recorder_sends_raw_samples(self):
        # Without --raw, pw-record writes a Sun .snd header and big-endian floats to a pipe.
        args = json.loads(node_eval("import * as m from './softly-speech.mjs'; console.log(JSON.stringify(m.RECORDER_ARGS))"))
        self.assertEqual(args[0], "pw-record")
        self.assertIn("--raw", args)
        self.assertEqual(args[args.index("--format") + 1], "f32")

    def test_bad_samples_are_neutralised(self):
        out = json.loads(node_eval("import * as m from './softly-speech.mjs';"
                                   "console.log(JSON.stringify(Array.from(m.sanitize(new Float32Array([NaN, Infinity, 2, -3, 0.5])))))"))
        self.assertEqual(out, [0, 0, 1, -1, 0.5])

    def test_vocabulary_comes_from_voxtype_initial_prompt(self):
        toml = '[whisper]\nmodel = "x"\ninitial_prompt = "Omarchy, Hyprland, T3 \\"Code\\"."\n'
        self.assertEqual(self.call("vocabulary", toml), ["Omarchy", "Hyprland", 'T3 "Code"'])
        self.assertEqual(self.call("vocabulary", "[whisper]\n"), [])


class EngineSwitch(unittest.TestCase):
    """control.py picks Instant and goes back to Voxtype without leaving both running."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        t = self.tmp.name
        self.calls = []

        def fake_run(cmd, timeout=10, env=None):
            self.calls.append(cmd)
            if cmd[:2] == ["voxtype", "config"] and cmd[2] == "get":
                return 0, {"whisper.language": "en"}.get(cmd[3], ""), ""
            return 0, "", ""

        for name, value in (("SETTINGS", os.path.join(t, "softly.json")),
                            ("SPEECH_HOME", os.path.join(t, "speech")),
                            ("SPEECH_MODELS", os.path.join(t, "models")),
                            ("SPEECH_UNIT", os.path.join(t, "systemd", "softly-speech.service")),
                            ("ENGINE_DROPIN", os.path.join(t, "dropin.conf")),
                            ("OMARCHY_BACKEND", os.path.join(t, "omarchy", "defaults", "dictation")),
                            ("OMARCHY_ADAPTER", os.path.join(t, "bin", "omarchy-dictation-softly")),
                            ("SOFTLY_CMD", os.path.join(t, "bin", "softly"))):
            p = patch.object(control, name, value)
            p.start()
            self.addCleanup(p.stop)
        p = patch.object(control, "run", fake_run)
        p.start()
        self.addCleanup(p.stop)
        # An installed engine: the sources copied and the native package present.
        for package in ("transcribe-cpp", "onnxruntime-node"):
            os.makedirs(os.path.join(control.SPEECH_HOME, "node_modules", package))
            open(os.path.join(control.SPEECH_HOME, "node_modules", package, "package.json"), "w").close()
        for f in control.SPEECH_SOURCES:
            os.makedirs(os.path.dirname(os.path.join(control.SPEECH_HOME, f)), exist_ok=True)
            shutil.copyfile(os.path.join(control.SPEECH_SRC, f), os.path.join(control.SPEECH_HOME, f))
        self.instant = control.model_by_id("instant")

    def omarchy(self, backend, present=True):
        os.makedirs(os.path.dirname(control.OMARCHY_BACKEND), exist_ok=True)
        if backend is not None:
            with open(control.OMARCHY_BACKEND, "w") as f:
                f.write(backend + "\n")
        p = patch.object(control, "omarchy_dictation", lambda: present)
        p.start()
        self.addCleanup(p.stop)

    def test_omarchy_keys_follow_instant_and_go_back_to_voxtype(self):
        self.omarchy("voxtype")
        os.makedirs(os.path.join(control.SPEECH_MODELS), exist_ok=True)
        self.assertEqual(control.use_softly_engine(), [])
        self.assertEqual(control.omarchy_backend(), "softly")
        adapter = control.read_text(control.OMARCHY_ADAPTER)
        self.assertIn(os.path.join(control.SPEECH_HOME, "softly-speech.mjs") + '"', adapter)
        self.assertTrue(os.access(control.OMARCHY_ADAPTER, os.X_OK))
        self.assertEqual(os.readlink(control.SOFTLY_CMD), os.path.join(control.SPEECH_HOME, "softly-speech.mjs"))
        self.assertEqual(control.use_voxtype_engine(), [])
        self.assertEqual(control.omarchy_backend(), "voxtype")
        self.assertFalse(os.path.lexists(control.OMARCHY_ADAPTER))
        self.assertFalse(os.path.lexists(control.SOFTLY_CMD))
        self.assertNotIn("omarchyBackendBefore", control.read_settings())

    def test_another_omarchy_dictation_app_is_left_alone(self):
        self.omarchy("superwhisper")
        self.assertEqual(control.use_softly_engine(), [])
        self.assertEqual(control.omarchy_backend(), "superwhisper")
        control.use_voxtype_engine()
        self.assertEqual(control.omarchy_backend(), "superwhisper")

    def test_without_omarchy_dictation_nothing_is_written(self):
        self.omarchy(None, present=False)
        self.assertEqual(control.use_softly_engine(), [])
        self.assertFalse(os.path.exists(control.OMARCHY_BACKEND))
        self.assertFalse(os.path.lexists(control.OMARCHY_ADAPTER))

    def test_a_command_named_softly_that_is_not_ours_stays(self):
        self.omarchy("voxtype")
        os.makedirs(os.path.dirname(control.SOFTLY_CMD), exist_ok=True)
        with open(control.SOFTLY_CMD, "w") as f:
            f.write("#!/bin/sh\n")
        control.use_softly_engine()
        control.use_voxtype_engine()
        self.assertTrue(os.path.isfile(control.SOFTLY_CMD) and not os.path.islink(control.SOFTLY_CMD))

    def systemctl(self):
        return [c[2:] for c in self.calls if c[:2] == ["systemctl", "--user"]]

    def test_instant_is_offered_and_needs_its_files(self):
        self.assertIsNotNone(self.instant)
        self.assertFalse(control.model_downloaded(self.instant))
        os.makedirs(control.SPEECH_MODELS)
        for f in control.INSTANT_FILES:
            open(os.path.join(control.SPEECH_MODELS, f["file"]), "w").close()
        self.assertTrue(control.model_downloaded(self.instant))

    def test_stale_engine_code_counts_as_not_installed(self):
        with open(os.path.join(control.SPEECH_HOME, "softly-speech.mjs"), "a") as f:
            f.write("// older copy\n")
        self.assertFalse(control.speech_installed())

    def test_picking_instant_swaps_the_daemons(self):
        self.assertEqual(control.use_model(self.instant), [])
        self.assertEqual(control.engine(), "softly")
        self.assertEqual(control.current_model_id(""), "instant")
        self.assertTrue(os.path.exists(control.SPEECH_UNIT))
        calls = self.systemctl()
        self.assertIn(["disable", "--now", "voxtype"], calls)
        self.assertIn(["enable", "softly-speech"], calls)
        self.assertIn(["restart", "softly-speech"], calls)
        self.assertEqual(control.engine_unit(), "softly-speech")

    def test_picking_a_whisper_model_brings_voxtype_back(self):
        control.use_model(self.instant)
        self.calls.clear()
        control.use_model(control.model_by_id("balanced"))
        self.assertEqual(control.engine(), "voxtype")
        calls = self.systemctl()
        self.assertIn(["disable", "--now", "softly-speech"], calls)
        self.assertIn(["restart", "voxtype"], calls)
        self.assertLess(calls.index(["disable", "--now", "softly-speech"]), calls.index(["restart", "voxtype"]))

    def test_vocabulary_edits_do_not_wake_voxtype(self):
        control.use_model(self.instant)
        self.calls.clear()
        self.assertEqual(control.restart(), [])
        self.assertNotIn(["restart", "voxtype"], self.systemctl())

    def test_service_button_starts_the_active_engine(self):
        control.use_model(self.instant)
        self.calls.clear()
        control.service("start")
        self.assertEqual(self.systemctl(), [["start", "softly-speech"]])

    def test_other_languages_refuse_instant(self):
        with patch.object(control, "current_language", lambda: "es"):
            self.assertTrue(control.use_model(self.instant))
        self.assertEqual(control.engine(), "voxtype")

    def test_other_settings_survive_the_switch(self):
        control.write_settings({"sounds": False, "replacements": [{"from": "a", "to": "b"}]})
        control.use_model(self.instant)
        control.use_model(control.model_by_id("balanced"))
        self.assertEqual(control.read_settings(), {"sounds": False, "replacements": [{"from": "a", "to": "b"}]})


MODELS = os.environ.get("SOFTLY_SPEECH_MODELS", "")
CLIP = os.environ.get("SOFTLY_SPEECH_CLIP", "")


@unittest.skipUnless(NODE and MODELS and CLIP and os.path.isdir(os.path.join(SPEECH, "node_modules")),
                     "needs node, npm ci in plugin/speech, SOFTLY_SPEECH_MODELS and SOFTLY_SPEECH_CLIP")
class DaemonEndToEnd(unittest.TestCase):
    """The real daemon in a private runtime dir: a stand-in recorder plays the
    clip at real-time pace, record start/stop over the socket, text out."""

    # Like the real wl-copy: forks a child that keeps serving the clipboard with
    # the parent's pipes still open, and exits the parent at once.
    real_clipboard = False

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        t = self.tmp.name
        self.runtime = os.path.join(t, "run")
        os.makedirs(self.runtime, mode=0o700)
        self.out = os.path.join(t, "out.txt")
        player = os.path.join(t, "player.py")
        with open(player, "w") as f:
            f.write("import sys, time\nd=open(sys.argv[1],'rb').read()\nstep=640*4\n"
                    "for i in range(0,len(d),step):\n sys.stdout.buffer.write(d[i:i+step]); sys.stdout.flush(); time.sleep(0.04)\n"
                    "time.sleep(60)\n")
        sink = os.path.join(t, "sink.sh")
        with open(sink, "w") as f:
            f.write("#!/bin/sh\ncat > %s\n" % self.out)
        os.chmod(sink, 0o755)
        env = dict(os.environ, XDG_RUNTIME_DIR=self.runtime, HOME=t, XDG_CONFIG_HOME=os.path.join(t, "config"),
                   SOFTLY_SPEECH_MODELS=MODELS, SOFTLY_SPEECH_OUTPUT=sink,
                   SOFTLY_SPEECH_RECORDER=json.dumps([sys.executable, player, CLIP]))
        if self.real_clipboard:
            fake_bin = os.path.join(t, "bin")
            os.makedirs(fake_bin)
            with open(os.path.join(fake_bin, "wl-copy"), "w") as f:
                f.write("#!/bin/sh\ncat > %s\n( sleep 120 ) &\nexit 0\n" % self.out)
            os.chmod(os.path.join(fake_bin, "wl-copy"), 0o755)
            del env["SOFTLY_SPEECH_OUTPUT"]
            env["PATH"] = fake_bin + os.pathsep + env["PATH"]
        self.env = env
        self.daemon = subprocess.Popen([NODE, os.path.join(SPEECH, "softly-speech.mjs"), "serve"], env=env,
                                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        self.addCleanup(self.stop_daemon)
        self.sock = os.path.join(self.runtime, "softly-speech", "sock")
        deadline = time.time() + 120
        while not os.path.exists(self.sock):
            if self.daemon.poll() is not None or time.time() > deadline:
                self.fail("daemon did not start: " + (self.daemon.stderr.read() if self.daemon.poll() is not None else "timeout"))
            time.sleep(0.2)

    def stop_daemon(self):
        self.daemon.terminate()
        try:
            self.daemon.wait(10)
        except subprocess.TimeoutExpired:
            self.daemon.kill()
        self.daemon.stderr.close()

    def send(self, cmd):
        s = socket.socket(socket.AF_UNIX)
        s.connect(self.sock)
        s.sendall((cmd + "\n").encode())
        reply = s.recv(4096).decode()
        s.close()
        return reply

    def state(self):
        with open(os.path.join(self.runtime, "softly-speech", "state")) as f:
            return f.read().strip()

    def test_dictation_round_trip(self):
        self.assertEqual(self.state(), "idle")
        self.send("start")
        time.sleep(0.3)
        self.assertEqual(self.state(), "recording")
        time.sleep(11.5)  # the clip is 11 s
        stopped = time.time()
        self.send("stop")
        while self.state() != "idle" and time.time() - stopped < 10:
            time.sleep(0.02)
        after = time.time() - stopped
        with open(self.out) as f:
            text = f.read()
        self.assertIn("ask not what your country can do for you", text.lower())
        self.assertTrue(text.endswith("."), text)
        self.assertLess(after, 2.0, "text should be ready soon after stop")

    def finish_one(self, seconds=3):
        self.send("start")
        time.sleep(seconds)
        stopped = time.time()
        self.send("stop")
        while self.state() != "idle" and time.time() - stopped < 15:
            time.sleep(0.05)
        return time.time() - stopped

    def test_cancel_outputs_nothing(self):
        self.send("start")
        time.sleep(2)
        self.send("cancel")
        time.sleep(0.5)
        self.assertEqual(self.state(), "idle")
        self.assertFalse(os.path.exists(self.out))

    def test_status_reports_the_engine(self):
        status = json.loads(self.send("status"))
        self.assertEqual(status["state"], "idle")
        self.assertTrue(status["silero"])



class DaemonClipboard(DaemonEndToEnd):
    """The real clipboard path: the key must keep working after a copy."""
    real_clipboard = True

    def test_dictation_round_trip(self):
        self.assertLess(self.finish_one(11.5), 3.0, "stuck after copying")
        with open(self.out) as f:
            self.assertIn("ask not what your country", f.read().lower())
        os.remove(self.out)
        # A second dictation right after: the old bug ignored every key from here on.
        self.assertLess(self.finish_one(4), 3.0, "second dictation stuck")
        self.assertEqual(self.state(), "idle")

    def test_cancel_outputs_nothing(self):
        pass

    def test_status_reports_the_engine(self):
        pass


if __name__ == "__main__":
    unittest.main()
