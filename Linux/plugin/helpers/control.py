#!/usr/bin/env python3
"""Softly settings helper for the bar popover.

    control.py state                 -> JSON snapshot
    control.py set sounds true|false -> ~/.config/omarchy/softly.json
    control.py set pause-media true|false -> ~/.config/omarchy/softly.json
    control.py set tap true|false    -> tap to start and stop (false: hold-only), same file
    control.py set submit true|false -> a final spoken "submit" presses Enter, same file
    control.py set pill true|false   -> show the pill while dictating (false: the glow alone), same file
    control.py set theme <id>        -> pill style (see Themes.js), same file
    control.py add <word>            -> Voxtype whisper.initial_prompt, restart daemon
    control.py remove <word>         -> same
    control.py restart               -> restart the Voxtype daemon
    control.py fix-add <heard> [type] -> "heard this, type that" fix (empty type drops it), softly.json
    control.py fix-remove <heard>    -> same
    control.py model <id>            -> speech model fast|balanced|accurate|parakeet|instant; downloads it first in the background.
                                        instant runs Softly's own engine (softly-speech) instead of Voxtype
    control.py cancel-download       -> stop that download
    control.py language <code>       -> Voxtype whisper.language (en, auto, es, ...); other than English
                                        switches to the model's multilingual file, downloading it first
    control.py remember <file>       -> keep this transcript in the recent list
    control.py clear-recent          -> forget the recent list
    control.py check-update          -> compare the manifest version with the latest GitHub release
    control.py update                -> run `omarchy plugin update` when a newer release exists
    control.py setup <key>           -> with the user's consent: paste helper, Voxtype output, Hyprland module
    control.py hotkey <key>          -> save the dictation key and rewrite the Hyprland module for it
    control.py mode softly|omarchy [key] -> who owns the dictation keys (Omarchy 4.5+ only; softly.json)
    control.py teardown              -> undo setup (settings and vocabulary stay)
    control.py glow on|off           -> recording glow over the focused window (softly.json "glow")
    control.py glow shuffle on|off   -> a different look at random every dictation
    control.py glow look <id>        -> pick a look from glow/Looks.js; drops custom tweaks
    control.py glow import           -> a look copied from the Glow Lab, as JSON on stdin
    control.py glow set <key> <value> -> tune the current look (strength 0.9, colA #aabbcc, edges all, ...)
    control.py set wide true|false   -> open the settings as the wide window (the panel remembers)

Sounds are read live by Service.qml from softly.json, and so are the fixes,
by ~/.local/bin/softly-fix, Voxtype's post-process command. The vocabulary is
Voxtype's own initial prompt ("A, B, C."), the same format the Mac app uses,
so the two lists can be copied across by hand.
"""
import hashlib
import json
import os
import tempfile
import stat
import signal
import re
import shutil
import subprocess
import sys
import time
import urllib.request


def config_home():
    x = os.environ.get("XDG_CONFIG_HOME", "")
    return x if x.startswith("/") else os.path.expanduser("~/.config")


SETTINGS = os.path.join(config_home(), "omarchy", "softly.json")
# Last few dictations live in the runtime dir (tmpfs): copyable until logout, never on disk.
RECENT = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "softly", "recent.json")
RECENT_MAX = 5


def read_recent():
    try:
        with open(RECENT) as f:
            data = json.load(f)
        return data if isinstance(data, list) else []
    except (OSError, ValueError):
        return []


def write_recent(items):
    os.makedirs(os.path.dirname(RECENT), mode=0o700, exist_ok=True)
    tmp = RECENT + ".tmp"
    with open(tmp, "w") as f:
        json.dump(items[:RECENT_MAX], f)
    os.replace(tmp, RECENT)


def remember(path):
    try:
        with open(path) as f:
            text = f.read().strip()
    except OSError:
        return
    if not text:
        return
    items = [i for i in read_recent() if i.get("text") != text]
    write_recent([{"text": text, "at": int(time.time())}] + items)


PLUGIN_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = "denonmaryland/omarchy-softly"
ID = "io.github.denonmaryland.softly"


def plugin_version():
    try:
        with open(os.path.join(PLUGIN_DIR, "manifest.json")) as f:
            return str(json.load(f).get("version", "0"))
    except (OSError, ValueError):
        return "0"


def version_parts(v):
    out = []
    for p in v.split("."):
        digits = "".join(ch for ch in p if ch.isdigit())
        out.append(int(digits) if digits else 0)
    return out


def is_newer(a, b):
    pa, pb = version_parts(a), version_parts(b)
    for i in range(max(len(pa), len(pb))):
        x = pa[i] if i < len(pa) else 0
        y = pb[i] if i < len(pb) else 0
        if x != y:
            return x > y
    return False


def fetch(url, binary=False):
    req = urllib.request.Request(url, headers={
        "User-Agent": "Softly/" + plugin_version() + " (Omarchy)",
        "Accept": "application/octet-stream" if binary else "application/vnd.github+json",
    })
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.read()


def latest_release():
    data = json.loads(fetch("https://api.github.com/repos/%s/releases/latest" % REPO))
    tag = str(data.get("tag_name", ""))
    version = tag[1:] if tag.startswith("v") else tag
    if not version:
        raise RuntimeError("No release found")
    return version, str(data.get("html_url", ""))


def check_update():
    try:
        latest, url = latest_release()
        return {"current": plugin_version(), "latest": latest, "available": is_newer(latest, plugin_version()), "url": url}
    except Exception as e:  # network, JSON, missing asset
        return {"current": plugin_version(), "error": str(e)}


def git_managed():
    """True when `omarchy plugin add` installed this folder (it keeps the clone's .git)."""
    return os.path.isdir(os.path.join(PLUGIN_DIR, ".git"))


def update():
    """Pulls the newer release with Omarchy's own plugin updater. Nothing is
    downloaded by this helper; a folder install (deploy.sh) is left alone."""
    info = check_update()
    if "error" in info:
        return [info["error"]]
    if not info["available"]:
        return []
    if not git_managed():
        return ["This copy was installed from a folder; update it from the Softly repo (Linux/deploy.sh)"]
    code, out, err = run(["omarchy", "plugin", "update", ID, "--yes"], timeout=120)
    if code != 0:
        return ["omarchy plugin update failed: " + (err or out or str(code))]
    if os.path.exists(PASTE_DEST):
        shutil.copyfile(PASTE_SRC, PASTE_DEST)
        os.chmod(PASTE_DEST, 0o755)
    return []


# ---------------------------------------------------------------- set up
# Softly needs three things on a machine; each is written only when the user
# presses Set up, and every file is backed up first (name.bak.<time>-softly).
HYPR_DIR = os.path.join(config_home(), "hypr")
HYPRLAND = os.path.join(HYPR_DIR, "hyprland.lua")
MODULE = os.path.join(HYPR_DIR, "softly.lua")
MARK = "-- Softly (remove via its panel)"
LOADER = ('do local d = debug.getinfo(1, "S").source:match("^@(.*/)") or os.getenv("HOME") .. "/.config/hypr/"; '
          'local p = d .. "softly.lua"; local f = io.open(p); if f then f:close(); dofile(p) end end ' + MARK)
PASTE_SRC = os.path.join(PLUGIN_DIR, "bin", "softly-paste")
PASTE_DEST = os.path.expanduser("~/.local/bin/softly-paste")
FIX_SRC = os.path.join(PLUGIN_DIR, "bin", "softly-fix")
FIX_DEST = os.path.expanduser("~/.local/bin/softly-fix")
VOXTYPE_CONFIG = os.path.join(config_home(), "voxtype", "config.toml")
VOXTYPE_KEYS = {
    "output.mode": "clipboard",
    "output.pre_output_command": PASTE_DEST + " save",
    "output.post_output_command": PASTE_DEST + " paste",
    "output.post_process.command": FIX_DEST,
    "output.post_process.fallback_on_empty": "false",  # all filler, or just "submit": type nothing
    # One pass over the whole recording. Voxtype's transcribe-while-you-talk decodes each
    # ~15 s piece alone, and a piece that is mostly a pause comes back as video-outro text
    # ("Thanks for watching!") in the middle of the dictation.
    "whisper.eager_processing": "false",
    "osd.enabled": "false",      # the pill replaces Voxtype's overlay
    "hotkey.enabled": "false",   # Hyprland drives it
}
VOXTYPE_MISSING = ("Voxtype is not installed. Install it first: Install > AI > Dictation on Omarchy 4.0, "
                   "Setup > Defaults > Dictation > Voxtype on Omarchy 4.5.")
