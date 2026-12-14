"""Recording glow: the looks table (glow/Looks.js), the checks control.py makes
before saving a look pasted from the Glow Lab, and the shipped shader bundle.
Nothing here touches the live softly.json or the running shell.
Run: python3 -m unittest discover Linux/tests"""
import importlib.machinery
import importlib.util
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN = os.path.join(HERE, "..", "plugin")
GLOW = os.path.join(PLUGIN, "glow")
LAB = os.path.join(HERE, "..", "..", "site", "glow-lab", "index.html")
loader = importlib.machinery.SourceFileLoader("softly_control_glow", os.path.join(PLUGIN, "helpers", "control.py"))
spec = importlib.util.spec_from_loader("softly_control_glow", loader)
control = importlib.util.module_from_spec(spec)
loader.exec_module(control)

NODE = shutil.which("node")
QSB = shutil.which("qsb") or ("/usr/lib/qt6/bin/qsb" if os.path.exists("/usr/lib/qt6/bin/qsb") else None)


def looks_js():
    """Looks.js evaluated by node, as plain data."""
    script = ("const fs=require('fs');const src=fs.readFileSync(process.argv[1],'utf8').replace('.pragma library','');"
              "const L=new Function(src+';return {BASE,LOOKS,ORDER,TEX,EDGES,PALETTES,SHAPES,PARTICLES,GLYPHSETS,CATEGORIES};')();"
              "process.stdout.write(JSON.stringify(L))")
    out = subprocess.run([NODE, "-e", script, os.path.join(GLOW, "Looks.js")], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@unittest.skipUnless(NODE, "node is needed to read Looks.js")
class LooksTable(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.L = looks_js()

    def test_python_checks_match_the_table(self):
        L = self.L
        self.assertEqual(set(control.GLOW_CHOICES["tex"]), set(L["TEX"]))
        self.assertEqual(set(control.GLOW_CHOICES["edges"]), set(L["EDGES"]))
        self.assertEqual(set(control.GLOW_CHOICES["pal"]), set(L["PALETTES"]))
        self.assertEqual(set(control.GLOW_CHOICES["shape"]), set(L["SHAPES"]))
        self.assertEqual(list(control.GLOW_CHOICES["particles"]), L["PARTICLES"])
        self.assertEqual(set(control.GLOW_CHOICES["glyphs"]), set(L["GLYPHSETS"]))
        numbers = {k for k, v in L["BASE"].items() if isinstance(v, (int, float))}
        self.assertEqual(numbers, set(control.GLOW_NUMBERS))
        colors = {k for k, v in L["BASE"].items() if isinstance(v, str) and v.startswith("#")}
        self.assertEqual(colors, set(control.GLOW_COLORS))

    def test_every_look_is_valid_and_listed(self):
        L = self.L
        self.assertEqual(sorted(L["ORDER"]), sorted(L["LOOKS"]))
        self.assertEqual(len(L["LOOKS"]), 51)
        cats = {c["id"] for c in L["CATEGORIES"]}
        for lid, look in L["LOOKS"].items():
            self.assertRegex(lid, control.GLOW_LOOK_RE.pattern)
            self.assertIn(look["cat"], cats, lid)
            cleaned = control.clean_glow_look(look)
            for key in L["BASE"]:
                self.assertEqual(cleaned.get(key), look[key], "%s.%s" % (lid, key))

    def test_glyph_sets_are_not_empty(self):
        for gid, chars in self.L["GLYPHSETS"].items():
            self.assertTrue(chars.strip(), gid)


@unittest.skipUnless(NODE, "node is needed to read Looks.js")
class GlowLabPage(unittest.TestCase):
    """site/glow-lab/ is where looks are designed; its table must equal Looks.js,
    and what its Copy settings button produces must be something Softly accepts."""

    @classmethod
    def setUpClass(cls):
        cls.L = looks_js()
        with open(LAB, encoding="utf-8") as f:
            cls.page = f.read()
        script = ("const fs=require('fs');const p=fs.readFileSync(process.argv[1],'utf8');"
                  "const a=p.indexOf('// ---------- looks ----------'),b=p.indexOf('const LS =');"
                  "if(a<0||b<a){console.error('looks block not found');process.exit(1)}"
                  "const D=new Function(p.slice(a,b)+';return {BASE,PRESETS,ORDER,GLYPHSETS,CATS,FXGLYPH,KEYS};')();"
                  "process.stdout.write(JSON.stringify(D))")
        out = subprocess.run([NODE, "-e", script, LAB], capture_output=True, text=True, check=True)
        cls.lab = json.loads(out.stdout)

    def test_same_looks_as_the_plugin(self):
        L, lab = self.L, self.lab
        self.assertEqual(lab["BASE"], L["BASE"])
        self.assertEqual(lab["ORDER"], L["ORDER"])
        self.assertEqual(lab["GLYPHSETS"], L["GLYPHSETS"])
        self.assertEqual([{"id": c[0], "name": c[1]} for c in lab["CATS"]], L["CATEGORIES"])
        self.assertEqual(set(lab["PRESETS"]), set(L["LOOKS"]))
        for lid, look in L["LOOKS"].items():
            for key in list(L["BASE"]) + ["cat", "name"]:
                self.assertEqual(lab["PRESETS"][lid][key], look[key], "%s.%s" % (lid, key))

    def test_copied_settings_paste_into_softly(self):
        # What Copy settings writes: {softlyGlow: {look, ...every BASE key}}.
        lab = self.lab
        with tempfile.TemporaryDirectory() as d, patch.object(control, "SETTINGS", os.path.join(d, "softly.json")):
            for lid in ("milk", "transcript", "gold"):
                copied = {"softlyGlow": dict({"look": lid}, **{k: lab["PRESETS"][lid][k] for k in lab["KEYS"]})}
                self.assertEqual(control.glow_import(json.dumps(copied)), [], lid)
                state = control.glow_state()
                self.assertEqual(state["look"], lid)
                self.assertEqual(state["overrides"], control.clean_glow_look(self.L["LOOKS"][lid]), lid)

    def test_page_never_listens_or_sends(self):
        for needle in ("getUserMedia", "mediaDevices", "AudioContext", "fetch(", "XMLHttpRequest", "WebSocket", "sendBeacon"):
            self.assertNotIn(needle, self.page, needle)
        self.assertIn("Copyright (c) 2026 JDhruv14", self.page)  # ascii-diorama's MIT notice travels with the shader

    def test_page_loads_only_its_fonts_from_elsewhere(self):
        # Not "self-contained": the page does ask Google Fonts for its typefaces. Nothing else.
        self.assertNotRegex(self.page, r"<script[^>]*\bsrc=")
        self.assertNotRegex(self.page, r"<(img|iframe|video|audio|source|object|embed)[^>]*\bsrc=[\"']https?:")
        self.assertNotRegex(self.page, r"@import|url\(\s*[\"']?https?:")
        hosts = set(re.findall(r"<link[^>]*\bhref=[\"']https?://([^/\"']+)", self.page))
        self.assertEqual(hosts, {"fonts.googleapis.com", "fonts.gstatic.com"})


class CleanLook(unittest.TestCase):
    def test_keeps_known_values_and_drops_the_rest(self):
        raw = {"strength": 0.9, "tex": "ascii", "colA": "#AABBCC", "particles": "dust",
               "evil": "rm -rf", "tex2": "x", "pal": "neon", "colB": "red", "reach": "0.5"}
        self.assertEqual(control.clean_glow_look(raw),
                         {"strength": 0.9, "tex": "ascii", "colA": "#aabbcc", "particles": "dust"})

    def test_numbers_are_clamped_and_bools_refused(self):
        out = control.clean_glow_look({"strength": 99, "reach": -3, "milk": True, "turb": float("nan")})
        self.assertEqual(out, {"strength": 2.0, "reach": 0.0})

    def test_not_a_dict(self):
        self.assertEqual(control.clean_glow_look(["tex", "ascii"]), {})


class GlowSettings(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        p = patch.object(control, "SETTINGS", os.path.join(self.dir.name, "softly.json"))
        p.start()
        self.addCleanup(p.stop)

    def saved(self):
        with open(control.SETTINGS) as f:
            return json.load(f)

    def test_import_from_the_glow_lab(self):
        lab = {"softlyGlow": {"look": "phosphor", "strength": 1.2, "tex": "ascii", "glyphs": "braille", "colA": "#D4FFBF"}}
        self.assertEqual(control.glow_import(json.dumps(lab)), [])
        g = self.saved()["glow"]
        self.assertEqual(g["look"], "phosphor")
        self.assertEqual(g["overrides"], {"strength": 1.2, "tex": "ascii", "glyphs": "braille", "colA": "#d4ffbf"})
        self.assertEqual(control.glow_state(), {"enabled": True, "style": "glow", "look": "phosphor", "custom": True, "shuffle": False,
                                                "overrides": {"strength": 1.2, "tex": "ascii", "glyphs": "braille", "colA": "#d4ffbf"}})

    def test_custom_lab_look_keeps_the_saved_base(self):
        control.save_glow({"look": "gold"})
        control.glow_import(json.dumps({"softlyGlow": {"look": "custom", "reach": 0.5}}))
        self.assertEqual(self.saved()["glow"]["look"], "gold")

    def test_import_refuses_other_clipboard_text(self):
        for text in ("hello there", "[]", json.dumps({"softlyGlow": {"bogus": 1}}), json.dumps({"other": {}})):
            self.assertTrue(control.glow_import(text), text)
        self.assertFalse(os.path.exists(control.SETTINGS))

    def test_picking_a_look_drops_custom_tweaks(self):
        control.save_glow({"look": "milk", "overrides": {"reach": 0.9}, "enabled": False})
        with patch.object(control, "state", lambda errors=None: {"errors": errors or []}), \
             patch("sys.stdout", new_callable=io.StringIO):
            control.main(["control.py", "glow", "look", "storm"])
            control.main(["control.py", "glow", "on"])
        self.assertEqual(self.saved()["glow"], {"look": "storm", "enabled": True})

    def test_shuffle_is_kept_with_the_look(self):
        control.save_glow({"look": "storm"})
        with patch.object(control, "state", lambda errors=None: {"errors": errors or []}), \
             patch("sys.stdout", new_callable=io.StringIO):
            control.main(["control.py", "glow", "shuffle", "on"])
        self.assertEqual(self.saved()["glow"], {"look": "storm", "shuffle": True})
        self.assertTrue(control.glow_state()["shuffle"])
        with patch.object(control, "state", lambda errors=None: {"errors": errors or []}), \
             patch("sys.stdout", new_callable=io.StringIO):
            control.main(["control.py", "glow", "shuffle", "off"])
        self.assertFalse(control.glow_state()["shuffle"])

    def test_bad_look_id_is_refused(self):
        with patch.object(control, "state", lambda errors=None: {"errors": errors or []}), \
             patch("sys.stdout", new_callable=io.StringIO) as out:
            code = control.main(["control.py", "glow", "look", "../../etc"])
        self.assertEqual(code, 1)
        self.assertIn("Unknown glow look", out.getvalue())

    def test_pill_is_optional(self):
        with patch.object(control, "state", lambda errors=None: {"errors": errors or []}), \
             patch("sys.stdout", new_callable=io.StringIO):
            control.main(["control.py", "set", "pill", "false"])
        self.assertIs(self.saved()["pill"], False)

    def test_rim_style_is_kept_and_checked(self):
        # Through main(), as the popover and Settings call it. main() prints the
        # whole state, recent dictations included: point those at a temp file
        # and keep stdout out of the test log.
        quiet = patch("sys.stdout", new_callable=io.StringIO)
        quiet.start(); self.addCleanup(quiet.stop)
        recent = patch.object(control, "RECENT", os.path.join(self.dir.name, "recent.json"))
        recent.start(); self.addCleanup(recent.stop)
        stub = patch.object(control, "run", return_value=(1, "", ""))
        stub.start(); self.addCleanup(stub.stop)
        self.assertEqual(control.main(["control.py", "glow", "style", "rim"]), 0)
        self.assertEqual(control.glow_state()["style"], "rim")
        control.main(["control.py", "glow", "look", "aurora"])
        self.assertEqual(control.glow_state()["style"], "rim")
        control.main(["control.py", "glow", "style", "sparkle"])
        self.assertEqual(control.glow_state()["style"], "rim")

    def test_default_state_is_on_with_milk(self):
        self.assertEqual(control.glow_state(), {"enabled": True, "style": "glow", "look": "milk", "custom": False, "shuffle": False, "overrides": {}})

    def test_tuning_one_value(self):
        control.save_glow({"look": "storm"})
        self.assertEqual(control.glow_tune("strength", "0.7"), [])
        self.assertEqual(control.glow_tune("colA", "#FFAA00"), [])
        self.assertEqual(control.glow_tune("edges", "all"), [])
        self.assertEqual(self.saved()["glow"], {"look": "storm", "overrides": {"strength": 0.7, "colA": "#ffaa00", "edges": "all"}})
        self.assertTrue(control.glow_tune("strength", "loud"))
        self.assertTrue(control.glow_tune("edges", "diagonal"))
        self.assertTrue(control.glow_tune("evil", "1"))
        self.assertEqual(len(self.saved()["glow"]["overrides"]), 3)


@unittest.skipUnless(QSB, "Qt's qsb is needed to check the shader bundle")
class ShaderBundle(unittest.TestCase):
    def test_bundle_matches_source(self):
        with tempfile.TemporaryDirectory() as d:
            out = os.path.join(d, "glow.frag.qsb")
            subprocess.run([QSB, "--glsl", "100 es,120,150", "--hlsl", "50", "--msl", "12", "-o", out,
                            os.path.join(GLOW, "glow.frag")], check=True, capture_output=True)
            with open(out, "rb") as a, open(os.path.join(GLOW, "glow.frag.qsb"), "rb") as b:
                self.assertEqual(a.read(), b.read(), "glow.frag changed: run glow/build-shader.sh")


if __name__ == "__main__":
    unittest.main()


class MacShaderTests(unittest.TestCase):
    """The Mac draws the glow with glow.frag translated to Metal
    (scripts/build-glow-metal.sh); the copy must follow every change."""

    def test_metal_copy_matches_glow_frag(self):
        import hashlib
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        with open(os.path.join(root, "Linux", "plugin", "glow", "glow.frag"), "rb") as f:
            want = hashlib.sha256(f.read()).hexdigest()
        with open(os.path.join(root, "Resources", "Glow", "glow.metal")) as f:
            header = f.read(400)
        self.assertIn("glow.frag sha256: " + want, header, "run scripts/build-glow-metal.sh")
        with open(os.path.join(root, "Resources", "Glow", "glow.metal")) as f:
            metal = f.read()
        self.assertIn("fragment main0_out main0(", metal)
        self.assertIn("vertex softly_glow_vout softly_glow_vertex(", metal)
