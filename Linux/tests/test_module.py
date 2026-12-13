"""The Hyprland module helpers/control.py writes to ~/.config/hypr/softly.lua.
Rendering only reads hypr/module.lua; nothing here touches the live config.
Run: python3 -m unittest discover Linux/tests"""
import importlib.machinery
import importlib.util
import os
import sys
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader("softly_control", os.path.join(HERE, "..", "plugin", "helpers", "control.py"))
spec = importlib.util.spec_from_loader("softly_control", loader)
control = importlib.util.module_from_spec(spec)
loader.exec_module(control)

PRESS = 'o.bind("Alt_R", "Softly: tap or hold to dictate", hl.dsp.global("softly:press"))'
RELEASE = 'o.bind("ALT + Alt_R", "Softly: release", hl.dsp.global("softly:release"), { release = true })'


def code(text):
    """The Lua lines that do something, comments and blanks dropped."""
    out = []
    for line in text.splitlines():
        line = line.split("  --", 1)[0].strip()
        if line and not line.startswith("--"):
            out.append(line)
    return out


class SoftlyModeTests(unittest.TestCase):
    def test_takes_omarchy_45_keys_back_before_its_own_binds(self):
        lines = code(control.render_module("Alt_R", "softly"))
        self.assertEqual(lines[:3], ["if o.dictation_installed then", 'hl.unbind("ALT + SPACE")', 'hl.unbind("ALT + Alt_R")'])
        press = lines.index(PRESS)
        self.assertEqual(lines[press - 1:press + 2], ["end", PRESS, RELEASE])

    def test_takes_omarchy_46_altgr_key_back_only_when_omarchy_bound_it(self):
        # 4.6 binds ISO_Level3_Shift to hold-to-talk on AltGr layouts
        # (default.hypr.keyboard.altgr()); the unbind is guarded by that check.
        lines = code(control.render_module("Alt_R", "softly"))
        guard = next(i for i, l in enumerate(lines) if l.startswith("if ok and"))
        self.assertIn('pcall(require, "default.hypr.keyboard")', lines[guard - 1])
        self.assertIn("keyboard.altgr()", lines[guard + 1])
        self.assertEqual(lines[guard + 2:guard + 5], ['hl.unbind("ISO_Level3_Shift")', "end", "end"])

    def test_header_records_key_and_mode(self):
        text = control.render_module("Alt_R", "softly")
        self.assertTrue(text.startswith("-- softly-hotkey: Alt_R\n-- softly-mode: softly\n"))
        self.assertNotIn("@", text.split("local softly_esc")[0])

    def test_omarchy_dictation_keys_on_softlys_key_are_unbound(self):
        self.assertIn('hl.unbind("F9")', code(control.render_module("F9", "softly")))
        self.assertIn('hl.unbind("SUPER + CTRL + X")', code(control.render_module("CTRL + SUPER + X", "softly")))
        self.assertNotIn('hl.unbind("F9")', code(control.render_module("Alt_R", "softly")))


class OmarchyModeTests(unittest.TestCase):
    def test_binds_nothing_where_omarchy_has_dictation_keys(self):
        lines = code(control.render_module("Alt_R", "omarchy"))
        self.assertEqual(lines[:4], ["if not o.dictation_installed then", PRESS, RELEASE, "end"])
        self.assertFalse(any("unbind(\"ALT" in l for l in lines))

    def test_esc_cancel_stays(self):
        self.assertIn("softly_esc", control.render_module("Alt_R", "omarchy"))


class KeyTests(unittest.TestCase):
    def test_release_keys_add_the_modifier_a_lone_modifier_key_holds(self):
        self.assertEqual(control.release_keys("Alt_R"), "ALT + Alt_R")
        self.assertEqual(control.release_keys("F9"), "F9")

    def test_key_identity_ignores_order_case_and_control_spelling(self):
        self.assertEqual(control.key_id("control + super + x"), control.key_id("SUPER + CTRL + X"))
        self.assertNotEqual(control.key_id("SUPER + X"), control.key_id("SUPER + CTRL + X"))


class SetupTests(unittest.TestCase):
    def test_overlay_drift_is_reported_separately(self):
        for overlay, expected in (("true", False), ("false", True)):
            with self.subTest(overlay=overlay), \
                    patch.object(control.shutil, "which", return_value="/usr/bin/voxtype"), \
                    patch.object(control, "voxtype_get", side_effect=lambda k: overlay if k == "osd.enabled" else control.VOXTYPE_KEYS[k]), \
                    patch.object(control, "read_text", return_value=""), \
                    patch.object(control.os.path, "exists", return_value=False):
                state = control.setup_state()
                self.assertEqual(state["overlayOff"], expected)
                self.assertEqual(state["voxtype"], expected)

    def test_failed_restart_reports_error_before_binding_key(self):
        def run(args, **kwargs):
            if args[:3] == ["systemctl", "--user", "restart"]:
                return (1, "", "service restart failed")
            return (0, "", "")

        # Voxtype records here (not Instant), whatever the live softly.json says.
        with patch.object(control, "engine", return_value="voxtype"), \
                patch.object(control.shutil, "which", return_value="/usr/bin/voxtype"), \
                patch.object(control.shutil, "copyfile"), \
                patch.object(control.os, "makedirs"), \
                patch.object(control.os, "chmod"), \
                patch.object(control, "backup"), \
                patch.object(control, "run", side_effect=run) as commands, \
                patch.object(control, "atomic_write") as write:
            errors = control.setup("F9")
        self.assertEqual(len(errors), 1)
        self.assertIn("restart failed", errors[0])
        self.assertIn("Apply setup again", errors[0])
        write.assert_not_called()
        self.assertNotIn(unittest.mock.call(["hyprctl", "reload"]), commands.call_args_list)


if __name__ == "__main__":
    unittest.main()
