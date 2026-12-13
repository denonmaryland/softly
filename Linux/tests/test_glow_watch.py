"""bin/softly-glow-watch: the helper that follows another dictation app and
reads the microphone's loudness for the glow while that app records.

These tests run the shipped helper as a real process, but never near a real
microphone or a real dictation app: `pw-record` is a stand-in script on a
private PATH that writes a made-up byte pattern (or nothing), and the backend
is a made-up control socket in a temporary directory. They check that the
microphone stand-in is closed whenever the backend stops, disappears or hangs,
whenever the helper is told to stop or is killed (also in the instant between
forking the recorder and starting it), and that no audio byte reaches a file
or the helper's output.
Run: python3 -m unittest discover Linux/tests"""
import importlib.machinery
import importlib.util
import json
import os
import re
import select
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
WATCH = os.path.join(HERE, "..", "plugin", "bin", "softly-glow-watch")
loader = importlib.machinery.SourceFileLoader("softly_glow_watch", WATCH)
spec = importlib.util.spec_from_loader("softly_glow_watch", loader)
watch = importlib.util.module_from_spec(spec)
loader.exec_module(watch)

MARKER = b"SOFTLY-TEST-PCM!"  # made-up "audio": 16 bytes, repeated

STAND_IN = """#!%(python)s
import os, signal, sys, time
rig = %(rig)r
with open(os.path.join(rig, "recorder.pids"), "a") as f:
    f.write("%%d\\n" %% os.getpid())
with open(os.path.join(rig, "recorder.argv"), "w") as f:
    f.write("\\n".join(sys.argv[1:]))
with open(os.path.join(rig, "mode")) as f:
    mode = f.read().split()
if "deaf" in mode:
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
if "tone" in mode:
    piece = %(marker)r * 40  # 640 bytes: 20 ms of 16 kHz mono
    while True:
        os.write(1, piece)
        time.sleep(0.02)
while True:  # "silent": the stream stays open and carries nothing
    time.sleep(1)
"""


def state_of(pid):
    """A process's state letter from /proc, or None when it has no entry."""
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().rsplit(")", 1)[1].split()[0]
    except (OSError, IndexError):
        return None


def gone(pid):
    return state_of(pid) in (None, "Z", "X")


def until(test, timeout=3.0, step=0.01):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        got = test()
        if got:
            return got
        time.sleep(step)
    return test()


class Backend:
    """A made-up dictation app: answers `status` on a control socket."""

    def __init__(self, folder):
        self.path = os.path.join(folder, "control.sock")
        self.phase = "idle"
        self.hang = False
        self.calls = 0
        self.held = []
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.bind(self.path)
        self.sock.listen(8)
        self.sock.settimeout(0.02)
        self.open = True
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()

    def serve(self):
        while self.open:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                continue
            try:
                conn.settimeout(0.5)
                asked = conn.recv(4096)
                self.calls += 1
                if self.hang:
                    self.held.append(conn)  # never answers
                    continue
                if b'"status"' in asked:
                    conn.sendall(json.dumps({"ready": True, "phase": self.phase}).encode() + b"\n")
            except OSError:
                pass
            conn.close()

    def vanish(self):
        if self.open:
            self.open = False
            self.thread.join(timeout=1)
            self.sock.close()
            for c in self.held:
                c.close()
            try:
                os.unlink(self.path)
            except OSError:
                pass


