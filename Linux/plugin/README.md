<div align="center">

<img src="docs/wordmark.svg" alt="Softly" width="560">

<p><strong>Local Whisper dictation for Omarchy, with a pill that stays out of your way.</strong><br>
Tap a key, speak, tap again, and the words land where your cursor is. Nothing leaves the machine.</p>

<p>
<a href="https://github.com/denonmaryland/omarchy-softly/releases"><img alt="Release" src="https://img.shields.io/github/v/release/denonmaryland/omarchy-softly?style=flat-square&label=release&color=4C8DFF"></a>
<a href="https://omarchyplugins.com/"><img alt="Omarchy plugin" src="https://img.shields.io/badge/omarchy-plugin-4C8DFF?style=flat-square"></a>
<img alt="Omarchy 4.0.x and 4.5" src="https://img.shields.io/badge/omarchy-4.0.x%20%C2%B7%204.5-1E2330?style=flat-square">
<img alt="Runs locally" src="https://img.shields.io/badge/whisper-on%20device-1E2330?style=flat-square">
<a href="LICENSE"><img alt="MIT" src="https://img.shields.io/badge/license-MIT-1E2330?style=flat-square"></a>
<a href="https://github.com/denonmaryland/softly"><img alt="Also on macOS and Windows" src="https://img.shields.io/badge/also%20on-macOS%20%C2%B7%20Windows-1E2330?style=flat-square"></a>
</p>

<img src="docs/demo-dictation.gif" alt="Hold F9 and speak: the pill appears, the words land in Obsidian; a tap dictates hands-free into another note; the popover shows what was just said" width="880">

</div>

<br>

<table align="center">
<tr>
<td align="center" width="33%"><h3>Tap</h3>Tap <kbd>F9</kbd>, or the key you pick under Dictation key on the panel's Voice tab. The pill rises from the bottom of the screen with a live waveform and a timer.</td>
<td align="center" width="33%"><h3>Speak</h3>Say it however it comes. One tap and Softly keeps listening hands-free until you tap again; hold the key instead for push-to-talk.</td>
<td align="center" width="33%"><h3>Release</h3>Whisper runs on this machine, the groove dims while it works, and the text is pasted into the app you were in.</td>
</tr>
</table>

<br>

## Why Softly

<table>
<tr>
<td width="50%" valign="top"><strong>A pill, not a panel.</strong><br>One small capsule with a backlit groove. It appears when you press the key and leaves when the words have landed. Esc or the × cancels.</td>
<td width="50%" valign="top"><strong>Private by construction.</strong><br>Voxtype's Whisper model runs on your GPU or CPU. Audio stays in memory, the transcript stays on your clipboard, and the plugin never phones home except when you ask it to check for updates. Softly opens the microphone itself in one setup only, to read a loudness number for the glow; see <a href="#a-second-microphone-stream-in-one-setup-only">below</a>.</td>
</tr>
<tr>
<td width="50%" valign="top"><strong>Pastes like you would.</strong><br>Ctrl+V in normal apps, Shift+Insert in windows tagged as terminals, sent through Hyprland so Electron apps behave too. If a field refuses the paste, the text is still on the clipboard.</td>
<td width="50%" valign="top"><strong>The few settings that matter.</strong><br>Sounds on or off, a vocabulary of names Whisper gets wrong, the last few transcripts with copy buttons, status, and a preview of the pill and the glow. All in one panel on the bar.</td>
</tr>
</table>

## It follows your theme

The capsule, the groove's backlight and the bars take their colours from the Omarchy theme, so the pill looks like it was always part of the desktop. Switch themes and it switches with you.

<div align="center">
<img src="docs/pill-themes.gif" alt="The pill under Gallery City 783, Catppuccin Latte, Synthwave 84 and Tokyo Night" width="760">
<br><br>
<img src="docs/pill-strip.png" alt="Five themes, one pill" width="880">
<br><br>
<img src="docs/demo-themes.gif" alt="Catppuccin Latte, Synthwave 84 and Tokyo Night, with a dictation under each" width="880">
</div>

## Recording glow

While you dictate, light rises inside the window you're talking into and swells with your voice. There are 51 looks in six groups: milky haze and light, surface textures, ASCII and symbol type, ASCII FX (edge ink, a lit ASCII diorama, meadow, tide, a typing transcript, ANSI art and more, adapted from ascii-diorama; see THIRD_PARTY_NOTICES.md), patterns and shapes, and slow particles (sparklers, gold dust, fireflies, snow). Pick one on the panel's **Glow** tab: click a look and it is kept, and a silent preview plays it on your desktop. **Glow on** under the gallery switches the glow off and back on.