HOTKEY_RE = re.compile(r"^[A-Za-z0-9_]+( *\+ *[A-Za-z0-9_]+)*$")


def backup(path):
    """Copy path to path.bak.<time>-softly. The copy is created private (0600,
    O_EXCL) and filled before it gets the original's permissions and times,
    so a private config is never readable by others, even for a moment."""
    if not os.path.exists(path):
        return
    stamp = "%s.bak.%s" % (path, time.strftime("%Y%m%d-%H%M%S"))
    for n in range(100):
        dest = stamp + ("-%d" % n if n else "") + "-softly"
        try:
            fd = os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
            break
        except FileExistsError:
            continue
    else:
        raise FileExistsError(stamp + "-softly")
    try:
        with os.fdopen(fd, "wb") as out, open(path, "rb") as src:
            shutil.copyfileobj(src, out)
        shutil.copystat(path, dest)
    except BaseException:
        try:
            os.unlink(dest)
        except OSError:
            pass
        raise


def atomic_write(path, text, mode=0o644):
    """Replace path atomically. An existing file keeps its own permissions, so
    a private (0600) hyprland.lua stays private; `mode` only applies to new
    files. The temporary file is created private (mkstemp, 0600)."""
    try:
        mode = stat.S_IMODE(os.stat(path).st_mode)
    except FileNotFoundError:
        pass
    fd, tmp = tempfile.mkstemp(prefix="." + os.path.basename(path) + ".", suffix=".tmp",
                               dir=os.path.dirname(path) or ".")
    try:
        with os.fdopen(fd, "w") as f:
            f.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def read_text(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return ""


def module_hotkey():
    m = re.match(r"-- softly-hotkey: (.+)", read_text(MODULE))
    return m.group(1).strip() if m else ""


def module_mode():
    m = re.search(r"^-- softly-mode: (\w+)", read_text(MODULE), re.M)
    return m.group(1) if m else "softly"


# ---------- Omarchy's own dictation (4.5 and newer) ----------
# Omarchy 4.5 runs dictation itself: `omarchy-dictation start|stop|toggle`
# drives the app picked in Setup > Defaults > Dictation (Voxtype or
# Superwhisper), bound to Alt + Space (toggle) and Right Alt (hold), and its
# update keeps F9 / Super + Ctrl + X in bindings.lua for people who dictated
# before. Omarchy 4.0 has none of that and binds F9 / Super + Ctrl + X to
# Voxtype directly. Omarchy 4.6 binds Super + Ctrl + X to its Agents panel, so
# a Softly key set to it by hand takes that shortcut over; the panel never
# offers it. hl.unbind drops every bind made with the same key string
# (spaces and case aside), press and release halves alike, so these are the
# exact strings Omarchy binds them with.
OMARCHY_DICTATION_KEYS = ("ALT + SPACE", "ALT + Alt_R")
OMARCHY_LEGACY_KEYS = ("F9", "SUPER + CTRL + X")
MODES = ("softly", "omarchy")


def omarchy_dictation():
    """True on Omarchy 4.5 and newer, which bind dictation keys of their own."""
    return shutil.which("omarchy-dictation") is not None


def omarchy_dictation_info():
    """None before Omarchy 4.5; else the dictation app Omarchy's keys run."""
    if not omarchy_dictation():
        return None
    code, out, _ = run(["omarchy-default-dictation"])
    backend = out if code == 0 and re.fullmatch(r"[a-z0-9][a-z0-9-]*", out) else ""
    return {"backend": backend, "installed": bool(backend) and shutil.which(backend) is not None}


def dictation_mode():
    """softly (the default): Softly's key drives Voxtype. omarchy: Omarchy's
    own dictation keys do, and Softly binds none; only where Omarchy has them."""
    return "omarchy" if read_settings().get("dictationMode") == "omarchy" and omarchy_dictation() else "softly"


# A modifier pressed on its own (Right Alt, say) is still held when Hyprland
# matches its release, so the release bind needs the modifier in front.
MODIFIER_KEYS = {"alt": "ALT", "super": "SUPER", "control": "CTRL", "shift": "SHIFT", "meta": "ALT"}


def release_keys(hotkey):
    parts = [p.strip() for p in hotkey.split("+")]
    key = parts[-1]
    m = re.fullmatch(r"(alt|super|control|shift|meta)_[lr]", key.lower())
    if m and MODIFIER_KEYS[m.group(1)] not in [p.upper() for p in parts[:-1]]:
        parts.insert(len(parts) - 1, MODIFIER_KEYS[m.group(1)])
    return " + ".join(parts)


def key_id(keys):
    parts = [p.strip().upper() for p in keys.split("+") if p.strip()]
    mods = frozenset("CTRL" if p == "CONTROL" else p for p in parts[:-1])
    return mods, parts[-1] if parts else ""


def softly_keys(hotkey):
    """Softly's own binds, after taking the key from an Omarchy dictation bind."""
    same = [k for k in OMARCHY_LEGACY_KEYS if key_id(k) == key_id(hotkey)]
    lines = ['hl.unbind("%s")  -- Omarchy binds %s to its own dictation (4.6: the Agents panel)' % (same[0], same[0]) if same
             else "-- (Omarchy's F9 and Super + Ctrl + X dictation keys are left alone)"]
    # Hyprland hands the key straight to the shell (a global shortcut Softly
    # registers in Service.qml), so a press spawns no process: ~30-70 ms faster
    # than running omarchy-shell, which matters most for how dictation starts.
    lines.append('o.bind("%s", "Softly: tap or hold to dictate", hl.dsp.global("softly:press"))' % hotkey)
    lines.append('o.bind("%s", "Softly: release", hl.dsp.global("softly:release"), { release = true })' % release_keys(hotkey))
    return lines


def render_module(hotkey, mode="softly"):
    with open(os.path.join(PLUGIN_DIR, "hypr", "module.lua")) as f:
        text = f.read()
    if mode == "omarchy":
        summary = "Softly: Omarchy's own dictation keys are in charge; Softly binds none."
        keys = ["-- Omarchy 4.5 binds Alt + Space and Right Alt to the dictation app picked in",
                "-- Setup > Defaults > Dictation; Softly leaves those keys alone. Omarchy 4.0",
                "-- has no o.dictation_installed and no such keys, so Softly keeps %s there." % hotkey,
                "if not o.dictation_installed then"] + ["  " + l for l in softly_keys(hotkey)] + ["end"]
    else:
        summary = "Softly: tap %s to start and again to finish, or hold it to talk." % hotkey
        keys = ["-- Omarchy 4.5 binds Alt + Space and Right Alt to its own dictation, which would",
                "-- start Voxtype a second time; Softly drives Voxtype itself, so it takes them",
                "-- back. Omarchy 4.0 has no o.dictation_installed and skips this.",
                "if o.dictation_installed then"] + ['  hl.unbind("%s")' % k for k in OMARCHY_DICTATION_KEYS] + [
                "  -- Omarchy 4.6 also holds Right Alt as ISO_Level3_Shift where an AltGr layout",
                "  -- leads (default.hypr.keyboard, absent before 4.6); only then is it Omarchy's.",
                '  local ok, keyboard = pcall(require, "default.hypr.keyboard")',
                "  if ok and type(keyboard) == \"table\" and type(keyboard.altgr) == \"function\"",
                "      and o.dictation_installed() and keyboard.altgr() then",
                '    hl.unbind("ISO_Level3_Shift")',
                "  end",
                "end"] + softly_keys(hotkey)
    return (text.replace("@HOTKEY@", hotkey).replace("@MODE@", mode)
            .replace("@SUMMARY@", summary).replace("@KEYS@", "\n".join(keys)))


def voxtype_get(key):
    code, out, _ = run(["voxtype", "config", "get", key])
    return out.strip() if code == 0 else None


def setup_state():
    paste_ok = all(os.path.exists(d) and read_text(d) == read_text(s) for s, d in ((PASTE_SRC, PASTE_DEST), (FIX_SRC, FIX_DEST)))
    vox_installed = shutil.which("voxtype") is not None
    vox_settings = {k: voxtype_get(k) for k in VOXTYPE_KEYS} if vox_installed else {}
    vox_ok = vox_installed and all(vox_settings.get(k) == v for k, v in VOXTYPE_KEYS.items())
    hypr_ok = MARK in read_text(HYPRLAND) and os.path.exists(MODULE)
    return {
        "paste": paste_ok, "voxtype": vox_ok, "hypr": hypr_ok,
        "complete": paste_ok and vox_ok and hypr_ok,
        "stale": hypr_ok and module_stale(),
        "hotkey": module_hotkey(),
        "mode": module_mode(),
        "voxtypeInstalled": vox_installed,
        "overlayOff": vox_installed and vox_settings.get("osd.enabled") == "false",
    }


def module_stale():
    """True when softly.lua differs from what this version writes for its key
    and mode, as after an update (Omarchy 4.5 rules) or a mode switch made
    before Set up. Apply in the panel rewrites it."""
    hotkey = module_hotkey()
    if not HOTKEY_RE.match(hotkey):
        return False
    try:
        return read_text(MODULE) != render_module(hotkey, dictation_mode())
    except OSError:
        return False


def hypr_errors():
    code, out, err = run(["hyprctl", "configerrors"])
    text = (out + "\n" + err).strip()
    return [l for l in text.splitlines() if l.strip() and "no errors" not in l.lower()]


def setup(hotkey):
    hotkey = hotkey.strip()
    if not HOTKEY_RE.match(hotkey):
        return ["Not a usable key name: " + hotkey]
    if shutil.which("voxtype") is None:
        return [VOXTYPE_MISSING]
    if run(["hyprctl", "version"])[0] != 0:
        return ["Hyprland is not running"]
    errors = []
    # 1. The paste and fix helpers.
    try:
        os.makedirs(os.path.dirname(PASTE_DEST), exist_ok=True)
        for src, dest in ((PASTE_SRC, PASTE_DEST), (FIX_SRC, FIX_DEST)):
            shutil.copyfile(src, dest)
            os.chmod(dest, 0o755)
    except OSError as e:
        return ["Could not install the paste helper: " + str(e)]
    # 2. Voxtype: clipboard output through the helper, its own overlay and hotkey off.
    backup(VOXTYPE_CONFIG)
    for key, value in VOXTYPE_KEYS.items():
        code, out, err = run(["voxtype", "config", "set", key, value])
        if code != 0:
            errors.append("Voxtype %s: %s" % (key, err or out))
    if errors:
        return errors
    # While Instant records, Voxtype stays off; its settings apply when it is back.
    code, out, err = (0, "", "") if engine() == "softly" else run(["systemctl", "--user", "restart", "voxtype"], timeout=30)
    if code != 0:
        return ["Voxtype settings were saved, but its restart failed. Apply setup again to activate them: "
                + (err or out or "Could not restart Voxtype.")]
    # 3. Hyprland: the module, loaded by one marked line.
    backup(HYPRLAND)
    try:
        atomic_write(MODULE, render_module(hotkey, dictation_mode()))
        text = read_text(HYPRLAND)
        if MARK not in text:
            if text and not text.endswith("\n"):
                text += "\n"
            atomic_write(HYPRLAND, text + LOADER + "\n")
    except OSError as e:
        return ["Could not write the Hyprland module: " + str(e)]
    run(["hyprctl", "reload"])
    problems = [l for l in hypr_errors() if "softly" in l.lower()]
    if problems:
        return ["Hyprland rejected the module: " + problems[0]]
    return []


def set_hotkey(hotkey):
    """Saves the key in the widget's settings and, once Softly is set up,
    rewrites its Hyprland module for it. Voxtype is left alone."""
    hotkey = hotkey.strip()
    if not HOTKEY_RE.match(hotkey):
        return ["Not a usable key name: " + hotkey]
    code, out, err = run(["omarchy", "bar", "set", ID, "hotkey", hotkey], timeout=15)
    if code != 0:
        return ["Could not save the key: " + (err or out).strip()]
    if not (MARK in read_text(HYPRLAND) and os.path.exists(MODULE)):
        return []  # applied by Set up later
    return apply_module(render_module(hotkey, dictation_mode()), "that key")


def apply_module(text, what):
    """Rewrites the Hyprland module and reloads; puts the old one back if Hyprland objects."""
    old = read_text(MODULE)
    try:
        atomic_write(MODULE, text)
    except OSError as e:
        return ["Could not write the Hyprland module: " + str(e)]
    run(["hyprctl", "reload"])
    problems = [l for l in hypr_errors() if "softly" in l.lower()]
    if problems:
        atomic_write(MODULE, old)
        run(["hyprctl", "reload"])
        return ["Hyprland rejected %s: %s" % (what, problems[0])]
    return []


def set_mode(mode, hotkey=""):
    """Softly's key drives Voxtype (softly), or Omarchy 4.5's own dictation
    keys run the app picked in Omarchy (omarchy) and Softly binds none.
    Nothing is registered with Omarchy and Voxtype's settings stay as they are."""
    if mode not in MODES:
        return ["Unknown dictation mode: " + mode]
    if mode == "omarchy" and not omarchy_dictation():
        return ["Omarchy's own dictation keys need Omarchy 4.5 or newer."]
    settings = read_settings()
    previous = settings.get("dictationMode")
    settings["dictationMode"] = mode
    write_settings(settings)
    if not (MARK in read_text(HYPRLAND) and os.path.exists(MODULE)):
        return []  # applied by Set up later
    key = module_hotkey() or hotkey.strip() or "F9"
    if not HOTKEY_RE.match(key):
        return ["Not a usable key name: " + key]
    errors = apply_module(render_module(key, mode), "the change")
    if errors:
        settings = read_settings()
        if previous is None:
            settings.pop("dictationMode", None)
        else:
            settings["dictationMode"] = previous
        write_settings(settings)
    return errors


def without_loader(text):
    return "".join(l for l in text.splitlines(True) if MARK not in l)


def teardown():
    errors = []
    text = read_text(HYPRLAND)
    if MARK in text:
        backup(HYPRLAND)
        try:
            atomic_write(HYPRLAND, without_loader(text))
        except OSError as e:
            errors.append("Could not edit hyprland.lua: " + str(e))
    try:
        if os.path.exists(MODULE):
            os.remove(MODULE)
    except OSError as e:
        errors.append(str(e))
    run(["hyprctl", "reload"])
    # Instant's service goes; its engine and models stay, like the Whisper files.
    errors += use_voxtype_engine()
    try:
        if os.path.exists(SPEECH_UNIT):
            os.remove(SPEECH_UNIT)
            run(["systemctl", "--user", "daemon-reload"])
    except OSError as e:
        errors.append(str(e))
    if shutil.which("voxtype"):
        backup(VOXTYPE_CONFIG)
        errors += use_whisper_engine()
        for key in VOXTYPE_KEYS:
            run(["voxtype", "config", "unset", key])
        run(["systemctl", "--user", "restart", "voxtype"], timeout=30)
    for dest in (PASTE_DEST, FIX_DEST):
        try:
            if os.path.exists(dest):
                os.remove(dest)
        except OSError as e:
            errors.append(str(e))
    return errors


def read_settings():
    try:
        with open(SETTINGS) as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def write_settings(data):
    os.makedirs(os.path.dirname(SETTINGS), exist_ok=True)
    tmp = SETTINGS + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.replace(tmp, SETTINGS)


# Recording glow. Looks live in glow/Looks.js; these lists mirror its BASE keys
# and enum values so a look pasted from the Glow Lab is checked before saving
# (tests/test_glow.py keeps the two in step).
GLOW_NUMBERS = ("strength", "reach", "turb", "scale", "drift", "milk", "texSize", "texAmt", "motion", "pAmount", "pSpeed")
GLOW_COLORS = ("colA", "colB", "pColor")
GLOW_CHOICES = {
    "edges": ("bottom", "sides", "all"),
    "target": ("focused", "all"),
    "pal": ("two", "ramp", "rainbow", "iri"),
    "tex": ("smooth", "grain", "dither", "halftone", "ascii", "symbols", "rain", "hex", "tri", "crystal", "crt",
            "contour", "hatch", "mosaic", "truchet", "led", "stripes", "eq", "sonar", "shapes", "electric",
            "caustics", "silk", "glitch", "grid", "edge", "ramp70", "relief", "meadow", "tide", "bloom", "typing",
            "ansi", "term", "iso"),
    "glyphs": ("ramp", "blocks", "braille", "binary", "kana", "hexd", "box", "music", "stars", "hearts", "arrows", "math",
               "fx", "r70", "typing"),
    "shape": ("circle", "diamond", "star", "heart", "plus", "triangle", "ring"),
    "particles": ("off", "spark", "dust", "embers", "bubbles", "snow", "fireflies", "confetti", "bokeh", "symbols"),
}
GLOW_LOOK_RE = re.compile(r"^[a-z0-9-]{1,32}$")
COLOR_RE = re.compile(r"^#[0-9a-fA-F]{6}$")


def glow_settings():
    g = read_settings().get("glow")
    return dict(g) if isinstance(g, dict) else {}


def save_glow(g):
    settings = read_settings()
    settings["glow"] = g
    write_settings(settings)


def clean_glow_look(raw):
    """The known, well-typed keys of a Glow Lab look; everything else dropped."""
    out = {}
    if not isinstance(raw, dict):
        return out
    for k in GLOW_NUMBERS:
        v = raw.get(k)
        if isinstance(v, (int, float)) and not isinstance(v, bool) and v == v:
            out[k] = round(max(0.0, min(2.0, float(v))), 4)
    for k in GLOW_COLORS:
        v = raw.get(k)
        if isinstance(v, str) and COLOR_RE.match(v):
            out[k] = v.lower()
    for k, allowed in GLOW_CHOICES.items():
        if raw.get(k) in allowed:
            out[k] = raw[k]
    return out


def glow_import(text):
    try:
        data = json.loads(text)
    except ValueError:
        return ["That isn't a Glow Lab look. Use Copy settings in the Glow Lab first."]
    look = data.get("softlyGlow") if isinstance(data, dict) else None
    if not isinstance(look, dict):
        return ["That isn't a Glow Lab look. Use Copy settings in the Glow Lab first."]
    overrides = clean_glow_look(look)
    if not overrides:
        return ["That Glow Lab look had no settings Softly can use."]
    g = glow_settings()
    name = look.get("look")
    g["look"] = name if isinstance(name, str) and GLOW_LOOK_RE.match(name) and name != "custom" else g.get("look", "milk")
    g["overrides"] = overrides
    save_glow(g)
    return []


def glow_tune(key, value):
    """One tweak on top of the current look, checked like a Glow Lab import."""
    raw = value
    if key in GLOW_NUMBERS:
        try:
            raw = float(value)
        except ValueError:
            return ["Not a number for " + key + ": " + value]
    cleaned = clean_glow_look({key: raw})
    if key not in cleaned:
        return ["Can't set glow " + key + " to " + value]
    g = glow_settings()
    overrides = g.get("overrides") if isinstance(g.get("overrides"), dict) else {}
    overrides[key] = cleaned[key]
    g["overrides"] = overrides
    save_glow(g)
    return []


# How the screen shows Softly is listening: "glow" (the look, rising inside
# the window) or "rim" (a thin ink line round the screen edge).
GLOW_STYLES = ("glow", "rim")


def glow_state():
    g = glow_settings()
    look = g.get("look")
    overrides = clean_glow_look(g.get("overrides"))
    return {"enabled": g.get("enabled", True) is not False,
            "style": g.get("style") if g.get("style") in GLOW_STYLES else "glow",
            "look": look if isinstance(look, str) and GLOW_LOOK_RE.match(look) else "milk",
            "custom": bool(overrides),
            "shuffle": g.get("shuffle") is True,
            "overrides": overrides}


def microphone():
    """The default input's name, shortened for a settings row; "" when there is
    none. Only the device name is read, never audio."""
    code, default, _ = run(["pactl", "get-default-source"], timeout=3)
    if code != 0 or not default or default.endswith(".monitor"):
        return ""
    code, out, _ = run(["pactl", "-f", "json", "list", "sources"], timeout=3)
    try:
        sources = json.loads(out) if code == 0 else []
    except ValueError:
        sources = []
    for s in sources:
        if isinstance(s, dict) and s.get("name") == default:
            desc = str(s.get("description") or "")
            if default.startswith("alsa_input.pci-"):
                return "Built-in microphone"
            return re.sub(r"\s+(Analog|Digital)\s+(Stereo|Mono)$", "", desc).strip() or "Microphone"
    return "Microphone"


def service(action):
    """Start or stop the recording daemon (Voxtype, or Softly's own engine for
    Instant) for this session, not at login."""
    unit = engine_unit()
    code, _, err = run(["systemctl", "--user", action, unit], timeout=30)
    name = "Voxtype" if unit == "voxtype" else "Softly's speech engine"
    return [] if code == 0 else [err or "Could not " + action + " " + name + "."]


def speech_daemon_state():
    path = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "softly-speech", "state")
    return read_text(path).strip() or "unknown"


