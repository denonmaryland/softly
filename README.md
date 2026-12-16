<div align="center">

<a href="https://denonmaryland.github.io/softly/"><img src="docs/wordmark.svg" alt="Softly" width="560"></a>

<p><strong>Tap a key, speak, and tap again. Softly pastes your words at the cursor.</strong></p>

<p>Free, open-source dictation for Mac, Windows and Omarchy Linux.<br>
Speech recognition runs on your computer. No account, subscription or monthly word limit.</p>

<p><a href="https://denonmaryland.github.io/softly/"><strong>Visit Softly</strong></a> &nbsp;·&nbsp;
<a href="#download">Download</a> &nbsp;·&nbsp;
<a href="#speed-and-accuracy">Speed and accuracy</a> &nbsp;·&nbsp;
<a href="https://denonmaryland.github.io/softly/glow-lab/">Glow Lab</a></p>

<img src="Linux/plugin/docs/demo-dictation.gif" alt="On Omarchy, a small waveform appears while you speak. The words land in Obsidian when you release the key." width="880">

</div>

## Download

| Platform | Latest build | Setup | Default key |
| --- | --- | --- | --- |
| macOS 14+ on Apple silicon | [Mac disk image](https://github.com/denonmaryland/softly/releases/latest/download/Softly-mac.dmg) | [Mac guide](#the-mac-app) | <kbd>Right Option</kbd> |
| Windows 10 (1809+) or 11, x64 | [Windows ZIP](https://github.com/denonmaryland/softly/releases/latest/download/Softly-windows.zip) | [Windows guide](#the-windows-app) | <kbd>Right Alt</kbd> |
| Omarchy Linux 4.0.x, 4.5 or 4.6 | [Plugin ZIP](https://github.com/denonmaryland/softly/releases/latest/download/Softly-omarchy.zip) | [Omarchy guide](#omarchy-linux) | <kbd>F9</kbd> |

Download a speech model once, then dictate offline. The [latest release](https://github.com/denonmaryland/softly/releases/latest) also includes a Mac ZIP and release notes.

**Try it in a blank note.** Tap the key once, say a sentence, then tap again. For a short reply, hold the key while you talk and release it to paste. Press <kbd>Esc</kbd> to cancel a recording. If a text field refuses the paste, the transcript is still on your clipboard.

## What it does

- **Correct yourself as you go.** On Mac and Omarchy, say “Send it Tuesday. Scratch that. Send it Wednesday.” Softly pastes “Send it Wednesday.”
- **Get names right.** Add names and technical terms under **Words** to guide recognition. If a mistake keeps coming back, add a fix that changes “cloud code” to “Claude Code” every time.
- **Clean up speech.** Instant can remove fillers, repeats and false starts, and format numbers and punctuation. “Um, send it at five thirty” can become “Send it at 5:30.”
- **Send hands-free.** Enable **Say “submit” to send** and finish a dictation with “submit” to press Enter after pasting. This is off by default.
- **Pause your music.** Softly can pause supported players during a recording and resume them afterwards. On Omarchy it can also mute audio streams that lack playback controls.
- **See when the mic is open.** A small pill shows the waveform and elapsed time. Choose from 11 styles on Mac and Windows, or match your desktop theme on Omarchy. On Mac and Omarchy, choose from 51 window glows that respond to your voice, or shuffle them. Preview and customise looks in the [Glow Lab](https://denonmaryland.github.io/softly/glow-lab/) and import them on Omarchy.

<div align="center">
<img src="Linux/plugin/docs/pill-themes.gif" alt="The recording pill changes colour with the Omarchy desktop theme" width="760">
</div>

## Speed and accuracy

In streaming tests on an M1 Max MacBook Pro, **Instant needed 60–190 ms to finish recognising speech after the stop signal**. A Linux test with Vulkan took 105 ms. Instant processes English speech as you talk, so only the last part remains when you stop. These timings exclude model startup, cleanup and the final paste. Your hardware, microphone and voice all affect the result.

**Balanced on Mac** now skips much of the padding that Whisper would process around short clips. On the same M1 Max, each pair below produced identical text. Times are the median of five transcription runs per clip after a warm-up.

| Clip | Full 30-second window | Shortened window |
| ---: | ---: | ---: |
| 3 seconds | 122 ms | 48 ms |
| 8.5 seconds | 201 ms | 140 ms |
| 11 seconds | 178 ms | 128 ms |
| 20 seconds | 366 ms | 306 ms |

Four matching transcripts are too small a sample to establish an accuracy rate. Check names and numbers before sending. If you need a literal transcript, switch off cleanup and the “scratch that” command where available. Cleanup can mistake those words for a correction even in ordinary speech.

<details>
<summary>Run the Mac timing checks</summary>

Download the models first and select Balanced in **Speech** for the Whisper runs. Use the app executable and a test WAV. The commands print the transcript.

```bash
softly=/Applications/Softly.app/Contents/MacOS/Softly
"$softly" --transcribe clip.wav --instant
"$softly" --transcribe clip.wav --whisper
SOFTLY_AUDIO_CTX=-1 "$softly" --transcribe clip.wav --whisper
```

Instant reports the time remaining after the stream drains, then times cleanup separately. The last command restores Whisper's full window for that run.

</details>

## The speech models

Choose **Speech** on Mac or Windows, or **Voice** on Omarchy. Start with Instant for English on Apple silicon or Omarchy, Fast on Intel Macs, and Balanced for Windows or other languages.

| Model | Good for | Approximate download | Availability |
| --- | --- | --- | --- |
| **Instant** · Parakeet Unified | Streaming English while you speak | 698 MB model on Mac, 770 MB including engine on Omarchy, plus optional cleanup | Apple silicon and Omarchy |
| **Fast** · Whisper base | Short messages and small downloads | 60 MB | All three |
| **Balanced** · Whisper small | Everyday dictation | 190 MB | All three |
| **Accurate** · Whisper large-v3-turbo | Names, code and technical terms | 574 MB | All three |
| **Parakeet** · TDT 0.6B v3 | Automatic detection across 25 European languages | 480 MB on Mac, 671 MB on Windows, 640 MB on Omarchy | Apple silicon, Windows and Omarchy with Voxtype ONNX |

Softly offers 16 languages plus automatic detection for Whisper. Selecting a language other than English or choosing **Detect** downloads a multilingual file for Fast or Balanced if needed. Accurate already includes it. Parakeet TDT accepts vocabulary hints on Mac. Use fix rules on Windows and Omarchy.

## The Mac app

**Intel MacBooks** need the universal build and macOS 14 or newer. The published 0.7.2 Mac download is Apple silicon only. To build a universal copy from this branch, follow the Mac build instructions below. On Intel, choose **Fast** (about 60 MB), **Balanced** or **Accurate**. These run Whisper locally on the CPU. On Mac, Instant and Parakeet require Apple silicon.

1. Open the [disk image](https://github.com/denonmaryland/softly/releases/latest/download/Softly-mac.dmg), drag **Softly** into **Applications** and launch it from there.
2. The app is ad-hoc signed and lacks Apple notarization. If macOS blocks the first launch and you trust the download, go to **System Settings → Privacy & Security → Open Anyway** next to Softly.
3. In setup, choose **Fast** on Intel or **Instant** for English on Apple silicon. **Balanced** supports multiple languages on both. The download can continue while you set permissions. For other languages, choose your language under **Speech** after setup.
4. Allow **Microphone** for recording, **Input Monitoring** for the shortcut and **Accessibility** for pasting. If macOS offers **Quit & Reopen**, accept it. Setup resumes at the same step. If prompted, select **Restart Softly**.
5. Once the model is ready, click the practice box, tap <kbd>Right Option</kbd>, speak, then tap again. Choose whether Softly should **Open at login** and click **Done**.

Softly stays in the menu bar. Existing installations with a working shortcut, mic access and a downloaded model skip setup. Choose **About → Run setup again** to revisit it, or change **Open at login** there.

<details>
<summary>Shortcuts, troubleshooting and uninstall</summary>

- **Shortcut** lets you pick a microphone, change the key or disable tap-to-start. Using Right Option in a keyboard shortcut discards the recording. The hotkey runs on its own thread so other typing can continue while the app is busy.
- **Home** shows what's missing if dictation isn't ready. Check all three permissions in **About**. If an older grant looks enabled but doesn't work, remove Softly from Input Monitoring and Accessibility, relaunch and grant them again.
- Recordings stop after 15 minutes. Very quiet audio can be mistaken for silence. Try the built-in microphone if a Bluetooth headset sounds muffled. If you switch microphones during recording, Softly transcribes what it already captured.
- Paste uses the physical V key with Command. Some non-QWERTY layouts may need a manual paste.
- Music and Spotify may ask once for Automation access. Browser video pausing depends on the player appearing in Now Playing.
- Whisper and Instant models live in `~/Library/Application Support/Softly/Models`. FluidAudio keeps its own cache for Parakeet.
- To uninstall, turn off **Open at login**, quit Softly from the menu bar and move the app to Trash. Remove its permissions in **Privacy & Security**. To clear local files and settings, remove `~/Library/Application Support/Softly` and run `defaults delete com.denon.Softly`.

</details>

## The Windows app

1. Unzip the [Windows download](https://github.com/denonmaryland/softly/releases/latest/download/Softly-windows.zip) into a folder such as `C:\Softly` and run **Softly.exe**. The app includes .NET.
2. The build is unsigned. If SmartScreen appears and you trust the download, choose **More info → Run anyway**.
3. On **Home**, download Balanced or choose another model under **Speech**. Allow desktop apps to use the microphone in Windows privacy settings.
4. Click the practice box and tap <kbd>Right Alt</kbd> to start and stop. If your layout uses AltGr, pick another key under **Shortcut**.

Softly lives in the system tray. Search for **Softly** in Start to reopen the window. Windows supports four speech models. Instant and its cleanup are available on Apple silicon and Omarchy. “Scratch that” and the recording glow work on Mac and Omarchy.

<details>
<summary>Uninstall on Windows</summary>

Quit Softly from the tray and delete the folder you unzipped. Remove `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Softly.lnk` from the Start menu. Remove `%LOCALAPPDATA%\Softly` for models and logs, and `%APPDATA%\Softly` for settings.

</details>

## Omarchy Linux

Install Voxtype and its Whisper model first. On Omarchy 4.0.x use **Install → AI → Dictation**. On 4.5 and 4.6 choose **Setup → Defaults → Dictation → Voxtype**.

For updates from the panel, install from the [plugin repository](https://github.com/denonmaryland/omarchy-softly).

```bash
omarchy plugin add https://github.com/denonmaryland/omarchy-softly --enable
```

For a manual install, download the [plugin ZIP](https://github.com/denonmaryland/softly/releases/latest/download/Softly-omarchy.zip) and run these commands from the download folder.

```bash
mkdir -p ~/.config/omarchy/plugins
unzip Softly-omarchy.zip -d ~/.config/omarchy/plugins
omarchy-shell shell rescanPlugins
omarchy plugin enable io.github.denonmaryland.softly
```

Click the microphone in the bar, choose **Set up Softly**, then tap <kbd>F9</kbd> to try it. For streaming English dictation, install Node.js and npm and select **Voice → Model → Instant**. This starts Softly's own speech engine and stops Voxtype until you switch back.

The [plugin guide](Linux/plugin/README.md) covers key bindings, settings and removal. It also explains when the glow opens a second microphone stream to follow Superwhisper.

## Privacy and updates

Softly processes speech locally. It uses the network for model and dependency downloads and update checks. Your text goes on the clipboard and into the app you choose. That app and any clipboard manager you use may save or sync it. Recent dictations are available for copying again during the session.

For Mac and Windows, open **About** to check for updates. If you installed the Omarchy ZIP, get updates from [GitHub Releases](https://github.com/denonmaryland/softly/releases). The plugin updater works with Git installations.

## Build from source

On a Mac with Xcode 16 or later, open Xcode once to finish setup, then run these commands.

```bash
git clone https://github.com/denonmaryland/softly ~/Projects/softly
cd ~/Projects/softly
swift test
scripts/build-app.sh
```

The build checks that `build/Softly.app` and its embedded libraries include both arm64 and x86_64. Add `--install` to the build command to install in `~/Applications` and launch. Set `SIGN_IDENTITY` to use your own signing identity. For light and dark window previews, run `build/Softly.app/Contents/MacOS/Softly --snapshot /tmp/shots`.

| Source | What you'll find |
| --- | --- |
| [DictationCore](Sources/DictationCore) and [tests](Tests/DictationCoreTests) | Gesture handling, waveform, speech gating, transcript cleanup and corrections |
| [Mac app](Sources/Softly) | SwiftUI, Metal, whisper.cpp, FluidAudio and streaming through transcribe.cpp |
| [Windows guide](Windows/README.md) | .NET 8, WPF, Whisper.net and sherpa-onnx build and test instructions |
| [Omarchy plugin](Linux/plugin) and [tests](Linux/tests) | QML, Python, Voxtype and Instant. Run `python3 -m unittest discover -s Linux/tests` from the repo root. |
| [Website](site) | GitHub Pages and Glow Lab |

Softly is [MIT licensed](LICENSE). Instant uses transcribe.cpp, Silero voice activity detection and T3 Code’s cleanup pass with Hex’s tagger. See the [third-party notices](THIRD_PARTY_NOTICES.md) for attribution and licences.