The looks were designed in the [Glow Lab](https://denonmaryland.github.io/softly/glow-lab/), a page where every setting is a slider; it runs in the browser with a simulated voice and never uses the microphone (the only thing it fetches is its typefaces, from Google Fonts). Its **Copy settings** button puts a look on the clipboard, and **Paste a look from the Glow Lab**, under the gallery on the Glow tab, saves it to Softly. Softly keeps only the settings it knows and drops anything else that was on the clipboard.

The glow follows Softly's own dictations, and for those nothing new touches the microphone: the level comes from Voxtype's own meter, the one the pill has always used.

### A second microphone stream, in one setup only

If you hand the dictation keys to Omarchy (Voice tab › **Dictation keys** › **Omarchy dictation**) and Omarchy's dictation app is Superwhisper, the glow follows Superwhisper's dictations too. Softly gets no loudness from Superwhisper, so in that setup, and only with the glow on, a small helper (`bin/softly-glow-watch`) does two things:

- It asks Superwhisper's local control socket, several times a second, whether it is recording. It reads only that answer.
- **While Superwhisper is recording, it opens the microphone a second time**, beside Superwhisper's own recording, by running PipeWire's `pw-record`. Each 40 ms of sound is reduced to one loudness number in memory and then dropped.

No audio is written to a file, kept or sent anywhere, and Softly never sees the words. The stream is closed as soon as Superwhisper stops recording or can't be reached, and whenever the helper stops (glow switched off, keys handed back to Softly, shell restarted); if the helper is killed, the recorder is taken down with it. While it runs, your desktop's audio tools list two microphone streams instead of one.

This is new in 0.6.0: before it, Softly never opened the microphone itself. If you would rather it didn't, switch the glow off (Glow tab › **Glow on**) or keep the dictation keys with Softly; either way the helper does not run.

## The panel

Click the microphone in the bar. On top is a live preview of your glow with its name and Softly's status; under it are five tabs.

| Tab | What is on it |
|---|---|
| **Glow** | The gallery of 51 looks, each one playing live, with a filter per group. Click a look to keep it. Underneath: three switches (glow, pill, sounds) and **Paste a look from the Glow Lab**. |
| **Pill** | **Show pill**, the pill's style (your Omarchy theme or one of the fixed looks), and a silent preview of the pill and the glow. With the pill off, the glow and the sounds alone show that Softly is listening. |
| **Voice** | The speech model, sounds, tap to start and stop, say "submit" to send, who owns the dictation keys, the dictation key, and the language. |
| **Words** | Vocabulary (names Whisper gets wrong) and fixes (hear this, type that). |
| **Recent** | The last few transcripts with copy buttons, the version with **Check for updates**, and **Remove Softly's setup from this machine**. |

Until Softly is set up, the panel opens on Recent and shows **Set up Softly** on every tab but Glow.

Press <kbd>E</kbd>, or **Expand**, for a wide window: the preview, the tabs and a **Tune this look** sidebar on the left (strength, reach, colour, texture and which edges glow, with **Reset** to go back to the look as designed), and a large gallery with search on the right. <kbd>E</kbd> or **Compact** brings the card back, and Softly remembers which one you left open.

It works from the keyboard:

| Key | Does |
|---|---|
| <kbd>1</kbd> to <kbd>5</kbd> | Jump to a tab |
| Arrows, <kbd>Enter</kbd> | On the Glow tab, browse the looks and keep one; on the other tabs, Up and Down move between rows and Enter activates |
| <kbd>/</kbd> | Search the looks (wide window) |
| <kbd>P</kbd> | Silent preview: the glow, and the pill if it is on, without the microphone |
| <kbd>E</kbd> | Wide window or compact card |
| <kbd>Esc</kbd> | Close |

## Install

```bash
omarchy plugin add https://github.com/denonmaryland/omarchy-softly --enable
```

Works on **Omarchy 4.0.x and 4.5**. Then click the microphone icon in the bar and press **Set up Softly**. Softly only writes to your system after that press, and it backs every file up first (`name.bak.<time>-softly`). Prefer a different key? Pick it under **Dictation key** on the panel's Voice tab, then press **Apply**.

<details>
<summary><strong>What Set up writes</strong></summary>
<br>

1. `~/.local/bin/softly-paste`, the app-aware paste helper.
2. Voxtype's output settings in `~/.config/voxtype/config.toml`: clipboard output through that helper, Voxtype's own overlay and hotkey off.
3. `~/.config/hypr/softly.lua` for your dictation key, loaded by one marked line at the end of `~/.config/hypr/hyprland.lua`. With F9 it takes over Omarchy's own F9 dictation binding (stock on Omarchy 4.0; the 4.5 update keeps it in `bindings.lua` for people who already dictated); other keys leave F9 alone. On Omarchy 4.5 it also switches off Omarchy's Alt + Space and Right Alt dictation keys, unless you hand dictation to Omarchy (below).

</details>

<details>
<summary><strong>Omarchy 4.5's own dictation keys</strong></summary>
<br>

Omarchy 4.5 binds <kbd>Alt</kbd>+<kbd>Space</kbd> (toggle) and holding <kbd>Right Alt</kbd> to its own dictation, which runs the app picked under **Setup › Defaults › Dictation** (Voxtype or Superwhisper). Softly stays in charge by default: its module switches those two keys off, so Voxtype never starts twice and tap-to-start keeps working.

To use Omarchy's keys instead, open the panel's **Voice** tab and pick **Omarchy dictation** under **Dictation keys**. Softly then binds no dictation key at all and leaves Omarchy's alone; pick **Softly** to get your key back. Nothing is registered with Omarchy and Voxtype's settings are not changed, so with Voxtype as Omarchy's app the pill, paste helper and fixes keep working. On Omarchy 4.0 the option is hidden and nothing changes.

</details>

<details>
<summary><strong>Files it touches</strong></summary>
<br>

| Path | Why |
|---|---|
| `~/.config/omarchy/softly.json` | settings: sounds, tap to start, fixes, pill on or off and its style, the glow and its look, who owns the dictation keys |
| `$XDG_RUNTIME_DIR/softly/` | recent transcripts (tmpfs, gone at logout) and paste state |
| `~/.config/voxtype/config.toml` | output settings, on Set up (backed up) |
| `~/.config/hypr/softly.lua`, one line in `hyprland.lua` | the key binding, on Set up (backed up) |
| `~/.local/bin/softly-paste` | the paste helper, on Set up |
| `~/.local/bin/softly-fix` | applies your fix rules to each transcript, on Set up |
| `~/.config/systemd/user/voxtype.service.d/30-softly-engine.conf` | only when you pick Parakeet: points your `voxtype` service at its ONNX build |
| `~/.local/share/voxtype/models/` | speech models you download from the panel |

</details>

<details>
<summary><strong>Dependencies</strong></summary>
<br>

**Voxtype**, the dictation daemon and its Whisper model. The plugin never installs it, only checks that it is there. On Omarchy 4.0 install it from **Install › AI › Dictation**; on Omarchy 4.5, where a fresh install defaults to Superwhisper, pick **Setup › Defaults › Dictation › Voxtype**. The rest is part of a stock Omarchy install: `wl-clipboard`, `jq`, `hyprctl`, `python3`, and PipeWire's `pw-record`, run only while the glow follows a Superwhisper recording (see [A second microphone stream](#a-second-microphone-stream-in-one-setup-only)) or while you dictate with Instant. No sudo or pkexec is required. The only services it touches are your own user-level `voxtype` service, restarted after a vocabulary change or Set up, and `softly-speech` when you pick Instant. Network access happens only when you ask for it: **Check for updates** reads the latest release tag on GitHub, and picking a speech model you don't have yet downloads it from huggingface.co (Instant also fetches its engine from the npm registry). Updates install through `omarchy plugin update`.

**Instant** (optional) is Softly's own speech engine in place of Voxtype: NVIDIA Parakeet through [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp), decoded while you talk, with Silero VAD dropping silence, as T3 Code's dictation does. Pick it under **Voice › Model**. It needs Node.js and npm (`sudo pacman -S nodejs npm`), downloads about 770 MB into `~/.local/share/softly/` (checksummed), runs as your user service `softly-speech`, and stops and disables Voxtype while it is picked; any other model brings Voxtype back. English only. Audio stays in memory and is never written to disk. After Parakeet, T3 Code's cleanup pass (Hex's cleanup tagger, about 27 MB more, on ONNX Runtime) drops fillers, false starts and repeats and fixes punctuation, capitals and numbers; **Remove filler words** turns it off.

</details>

<details>
<summary><strong>Remove</strong></summary>
<br>

On the panel's Recent tab, **Remove Softly's setup from this machine** undoes the three writes above: Voxtype keys go back to their defaults, the Hyprland line and module are removed, the helper is deleted. Then:

```bash
omarchy plugin remove io.github.denonmaryland.softly
```

Your vocabulary stays in Voxtype's config. Left behind, and safe to delete: your settings in `~/.config/omarchy/softly.json`, the backups Softly made (`*.bak.<time>-softly` next to `hyprland.lua` and Voxtype's `config.toml`), and any speech models in `~/.local/share/voxtype/models/`.

</details>

## Same pill, other desks

Softly also runs on **macOS** and **Windows**, with the same pill and the same gesture rules. Both live in the [Softly repo](https://github.com/denonmaryland/softly), where this plugin's source is kept under `Linux/plugin` and published here on every release.

<br>

<div align="center">
<sub>MIT licensed · built on <a href="https://omarchy.org">Omarchy</a>, <a href="https://voxtype.io">Voxtype</a> and whisper.cpp · made by <a href="https://github.com/denonmaryland">denonmaryland</a></sub>
</div>