def run(cmd, timeout=10, env=None):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           env=None if env is None else {**os.environ, **env})
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except (OSError, subprocess.SubprocessError) as e:
        return 1, "", str(e)


def words_from(prompt):
    return [w.strip() for w in prompt.strip().rstrip(".").split(",") if w.strip()]


def prompt_from(words):
    return ", ".join(words) + "." if words else ""


def current_words():
    code, out, _ = run(["voxtype", "config", "get", "whisper.initial_prompt"])
    return words_from(out) if code == 0 else []


def save_words(words):
    prompt = prompt_from(words)
    if prompt:
        code, out, err = run(["voxtype", "config", "set", "whisper.initial_prompt", prompt])
    else:
        code, out, err = run(["voxtype", "config", "unset", "whisper.initial_prompt"])
    return [] if code == 0 else [err or out or "Could not write the Voxtype config."]


# ---------- "Heard this, type that" fixes ----------

def current_fixes():
    rules = read_settings().get("replacements", [])
    if not isinstance(rules, list):
        return []
    return [{"from": str(r.get("from", "")), "to": str(r.get("to", ""))} for r in rules
            if isinstance(r, dict) and str(r.get("from", "")).strip()]


def save_fixes(rules):
    settings = read_settings()
    settings["replacements"] = rules
    write_settings(settings)