class Rig:
    """The helper under test, with its stand-in recorder and backend."""

    def __init__(self, case, mode):
        self.case = case
        self.tmp = tempfile.TemporaryDirectory()
        root = self.tmp.name
        self.dirs = {n: os.path.join(root, n) for n in ("bin", "rig", "sw", "home", "run", "tmp", "cwd")}
        for d in self.dirs.values():
            os.mkdir(d)
        with open(os.path.join(self.dirs["rig"], "mode"), "w") as f:
            f.write(mode)
        fake = os.path.join(self.dirs["bin"], "pw-record")
        with open(fake, "w") as f:
            f.write(STAND_IN % {"python": sys.executable, "rig": self.dirs["rig"], "marker": MARKER})
        os.chmod(fake, 0o755)
        self.backend = Backend(self.dirs["sw"])
        self.lines, self.raw, self.reader_stop = [], bytearray(), False
        read_end, write_end = os.pipe()
        env = {"PATH": self.dirs["bin"],  # the real pw-record is not reachable from here
               "HOME": self.dirs["home"], "XDG_RUNTIME_DIR": self.dirs["run"], "TMPDIR": self.dirs["tmp"],
               "SUPERWHISPER_RUNTIME": self.dirs["sw"], "PYTHONDONTWRITEBYTECODE": "1"}
        self.proc = subprocess.Popen([sys.executable, WATCH, "superwhisper"], env=env, cwd=self.dirs["cwd"],
                                     stdin=subprocess.DEVNULL, stdout=write_end, stderr=subprocess.PIPE)
        os.close(write_end)
        self.read_end = read_end
        self.reader = threading.Thread(target=self.read, daemon=True)
        self.reader.start()
        case.addCleanup(self.close)

    def read(self):
        pending = b""
        while not self.reader_stop:
            ready, _, _ = select.select([self.read_end], [], [], 0.02)
            if not ready:
                continue
            data = os.read(self.read_end, 65536)
            if not data:
                break
            self.raw += data
            pending += data
            *whole, pending = pending.split(b"\n")
            for line in whole:
                self.lines.append(json.loads(line))
        os.close(self.read_end)

    def stop_reading(self):
        self.reader_stop = True
        self.reader.join(timeout=2)

    def recorders(self):
        try:
            with open(os.path.join(self.dirs["rig"], "recorder.pids")) as f:
                return [int(x) for x in f.read().split()]
        except OSError:
            return []

    def recorder(self):
        """The pid of the stand-in recorder, once it runs."""
        pid = until(lambda: (self.recorders() or [None])[-1])
        self.case.assertIsNotNone(pid, "the recorder never started")
        return pid

    def start_recording(self):
        self.backend.phase = "recording"
        return self.recorder()

    def said(self, obj):
        return until(lambda: obj in self.lines)

    def last_recording(self):
        flags = [l["recording"] for l in self.lines if "recording" in l]
        return flags[-1] if flags else None

    def close(self):
        if self.proc.poll() is None:
            self.proc.kill()
        self.proc.wait(timeout=3)
        self.proc.stderr.close()
        for pid in self.recorders():  # only stand-ins this rig started
            if not gone(pid):
                try:
                    os.kill(pid, signal.SIGKILL)
                except OSError:
                    pass
        self.backend.vanish()
        if self.reader.is_alive():
            self.stop_reading()
        self.tmp.cleanup()


class Follows(unittest.TestCase):
    def test_level_while_recording_and_closed_when_it_stops(self):
        rig = Rig(self, "tone")
        self.assertTrue(rig.said({"recording": False}))
        self.assertEqual(rig.recorders(), [], "the microphone is opened only while the backend records")
        pid = rig.start_recording()
        self.assertTrue(rig.said({"recording": True}))
        self.assertTrue(until(lambda: any(l.get("rms", 0) > 0 for l in rig.lines)), "no level arrived")
        rig.backend.phase = "idle"
        self.assertTrue(until(lambda: state_of(pid) is None), "the recorder was not closed and reaped")
        self.assertIsNone(rig.proc.poll(), "the helper keeps running, waiting for the next dictation")
        # The stop is announced right after the recorder is reaped; wait for that line.
        self.assertTrue(until(lambda: rig.last_recording() is False), "the stop was never announced")
        seen = len(rig.lines)
        time.sleep(0.3)
        self.assertEqual([l for l in rig.lines[seen:] if "rms" in l], [], "levels kept coming after the stop")
        self.assertEqual(rig.recorders(), [pid], "one recorder per dictation")

    def test_recorder_writes_to_the_pipe_only(self):
        rig = Rig(self, "tone")
        rig.start_recording()
        with open(os.path.join(rig.dirs["rig"], "recorder.argv")) as f:
            argv = f.read().split("\n")
        self.assertEqual(argv[-1], "-", "pw-record must write to stdout, never to a file")
        self.assertEqual([a for a in argv if "/" in a or a.endswith((".wav", ".raw", ".pcm", ".flac"))], [])
        self.assertEqual(watch.RECORDER[0], "pw-record")
        self.assertEqual(watch.RECORDER[-1], "-")


