import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import QtQuick.Effects
import qs.Commons as Commons
import "Controller.js" as Keys
import "Themes.js" as Themes
import "glow"
import "glow/Looks.js" as Looks

Item {
    id: root
    property var controller: Keys.createController()
    property string daemon: "idle"
    property string displayState: "recording"
    property bool locked: false
    property bool held: false
    property bool showing: false
    // The pill is on screen (or still leaving it).
    readonly property bool pillLive: showing || departure.running || presence > 0.002
    property var selectedScreen: Quickshell.screens[0]
    property var commands: []
    property real rms: 0
    property real envelope: 0
    property var levels: Array(19).fill(0)
    property var shown: Array(19).fill(0)
    property real phase: 0
    property real presence: 0
    property real surfaceOpacity: 0
    property real contentPresence: 0
    // Independent state weights keep waveform, light and labels continuous.
    // While hidden they snap, so a new session never replays the last ending.
    property real processingMix: displayState === "transcribing" ? 1 : 0
    property real completionMix: displayState === "complete" ? 1 : 0
    Behavior on processingMix { enabled: root.pillLive; NumberAnimation { duration: 180; easing.type: Easing.InOutCubic } }
    Behavior on completionMix { enabled: root.pillLive; NumberAnimation { duration: 180; easing.type: Easing.InOutCubic } }
    // Status glyph: three round-capped lines in a 14-unit box; unused lines
    // collapse to the centre so any shape morphs into any other.
    readonly property var glyphShapes: ({
        none: [[7, 7, 7, 7, 0], [7, 7, 7, 7, 0], [7, 7, 7, 7, 0]],
        more: [[2.5, 7, 2.5, 7, 1], [7, 7, 7, 7, 1], [11.5, 7, 11.5, 7, 1]],
        check: [[2.5, 7.5, 5.5, 10.5, 1], [5.5, 10.5, 11.5, 3.5, 1], [7, 7, 7, 7, 0]],
        cross: [[3, 3, 11, 11, 1], [7, 7, 7, 7, 0], [11, 3, 3, 11, 1]]
    })
    component Morph: NumberAnimation { duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.19, 1, 0.22, 1, 1, 1] }
    function ramp(a, b, t) {
        const x = Math.max(0, Math.min(1, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }
    property bool outputReady: false
    property bool silentCycle: false
    property bool soundsEnabled: true
    property bool pauseMediaEnabled: true
    // Pill style id from Themes.js; "omarchy" follows the desktop theme.
    property string pillTheme: "omarchy"
    // "Tap to start and stop"; off is hold-only.
    property bool tapToStart: true
    readonly property var themeColors: Themes.named(pillTheme)
    // Shared with the bar popover (Panel.qml); edits there apply live.
    readonly property string settingsPath: ((Quickshell.env("XDG_CONFIG_HOME") || "").startsWith("/") ? Quickshell.env("XDG_CONFIG_HOME") : Quickshell.env("HOME") + "/.config") + "/omarchy/softly.json"
    // Recording glow (glow/Glow.qml): on unless turned off in the panel.
    property var glowConfig: ({})
    // "Shuffle" in the Glow tab: a different look, at random, every dictation.
    property bool glowShuffle: false
    property string shuffleLook: ""
    readonly property var glowActive: glowShuffle && shuffleLook && !previewing
        ? ({ enabled: glowConfig.enabled, style: glowConfig.style, look: shuffleLook, overrides: shuffleScale(shuffleLook) })
        : glowConfig
    // A look you tuned softer (or stronger) sets the level for shuffled ones:
    // each keeps its own character at the same share of its strength and reach.
    function shuffleScale(id) {
        const mine = Looks.LOOKS[glowConfig.look], next = Looks.LOOKS[id], o = glowConfig.overrides || {}
        if (!mine || !next) return {}
        const out = {}
        for (const key of ["strength", "reach"]) {
            if (typeof o[key] !== "number" || !(mine[key] > 0)) continue
            out[key] = Math.max(0, Math.min(2, next[key] * o[key] / mine[key]))
        }
        return out
    }
    // Whether the current shuffle look has been on screen since it was picked.
    property bool shuffleShown: false
    // Shows the glow as a dictation would, without recording (IPC glowTest).
    property bool glowTest: false
    function pickShuffle() {
        shuffleShown = false
        if (!glowShuffle) return
        const all = Looks.ORDER
        if (!all.length) return
        const current = shuffleLook || glowConfig.look || ""
        let next = current
        while (all.length > 1 && next === current) next = all[Math.floor(Math.random() * all.length)]
        shuffleLook = next
    }
    // The pill is optional: off, dictation still runs, sounds still play and
    // the glow alone shows that Softly is listening.
    property bool pillEnabled: true
    property bool glowEnabled: true
    property string dictationMode: "softly"
    // "glow" lights the window; "rim" draws a thin ink line round the screen.
    property string glowStyle: "glow"

    // Solid Glass (optional): when ~/.local/state/omarchy-solid-glass/tokens.json
    // says the material is on, the pill is drawn as a flat glass capsule with
    // the material's own colours. Without that file Softly looks as it always did.
    property var sg: ({})
    readonly property bool glass: sg.enabled === true
    readonly property bool glassLight: sg.mode === "light"
    function tok(name, fallback) { return typeof sg[name] === "string" && sg[name] !== "" ? sg[name] : fallback }
    FileView {
        path: Quickshell.env("HOME") + "/.local/state/omarchy-solid-glass/tokens.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { const t = JSON.parse(text()); root.sg = t && t.version === 1 ? t : ({}) } catch (e) { root.sg = ({}) } }
        onLoadFailed: root.sg = ({})
    }
    // The key Softly's Hyprland module binds (first line of softly.lua), for the
    // pill's "Tap Right Alt to finish" line.
    property string hotkey: ""
    readonly property string hotkeyLabel: ({ "Alt_R": "Right Alt", "Alt_L": "Left Alt", "Super_R": "Right Super", "Control_R": "Right Ctrl", "Shift_R": "Right Shift" })[hotkey] || hotkey
    FileView {
        path: ((Quickshell.env("XDG_CONFIG_HOME") || "").startsWith("/") ? Quickshell.env("XDG_CONFIG_HOME") : Quickshell.env("HOME") + "/.config") + "/hypr/softly.lua"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { const m = /^-- softly-hotkey: (.+)$/m.exec(text()); root.hotkey = m ? m[1].trim() : "" }
        onLoadFailed: root.hotkey = ""
    }
    // Who records: Voxtype, or Softly's own engine (the Instant model). Both
    // take the same start/stop/cancel and write the same states to a file.
    property string engine: "voxtype"
    readonly property string speechBin: ((Quickshell.env("XDG_DATA_HOME") || "").startsWith("/") ? Quickshell.env("XDG_DATA_HOME") : Quickshell.env("HOME") + "/.local/share") + "/softly/speech/softly-speech.mjs"
    function applySettings(text) {
        try {
            const s = JSON.parse(text)
            root.soundsEnabled = s.sounds !== false
            root.pauseMediaEnabled = s.pauseMedia !== false
            root.tapToStart = s.tapToStart !== false
            root.pillTheme = typeof s.pillTheme === "string" ? s.pillTheme : "omarchy"
            root.pillEnabled = s.pill !== false
            const g = s.glow && typeof s.glow === "object" ? s.glow : {}
            root.glowEnabled = g.enabled !== false
            root.glowConfig = g
            root.glowShuffle = g.shuffle === true
            if (root.glowShuffle && !root.shuffleLook) root.pickShuffle()
            root.glowStyle = g.style === "rim" ? "rim" : "glow"
            root.dictationMode = s.dictationMode === "omarchy" ? "omarchy" : "softly"
            root.engine = s.engine === "softly" ? "softly" : "voxtype"
        } catch (e) {}
    }
    // When Omarchy's keys run another dictation app, a helper reports when it
    // listens and the voice level, so the glow follows that app too.
    property string omarchyBackend: ""
    FileView {
        path: ((Quickshell.env("XDG_CONFIG_HOME") || "").startsWith("/") ? Quickshell.env("XDG_CONFIG_HOME") : Quickshell.env("HOME") + "/.config") + "/omarchy/defaults/dictation"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.omarchyBackend = (text().trim().split("\n")[0] || "")
        onLoadFailed: root.omarchyBackend = ""
    }
    readonly property bool watchOther: glowEnabled && dictationMode === "omarchy" && omarchyBackend === "superwhisper"
    property bool otherRecording: false
    property real otherRms: 0
    Process {
        id: otherWatch
        command: [Qt.resolvedUrl("bin/softly-glow-watch").toString().replace("file://", ""), root.omarchyBackend]
        running: root.watchOther
        stdout: SplitParser {
            onRead: data => {
                try {
                    const m = JSON.parse(data)
                    if (typeof m.recording === "boolean") { root.otherRecording = m.recording; if (!m.recording) root.otherRms = 0 }
                    if (typeof m.rms === "number") root.otherRms = Math.max(0, Math.min(1, m.rms))
                } catch (e) {}
            }
        }
        onExited: { root.otherRecording = false; root.otherRms = 0; if (root.watchOther) otherRestart.restart() }
    }
    Timer { id: otherRestart; interval: 2000; onTriggered: if (root.watchOther) otherWatch.running = true }
    readonly property bool ownListening: recording || (previewing && displayState === "preview")
    // The glow, the pill and the start sound all begin on the key press itself;
    // Voxtype confirms ~170 ms later. If it never does, they let go after two
    // seconds. Shared ease-out curve (see glow/Glow.qml) for every entrance.
    readonly property var easeOut: [0.23, 1, 0.32, 1, 1, 1]
    property bool starting: false
    property double pressedAt: 0
    function beginSession() {
        if (showing || previewing) return
        silentCycle = false; selectScreen(); startedAt = Date.now(); elapsed = 0; envelope = 0
        levels = Array(19).fill(0); shown = Array(19).fill(0); outputReady = false
        idleSettle.stop(); completionHold.stop()
        displayState = "recording"
        showing = true
    }
    Timer { id: startingTimeout; interval: 2000; onTriggered: { root.starting = false; if (root.daemon === "idle" && root.showing && !root.previewing) root.showing = false } }
    Glow {
        id: glowItem
        enabled: root.glowEnabled
        active: root.ownListening || root.starting || root.otherRecording || root.glowTest
        rms: root.ownListening ? root.rms : root.otherRms
        config: root.glowActive
        style: root.glowStyle
        // Shuffle: the next look is picked the moment a dictation's glow has
        // faded out (0.4 s), or when the next dictation starts while what is
        // left of it is too faint to see a swap, so quick dictations in a row
        // each get their own look.
        onActiveChanged: {
            if (!glowItem.active) return
            if (root.shuffleShown && glowItem.presence < 0.25 && !root.previewing) root.pickShuffle()
            root.shuffleShown = true
        }
        onPresenceChanged: if (glowItem.presence <= 0.001 && !glowItem.active && root.shuffleShown && !root.previewing) root.pickShuffle()
        ink: root.glass ? root.tok("primary", "#ebebeb") : Commons.Color.foreground
    }
    FileView {
        path: root.settingsPath
        watchChanges: true
        printErrors: false
        onLoaded: root.applySettings(text())
        onFileChanged: reload()
    }
    // The surface leads the content. All animations resume from their current
    // values if dismissed/reopened; never reset an in-flight reveal to zero.
    // System feedback uses bounded easing, without overshoot or text squashing.
    onShowingChanged: {
        if (showing) {
            departure.stop()
            arrival.restart()
            closeCued = false
            if (!silentCycle) playCue("open")
        } else {
            arrival.stop()
            departure.restart()
            // Normally already played on the key press that ended listening.
            if (!silentCycle && !closeCued) playCue("close")
            closeCued = false
        }
    }
    ParallelAnimation {
        id: arrival
        NumberAnimation { target: root; property: "presence"; to: 1; duration: 240; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
        NumberAnimation { target: root; property: "surfaceOpacity"; to: 1; duration: 160; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
        SequentialAnimation {
            PauseAnimation { duration: 30 }
            NumberAnimation { target: root; property: "contentPresence"; to: 1; duration: 180; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
        }
    }
    // Motion still builds with ease-in; the fades are spread evenly so the
    // surface dissolves instead of popping off in the last frames.
    ParallelAnimation {
        id: departure
        NumberAnimation { target: root; property: "presence"; to: 0; duration: 160; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
        NumberAnimation { target: root; property: "surfaceOpacity"; to: 0; duration: 150; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
        NumberAnimation { target: root; property: "contentPresence"; to: 0; duration: 100; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
    }
    // Music and videos pause while you talk (any MPRIS player: Spotify,
    // browsers, mpv) and pick up again when you stop. Only what Softly paused
    // resumes, so something you had paused yourself stays paused.
    // Apps with no media controls (Ladybird, for one) cannot be paused from
    // outside: bin/softly-media mutes their sound instead and unmutes it after.
    property var pausedPlayers: []
    property bool mediaHeld: false
    property string mediaNext: ""
    function muteStreams(on) {
        mediaNext = on ? "mute" : "unmute"
        runMedia()
    }
    function runMedia() {
        if (mediaProc.running || !mediaNext) return
        mediaProc.command = [Qt.resolvedUrl("bin/softly-media").toString().replace("file://", ""), mediaNext]
        mediaNext = ""
        mediaProc.running = true
    }
    Process { id: mediaProc; onExited: root.runMedia() }
    // After an update, brings an installed Instant engine up to date (its code,
    // the cleanup model) in the background; a no-op when it already is.
    Process {
        id: refreshEngine
        command: ["/usr/bin/python", Qt.resolvedUrl("helpers/control.py").toString().replace("file://", ""), "refresh-engine"]
        Component.onCompleted: running = true
    }
    function pauseMedia() {
        if (!pauseMediaEnabled || mediaHeld) return
        mediaHeld = true
        muteStreams(true)
        const paused = []
        for (const player of (Mpris.players ? Mpris.players.values : [])) {
            if (!player || !player.isPlaying) continue
            if (player.canPause) player.pause()
            else if (player.canTogglePlaying) player.togglePlaying()
            else continue
            paused.push(player)
        }
        pausedPlayers = paused
    }
    function resumeMedia() {
        if (!mediaHeld) return
        mediaHeld = false
        muteStreams(false)
        const paused = pausedPlayers
        pausedPlayers = []
        for (const player of paused) {
            try { if (player && !player.isPlaying && player.canPlay) player.play() } catch (e) {}
        }
    }

    // The closing sound belongs to the key press that stops listening, not to
    // the pill leaving: that waits for the transcript, the paste and the ✓,
    // which put the sound half a second or more after the press.
    property bool closeCued: false
    function cueClose() {
        if (closeCued || silentCycle || !showing) return
        closeCued = true
        playCue("close")
    }
    function playCue(which) {
        // One player per sound, so a quick stop is not swallowed by a start sound still playing.
        const player = which === "open" ? openCue : closeCue
        if (!soundsEnabled || player.running) return
        player.command = ["pw-play", Qt.resolvedUrl("sounds/" + which + ".wav").toString().replace("file://", "")]
        player.running = true
    }
    Process { id: openCue }
    Process { id: closeCue }
    Timer {
        id: idleSettle; interval: 75
        onTriggered: {
            if (root.outputReady) {
                root.displayState = "complete"
                completionHold.restart()
            } else root.showing = false
        }
    }
    Timer { id: completionHold; interval: 450; onTriggered: root.showing = false }
    property double startedAt: 0
    property int elapsed: 0
    property bool previewing: false
    readonly property bool recording: daemon === "recording" || daemon === "streaming"
    readonly property color background: themeColors.background || Commons.Color.background
    readonly property color foreground: themeColors.foreground || Commons.Color.foreground
    readonly property color accent: themeColors.accent || Commons.Color.accent
    readonly property bool lightTheme: background.hslLightness > 0.5
    // Backlit groove: the accent glow under the waveform replaces the old status dot.
    readonly property real glowTarget: displayState === "transcribing" ? 0 : (displayState === "complete" ? 0.55 : 1)
    property real glow: glowTarget
    Behavior on glow { enabled: root.pillLive; NumberAnimation { duration: 220; easing.type: Easing.InOutCubic } }
    readonly property color floor: lightTheme ? Qt.darker(background, 1.12) : Qt.darker(background, 1.5)
    readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR") + (engine === "softly" ? "/softly-speech" : "/voxtype")

    function selectScreen() {
        const name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
        for (let s of Quickshell.screens) if (s.name === name) { selectedScreen = s; return }
        selectedScreen = Quickshell.screens[0]
    }
    function handle(event) {
        controller.tapToStart = tapToStart
        const actions = controller.send(event, Date.now(), daemon)
        locked = controller.locked
        held = controller.held
        if (actions.indexOf("start") >= 0) { pressedAt = Date.now(); starting = true; startingTimeout.restart(); pauseMedia(); beginSession() }
        if (actions.indexOf("stop") >= 0 || actions.indexOf("cancel") >= 0) { cueClose(); resumeMedia() }
        if (event === "reset" || actions.indexOf("stop") >= 0 || actions.indexOf("cancel") >= 0) {
            // A start that Voxtype never confirmed (or refused) leaves gracefully.
            if (starting && daemon === "idle" && showing && !previewing) idleSettle.restart()
            starting = false; startingTimeout.stop()
        }
        for (let action of actions) { commands = commands.concat([action]); nextCommand() }
    }
    function nextCommand() {
        if (worker.running || !commands.length) return
        const action = commands[0]
        commands = commands.slice(1)
        worker.command = engine === "softly" ? [speechBin, "record", action] : ["voxtype", "record", action]
        worker.running = true
    }
    function updateState(next) {
        const previous = daemon
        daemon = next
        // However listening ended (a refused start, a watchdog, a script), nothing stays paused.
        if (next === "idle" && !starting) resumeMedia()
        if (next !== "idle") {
            if (previewing) stopPreview()
            displayState = next
            // Already shown on the key press (beginSession); don't restart its clock.
            // Started outside Softly's key (Omarchy's dictation keys, a script): media pauses here too.
            if (previous === "idle" && !starting) pauseMedia()
            if (previous === "idle" && !starting) { silentCycle = false; selectScreen(); startedAt = Date.now(); elapsed = 0; envelope = 0; levels = Array(19).fill(0); shown = Array(19).fill(0); outputReady = false; idleSettle.stop(); completionHold.stop() }
            showing = true
        } else if (!previewing && showing) idleSettle.restart()
        if (next === "idle" || next === "transcribing") {
            rms = 0
            handle("reset")
        }
    }
    Process {
        id: worker
        onExited: (code, status) => {
            if (code !== 0) { root.handle("reset"); console.warn("Softly:", root.engine, "command failed", code) }
            Qt.callLater(root.nextCommand)
        }
    }
    FileView {
        path: root.runtime + "/state"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.updateState(text().trim() || "idle")
        onLoadFailed: root.updateState("idle")
    }
    Process {
        id: audio
        command: root.engine === "softly" ? [root.speechBin, "levels"] : ["voxtype-audio-bridge"]
        running: root.recording
        stdout: SplitParser {
            onRead: data => {
                try {
                    const frame = JSON.parse(data)
                    if (typeof frame.rms === "number") root.rms = Math.max(0, Math.min(1, frame.rms))
                } catch (e) {}
            }
        }
        onExited: { root.rms = 0; if (root.recording) reconnect.restart() }
    }
    Timer { id: reconnect; interval: 1000; onTriggered: { if (root.recording) audio.running = true } }
    Timer {
        interval: 40; repeat: true; running: root.showing
        onTriggered: {
            // Preview fakes a speech-like level so the look can be checked without the mic.
            if (root.previewing) root.rms = 0.004 + 0.09 * Math.pow(Math.abs(Math.sin(root.phase * 3.1) * Math.sin(root.phase * 0.7 + 0.6)), 1.2) * Math.random()
            // RMS-driven, compressed and smoothed; never changes capture gain.
            const target = Math.min(1, Math.sqrt(root.rms) * 2.2)
            root.envelope += (target - root.envelope) * (target > root.envelope ? 0.5 : 0.2)
            const live = root.displayState === "transcribing" ? 0 : root.envelope * (0.55 + 0.45 * Math.random())
            root.levels = [live].concat(root.levels.slice(0, root.levels.length - 1))
            if (root.recording || root.previewing) root.elapsed = Math.floor((Date.now() - root.startedAt) / 1000)
        }
    }
    FrameAnimation {
        running: root.pillLive
        onTriggered: {
            root.phase += frameTime
            const k = 1 - Math.exp(-frameTime * 22)
            root.shown = root.shown.map((v, i) => v + (root.levels[i] - v) * k)
        }
    }

    function clock(s) { return Math.floor(s / 60) + ":" + (s % 60).toString().padStart(2, "0") }
    function stopPreview() {
        previewExpiry.stop(); previewProcessing.stop(); previewComplete.stop()
        previewing = false; rms = 0
    }
    function cancelNow() {
        root.outputReady = false; completionHold.stop(); idleSettle.stop()
        if (root.previewing) { root.stopPreview(); root.showing = false }
        else if (root.daemon === "idle") root.showing = false
        else root.handle("cancel")
    }

    // The dictation key reaches Softly as a Hyprland global shortcut
    // (hl.dsp.global("softly:press") in ~/.config/hypr/softly.lua): no process
    // per keypress, unlike the IPC calls below, which stay for scripts.
    GlobalShortcut { appid: "softly"; name: "press"; description: "Softly: start or stop dictation (tap) or hold to talk"; onPressed: root.handle("press") }
    // softly:release sits on a { release = true } bind, which Hyprland sends as
    // the shortcut's *released* event; listen for both so a key-up is never
    // missed (a missed one left the controller "held", ignoring every press).
    // A second release is a no-op in Controller.js.
    GlobalShortcut { appid: "softly"; name: "release"; description: "Softly: key released"; onPressed: root.handle("release"); onReleased: root.handle("release") }
    GlobalShortcut { appid: "softly"; name: "toggle"; description: "Softly: start or stop dictation"; onPressed: root.handle("toggle") }
    GlobalShortcut { appid: "softly"; name: "cancel"; description: "Softly: cancel dictation"; onPressed: root.cancelNow() }

    // A 1×1 invisible layer that exists exactly while a dictation is under way;
    // softly.lua binds Esc (cancel) while it is open, pill or no pill.
    PanelWindow {
        visible: root.showing
        anchors { top: true; left: true }
        implicitWidth: 1; implicitHeight: 1
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "softly-session"
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region {}
    }

    IpcHandler {
        target: "io.github.denonmaryland.softly"
        function press(): void { root.handle("press") }
        function release(): void { root.handle("release") }
        function toggle(): void { root.handle("toggle") }
        // What dictation does to music and videos, without recording; returns how many players it holds.
        function pauseMedia(): int { root.pauseMedia(); return root.pausedPlayers.length }
        function mediaHeld(): bool { return root.mediaHeld }
        // Shuffle's next look, as a dictation's end would pick it.
        function nextLook(): string { root.pickShuffle(); return root.shuffleLook }
        function shuffleLook(): string { return root.glowShuffle ? root.shuffleLook : "" }
        function glowTest(on: bool): string { root.glowTest = on; return root.glowActive.look || "" }
        function glowActive(): string { return JSON.stringify(root.glowActive) }
        function resumeMedia(): void { root.resumeMedia() }
        function cancel(): void { root.cancelNow() }
        // Called only after the output helper has retained a new clipboard transcript.
        function complete(): void {
            if (root.previewing || !root.showing) return
            root.outputReady = true
            if (root.daemon === "idle") idleSettle.restart()
        }
        // Silent simulated cycle: never activates the microphone or inserts text.
        function preview(): void {
            if (root.daemon !== "idle") return
            root.silentCycle = true; root.previewing = true; root.selectScreen(); root.displayState = "preview"
            root.startedAt = Date.now(); root.elapsed = 0; root.envelope = 0
            root.levels = Array(19).fill(0); root.shown = Array(19).fill(0)
            root.showing = true; previewExpiry.restart(); previewProcessing.restart(); previewComplete.restart()
        }
        function inspect(): string {
            return JSON.stringify({daemon: root.daemon, locked: root.locked, held: root.held,
                showing: root.showing, displayState: root.displayState, presence: root.presence,
                surfaceOpacity: root.surfaceOpacity, contentPresence: root.contentPresence,
                processingMix: root.processingMix, completionMix: root.completionMix, glyph: glyph.shape,
                previewing: root.previewing, panelVisible: root.pillLive, starting: root.starting, pressedAt: root.pressedAt, glowOnset: glowItem.onset, soundsEnabled: root.soundsEnabled, tapToStart: root.tapToStart, pillTheme: root.pillTheme, elapsed: root.elapsed, rms: root.rms,
                background: root.background.toString(), accent: root.accent.toString(),
                glowEnabled: root.glowEnabled, glowStyle: root.glowStyle, glass: root.glass, glowLook: root.glowActive.look || "milk", glowShuffle: root.glowShuffle, otherBackend: root.watchOther ? root.omarchyBackend : "", otherRecording: root.otherRecording})
        }
    }
    Timer { id: previewProcessing; interval: 3200; onTriggered: { if (root.previewing) root.displayState = "transcribing" } }
    Timer { id: previewComplete; interval: 4600; onTriggered: { if (root.previewing) root.displayState = "complete" } }
    Timer { id: previewExpiry; interval: 5200; onTriggered: { root.rms = 0; if (root.daemon === "idle") root.showing = false; root.previewing = false } }
    PanelWindow {
        id: panel
        screen: root.selectedScreen
        // Mapped for as long as the pill is on, empty and click-through while
        // idle: a fresh surface (and Hyprland's layer fade) made every start stutter.
        visible: root.pillEnabled
        anchors { bottom: true }
        margins { bottom: root.glass ? 30 : 14 }
        implicitWidth: root.glass ? 300 : 189
        implicitHeight: root.glass ? 104 : 64
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "softly"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        Region { id: clockRegion; item: root.glass ? glassClose : clockArea }
        Region { id: noRegion }
        mask: root.pillLive ? clockRegion : noRegion
        Item {
            id: motionSurface
            visible: !root.glass
            width: 189; height: 64
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 4 * (1 - root.presence)
            // Composite in a padded item to keep the original capsule size
            // and all shadows while applying opacity once to the whole surface.
            opacity: root.surfaceOpacity
            layer.enabled: true
            layer.smooth: true
            transform: Scale {
                origin.x: 94.5; origin.y: 32
                xScale: 0.96 + 0.04 * root.presence
                yScale: xScale
            }
            Item {
                id: pebble
                width: 153; height: 32.3
                anchors.centerIn: parent
                // Lifted: a tight contact shadow plus a soft ambient one.
                RectangularShadow {
                    anchors.fill: parent
                    offset: Qt.vector2d(0, 7)
                    radius: 16.15; blur: 15; spread: -5
                    color: Qt.rgba(0, 0, 0, root.lightTheme ? 0.18 : 0.6)
                }
                RectangularShadow {
                    anchors.fill: parent
                    offset: Qt.vector2d(0, 1)
                    radius: 16.15; blur: 1.5
                    color: Qt.rgba(0, 0, 0, root.lightTheme ? 0.14 : 0.4)
                }
                Rectangle {
                    anchors.fill: parent; anchors.margins: -1
                    radius: height / 2
                    color: Qt.rgba(0, 0, 0, root.lightTheme ? 0.14 : 0.55)
                }
                // Lit chamfer: the dark lower lip and lit upper lip peek out 1 px around the face.
                Rectangle {
                    anchors.fill: parent; radius: height / 2
                    color: Qt.tint(Qt.darker(root.background, 1.1), Qt.rgba(0, 0, 0, root.lightTheme ? 0.12 : 0.45))
                }
                Rectangle {
                    width: parent.width; height: parent.height - 1; radius: height / 2
                    color: Qt.tint(Qt.lighter(root.background, 1.13), Qt.rgba(1, 0.98, 0.92, root.lightTheme ? 0.6 : 0.18))
                }
                Rectangle {
                    y: 1; width: parent.width; height: parent.height - 2; radius: height / 2
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.lighter(root.background, root.lightTheme ? 1.03 : 1.13) }
                        GradientStop { position: 0.5; color: root.background }
                        GradientStop { position: 1; color: Qt.darker(root.background, 1.1) }
                    }
                }
                Item {
                    id: groove
                    opacity: root.contentPresence
                    x: 5.25; width: 107; height: 22
                    anchors.verticalCenter: parent.verticalCenter
                    // Lower lip catches the backlight; the upper edge falls into shadow.
                    Rectangle {
                        anchors.fill: parent; radius: height / 2
                        color: Qt.tint(root.floor, Qt.alpha(root.accent, 0.12 + 0.1 * root.glow))
                    }
                    Rectangle {
                        width: parent.width; height: parent.height - 1; radius: height / 2
                        color: Qt.darker(root.floor, root.lightTheme ? 1.15 : 1.6)
                    }
                    Rectangle {
                        id: grooveFloor
                        y: 1.25; width: parent.width; height: parent.height - 2.25; radius: height / 2
                        color: root.floor
                    }
                    Rectangle {
                        anchors.fill: grooveFloor; radius: height / 2
                        opacity: root.glow * (0.82 + 0.18 * root.envelope)
                        // The backlight blooms from the centre as the content arrives.
                        transform: Scale {
                            origin.x: grooveFloor.width / 2
                            xScale: 0.55 + 0.45 * root.contentPresence
                        }
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.alpha(root.accent, 0) }
                            GradientStop { position: 0.22; color: Qt.alpha(root.accent, 0.08) }
                            GradientStop { position: 0.5; color: Qt.alpha(root.accent, 0.3) }
                            GradientStop { position: 0.78; color: Qt.alpha(root.accent, 0.08) }
                            GradientStop { position: 1; color: Qt.alpha(root.accent, 0) }
                        }
                    }
                    // Inner shadow under the top edge keeps the glow low in the cut.
                    Rectangle {
                        anchors.fill: grooveFloor; radius: height / 2
                        gradient: Gradient {
                            GradientStop { position: 0; color: Qt.alpha(Qt.darker(root.floor, 1.4), 0.8) }
                            GradientStop { position: 0.45; color: Qt.alpha(root.floor, 0) }
                        }
                    }
                    Repeater {
                        model: 19
                        Rectangle {
                            required property int index
                            readonly property real fromCentre: Math.abs(index - 9) / 9
                            readonly property real taper: 1 - 0.65 * fromCentre
                            // Centre-out reveal: the outermost bar trails by ~60 ms (≈7 ms per step).
                            readonly property real reveal: Math.max(0, Math.min(1, (root.contentPresence - 0.35 * fromCentre) / 0.65))
                            readonly property real liveActivity: (root.shown[index] || 0) * taper
                            readonly property real processingActivity: 0.15 + 0.32 * (0.5 + 0.5 * Math.sin(root.phase * 6 - index * 0.55))
                            readonly property real activity: (liveActivity * (1 - root.processingMix)
                                + processingActivity * root.processingMix) * (1 - root.completionMix)
                            readonly property real home: 8 + index * 4.917
                            // On completion the waveform gathers into the centre dot.
                            x: home + (52.25 - home) * root.completionMix; width: 2.5
                            height: 2.5 + Math.min(1, activity) * 13
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 1.25
                            color: root.foreground
                            opacity: (0.95 - 0.25 * root.processingMix) * reveal * (1 - root.ramp(0.35, 0.9, root.completionMix))
                        }
                    }
                    Rectangle {
                        opacity: root.ramp(0.3, 0.85, root.completionMix)
                        scale: 0.5 + 0.5 * root.completionMix
                        width: 5; height: 5; radius: 2.5
                        anchors.centerIn: parent
                        color: root.foreground
                    }
                }
                Item {
                    id: clockArea
                    x: 112; width: 41; height: 32.3
                    opacity: root.contentPresence
                    property real hoverMix: clockMouse.containsMouse && root.displayState !== "complete" ? 1 : 0
                    Behavior on hoverMix { enabled: root.pillLive; NumberAnimation { duration: 140; easing.type: Easing.InOutCubic } }
                    // The timer clears before the glyph shows, so text and icon never overlap.
                    readonly property real timerMix: (1 - root.processingMix) * (1 - root.completionMix) * (1 - hoverMix)
                    scale: clockMouse.pressed ? 0.97 : 1
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Text {
                        anchors.centerIn: parent
                        text: root.clock(root.elapsed)
                        color: Qt.alpha(root.foreground, 0.76)
                        font.family: "Adwaita Sans"; font.pixelSize: 11; font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                        opacity: clockArea.timerMix * clockArea.timerMix
                    }
                    // Processing dots stretch into the check, or into × on hover;
                    // exponential ease-out reads as a quick snap with a soft settle.
                    Item {
                        id: glyph
                        readonly property real unit: 0.8
                        readonly property string shape: root.displayState === "complete" ? "check"
                            : clockMouse.containsMouse ? "cross"
                            : root.displayState === "transcribing" ? "more" : "none"
                        width: 14 * unit; height: 14 * unit
                        anchors.centerIn: parent
                        // Composited once so the check's overlapping caps keep even ink.
                        layer.enabled: true
                        layer.smooth: true
                        opacity: (0.76 + 0.24 * clockArea.hoverMix) * Math.max(0, Math.min(1, 1 - 2.5 * clockArea.timerMix))
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                readonly property var target: root.glyphShapes[glyph.shape][index]
                                property real x1: target[0]
                                property real y1: target[1]
                                property real x2: target[2]
                                property real y2: target[3]
                                property real ink: target[4]
                                property real stroke: glyph.shape === "more" ? 2.5 : 1.5
                                Behavior on x1 { enabled: root.pillLive; Morph {} }
                                Behavior on y1 { enabled: root.pillLive; Morph {} }
                                Behavior on x2 { enabled: root.pillLive; Morph {} }
                                Behavior on y2 { enabled: root.pillLive; Morph {} }
                                Behavior on ink { enabled: root.pillLive; Morph {} }
                                Behavior on stroke { enabled: root.pillLive; Morph {} }
                                width: Math.hypot(x2 - x1, y2 - y1) * glyph.unit + stroke
                                height: stroke; radius: stroke / 2
                                x: (x1 + x2) / 2 * glyph.unit - width / 2
                                y: (y1 + y2) / 2 * glyph.unit - height / 2
                                rotation: Math.atan2(y2 - y1, x2 - x1) * 180 / Math.PI
                                antialiasing: true
                                opacity: ink
                                color: root.foreground
                            }
                        }
                    }
                    MouseArea {
                        id: clockMouse
                        anchors.fill: parent; hoverEnabled: true
                        enabled: root.showing && root.contentPresence > 0.9
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.cancelNow()
                    }
                }
            }
        }
        // ---------- Solid Glass pill (Paper "T2 · Dictation on the desktop") ----------
        // A flat capsule: status dot, waveform, mono timer and a round close
        // button, with the key hint under it. The Omarchy style takes the
        // material's colours; a fixed style keeps its own on the same shape.
        Item {
            id: glassSurface
            visible: root.glass
            width: 300; height: 104
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 4 * (1 - root.presence)
            opacity: root.surfaceOpacity
            layer.enabled: visible && root.pillLive
            layer.smooth: true
            transform: Scale {
                origin.x: 150; origin.y: 46
                xScale: 0.96 + 0.04 * root.presence
                yScale: xScale
            }
            readonly property bool own: root.pillTheme === "omarchy"
            readonly property bool light: own ? root.glassLight : root.lightTheme
            readonly property color face: own ? (light ? "#f9fafc" : "#242424") : root.background
            readonly property color ink: own ? root.tok("primary", "#ebebeb") : root.foreground
            readonly property color text: own ? root.tok("foreground", "#fafafa") : root.foreground
            readonly property color soft: Qt.tint(face, Qt.alpha(text, light ? 0.86 : 0.84))
            readonly property color faint: Qt.tint(face, Qt.alpha(text, light ? 0.55 : 0.53))
            readonly property color tone: light ? "#292e38" : "#ffffff"
            readonly property color dot: root.displayState === "complete" ? root.tok("done", "#449df0")
                : own ? root.tok("brand", "#54d2a4") : root.accent
            readonly property string glyphShape: root.displayState === "complete" ? "check"
                : root.displayState === "transcribing" ? "more" : "cross"
            readonly property string keyName: root.hotkeyLabel || "the key"
            readonly property var hint: root.displayState === "preview" ? ["Silent preview", "", ""]
                : root.displayState === "transcribing" ? ["Turning speech into text", "", ""]
                : root.displayState === "complete" ? ["Done", "", ""]
                : root.dictationMode === "omarchy" ? ["Press", "Esc", "to cancel"]
                : root.held && !root.locked ? ["Release", keyName, "to finish"]
                : ["Tap", keyName, "to finish"]

            Item {
                id: glassPill
                x: 27; y: 24
                width: 246; height: 44
                RectangularShadow {
                    anchors.fill: parent
                    offset: Qt.vector2d(0, 18)
                    radius: 22; blur: 44; spread: -14
                    color: glassSurface.light ? "#2e1f2d4c" : "#a6000000"
                }
                RectangularShadow {
                    anchors.fill: parent
                    offset: Qt.vector2d(0, 2)
                    radius: 22; blur: 4
                    color: glassSurface.light ? "#1a1f2d4c" : "#4d000000"
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 22
                    color: glassSurface.face
                    border.width: 1
                    border.color: Qt.alpha(glassSurface.tone, glassSurface.light ? 0.14 : 0.14)
                }
                // The lit top line.
                Rectangle {
                    x: 16; y: 1; width: parent.width - 32; height: 1
                    color: Qt.alpha(glassSurface.light ? "#ffffff" : "#ffffff", glassSurface.light ? 0.9 : 0.12)
                }
                Rectangle {
                    x: 16; width: 7; height: 7; radius: 3.5
                    anchors.verticalCenter: parent.verticalCenter
                    color: glassSurface.dot
                    opacity: root.contentPresence * (root.displayState === "transcribing" ? 0.55 + 0.45 * Math.abs(Math.sin(root.phase * 3)) : 1)
                }
                Item {
                    id: glassWave
                    x: 35; width: 110; height: 24
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: root.contentPresence
                    Repeater {
                        model: 19
                        Rectangle {
                            required property int index
                            readonly property real fromCentre: Math.abs(index - 9) / 9
                            readonly property real taper: 1 - 0.55 * fromCentre
                            readonly property real liveActivity: (root.shown[index] || 0) * taper
                            readonly property real processingActivity: 0.15 + 0.32 * (0.5 + 0.5 * Math.sin(root.phase * 6 - index * 0.55))
                            readonly property real activity: (liveActivity * (1 - root.processingMix)
                                + processingActivity * root.processingMix) * (1 - root.completionMix)
                            readonly property real home: 1 + index * (107 / 18)
                            x: home + (55 - home) * root.completionMix - 1.3
                            width: 2.6
                            height: 3 + Math.min(1, activity) * 21
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 1.3
                            color: glassSurface.ink
                            opacity: (1 - 0.45 * root.processingMix) * (1 - root.ramp(0.35, 0.9, root.completionMix))
                        }
                    }
                }
                Text {
                    x: 157
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: root.contentPresence
                    text: root.clock(root.elapsed)
                    color: root.displayState === "transcribing" ? glassSurface.faint : glassSurface.text
                    font.family: "Geist Mono"; font.pixelSize: 13; font.weight: Font.Medium
                    font.features: { "tnum": 1 }
                }
                // Close: cancels while listening or transcribing.
                Item {
                    id: glassClose
                    x: parent.width - 8 - 28; width: 28; height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: root.contentPresence
                    scale: glassMouse.pressed ? 0.94 : 1
                    Rectangle {
                        anchors.fill: parent; radius: 14
                        color: Qt.alpha(glassSurface.tone, glassMouse.containsMouse ? (glassSurface.light ? 0.13 : 0.11) : (glassSurface.light ? 0.09 : 0.07))
                        border.width: 1
                        border.color: Qt.alpha(glassSurface.tone, glassSurface.light ? 0.12 : 0.11)
                    }
                    Item {
                        id: glassGlyph
                        readonly property real unit: 0.75
                        width: 14 * unit; height: 14 * unit
                        anchors.centerIn: parent
                        layer.enabled: root.pillLive
                        layer.smooth: true
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                readonly property var target: root.glyphShapes[glassSurface.glyphShape][index]
                                property real x1: target[0]
                                property real y1: target[1]
                                property real x2: target[2]
                                property real y2: target[3]
                                property real ink: target[4]
                                property real stroke: glassSurface.glyphShape === "more" ? 2.6 : 1.7
                                Behavior on x1 { enabled: root.pillLive; Morph {} }
                                Behavior on y1 { enabled: root.pillLive; Morph {} }
                                Behavior on x2 { enabled: root.pillLive; Morph {} }
                                Behavior on y2 { enabled: root.pillLive; Morph {} }
                                Behavior on ink { enabled: root.pillLive; Morph {} }
                                Behavior on stroke { enabled: root.pillLive; Morph {} }
                                width: Math.hypot(x2 - x1, y2 - y1) * glassGlyph.unit + stroke
                                height: stroke; radius: stroke / 2
                                x: (x1 + x2) / 2 * glassGlyph.unit - width / 2
                                y: (y1 + y2) / 2 * glassGlyph.unit - height / 2
                                rotation: Math.atan2(y2 - y1, x2 - x1) * 180 / Math.PI
                                antialiasing: true
                                opacity: ink
                                color: glassSurface.soft
                            }
                        }
                    }
                    MouseArea {
                        id: glassMouse
                        anchors.fill: parent; hoverEnabled: true
                        enabled: root.glass && root.showing && root.contentPresence > 0.9 && root.displayState !== "complete"
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.cancelNow()
                    }
                }
            }
            // Under the pill: what ends this dictation.
            Row {
                y: glassPill.y + glassPill.height + 10
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                opacity: root.contentPresence
                Repeater {
                    model: glassSurface.hint
                    Text {
                        required property string modelData
                        required property int index
                        visible: modelData !== ""
                        text: modelData
                        color: index === 1 ? glassSurface.soft : glassSurface.faint
                        font.family: index === 1 ? "Geist Mono" : "Geist"
                        font.pixelSize: index === 1 ? 11 : 12
                        height: 16
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }
}