def add_fix(heard, typed):
    heard = " ".join(heard.split())
    if not heard:
        return ["Say what Softly hears first."]
    # A new fix for the same phrase replaces the old one.
    rules = [r for r in current_fixes() if r["from"].lower() != heard.lower()]
    save_fixes(rules + [{"from": heard, "to": typed.strip()}])
    return []


def remove_fix(heard):
    save_fixes([r for r in current_fixes() if r["from"].lower() != heard.strip().lower()])
    return []


# ---------- Speech models ----------
# Same files, ids and checksums as SpeechModel.swift and SpeechModel.cs. They
# go in Voxtype's models folder and whisper.model points at the chosen one.

# Fast and Balanced have an English-only file and a multilingual one.
TURBO = {"file": "ggml-large-v3-turbo-q5_0.bin", "sha256": "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2", "sizeMB": 574}
MODELS = [
    {"id": "fast", "name": "Fast", "detail": "Smallest and quickest",
     "en": {"file": "ggml-base.en-q5_1.bin", "sha256": "4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f", "sizeMB": 60},
     "multi": {"file": "ggml-base-q5_1.bin", "sha256": "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898", "sizeMB": 60}},
    {"id": "balanced", "name": "Balanced", "detail": "The default",
     "en": {"file": "ggml-small.en-q5_1.bin", "sha256": "bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30", "sizeMB": 190},
     "multi": {"file": "ggml-small-q5_1.bin", "sha256": "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb", "sizeMB": 190}},
    {"id": "accurate", "name": "Accurate", "detail": "Best with names and code", "en": TURBO, "multi": TURBO},
    # NVIDIA Parakeet through Voxtype's ONNX build: fast, 25 European languages
    # detected on its own, but no vocabulary hints (fixes still apply).
    {"id": "parakeet", "name": "Parakeet", "detail": "Fast on CPU · detects 25 languages · no vocabulary hints",
     "engine": "parakeet", "dir": "parakeet-tdt-0.6b-v3-int8", "sizeMB": 640},
]
# Instant: Softly's own engine (speech/softly-speech.mjs), the pipeline T3 Code
# uses: Parakeet Unified streamed through transcribe.cpp while you talk, Silero
# dropping silence, Vulkan when there is a GPU. English only; takes the
# vocabulary as Parakeet hot words. Voxtype is stopped while it is picked.
SPEECH_HF = "https://huggingface.co/handy-computer/"
INSTANT_FILES = [
    {"file": "parakeet-unified-en-0.6b-Q8_0.gguf", "sizeMB": 698,
     "url": SPEECH_HF + "parakeet-unified-en-0.6b-gguf/resolve/7e948f21b7bdbac698d3318db9d350f1096f3b6c/parakeet-unified-en-0.6b-Q8_0.gguf",
     "sha256": "4b50b6dd862bf6e346929aaf4f5eaacec003bfa3f56462d6c874b41ef2f38795"},
    {"file": "silero-vad-v6.2-F32.gguf", "sizeMB": 1,
     "url": SPEECH_HF + "silero-vad-v6.2-gguf/resolve/97bbd75179f535e4708bccdf61e9278b8b60dfc7/silero-vad-v6.2-F32.gguf",
     "sha256": "0d871a800c420fdd5d1b17a3aea4296d1c39608f0ff4a9295eb76457eb1c88e6"},
]
MODELS.append({"id": "instant", "name": "Instant", "detail": "Parakeet, streamed while you talk · English · vocabulary hints",
               "engine": "softly", "sizeMB": 770})


