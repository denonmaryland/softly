# Changelog

## 0.7.2

- Updated the Omarchy guide with Instant setup, microphone use, media
  controls, spoken corrections and update instructions. The Linux plugin
  runs the same code as 0.7.1. The app changes in this release are for Mac.
- Upgrading from 0.6.2? See the 0.7.0 and 0.7.1 entries below for Instant,
  cleanup, glow shuffle and Omarchy's dictation keys.

## 0.7.1

- Say "scratch that" to take back the sentence you just said: "Send it
  Tuesday. Scratch that. Send it Wednesday." pastes "Send it Wednesday."
  Mid-sentence it drops the sentence so far. Works with every model (Voice ›
  "Say “scratch that” to undo", on by default); with Instant it is settled
  before and after the cleanup pass.
- Omarchy's own dictation keys (Alt + Space, Right Alt, F9, Super + Ctrl + X)
  work with Instant. While Instant is picked, Softly stands in for Voxtype as
  Omarchy's dictation backend (an omarchy-dictation-softly adapter and a
  `softly` command in ~/.local/bin); picking another model gives the keys back
  to Voxtype. A different app picked in Omarchy, Superwhisper say, is left
  alone. Recordings started from those keys pause media too.

## 0.7.0

- Instant cleans up what you said, like T3 Code: fillers ("um", "uh",
  "like", "you know"), false starts and repeated words come out, and
  punctuation, capitals and numbers are fixed ("five thirty pm" becomes
  "5:30 pm", "twenty five dollars" becomes "$25"). Hex's cleanup tagger
  runs on the CPU in about 10 ms after Parakeet. If it is missing, fails or
  misses its deadline, a word list removes fillers. Setting
  `"removeFillerWords": false` turns both off. About 27 MB more, fetched
  and checked once. An Instant engine is now brought up to date in the
  background after a plugin update.
- Shuffled glows keep the strength and reach you tuned your look to.
- Shuffle for the recording glow: a different one of the 51 looks at random
  every time you dictate, never the same twice in a row. Shuffle in the Glow
  tab (a switch in the narrow panel), or `control.py glow shuffle on|off`.
  The next look is picked as soon as the glow has faded (0.4 s), or as a new
  dictation starts while it is too faint to see, so quick dictations in a row
  each get their own; previews from the gallery still show the look you click.
- Music and videos pause while you dictate and resume when you stop, with any
  engine: Spotify, YouTube in the browser, mpv, anything that shows up as a
  media player (MPRIS), through the shell, with no playerctl needed. Only what
  Softly paused resumes. On by default; "Pause media while dictating" in
  Voice settings turns it off. Instant had dropped Voxtype's pause_media.
  Apps that cannot be paused from outside, Ladybird for one, are muted
  instead and unmuted when you stop (bin/softly-media, through pactl).
- The closing sound plays on the key press that stops listening, not when the
  pill leaves after the paste.
- Instant, a new speech model: Softly's own engine instead of Voxtype.
  NVIDIA Parakeet (Unified English 0.6B) through transcribe.cpp, decoded while
  you talk, with Silero VAD dropping silence and Vulkan when there is a GPU;
  the pipeline T3 Code uses. On this laptop 33 s of speech took 0.4 to 1 s
  against 34 s for Voxtype's Accurate, and text is ready about 0.1 s after the
  key is released. English only; the vocabulary goes in as Parakeet hot words,
  and fixes, "submit" and the app-aware paste work as before. Picking it
  downloads about 770 MB (engine and models, checksummed) and needs Node.js
  and npm; it stops and disables Voxtype, and picking any other model brings
  Voxtype back. While it is picked, Softly opens the microphone itself with
  pw-record, only while you dictate.

- Solid Glass, optional: while the Solid Glass material is on
  (~/.local/state/omarchy-solid-glass/tokens.json says so), the pill is a flat
  glass capsule (status dot, waveform, mono timer, round close button, and a
  "Tap Right Alt to finish" line under it), and the bar popover opens as a
  quick card with five states (ready, listening, transcribing, done, problem).
  Colours come from the material's tokens, so both follow the theme in dark
  and light. Without that file Softly looks exactly as before.
- Screen rim: the glow can be a thin ink line round the screen edge instead
  (`control.py glow style rim|glow`).
- integration/SettingsModel.qml: Softly's settings as a model a settings app
  can load by URL. `control.py state` now reports the default microphone's
  name, and `control.py service start|stop` starts or stops Voxtype.

## 0.6.2

