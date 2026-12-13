"""softly-media: mutes what plays while Softly listens, unmutes only that."""
import importlib.machinery
import importlib.util
import json
import os
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader("softly_media", os.path.join(HERE, "..", "plugin", "bin", "softly-media"))
spec = importlib.util.spec_from_loader("softly_media", loader)
media = importlib.util.module_from_spec(spec)
loader.exec_module(media)


def stream(index, app, binary=None, mute=False, corked=False):
    return {"index": index, "mute": mute, "corked": corked,
            "properties": {"application.name": app, "application.process.binary": binary or app}}


class FakePactl:
    def __init__(self, items):
        self.items = {s["index"]: s for s in items}

    def __call__(self, *args):
        if args[:3] == ("-f", "json", "list"):
            return 0, json.dumps(list(self.items.values()))
        if args[0] == "set-sink-input-mute":
            index = int(args[1])
            if index in self.items:
                self.items[index]["mute"] = args[2] == "1"
            return 0, ""
        return 1, ""

    def muted(self):
        return sorted(i for i, s in self.items.items() if s["mute"])


class MediaTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        patcher = mock.patch.object(media, "STATE", os.path.join(self.dir.name, "softly", "muted-streams.json"))
        patcher.start()
        self.addCleanup(patcher.stop)

    def use(self, items):
        fake = FakePactl(items)
        patcher = mock.patch.object(media, "pactl", fake)
        patcher.start()
        self.addCleanup(patcher.stop)
        return fake

    def test_mutes_what_plays_and_brings_back_only_that(self):
        fake = self.use([stream(1, "Ladybird", "AudioServer"), stream(2, "Ladybird", "AudioServer", corked=True),
                         stream(3, "Firefox", mute=True)])
        self.assertEqual(media.mute(), 1)
        self.assertEqual(fake.muted(), [1, 3])
        self.assertEqual(media.unmute(), 1)
        self.assertEqual(fake.muted(), [3])  # muted by you before: stays muted
        self.assertFalse(os.path.exists(media.STATE))

    def test_softly_and_the_shell_are_never_muted(self):
        fake = self.use([stream(5, "pw-play"), stream(6, "quickshell"), stream(7, "mpv")])
        media.mute()
        self.assertEqual(fake.muted(), [7])

    def test_a_second_mute_keeps_the_first_list(self):
        fake = self.use([stream(1, "Ladybird")])
        media.mute()
        fake.items[8] = stream(8, "mpv")
        self.assertEqual(media.mute(), 2)
        media.unmute()
        self.assertEqual(fake.muted(), [])

    def test_streams_that_ended_are_skipped(self):
        fake = self.use([stream(1, "Ladybird")])
        media.mute()
        del fake.items[1]
        self.assertEqual(media.unmute(), 0)

    def test_unmute_without_mute_does_nothing(self):
        fake = self.use([stream(1, "Ladybird", mute=True)])
        self.assertEqual(media.unmute(), 0)
        self.assertEqual(fake.muted(), [1])

    def test_without_pactl_nothing_breaks(self):
        with mock.patch.object(media, "pactl", lambda *a: (1, "")):
            self.assertEqual(media.mute(), 0)
            self.assertEqual(media.unmute(), 0)


if __name__ == "__main__":
    unittest.main()