def data_home():
    x = os.environ.get("XDG_DATA_HOME", "")
    return x if x.startswith("/") else os.path.expanduser("~/.local/share")


SPEECH_SRC = os.path.join(PLUGIN_DIR, "speech")
SPEECH_HOME = os.path.join(data_home(), "softly", "speech")
SPEECH_MODELS = os.path.join(data_home(), "softly", "models")
SPEECH_UNIT = os.path.join(config_home(), "systemd", "user", "softly-speech.service")
SPEECH_SOURCES = ("softly-speech.mjs", "speechAudio.mjs", "package.json", "package-lock.json") + tuple(
    "cleanup/" + f + ".mjs" for f in ("atoms", "bpe", "clock", "config", "crf", "decode", "itn", "itnCode",
                                      "runtime", "safety", "text"))
# The cleanup pass T3 Code runs after transcription (Hex's cleanup tagger 3:
# MIT code, weights fine-tuned from ModernBERT-base, Apache-2.0): drops
# fillers, false starts and spoken corrections, fixes punctuation, casing and
# numbers, never rewrites a word. Optional: without it, fillers are removed
# from a word list as before.
CLEANUP = {"url": "https://github.com/anomalyco/hex/releases/download/model-cleanup-tagger-3/HexCleanupTagger-3-onnx.zip",
           "bytes": 26975342, "sha256": "e8e468e3e36b45a0c62f6aab136a49ecb0de451e43690f02bffe5303140c42ce"}
CLEANUP_DIR = "cleanup-tagger-3"
# Each file the bundle must hold, with an upper bound on its unpacked size.
CLEANUP_FILES = {"tokenizer.json": 16 << 20, "runtime.json": 1 << 20, "cleanup_tagger_v3.int8.onnx": 64 << 20}


def engine():
    """Which daemon records: "softly" (Instant) or "voxtype" (every other model)."""
    return "softly" if read_settings().get("engine") == "softly" else "voxtype"


def engine_unit():
    return "softly-speech" if engine() == "softly" else "voxtype"


def speech_installed():
    """The engine's code is current and its native package is in place."""
    for package in ("transcribe-cpp", "onnxruntime-node"):
        if not os.path.exists(os.path.join(SPEECH_HOME, "node_modules", package, "package.json")):
            return False
    return all(read_text(os.path.join(SPEECH_SRC, f)) == read_text(os.path.join(SPEECH_HOME, f)) for f in SPEECH_SOURCES)


def install_speech():
    """Copies the engine next to the models and installs its dependencies
    (transcribe-cpp and onnxruntime-node, pinned by the lockfile), then the
    cleanup model. Needs Node and npm."""
    if not shutil.which("node") or not shutil.which("npm"):
        return ["Instant needs Node.js and npm: sudo pacman -S nodejs npm"]
    try:
        os.makedirs(SPEECH_HOME, exist_ok=True)
        for f in SPEECH_SOURCES:
            os.makedirs(os.path.dirname(os.path.join(SPEECH_HOME, f)), exist_ok=True)
            shutil.copyfile(os.path.join(SPEECH_SRC, f), os.path.join(SPEECH_HOME, f))
        os.chmod(os.path.join(SPEECH_HOME, "softly-speech.mjs"), 0o755)
    except OSError as e:
        return ["Could not install Softly's speech engine: " + str(e)]
    # ONNX Runtime's install script only fetches CUDA support, which the cleanup pass does not use.
    code, out, err = run(["npm", "ci", "--omit=dev", "--no-audit", "--no-fund", "--prefix", SPEECH_HOME], timeout=600,
                         env={"ONNXRUNTIME_NODE_INSTALL_CUDA": "skip", "ONNXRUNTIME_NODE_INSTALL": "skip"})
    if code != 0 or not speech_installed():
        return ["Could not install Softly's speech engine: " + ((err or out).strip().splitlines() or ["npm failed"])[-1]]
    prune_onnxruntime()
    error = install_cleanup()
    if error:
        print("softly: cleanup model not installed, fillers come off by word list: " + error, file=sys.stderr)
    return []


def prune_onnxruntime():
    """onnxruntime-node ships every platform's library (~300 MB); keep this one's."""
    import platform
    arch = {"x86_64": "x64", "amd64": "x64", "aarch64": "arm64", "arm64": "arm64"}.get(platform.machine().lower(), "")
    root = os.path.join(SPEECH_HOME, "node_modules", "onnxruntime-node", "bin")
    for napi in (os.listdir(root) if os.path.isdir(root) else []):
        for system in os.listdir(os.path.join(root, napi)):
            path = os.path.join(root, napi, system)
            if system != "linux":
                shutil.rmtree(path, ignore_errors=True)
                continue
            for a in os.listdir(path):
                if arch and a != arch:
                    shutil.rmtree(os.path.join(path, a), ignore_errors=True)


def cleanup_installed():
    folder = os.path.join(SPEECH_MODELS, CLEANUP_DIR)
    return read_text(os.path.join(folder, ".pin")).strip() == CLEANUP["sha256"] and all(
        os.path.isfile(os.path.join(folder, f)) for f in CLEANUP_FILES)


def unpack_cleanup(archive, destination):
    """Takes only the bundle's known files, flat or under one folder, within
    their size limits (T3's rules); "" or why the archive was refused."""
    import zipfile
    try:
        with zipfile.ZipFile(archive) as z:
            entries = z.infolist()
            if len(entries) > 16:
                return "unexpected cleanup bundle"
            found = set()
            os.makedirs(destination)
            for entry in entries:
                if entry.filename.endswith("/"):
                    continue
                parts = entry.filename.split("/")
                name = parts[-1]
                limit = CLEANUP_FILES.get(name)
                if (len(parts) > 2 or limit is None or name in found or entry.file_size > limit
                        or entry.flag_bits & 1 or entry.compress_type not in (0, 8)):
                    return "unexpected cleanup bundle"
                found.add(name)
                with z.open(entry) as src, open(os.path.join(destination, name), "xb") as dst:
                    shutil.copyfileobj(src, dst)
            if found != set(CLEANUP_FILES):
                return "incomplete cleanup bundle"
            json.loads(read_text(os.path.join(destination, "runtime.json")))
    except (OSError, ValueError, zipfile.BadZipFile) as e:
        return str(e) or "bad cleanup bundle"
    return ""


def install_cleanup(progress=lambda p: None):
    """Downloads, verifies and unpacks the cleanup model; "" when it is in place."""
    if cleanup_installed():
        return ""
    os.makedirs(SPEECH_MODELS, exist_ok=True)
    staging = tempfile.mkdtemp(prefix=".cleanup-", dir=SPEECH_MODELS)
    try:
        archive = os.path.join(staging, "bundle.zip")
        error = fetch_verified(CLEANUP["url"], CLEANUP["sha256"], archive, progress)
        if error:
            return error
        if os.path.getsize(archive) != CLEANUP["bytes"]:
            return "The cleanup download did not verify."
        unpacked = os.path.join(staging, "bundle")
        error = unpack_cleanup(archive, unpacked)
        if error:
            return error
        with open(os.path.join(unpacked, ".pin"), "w") as f:
            f.write(CLEANUP["sha256"])
        folder = os.path.join(SPEECH_MODELS, CLEANUP_DIR)
        shutil.rmtree(folder, ignore_errors=True)
        os.replace(unpacked, folder)
        return ""
    finally:
        shutil.rmtree(staging, ignore_errors=True)