class StalledAudio(unittest.TestCase):
    """Review finding 1: a recorder that stays open but silent must not stop
    the helper from seeing that the backend finished."""

    def test_status_is_still_polled_and_the_stop_is_seen(self):
        rig = Rig(self, "silent")
        pid = rig.start_recording()
        before = rig.backend.calls
        time.sleep(0.7)  # about five status checks' worth
        self.assertGreaterEqual(rig.backend.calls - before, 3, "status polling stalled with the audio")
        self.assertIn({"rms": 0.0}, rig.lines, "a stalled source should read as silence")
        self.assertFalse(gone(pid))
        rig.backend.phase = "idle"
        self.assertTrue(until(lambda: state_of(pid) is None, 1.5), "the recorder stayed open after the stop")
        # The stop is announced right after the recorder is reaped; wait for that line.
        self.assertTrue(until(lambda: rig.last_recording() is False), "the stop was never announced")

    def test_backend_disappearing_closes_the_recorder(self):
        rig = Rig(self, "silent")
        pid = rig.start_recording()
        rig.backend.vanish()
        self.assertTrue(until(lambda: state_of(pid) is None, 1.5), "the recorder outlived the backend")
        self.assertTrue(until(lambda: rig.last_recording() is False))

    def test_backend_that_stops_answering_closes_the_recorder(self):
        rig = Rig(self, "silent")
        pid = rig.start_recording()
        rig.backend.hang = True
        self.assertTrue(until(lambda: state_of(pid) is None, 2.0), "the recorder outlived a hung backend")
        self.assertTrue(until(lambda: rig.last_recording() is False))


class Stopping(unittest.TestCase):
    """Review finding 2: however the helper ends, its recorder ends with it."""

    def signalled(self, sig, mode="silent"):
        rig = Rig(self, mode)
        pid = rig.start_recording()
        self.assertTrue(rig.said({"recording": True}))
        rig.proc.send_signal(sig)
        try:
            code = rig.proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.fail("the helper did not stop on signal %d" % sig)
        # The helper reaps its recorder before it exits, so there is nothing
        # left of it the moment the helper is gone.
        self.assertTrue(until(lambda: gone(pid), 0.5), "signal %d left the recorder running" % sig)
        return rig, code

    def test_sigterm(self):
        rig, code = self.signalled(signal.SIGTERM)
        self.assertEqual(code, 0)
        self.assertEqual(rig.proc.stderr.read(), b"")

    def test_sigint(self):
        self.assertEqual(self.signalled(signal.SIGINT)[1], 0)

    def test_sighup(self):
        self.assertEqual(self.signalled(signal.SIGHUP)[1], 0)

    def test_sigterm_while_audio_flows(self):
        self.assertEqual(self.signalled(signal.SIGTERM, "tone")[1], 0)

    def test_recorder_that_ignores_sigterm_is_killed(self):
        self.assertEqual(self.signalled(signal.SIGTERM, "silent deaf")[1], 0)

    def test_recorder_that_ignores_sigterm_is_killed_when_the_backend_stops(self):
        rig = Rig(self, "silent deaf")
        pid = rig.start_recording()
        rig.backend.phase = "idle"
        self.assertTrue(until(lambda: state_of(pid) is None, 2.0), "a stubborn recorder was left open")

    def test_helper_killed_outright(self):
        rig = Rig(self, "silent")
        pid = rig.start_recording()
        rig.proc.kill()
        rig.proc.wait(timeout=3)
        self.assertTrue(until(lambda: gone(pid), 2.0), "SIGKILL of the helper left the recorder running")

    def test_reader_gone(self):
        rig = Rig(self, "tone")
        pid = rig.start_recording()
        self.assertTrue(until(lambda: any("rms" in l for l in rig.lines)))
        rig.stop_reading()  # closes the only reader of the helper's output
        try:
            rig.proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.fail("the helper kept running with nobody reading it")
        self.assertTrue(until(lambda: gone(pid), 0.5), "the recorder outlived the helper")
        self.assertEqual(rig.proc.stderr.read(), b"")


