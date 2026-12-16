<div align="center">

<a href="https://denonmaryland.github.io/softly/"><img src="docs/wordmark.svg" alt="Softly" width="560"></a>

<p><strong>Free, open-source dictation for Omarchy Linux.</strong><br>
Tap F9, speak, and tap again. Softly pastes your words at the cursor.<br>
Speech recognition runs on your computer, even offline once the models are installed.</p>

<p><a href="https://denonmaryland.github.io/softly/">Visit Softly</a> ·
<a href="#install">Install</a> ·
<a href="https://denonmaryland.github.io/softly/glow-lab/">Glow Lab</a> ·
<a href="CHANGELOG.md">What's new</a> ·
<a href="https://github.com/denonmaryland/softly">Mac and Windows</a></p>

<img src="docs/demo-dictation.gif" alt="The waveform follows speech and the resulting text lands in Obsidian." width="880">

</div>

## Install

First install **Voxtype** and a Whisper model, even if you plan to use Instant later. On Omarchy 4.0.x choose **Install → AI → Dictation**. On 4.5 and 4.6 choose **Setup → Defaults → Dictation → Voxtype**.

```bash
omarchy plugin add https://github.com/denonmaryland/omarchy-softly --enable
```

1. Click the microphone in the bar and choose **Set up Softly**. If you use Solid Glass, choose **Set up** on the compact card.
2. Open a blank note. Tap <kbd>F9</kbd> to start, say a sentence, then tap again. Or hold the key while you speak and release to paste. Press <kbd>Esc</kbd> to cancel.
3. To change the key, open **Voice → Dictation key**. If the panel asks you to apply a change or retry setup, click **Apply**.

For a manual installation, follow the [plugin ZIP instructions](https://github.com/denonmaryland/softly#omarchy-linux).

## Choose a speech model

Open **Voice → Model**. If you see the Solid Glass card, **Dictation settings** opens the full settings.

- **Instant** recognises English as you speak. Install Node.js and npm first. Softly downloads the engine and models (about 770 MB), plus about 27 MB for cleanup. It runs NVIDIA Parakeet Unified through transcribe.cpp with Vulkan where available. One Linux test took **105 ms** to finish recognition after stop, excluding startup, cleanup and paste. [See the speed measurements](https://github.com/denonmaryland/softly#speed-and-accuracy).
- **Fast**, **Balanced** and **Accurate** use Voxtype's Whisper engine. Start with Balanced for everyday dictation. Choosing another language while using Instant switches to Balanced.
- **Parakeet** detects 25 European languages automatically. It appears when Voxtype's ONNX build is available.

Instant starts the `softly-speech` user service and stops and disables Voxtype. Picking another model brings Voxtype back. On Omarchy 4.5 and later, **Voice → Dictation keys → Omarchy dictation** lets Omarchy control the shortcuts. Instant takes Voxtype's place for those shortcuts while selected. A separately selected backend such as Superwhisper keeps its place.

## The panel

| Tab | What to try |
| --- | --- |
| **Glow** | Choose a look, tune its colours or shuffle the 51 looks between dictations. |
| **Pill** | Match your desktop theme, choose a fixed style or hide the waveform and timer. |
| **Voice** | Set your model, language, shortcut, sounds and spoken commands. **Pause media while dictating** pauses supported players and can mute other streams while you speak. |
| **Words** | Add vocabulary hints for Whisper or Instant. Use fixes to correct recurring mistakes with any model. |
| **Recent** | Copy or clear recent dictations, check for updates or remove Softly's setup. |

Say “Send it Tuesday. Scratch that. Send it Wednesday.” to paste “Send it Wednesday.” This command starts enabled. Ending a dictation with “submit” presses Enter after pasting only if you enable that option.

Instant's cleanup can remove fillers and repeated words, adjust punctuation and format numbers. Check the results before sending. The cleanup model can treat “scratch that” as a correction inside ordinary speech, even with the command disabled. To turn off both cleanup and its fallback filler list, set `"removeFillerWords": false` in `~/.config/omarchy/softly.json`.

## Recording glow

<div align="center">
<img src="docs/pill-themes.gif" alt="The pill adapts to light and dark Omarchy themes." width="760">
</div>

Press <kbd>P</kbd> in the panel for a preview without the microphone. Use <kbd>E</kbd> to expand or collapse the panel, <kbd>1</kbd> through <kbd>5</kbd> for tabs and <kbd>/</kbd> to search the expanded gallery. You can also tune a look in the browser with a simulated voice. Choose **Copy settings** in the [Glow Lab](https://denonmaryland.github.io/softly/glow-lab/), then **Paste a look from the Glow Lab** in the Glow tab.

## Microphone and privacy

With Instant, Softly opens the microphone through PipeWire's `pw-record` only during dictation and processes audio in memory. With the other models, Voxtype records. The glow reads the active engine's level meter. Text remains on the clipboard after pasting. Clipboard managers and destination apps may store or sync it.

### A second microphone stream, in one setup only

When Omarchy owns the keys, Superwhisper is the backend and the glow is on, `bin/softly-glow-watch` checks Superwhisper's local recording status. **During a Superwhisper recording, the helper opens a second microphone stream** to measure loudness every 40 ms. It discards the audio after measuring it and closes the stream when recording stops or the connection is lost. Turn off **Glow on** or give the dictation keys back to Softly to disable this helper.

## Updates and removal

For Git installations, choose **Recent → Check for updates**, then select the offered update. This checks [plugin releases](https://github.com/denonmaryland/omarchy-softly/releases) and runs Omarchy's plugin updater. ZIP installations need a fresh [release archive](https://github.com/denonmaryland/softly/releases/latest/download/Softly-omarchy.zip).

Model downloads and updates use the network. While Instant is selected, loading the shell can also refresh outdated engine dependencies from npm, download a missing cleanup model from GitHub and restart the speech service.

<details>
<summary>Files and settings Softly changes</summary>

| Location | Purpose |
| --- | --- |
| `~/.config/omarchy/softly.json` | Settings, fixes and the selected engine |
| `$XDG_RUNTIME_DIR/softly/` | Recent dictations and temporary state for this session |
| `~/.local/bin/softly-paste`, `softly-fix` | Paste and correction helpers installed during setup |
| `~/.config/voxtype/config.toml` | Setup configures clipboard output and disables Voxtype's overlay and shortcut. Vocabulary also lives here. |
| `~/.config/hypr/softly.lua` | Shortcut bindings loaded by a marked line in `hyprland.lua` |
| `~/.config/systemd/user/` | Instant's `softly-speech.service` or the Parakeet override for Voxtype |
| `~/.local/share/softly/`, `~/.local/share/voxtype/models/` | Instant's engine and models, and Voxtype's models |
| `~/.local/bin/omarchy-dictation-softly`, `~/.local/bin/softly` | Adapter and command for Omarchy's dictation keys while Instant is selected |

Setup backs up existing Voxtype and Hyprland configuration files before editing them. Look for files ending in `.bak.<time>-softly` alongside the originals.

</details>

To uninstall, first choose **Recent → Remove Softly's setup from this machine**. This removes the key bindings, helpers and Instant service, resets Voxtype's output settings and restarts Voxtype. Then run the following command.

```bash
omarchy plugin remove io.github.denonmaryland.softly
```

Your settings, vocabulary, backups, engine files and models remain on disk.

[MIT licence](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [Source and tests](https://github.com/denonmaryland/softly/tree/main/Linux)