# Omarchy 4.5+'s own dictation keys (Alt + Space, Right Alt, F9, Super + Ctrl +
# X) run `omarchy dictation`, which calls omarchy-dictation-<backend> for the
# backend in ~/.config/omarchy/defaults/dictation, and binds them only while a
# program named <backend> is installed. While Instant is picked Voxtype is off,
# so Softly takes Voxtype's place there: an adapter and a `softly` command (the
# engine's own CLI), both in ~/.local/bin. Another backend picked in Omarchy
# (Superwhisper, say) is left alone.
OMARCHY_BACKEND = os.path.join(config_home(), "omarchy", "defaults", "dictation")
OMARCHY_ADAPTER = os.path.expanduser("~/.local/bin/omarchy-dictation-softly")
SOFTLY_CMD = os.path.expanduser("~/.local/bin/softly")
ADAPTER_TEXT = """#!/bin/bash
# Written by Softly while its Instant model is picked: Omarchy's dictation keys
# (omarchy dictation start|stop|toggle) drive Softly's speech engine. Softly
# puts Voxtype back as Omarchy's dictation backend, and removes this, when
# another model is picked.
engine="%s"
case "${1:-}" in
  start|toggle) exec "$engine" record "$1" ;;
  stop) "$engine" record stop >/dev/null 2>&1; exit 0 ;;
  *) echo "Usage: omarchy-dictation-softly <start|stop|toggle>" >&2; exit 1 ;;
esac
"""


def omarchy_backend():
    return read_text(OMARCHY_BACKEND).strip().split("\n")[0].strip()


def set_omarchy_backend(name):
    os.makedirs(os.path.dirname(OMARCHY_BACKEND), exist_ok=True)
    atomic_write(OMARCHY_BACKEND, name + "\n")


def link_omarchy_backend():
    """Instant on: Omarchy's dictation keys record with Softly instead of a stopped Voxtype."""
    if not omarchy_dictation():
        return []
    try:
        os.makedirs(os.path.dirname(OMARCHY_ADAPTER), exist_ok=True)
        engine_cli = os.path.join(SPEECH_HOME, "softly-speech.mjs")
        if read_text(OMARCHY_ADAPTER) != ADAPTER_TEXT % engine_cli:
            atomic_write(OMARCHY_ADAPTER, ADAPTER_TEXT % engine_cli)
        os.chmod(OMARCHY_ADAPTER, 0o755)
        if os.path.islink(SOFTLY_CMD) and os.readlink(SOFTLY_CMD) != engine_cli:
            os.remove(SOFTLY_CMD)
        if not os.path.lexists(SOFTLY_CMD):
            os.symlink(engine_cli, SOFTLY_CMD)
        current = omarchy_backend()
        if current in ("", "voxtype"):
            settings = read_settings()
            settings["omarchyBackendBefore"] = current or "voxtype"
            write_settings(settings)
            set_omarchy_backend("softly")
    except OSError as e:
        return ["Could not hand Omarchy's dictation keys to Softly: " + str(e)]
    return []


def unlink_omarchy_backend():
    """Instant off: Omarchy's keys go back to the backend they had (Voxtype)."""
    errors = []
    settings = read_settings()
    before = settings.pop("omarchyBackendBefore", None)
    if before is not None:
        write_settings(settings)
    try:
        if omarchy_backend() == "softly":
            set_omarchy_backend(before or "voxtype")
        if os.path.exists(OMARCHY_ADAPTER) and "Written by Softly" in read_text(OMARCHY_ADAPTER):
            os.remove(OMARCHY_ADAPTER)
        if os.path.islink(SOFTLY_CMD) and os.readlink(SOFTLY_CMD).endswith("softly-speech.mjs"):
            os.remove(SOFTLY_CMD)
    except OSError as e:
        errors.append("Could not give Omarchy's dictation keys back to Voxtype: " + str(e))
    return errors


def refresh_engine():
    """After a plugin update: an Instant engine whose code changed is
    reinstalled and restarted, and a missing cleanup model fetched. A no-op
    when everything is current, so the shell runs it on every load."""
    if engine() != "softly":
        return []
    errors = link_omarchy_backend()
    if errors:
        return errors
    restart_needed = False
    if not speech_installed():
        errors = install_speech()
        if errors:
            return errors
        restart_needed = True
    elif not cleanup_installed():
        restart_needed = install_cleanup() == ""
    if restart_needed:
        code, _, err = run(["systemctl", "--user", "restart", "softly-speech"], timeout=30)
        if code != 0:
            return [err or "Could not restart Softly's speech engine."]
    return []


SPEECH_UNIT_TEXT = """# Written by Softly when the Instant model is picked; disabled when another model is.
[Unit]
Description=Softly speech engine (Parakeet, streaming)
PartOf=graphical-session.target
After=graphical-session.target

[Service]
Type=simple
ExecStart=/usr/bin/env node %h/.local/share/softly/speech/softly-speech.mjs serve
Restart=on-failure
RestartSec=5
Environment=XDG_RUNTIME_DIR=%t

[Install]
WantedBy=graphical-session.target
"""


def use_softly_engine():
    """Instant on: softly-speech records from login on; Voxtype stops and stays off."""
    if not speech_installed():
        errors = install_speech()
        if errors:
            return errors
    try:
        os.makedirs(os.path.dirname(SPEECH_UNIT), exist_ok=True)
        atomic_write(SPEECH_UNIT, SPEECH_UNIT_TEXT)
    except OSError as e:
        return ["Could not install the speech service: " + str(e)]
    run(["systemctl", "--user", "daemon-reload"])
    settings = read_settings()
    settings["engine"] = "softly"
    write_settings(settings)
    run(["systemctl", "--user", "disable", "--now", "voxtype"], timeout=30)
    errors = link_omarchy_backend()
    if errors:
        return errors
    code, _, err = run(["systemctl", "--user", "enable", "softly-speech"], timeout=30)
    if code != 0:
        return [err or "Could not enable Softly's speech engine."]
    code, _, err = run(["systemctl", "--user", "restart", "softly-speech"], timeout=30)
    return [] if code == 0 else [err or "Could not start Softly's speech engine."]


def use_voxtype_engine():
    """Instant off: Voxtype records again, as before. The caller restarts it."""
    errors = unlink_omarchy_backend()
    if read_settings().get("engine") != "softly" and not os.path.exists(SPEECH_UNIT):
        return errors
    settings = read_settings()
    settings.pop("engine", None)
    write_settings(settings)
    if os.path.exists(SPEECH_UNIT):
        run(["systemctl", "--user", "disable", "--now", "softly-speech"], timeout=30)
    if shutil.which("voxtype"):
        run(["systemctl", "--user", "enable", "voxtype"], timeout=30)
    return errors


# Parakeet needs Voxtype's ONNX binary; this drop-in runs the daemon with it.
ENGINE_DROPIN = os.path.join(config_home(), "systemd", "user", "voxtype.service.d", "30-softly-engine.conf")


def onnx_binary():
    flags = read_text("/proc/cpuinfo")
    name = "voxtype-onnx-avx512" if " avx512f" in flags else "voxtype-onnx-avx2"
    path = os.path.join("/usr/lib/voxtype", name)
    return path if os.path.exists(path) else None
# Same list as Languages.swift and Languages.cs.
LANGUAGES = [
    ("en", "English"), ("auto", "Detect automatically"),
    ("es", "Spanish"), ("fr", "French"), ("de", "German"), ("it", "Italian"),
    ("pt", "Portuguese"), ("nl", "Dutch"), ("pl", "Polish"), ("ru", "Russian"),
    ("uk", "Ukrainian"), ("tr", "Turkish"), ("ar", "Arabic"), ("hi", "Hindi"),
    ("ja", "Japanese"), ("ko", "Korean"), ("zh", "Chinese"),
]


def current_language():
    return voxtype_get("whisper.language") or "en"


def model_file(model, language=None):
    """The file a model needs for the language: English-only, or multilingual."""
    if model.get("engine") == "softly":
        return {"file": INSTANT_FILES[0]["file"], "sizeMB": model["sizeMB"]}
    if model.get("engine") == "parakeet":
        return {"file": model["dir"], "sizeMB": model["sizeMB"]}
    language = current_language() if language is None else language
    return model["en"] if language == "en" else model["multi"]


def model_downloaded(model, language=None):
    if model.get("engine") == "softly":
        return all(os.path.exists(os.path.join(SPEECH_MODELS, f["file"])) for f in INSTANT_FILES) and speech_installed()
    path = os.path.join(models_dir(), model_file(model, language)["file"])
    if model.get("engine") == "parakeet":
        return os.path.exists(os.path.join(path, "encoder-model.int8.onnx"))
    return os.path.exists(path)