# Runs the shipped helper with a made-up backend that is always recording and
# a stand-in recorder, and can park the freshly forked recorder process just
# before or just after the helper's pre-exec setup, so a test can kill the
# helper at exactly that point. Only the scheduling is changed; the setup that
# runs is the shipped one.
RUNNER = r'''
import importlib.machinery, importlib.util, os, sys, time
helper, mode, rig = sys.argv[1:4]
loader = importlib.machinery.SourceFileLoader("softly_glow_watch_run", helper)
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
mod.RECORDER = [sys.executable, os.path.join(rig, "recorder.py")]
mod.BACKENDS["superwhisper"] = lambda: True
real = mod._before_exec


def hold():
    tmp = os.path.join(rig, "child.tmp")
    with open(tmp, "w") as f:
        f.write(str(os.getpid()))
    os.rename(tmp, os.path.join(rig, "child"))
    end = time.monotonic() + 15
    while not os.path.exists(os.path.join(rig, "release")):
        if time.monotonic() > end:
            os._exit(0)
        time.sleep(0.005)


def staged(*args):
    if mode == "before":
        hold()
    real(*args)
    if mode == "after":
        hold()


class RefusingLibc:
    @staticmethod
    def prctl(*args):
        return -1


if mode in ("before", "after"):
    mod._before_exec = staged
elif mode == "no-libc":
    mod._libc = None
elif mode == "prctl-refused":
    mod._libc = RefusingLibc
sys.exit(mod.main(["softly-glow-watch", "superwhisper"]))
'''

RUNNER_RECORDER = r'''
import os, time
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "recorder.pids"), "a") as f:
    f.write("%d\n" % os.getpid())
end = time.monotonic() + 20
while time.monotonic() < end:
    time.sleep(0.1)
'''


class StartRig:
    """The helper started through RUNNER; see there."""

    def __init__(self, case, mode):
        self.case = case
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = self.tmp.name
        for name, text in (("runner.py", RUNNER), ("recorder.py", RUNNER_RECORDER)):
            with open(os.path.join(self.dir, name), "w") as f:
                f.write(text)
        self.err = open(os.path.join(self.dir, "stderr"), "w+")
        env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
        self.proc = subprocess.Popen([sys.executable, os.path.join(self.dir, "runner.py"), WATCH, mode, self.dir],
                                     env=env, cwd=self.dir, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                     stderr=self.err)
        case.addCleanup(self.close)

    def pids(self, name):
        try:
            with open(os.path.join(self.dir, name)) as f:
                return [int(x) for x in f.read().split()]
        except OSError:
            return []

    def stderr(self):
        self.err.seek(0)
        return self.err.read()

    def held(self):
        """The pid of the forked, not yet started recorder, once it is parked."""
        pid = until(lambda: (self.pids("child") or [None])[0])
        self.case.assertIsNotNone(pid, "the recorder process never reached the barrier: " + self.stderr())
        self.case.assertFalse(gone(pid))
        self.case.assertEqual(self.pids("recorder.pids"), [], "the recorder started before the barrier")
        return pid

    def release(self):
        with open(os.path.join(self.dir, "release"), "w"):
            pass

    def kill_helper(self):
        self.proc.kill()
        self.proc.wait(timeout=3)

    def close(self):
        if self.proc.poll() is None:
            self.proc.kill()
        self.proc.wait(timeout=3)
        self.release()
        for pid in self.pids("child") + self.pids("recorder.pids"):  # only processes this rig started
            if not gone(pid):
                try:
                    os.kill(pid, signal.SIGKILL)
                except OSError:
                    pass
        self.err.close()
        self.tmp.cleanup()