- Backups Softly makes of `hyprland.lua` and Voxtype's config are now
  private (0600) from the moment they're created, and only take the
  original file's permissions once they're filled. Before, a backup of a
  private config was briefly readable by others while it was being copied
  (omacom/omarchy-plugin-marketplace#13604). Two backups in the same second
  no longer overwrite each other.

## 0.6.1

- Omarchy 4.6: on keyboard layouts where Right Alt is AltGr (it types extra
  characters), 4.6 also binds Right Alt as `ISO_Level3_Shift` to hold-to-talk
  dictation. Softly now switches that one off too, so Omarchy's dictation and
  Softly's don't both start. It does so only when Omarchy really bound it.
  It changes nothing on 4.5 or 4.0, though the panel offers Update once to
  rewrite the module.
- Omarchy 4.6 binds Super + Ctrl + X to its Agents panel. The panel never offers
  that key; a Softly key set to it by hand still takes the shortcut over, and
  the generated module now says so.
- Tidied: a compiled Python cache file that slipped back into the plugin
  repo is gone, and cache files are now ignored so they can't ship again.

## 0.6.0

- Tidied: a compiled Python cache file no longer ships with the plugin, and
  the README now lists every file Softly writes (the `softly-fix` helper, the
  Parakeet service drop-in, downloaded models), what removal leaves behind,
  and that picking a new speech model downloads it.

- Fixed: long dictations no longer pick up phantom sentences such as "Thanks
  for watching!" or repeated words. Voxtype's transcribe-while-you-talk
  (on since 0.3.0) decoded each ~15 s piece alone and invented text for quiet
  ones; Softly now has Voxtype transcribe the recording in one pass. Set up
  again to apply it.

- Faster, smoother start, following Emil Kowalski's interface-motion rules
  (github.com/emilkowalski/skills). The dictation key now reaches Softly as a
  Hyprland global shortcut (`softly:press`/`release`/`cancel`) instead of
  running omarchy-shell per keypress; the glow, pill and start sound begin on
  the press itself; entrances use one strong ease-out (cubic-bezier 0.23, 1,
  0.32, 1) that is fully in by ~90 ms; a short "listening" bloom rises from the
  edge before any voice; the voice level moves on damped springs; exits are
  shorter than entrances. Measured: key to glow fully on in ~100 ms (was
  ~600 ms). Both layers stay mapped between dictations. Set up again (or let
  the panel's Apply rewrite softly.lua) to get the new key binds.
- Esc cancels only while a dictation is under way, now also with the pill off
  (it follows a tiny `softly-session` layer instead of the pill's).
- Much lighter settings panel: the glow shader no longer branches on plain
  uniforms, which made radeonsi rebuild specialised shaders every frame
  (about 1.6 CPU cores while the panel was open, now about 0.2).

- New settings panel, "Stage": a live preview of your glow on top, then five
  tabs (Glow, Pill, Voice, Words, Recent). The Glow tab is a gallery where
  every look plays live. Press E, or Expand, for a wide window with a tuning
  sidebar (strength, reach, colour, texture, which edges glow) and a large
  gallery with search and categories; Compact (or E) brings the card back.
  Arrows browse the looks, Enter keeps one, 1–5 jump between tabs. Look names
  are set in Instrument Serif (bundled, SIL OFL; see THIRD_PARTY_NOTICES.md).

- New: the pill is optional (Pill tab › Show pill); with it off,
  the recording glow and sounds alone show that Softly is listening.
- New: recording glow. While you dictate, light rises inside the focused
  window (or every window on that screen) and swells with your voice. 51
  looks: haze, textures, ASCII and symbol type, ASCII FX (adapted from
  ascii-diorama, MIT; see THIRD_PARTY_NOTICES.md), patterns and shapes, and
  particles. Pick one on the panel's Glow tab, paste one copied from the Glow
  Lab (https://denonmaryland.github.io/softly/glow-lab/), or switch the glow
  off there. The shader is `glow/glow.frag`; rebuild `glow.frag.qsb` with
  `glow/build-shader.sh` after editing it.
- New, and a change to what Softly does with the microphone: the glow also
  follows Superwhisper when Omarchy's dictation keys run it. For Softly's own
  dictations nothing changes (the level still comes from Voxtype's meter).
  For Superwhisper's, with the glow on and the dictation keys handed to
  Omarchy, `bin/softly-glow-watch` opens the microphone a second time while
  Superwhisper records, through PipeWire's `pw-record`, and reduces the sound
  to a loudness number in memory. No audio is written, kept or sent. The
  stream closes when Superwhisper stops or can't be reached and when the
  helper is stopped or killed. Before 0.6.0 Softly never opened the
  microphone itself; switching the glow off, or keeping the dictation keys
  with Softly, keeps it that way. See "A second microphone stream" in the
  README.

- Setup explains when Voxtype's own overlay still needs disabling, so it
  does not appear alongside Softly's pill. Disabling it is already part of
  Set up Softly.
- Report a failed Voxtype restart during setup instead of silently
  continuing with settings the running daemon may not have loaded.

## 0.5.1

- Setup and removal keep `hyprland.lua`'s own permissions when they edit it
  (a private 0600 file stays private), and write through a private temporary
  file. Thanks to the Omarchy plugin marketplace review.
- Copying a recent dictation hands the text to `wl-copy` on stdin instead of
  its command line, so other local accounts can't read it from the process
  list.

## 0.5.0

- Ready for Omarchy 4.5, which binds Alt + Space and holding Right Alt to
  its own dictation. Softly stays in charge by default and switches those
  keys off, so Right Alt no longer starts Voxtype twice and a tap no longer
  stops the recording straight away. Omarchy 4.0.x works as before.
- New on Omarchy 4.5: Key, language & pill › Dictation keys. Pick
  Omarchy dictation to hand the keys to Omarchy's own setup (Voxtype or
  Superwhisper, chosen under Setup › Defaults › Dictation); Softly then binds
  no key. Pick Softly to take them back. Hidden on Omarchy 4.0.
- Picking F9 also takes over the F9 dictation key the Omarchy 4.5 update
  keeps for people who already dictated, and picking Super + Ctrl + X does
  the same for that key.
- Clearer help when Voxtype is missing: where to install it on Omarchy 4.0
  and on 4.5, where a fresh install defaults to Superwhisper.
- After updating, the popover offers Apply once: it rewrites softly.lua
  with the Omarchy 4.5 rules (Voxtype restarts and Hyprland reloads).

## 0.4.2

- No changes to the plugin. 0.4.1's Mac build failed on the release
  toolchain; this version ships the same changes: on the Mac, Parakeet now
  listens for your vocabulary words.

## 0.4.1

- No changes to the plugin; this version keeps it in step with the Mac and
  Windows apps. On the Mac, Parakeet now listens for your vocabulary words.

## 0.4.0

- A redesigned popover. The main page holds what you reach for: status,
  the speech model, the three switches and recent dictations. Words & fixes
  and Key, language & pill each get their own page, so the popover no longer
  runs past the bottom of the screen. Esc goes back a page, then closes.
- Vocabulary shows as chips you can remove with ×.
- The Mac and Windows apps get a new window to match: Home, Speech, Words,
  Shortcut, Look and About, with a real microphone picker.

## 0.3.0

- Pick your speech model in the popover: Fast, Balanced (the default),
  Accurate (Whisper large-v3-turbo) or Parakeet (NVIDIA Parakeet TDT v3
  through Voxtype's ONNX build, fast on the CPU). Models download in the
  background and the current one keeps working until the new one is ready.
- Pick your language: English, detect automatically, or one of 15 others.
- Fixes: "when Softly hears this, type that" rules, such as cloud code →
  Claude Code. Leave the right side empty to drop a word like "um".
- Say "submit" to send (off by default): end a dictation with "submit" and
  Softly presses Enter after pasting.
- Long dictations are transcribed while you talk, so stopping only leaves the
  last few seconds to do.
- The popover scrolls when it is taller than the screen.
- Press Set up Softly in the popover once after updating: it installs the
  new fix helper and the Voxtype settings that go with it.
- The Mac and Windows apps get the same features, plus a recent dictations
  menu.

## 0.2.12

- No changes to the plugin; this version keeps it in step with the Mac and
  Windows apps.

## 0.2.11

- Saying nothing types nothing. Whisper turns near-silence into lines like
  "Thanks for watching!"; a transcript that is only one of those is now
  dropped and the clipboard left as it was. The same words inside real
  speech are kept. The Mac and Windows apps get the same rule. Press Set up
  Softly in the popover once after updating to install the new paste helper.

## 0.2.10

- Dictation pastes into Herdr. Herdr's terminal panes ignored the Ctrl+V
  Softly sent (Codex read it as "paste an image"); Herdr now gets its own
  Ctrl+Shift+V. After updating, press Set up Softly in the popover once so
  the new paste helper is installed.

## 0.2.9

- No changes to the plugin; this version keeps it in step with the Mac and
  Windows apps.

## 0.2.8

- Pick your dictation key in the popover: Dictation key → Change offers F9,
  Right Alt, Right Ctrl, Right Super, F8, F10, F11 and F12. Switching
  rewrites Softly's Hyprland binding straight away. The Mac and Windows
  apps get a Change button that records the next key you press.

## 0.2.7

- A lone modifier works as the dictation key: set the hotkey to Alt_R
  (Right Alt), Super_R, Control_R or Shift_R and tap or hold it like F9.
  The popover names it as "Right Alt" and so on.

## 0.2.6

- New "Tap to start and stop" switch in the popover, on by default. Turn
  it off for hold-only: hold the key while you talk and let go to finish.
  The Mac and Windows apps get the same switch in Preferences.

## 0.2.5

- The pill still follows your Omarchy theme. For anyone who wants a fixed
  look, "Pill style" in the popover has a Change link with eleven styles
  (seven dark, three light, and Midnight); pick Omarchy to follow the
  theme again. The Mac and Windows apps get the same styles in Preferences.

## 0.2.4

- One tap starts hands-free dictation and the next tap finishes it; no
  more double-tap. Holding the key for half a second or longer still
  works as push-to-talk and finishes on release.

## 0.2.3

- No plugin changes; the version follows the Windows app, which now
  responds to the key immediately on a busy PC.

## 0.2.2

- No plugin changes; the version follows the Windows app, which now adds
  itself to the Start menu.

## 0.2.1

- No plugin changes; the version follows the Mac and Windows apps, which
  now keep their macOS permissions across updates.

## 0.2.0

- Popover wording: the vocabulary and status lines name Softly rather than
  the model. No behaviour change.

## 0.1.0

- First public release: the pill, the bar popover (sounds, recent
  transcripts, vocabulary, status, preview), consent-based Set up and Remove,
  a configurable dictation key, and update checks through
  `omarchy plugin update`.