MODEL_URL = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/"
DOWNLOAD = os.path.join(os.path.dirname(RECENT), "download.json")


def models_dir():
    x = os.environ.get("XDG_DATA_HOME", "")
    base = x if x.startswith("/") else os.path.expanduser("~/.local/share")
    return os.path.join(base, "voxtype", "models")


def model_by_id(model_id):
    return next((m for m in MODELS if m["id"] == model_id), None)


def current_model_id(model_setting):
    if engine() == "softly":
        return "instant"
    if os.path.exists(ENGINE_DROPIN) and voxtype_get("engine") == "parakeet":
        return "parakeet"
    name = os.path.basename(model_setting or "")
    return next((m["id"] for m in MODELS if "en" in m and name in (m["en"]["file"], m["multi"]["file"])), "")


def read_download():
    try:
        with open(DOWNLOAD) as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    # A download whose process died (logout, crash) is not still running.
    if data.get("phase") in ("downloading", "verifying"):
        try:
            os.kill(int(data.get("pid", 0)), 0)
        except (OSError, ValueError):
            return None
    return data


def write_download(data):
    os.makedirs(os.path.dirname(DOWNLOAD), mode=0o700, exist_ok=True)
    tmp = DOWNLOAD + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f)
    os.replace(tmp, DOWNLOAD)


def use_model(model):
    if model.get("engine") == "softly":
        if current_language() != "en":
            return ["Instant understands English only. Set the language to English first."]
        return use_softly_engine()
    errors = use_voxtype_engine()
    if errors:
        return errors
    if model.get("engine") == "parakeet":
        binary = onnx_binary()
        if not binary:
            return ["Voxtype's ONNX build is not installed, so Parakeet can't run here."]
        for key, value in (("parakeet.model", model["dir"]), ("parakeet.model_type", "tdt"), ("engine", "parakeet")):
            # The Whisper build refuses Parakeet keys; the ONNX build writes them.
            code, out, err = run([binary, "config", "set", key, value])
            if code != 0:
                return [err or out or "Could not write the Voxtype config."]
        try:
            os.makedirs(os.path.dirname(ENGINE_DROPIN), exist_ok=True)
            atomic_write(ENGINE_DROPIN, "# Softly: Parakeet needs Voxtype's ONNX build. Removed when a Whisper model is picked.\n"
                                        "[Service]\nExecStart=\nExecStart=%s daemon\n" % binary)
        except OSError as e:
            return ["Could not switch Voxtype's engine: " + str(e)]
        run(["systemctl", "--user", "daemon-reload"])
        return restart()
    errors = use_whisper_engine()
    if errors:
        return errors
    path = os.path.join(models_dir(), model_file(model)["file"])
    code, out, err = run(["voxtype", "config", "set", "whisper.model", path])
    if code != 0:
        return [err or out or "Could not write the Voxtype config."]
    return restart()


def use_whisper_engine():
    """Undoes Parakeet: Whisper engine, and the daemon's own binary again."""
    if os.path.exists(ENGINE_DROPIN):
        try:
            os.remove(ENGINE_DROPIN)
        except OSError as e:
            return ["Could not switch Voxtype's engine: " + str(e)]
        run(["systemctl", "--user", "daemon-reload"])
    if voxtype_get("engine") not in (None, "whisper"):
        code, out, err = run(["voxtype", "config", "set", "engine", "whisper"])
        if code != 0:
            return [err or out or "Could not write the Voxtype config."]
    return []