class KilledWhileStarting(unittest.TestCase):
    """Re-review finding: a helper that dies between forking the recorder and
    starting it must not leave a recorder behind."""

    def test_helper_dies_before_the_recorder_is_tied_to_it(self):
        rig = StartRig(self, "before")
        child = rig.held()
        rig.kill_helper()
        self.assertFalse(gone(child), "nothing has told it yet; it is still parked")
        rig.release()  # the shipped setup runs now, with the helper already gone
        self.assertTrue(until(lambda: gone(child), 2.0), "an orphaned recorder process stayed alive")
        time.sleep(0.2)
        self.assertEqual(rig.pids("recorder.pids"), [], "the recorder started although its helper was gone")

    def test_helper_dies_after_the_tie_and_before_the_recorder_starts(self):
        rig = StartRig(self, "after")
        child = rig.held()
        rig.kill_helper()
        # Still parked, never released: the kernel's signal alone must end it.
        self.assertTrue(until(lambda: gone(child), 2.0), "the kernel's signal was swallowed before exec")
        rig.release()
        time.sleep(0.2)
        self.assertEqual(rig.pids("recorder.pids"), [], "the recorder started although its helper was gone")

    def test_recorder_starts_normally_when_the_helper_lives(self):
        for mode in ("before", "after"):
            with self.subTest(barrier=mode):
                rig = StartRig(self, mode)
                child = rig.held()
                rig.release()
                self.assertTrue(until(lambda: rig.pids("recorder.pids")), "the recorder never started: " + rig.stderr())
                self.assertEqual(rig.pids("recorder.pids"), [child])
                rig.proc.send_signal(signal.SIGTERM)
                self.assertEqual(rig.proc.wait(timeout=3), 0, rig.stderr())
                self.assertTrue(until(lambda: gone(child), 0.5), "the recorder outlived the helper")
                self.assertEqual(rig.stderr(), "")

    def test_no_recorder_when_it_cannot_be_tied_to_the_helper(self):
        for mode in ("no-libc", "prctl-refused"):
            with self.subTest(mode=mode):
                rig = StartRig(self, mode)
                time.sleep(0.5)
                self.assertIsNone(rig.proc.poll(), "the helper should keep following: " + rig.stderr())
                self.assertEqual(rig.pids("recorder.pids"), [], "a recorder started without the tie")
                rig.proc.send_signal(signal.SIGTERM)
                self.assertEqual(rig.proc.wait(timeout=3), 0, rig.stderr())
                self.assertEqual(rig.pids("recorder.pids"), [])