def choose_model(model_id):
    model = model_by_id(model_id)
    if not model:
        return ["Unknown speech model: " + model_id]
    if model_downloaded(model):
        cancel_download()
        return use_model(model)
    current = read_download()
    if current and current.get("id") == model_id and current.get("phase") in ("downloading", "verifying"):
        return []
    cancel_download()
    # The download outlives this call (the popover waits on it), so it runs on its own.
    child = subprocess.Popen([sys.executable, os.path.abspath(__file__), "download-model", model_id],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
    write_download({"id": model_id, "phase": "downloading", "progress": 0, "pid": child.pid})
    return []


def cancel_download():
    current = read_download()
    if current and current.get("phase") in ("downloading", "verifying"):
        try:
            os.kill(int(current.get("pid", 0)), signal.SIGTERM)
        except (OSError, ValueError):
            pass
    try:
        os.remove(DOWNLOAD)
    except OSError:
        pass
    return []


def download_model(model_id):
    """Runs detached: fetch, verify, switch Voxtype over, restart it."""
    model = model_by_id(model_id)
    if not model:
        return
    pid = os.getpid()
    target = model_file(model)
    dest = os.path.join(models_dir(), target["file"])
    part = dest + ".part"

    def report(phase, progress=0.0, error=""):
        write_download({"id": model_id, "phase": phase, "progress": round(progress, 3), "error": error, "pid": pid})

    def stop(*_):
        try:
            os.remove(part)
        except OSError:
            pass
        sys.exit(0)

    signal.signal(signal.SIGTERM, stop)
    report("downloading")
    if model.get("engine") == "softly":
        errors = download_instant(report)
        if not errors:
            errors = use_model(model)
        if errors:
            report("failed", 0, errors[0])
        else:
            try:
                os.remove(DOWNLOAD)
            except OSError:
                pass
        return
    if model.get("engine") == "parakeet":
        # Voxtype's ONNX build fetches and checks its own model files.
        binary = onnx_binary()
        code, out, err = (1, "", "Voxtype's ONNX build is not installed.") if not binary else \
            run([binary, "setup", "--download", "--model", model["dir"], "--quiet", "--no-post-install"], timeout=3600)
        if code != 0 or not model_downloaded(model):
            report("failed", 0, (err or out or "Download failed").strip().splitlines()[-1])
            return
        errors = use_model(model)
        if errors:
            report("failed", 0, errors[0])
        else:
            try:
                os.remove(DOWNLOAD)
            except OSError:
                pass
        return
    try:
        os.makedirs(models_dir(), exist_ok=True)
        req = urllib.request.Request(MODEL_URL + target["file"], headers={"User-Agent": "Softly/" + plugin_version() + " (Omarchy)"})
        digest = hashlib.sha256()
        with urllib.request.urlopen(req, timeout=30) as r, open(part, "wb") as f:
            total = int(r.headers.get("Content-Length") or 0)
            done, last = 0, -1
            while True:
                chunk = r.read(1 << 16)
                if not chunk:
                    break
                f.write(chunk)
                digest.update(chunk)
                done += len(chunk)
                step = int(done * 100 / total) if total else 0
                if step != last:
                    last = step
                    report("downloading", done / total if total else 0)
        report("verifying", 1)
        if digest.hexdigest() != target["sha256"]:
            os.remove(part)
            report("failed", 0, "The download did not verify. Try again.")
            return
        os.replace(part, dest)
    except Exception as e:  # network, disk
        try:
            os.remove(part)
        except OSError:
            pass
        report("failed", 0, str(e))
        return
    errors = use_model(model)
    if errors:
        report("failed", 0, errors[0])
    else:
        try:
            os.remove(DOWNLOAD)
        except OSError:
            pass


def fetch_verified(url, sha256, dest, progress):
    """Downloads to dest.part, checks the hash, then moves it into place."""
    part = dest + ".part"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Softly/" + plugin_version() + " (Omarchy)"})
        digest = hashlib.sha256()
        with urllib.request.urlopen(req, timeout=30) as r, open(part, "wb") as f:
            total = int(r.headers.get("Content-Length") or 0)
            done, last = 0, -1
            while True:
                chunk = r.read(1 << 16)
                if not chunk:
                    break
                f.write(chunk)
                digest.update(chunk)
                done += len(chunk)
                step = int(done * 100 / total) if total else 0
                if step != last:
                    last = step
                    progress(done / total if total else 0)
        if digest.hexdigest() != sha256:
            os.remove(part)
            return "The download did not verify. Try again."
        os.replace(part, dest)
        return ""
    except Exception as e:  # network, disk
        try:
            os.remove(part)
        except OSError:
            pass
        return str(e)


def download_instant(report):
    """The engine first (small, and fails fast without npm), then the two models."""
    if not speech_installed():
        errors = install_speech()
        if errors:
            return errors
    os.makedirs(SPEECH_MODELS, exist_ok=True)
    total = sum(f["sizeMB"] for f in INSTANT_FILES)
    before = 0.0
    for f in INSTANT_FILES:
        share = f["sizeMB"] / total
        dest = os.path.join(SPEECH_MODELS, f["file"])
        if not os.path.exists(dest):
            error = fetch_verified(f["url"], f["sha256"], dest, lambda p, b=before, w=share: report("downloading", b + p * w))
            if error:
                return [error]
        before += share
    report("verifying", 1)
    return []


def set_language(code):
    if code not in [c for c, _ in LANGUAGES]:
        return ["Unknown language: " + code]
    code_, out, err = run(["voxtype", "config", "set", "whisper.language", code])
    if code_ != 0:
        return [err or out or "Could not write the Voxtype config."]
    # Re-pick the current model: English and other languages use different
    # files. One on disk is switched to (and Voxtype restarted) straight away.
    current = current_model_id(voxtype_get("whisper.model")) or "balanced"
    # Instant is English only; another language goes back to Voxtype's Balanced.
    if current == "instant" and code != "en":
        current = "balanced"
    return choose_model(current)


def restart():
    # Softly's engine reads the vocabulary at the start of every dictation:
    # nothing to restart, and Voxtype must stay off while it records.
    if engine() == "softly":
        return []
    code, _, err = run(["systemctl", "--user", "restart", "voxtype"], timeout=30)
    return [] if code == 0 else [err or "Could not restart Voxtype."]


def state(errors=None):
    settings = read_settings()
    _, active, _ = run(["systemctl", "--user", "is-active", engine_unit()])
    if engine() == "softly":
        code, daemon = 0, speech_daemon_state()
    else:
        code, daemon, _ = run(["voxtype", "status"])
    _, model, _ = run(["voxtype", "config", "get", "whisper.model"])
    errors = errors or []
    language = current_language()
    return {
        "ok": not errors,
        "errors": errors,
        "sounds": settings.get("sounds", True) is not False,
        "pauseMedia": settings.get("pauseMedia", True) is not False,
        "tapToStart": settings.get("tapToStart", True) is not False,
        "submitWord": settings.get("submitWord") is True,
        "scratchThat": settings.get("scratchThat", True) is not False,
        "pill": settings.get("pill", True) is not False,
        "panelWide": settings.get("panelWide") is True,
        "pillTheme": settings.get("pillTheme") if isinstance(settings.get("pillTheme"), str) else "omarchy",
        "vocabulary": current_words(),
        "service": active or "unknown",
        "daemon": daemon if code == 0 and daemon else "unknown",
        "model": os.path.basename(model) if model else "",
        "speechModel": current_model_id(model),
        "models": [{"id": m["id"], "name": m["name"], "detail": m["detail"], "sizeMB": model_file(m, language)["sizeMB"],
                    "downloaded": model_downloaded(m, language)} for m in MODELS if m.get("engine") != "parakeet" or onnx_binary()],
        "language": language,
        "languages": [{"code": c, "name": n} for c, n in LANGUAGES],
        "download": read_download(),
        "replacements": current_fixes(),
        "recent": read_recent(),
        "version": plugin_version(),
        "setup": setup_state(),
        "dictationMode": dictation_mode(),
        "omarchyDictation": omarchy_dictation_info(),
        "glow": glow_state(),
        "microphone": microphone(),
        "engine": engine(),
    }


def main(argv):
    cmd = argv[1] if len(argv) > 1 else "state"
    errors = []
    if cmd == "set" and len(argv) == 4 and argv[2] == "sounds":
        settings = read_settings()
        settings["sounds"] = argv[3].lower() in ("1", "true", "yes", "on")
        write_settings(settings)
    elif cmd == "set" and len(argv) == 4 and argv[2] == "pause-media":
        settings = read_settings()
        settings["pauseMedia"] = argv[3].lower() in ("1", "true", "yes", "on")
        write_settings(settings)
    elif cmd == "set" and len(argv) == 4 and argv[2] == "tap":
        settings = read_settings()
        settings["tapToStart"] = argv[3].lower() in ("1", "true", "yes", "on")
        write_settings(settings)
    elif cmd == "set" and len(argv) == 4 and argv[2] == "wide":
        settings = read_settings()
        settings["panelWide"] = argv[3].lower() in ("1", "true", "yes", "on")
        write_settings(settings)
    elif cmd == "set" and len(argv) == 4 and argv[2] == "pill":
        settings = read_settings()
        settings["pill"] = argv[3].lower() in ("1", "true", "yes", "on")
        write_settings(settings)
    elif cmd == "set" and len(argv) == 4 and argv[2] == "submit":
        settings = read_settings()
        settings["submitWord"] = argv[3].lower() in ("1", "true", "yes", "on")
        write_settings(settings)
    elif cmd == "set" and len(argv) == 4 and argv[2] == "scratch":
        settings = read_settings()
        settings["scratchThat"] = argv[3].lower() in ("1", "true", "yes", "on")
        write_settings(settings)
    elif cmd == "set" and len(argv) == 4 and argv[2] == "theme":
        if re.fullmatch(r"[a-z0-9-]{1,32}", argv[3]):
            settings = read_settings()
            settings["pillTheme"] = argv[3]
            write_settings(settings)
        else:
            errors = ["Unknown pill style: " + argv[3]]
    elif cmd == "add" and len(argv) == 3:
        word = argv[2].strip().strip(",.")
        words = current_words()
        if word and all(w.lower() != word.lower() for w in words):
            words.append(word)
            errors = save_words(words) or restart()
    elif cmd == "remove" and len(argv) == 3:
        word = argv[2].strip()
        words = [w for w in current_words() if w.lower() != word.lower()]
        errors = save_words(words) or restart()
    elif cmd == "fix-add" and len(argv) in (3, 4):
        errors = add_fix(argv[2], argv[3] if len(argv) == 4 else "")
    elif cmd == "fix-remove" and len(argv) == 3:
        errors = remove_fix(argv[2])
    elif cmd == "model" and len(argv) == 3:
        errors = choose_model(argv[2])
    elif cmd == "language" and len(argv) == 3:
        errors = set_language(argv[2])
    elif cmd == "cancel-download":
        errors = cancel_download()
    elif cmd == "download-model" and len(argv) == 3:
        download_model(argv[2])
        return 0
    elif cmd == "refresh-engine":
        errors = refresh_engine()
    elif cmd == "restart":
        errors = restart()
    elif cmd == "remember" and len(argv) == 3:
        remember(argv[2])
    elif cmd == "clear-recent":
        write_recent([])
    elif cmd == "check-update":
        s = state()
        s["update"] = check_update()
        print(json.dumps(s))
        return 0
    elif cmd == "update":
        errors = update()
    elif cmd == "setup" and len(argv) == 3:
        errors = setup(argv[2])
    elif cmd == "hotkey" and len(argv) == 3:
        errors = set_hotkey(argv[2])
    elif cmd == "mode" and len(argv) in (3, 4):
        errors = set_mode(argv[2], argv[3] if len(argv) == 4 else "")
    elif cmd == "teardown":
        errors = teardown()
    elif cmd == "glow" and len(argv) == 3 and argv[2] in ("on", "off"):
        g = glow_settings()
        g["enabled"] = argv[2] == "on"
        save_glow(g)
    elif cmd == "glow" and len(argv) == 4 and argv[2] == "look":
        if GLOW_LOOK_RE.match(argv[3]):
            g = glow_settings()
            g["look"] = argv[3]
            g.pop("overrides", None)
            save_glow(g)
        else:
            errors = ["Unknown glow look: " + argv[3]]
    elif cmd == "glow" and len(argv) == 4 and argv[2] == "shuffle" and argv[3] in ("on", "off"):
        g = glow_settings()
        g["shuffle"] = argv[3] == "on"
        save_glow(g)
    elif cmd == "glow" and len(argv) == 4 and argv[2] == "style":
        if argv[3] in GLOW_STYLES:
            g = glow_settings()
            g["style"] = argv[3]
            save_glow(g)
        else:
            errors = ["Unknown glow style: " + argv[3]]
    elif cmd == "service" and len(argv) == 3 and argv[2] in ("start", "stop"):
        errors = service(argv[2])
    elif cmd == "glow" and len(argv) == 5 and argv[2] == "set":
        errors = glow_tune(argv[3], argv[4])
    elif cmd == "glow" and len(argv) == 3 and argv[2] == "import":
        errors = glow_import(sys.stdin.read(1 << 16))
    elif cmd != "state":
        errors = ["Unknown command: " + " ".join(argv[1:])]
    print(json.dumps(state(errors)))
    return 0 if not errors else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