class NothingKept(unittest.TestCase):
    """The level is a number in memory; the audio itself goes nowhere."""

    def test_no_audio_reaches_a_file_or_the_output(self):
        rig = Rig(self, "tone")
        rec = rig.start_recording()
        self.assertTrue(until(lambda: sum(1 for l in rig.lines if "rms" in l) >= 5))

        # While it records, the helper holds no file it could write audio to:
        # only pipes, its control-socket connection (when one is in flight),
        # /dev/null, and shared libraries opened read-only (some libffi
        # builds, such as Ubuntu's, keep their own .so open for ctypes).
        helper = rig.proc.pid
        for _ in range(20):
            for fd in os.listdir("/proc/%d/fd" % helper):
                try:
                    target = os.readlink("/proc/%d/fd/%s" % (helper, fd))
                    if target.startswith(("pipe:", "socket:")) or target == "/dev/null":
                        continue
                    with open("/proc/%d/fdinfo/%s" % (helper, fd)) as f:
                        flags = int(next(l for l in f if l.startswith("flags:")).split()[1], 8)
                except (OSError, StopIteration):
                    continue  # closed between listing and reading
                library = os.path.basename(target).split(".so")[0] != os.path.basename(target) \
                    and target.startswith(("/usr/lib", "/lib"))
                self.assertTrue(library and flags & os.O_ACCMODE == os.O_RDONLY,
                                "the helper has %s open" % target)
            time.sleep(0.01)
        # The recorder's output is a pipe, and the helper is its only reader.
        pipe = os.readlink("/proc/%d/fd/1" % rec)
        self.assertTrue(pipe.startswith("pipe:"), pipe)
        self.assertIn(pipe, [os.readlink("/proc/%d/fd/%s" % (helper, fd)) for fd in os.listdir("/proc/%d/fd" % helper)])

        rig.backend.phase = "idle"
        self.assertTrue(until(lambda: state_of(rec) is None), "the recorder was not closed")
        rig.proc.send_signal(signal.SIGTERM)
        rig.proc.wait(timeout=3)
        time.sleep(0.1)
        rig.stop_reading()

        # Nothing was created where a program might leave files.
        for name in ("home", "run", "tmp", "cwd"):
            self.assertEqual(os.listdir(rig.dirs[name]), [], "the helper left files in its %s folder" % name)
        # No file in the whole test folder holds the audio pattern, except the
        # stand-in recorder's own source, which spells it.
        for folder, _, files in os.walk(rig.tmp.name):
            for name in files:
                path = os.path.join(folder, name)
                if path == os.path.join(rig.dirs["bin"], "pw-record") or not stat.S_ISREG(os.lstat(path).st_mode):
                    continue
                with open(path, "rb") as f:
                    self.assertNotIn(MARKER, f.read(), path)
        # The output is small JSON lines carrying a flag or one number.
        self.assertNotIn(MARKER, bytes(rig.raw))
        for line in rig.lines:
            self.assertIn(list(line), (["recording"], ["rms"]), line)
            if "rms" in line:
                self.assertIsInstance(line["rms"], float)
                self.assertTrue(0.0 <= line["rms"] <= 1.0, line)
            else:
                self.assertIsInstance(line["recording"], bool)

    def test_source_opens_no_file_and_no_network(self):
        with open(WATCH) as f:
            src = f.read()
        # The only open() is the standard /dev/null redirect for a closed output pipe.
        self.assertEqual(re.findall(r"(?<![\w.])open\(", src), [])
        self.assertEqual(re.findall(r"os\.open\(([^)]*)", src), ["os.devnull, os.O_WRONLY"])
        for needle in ("AF_INET", "urllib", "http", "requests", "tempfile", "shutil", "wave", "Path("):
            self.assertNotIn(needle, src, needle)
        self.assertEqual(re.findall(r"socket\.socket\(([^)]*)\)", src), ["socket.AF_UNIX, socket.SOCK_STREAM"])
        self.assertEqual(len(re.findall(r"Popen\(", src)), 1, "one child process: the recorder")

    def test_level_is_one_number(self):
        self.assertEqual(watch.rms(b""), 0.0)
        self.assertEqual(watch.rms(b"\x00\x00" * 640), 0.0)
        self.assertAlmostEqual(watch.rms(b"\xff\x7f\x01\x80" * 320), 1.0, places=3)


class Usage(unittest.TestCase):
    def test_unknown_backend_exits(self):
        p = subprocess.run([sys.executable, WATCH, "voxtype"], capture_output=True, text=True, timeout=5)
        self.assertEqual(p.returncode, 2)
        self.assertEqual(p.stdout, "")


if __name__ == "__main__":
    unittest.main()
