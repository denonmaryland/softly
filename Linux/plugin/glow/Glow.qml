import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "Looks.js" as Looks

// Recording glow: light that rises inside the focused window (or every window
// on that screen) while dictation listens, swelling with the voice level.
// A click-through layer above windows; glow.frag draws the look,
// Particles.qml the particles. Nothing here touches audio: Service.qml hands in the
// level it already has.
Scope {
    id: glow
    property bool enabled: true
    property bool active: false
    // Microphone RMS, 0..1, as the pill uses it.
    property real rms: 0
    // softly.json "glow": { look, overrides }
    property var config: ({})
    // "glow" draws the look; "rim" only a thin ink line round the screen edge
    // (Solid Glass's lit rim), brightening with the voice.
    property string style: "glow"
    property color ink: "#ebebeb"
    readonly property bool rim: style === "rim"
    readonly property var look: Looks.resolve(config)
    readonly property var glyphs: Looks.atlasGlyphs(look)

    property real level: 0
    property real glowLevel: 0
    property real presence: 0
    property real time: 0
    property var rects: []
    property var screen: null
    property real screenHeight: 0
    property real rounding: 10
    readonly property bool want: enabled && active
    readonly property bool running: enabled && (want || presence > 0.001 || warm)

    // Coming on is the moment that matters. The layer stays mapped (empty and
    // click-through while idle), so starting never waits for a new surface,
    // Hyprland's layer fade or a shader compile; window geometry is kept
    // current in the background; and presence eases in from rest instead of
    // jumping at full speed.
    onWantChanged: {
        if (want) { onset = { want: Date.now(), visible: 0, full: 0, frames: [], count: 0, worst: 0, slow: [] }; refresh(); fadeOut.stop(); fadeIn.restart(); ignition.restart() }
        else { fadeIn.stop(); ignition.stop(); kick = 0; fadeOut.restart() }
    }
    onLookChanged: refreshSoon.restart()
    // Motion follows Emil Kowalski's rules for interface animation: never ease
    // in on UI (it delays the moment the user is watching); a strong ease-out
    // that lands most of the change in the first ~100 ms; under 300 ms; exits
    // shorter than entrances; voice-driven values on springs, opacity never
    // bouncing. One curve for the glow and the pill so they read as one gesture.
    readonly property var easeOut: [0.23, 1, 0.32, 1, 1, 1]
    NumberAnimation { id: fadeIn; target: glow; property: "presence"; to: 1; duration: 210; easing.type: Easing.BezierSpline; easing.bezierCurve: glow.easeOut }
    // The exit is the exception to "exits shorter than entrances": at 170 ms on
    // the entrance curve the light was 90% gone within 60 ms and read as cut
    // off. It now lingers a beat and dissolves evenly while the light sinks.
    readonly property var dissolve: [0.4, 0, 0.2, 1, 1, 1]
    NumberAnimation { id: fadeOut; target: glow; property: "presence"; to: 0; duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: glow.dissolve }
    // The "I'm listening" bloom: on the key press the light swells up from the
    // edge before any voice arrives, then settles to its resting height.
    property real kick: 0
    SequentialAnimation {
        id: ignition
        NumberAnimation { target: glow; property: "kick"; to: 0.62; duration: 150; easing.type: Easing.BezierSpline; easing.bezierCurve: glow.easeOut }
        NumberAnimation { target: glow; property: "kick"; to: 0; duration: 720; easing.type: Easing.OutCubic }
    }
    // Spring state for the voice level (fast, alive) and the glow height (calmer).
    property real levelVel: 0
    property real glowVel: 0
    // Draw a few invisible frames once at start-up so the GPU pipeline exists
    // before the first dictation.
    property bool warm: true
    Timer { interval: 1500; running: true; onTriggered: glow.warm = false }
    Component.onCompleted: refresh()

    // Onset timing, read by `omarchy-shell io.github.denonmaryland.softly inspect`:
    // when the glow was asked for, first visible, fully in, and the first frames.
    property var onset: ({ want: 0, visible: 0, full: 0, frames: [] })
    onPresenceChanged: {
        if (presence <= 0 && !want) particles.reset()
        if (!want) return
        const now = Date.now()
        if (presence > 0.1 && !onset.visible) onset.visible = now
        if (presence > 0.95 && !onset.full) onset.full = now
    }
    function step(dt) {
        if (want && onset.frames.length < 30) onset.frames.push(Math.round(dt * 1000))
        // Whole session, fade-out included: how many frames, the worst one, and
        // when the slow ones (over 25 ms, a missed refresh at 60 Hz) happened.
        if (onset.want && (want || presence > 0.001)) {
            const ms = Math.round(dt * 1000)
            onset.count = (onset.count || 0) + 1
            if (ms > (onset.worst || 0)) onset.worst = ms
            if (ms > 25 && onset.slow && onset.slow.length < 60) onset.slow.push([Date.now() - onset.want, ms])
        }
        dt = Math.max(0, Math.min(0.05, dt))
        time += dt
        const target = want ? Math.min(1, Math.sqrt(Math.max(0, rms)) * 2.2) : 0
        // Damped springs (ratio 0.82: settles with no visible bounce). Rising is
        // quicker than falling, like a VU meter, and both carry velocity, so a
        // new syllable picks up from where the light is already heading.
        const spring = (x, v, to, wUp, wDown) => {
            const w = to > x ? wUp : wDown, z = 0.82
            v += (w * w * (to - x) - 2 * z * w * v) * dt
            return [x + v * dt, v]
        }
        let r = spring(level, levelVel, target, 30, 11)
        level = Math.max(0, Math.min(1, r[0])); levelVel = r[1]
        r = spring(glowLevel, glowVel, Math.max(level, kick), 16, 6)
        glowLevel = Math.max(0, Math.min(1, r[0])); glowVel = r[1]
        if (glowLevel <= 0 || glowLevel >= 1) glowVel = 0
        if (!rim && (look.particles !== "off" || particles.count > 0)) particles.advance(dt)
    }
    FrameAnimation {
        running: glow.running
        onTriggered: glow.step(frameTime)
    }

    // ---------- where the windows are ----------
    property bool refreshAgain: false
    function refresh() {
        if (geo.running) { refreshAgain = true; return }
        geo.running = true
    }
    function applyGeometry(text) {
        const parts = text.split("@@")
        let mons = [], clients = [], act = {}, rnd = {}
        try { mons = JSON.parse(parts[0]) } catch (e) {}
        try { clients = JSON.parse(parts[1]) } catch (e) {}
        try { act = JSON.parse(parts[2]) } catch (e) {}
        try { rnd = JSON.parse(parts[3]) } catch (e) {}
        if (rnd && typeof rnd.int === "number") rounding = rnd.int
        const mon = mons.find(m => act && m.id === act.monitor) || mons.find(m => m.focused) || mons[0]
        if (!mon) { rects = []; return }
        let scr = null
        for (const s of Quickshell.screens) if (s.name === mon.name) scr = s
        screen = scr || Quickshell.screens[0]
        const sw = screen ? screen.width : mon.width / mon.scale
        const sh = screen ? screen.height : mon.height / mon.scale
        screenHeight = sh
        const toRect = c => ({ x: c.at[0] - mon.x, y: c.at[1] - mon.y, w: c.size[0], h: c.size[1] })
        const out = []
        const ws = mon.activeWorkspace ? mon.activeWorkspace.id : null
        const special = mon.specialWorkspace ? mon.specialWorkspace.id : 0
        if (act && act.address && act.monitor === mon.id && act.size) out.push(toRect(act))
        if (look.target === "all") {
            for (const c of clients) {
                if (out.length >= 6) break
                if (!c.mapped || c.hidden || c.monitor !== mon.id || !c.workspace || c.address === act.address) continue
                if (c.workspace.id !== ws && c.workspace.id !== special) continue
                out.push(toRect(c))
            }
        }
        // Nothing focused on this screen: light the whole screen instead.
        if (!out.length) out.push({ x: 0, y: 0, w: sw, h: sh })
        rects = out.filter(r => r.w > 1 && r.h > 1)
    }
    Process {
        id: geo
        command: ["sh", "-c", "hyprctl -j monitors; echo '@@'; hyprctl -j clients; echo '@@'; hyprctl -j activewindow; echo '@@'; hyprctl -j getoption decoration:rounding"]
        stdout: StdioCollector { onStreamFinished: glow.applyGeometry(text) }
        onExited: if (glow.refreshAgain) { glow.refreshAgain = false; Qt.callLater(glow.refresh) }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (glow.enabled && /^(activewindow|movewindow|openwindow|closewindow|changefloatingmode|fullscreen|workspace|focusedmon|moveworkspace|resizewindow)/.test(event.name))
                refreshSoon.restart()
        }
    }
    // Focus changes arrive in bursts; one look a moment later is enough.
    Timer { id: refreshSoon; interval: 90; onTriggered: glow.refresh() }
    // Resizes send no event; a slow poll catches them while the glow is up.
    Timer { interval: 600; repeat: true; running: glow.want; onTriggered: glow.refresh() }

    function rectU(i) {
        const r = rects[i]
        if (!r) return Qt.vector4d(0, 0, 0, 0)
        return Qt.vector4d(r.x, screenHeight - r.y - r.h, r.w, r.h)
    }
    function act(i) { return rects[i] && (look.target === "all" || i === 0) ? 1 : 0 }

    PanelWindow {
        id: win
        screen: glow.screen
        visible: glow.enabled && glow.screen !== null
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "softly-glow"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region {}

        GlyphAtlas { id: glyphAtlas; glyphs: glow.glyphs }

        ShaderEffect {
            id: shader
            anchors.fill: parent
            visible: !glow.rim && (glow.presence > 0.001 || glow.warm)
            opacity: Math.max(glow.presence, glow.warm ? 0.004 : 0)
            blending: true
            fragmentShader: Qt.resolvedUrl("glow.frag.qsb")
            property var atlas: glyphAtlas.source
            property vector2d uRes: Qt.vector2d(width, height)
            property real uTime: glow.time
            property real uLevel: glow.glowLevel
            property real uStrength: glow.look.strength
            property real uReach: glow.look.reach
            property real uTurb: glow.look.turb
            property real uScale: 50 + glow.look.scale * 330
            property real uDrift: glow.look.drift
            property real uMilk: glow.look.milk
            property real uTexAmt: glow.look.texAmt
            property real uTexSize: glow.look.texSize
            property real uCell: Looks.cellSize(glow.look)
            property real uRadius: glow.rounding
            property real uGlyphs: Math.max(1, glow.glyphs.length)
            property real uMotion: glow.look.motion
            property real uCover: 0.55
            property real uEdges: Looks.EDGES[glow.look.edges] || 0
            property real uTex: Looks.TEX[glow.look.tex] || 0
            property real uPal: Looks.PALETTES[glow.look.pal] || 0
            property real uShape: Looks.SHAPES[glow.look.shape] || 0
            property vector4d uR0: glow.rectU(0)
            property vector4d uR1: glow.rectU(1)
            property vector4d uR2: glow.rectU(2)
            property vector4d uR3: glow.rectU(3)
            property vector4d uR4: glow.rectU(4)
            property vector4d uR5: glow.rectU(5)
            property vector3d uActA: Qt.vector3d(glow.act(0), glow.act(1), glow.act(2))
            property vector3d uActB: Qt.vector3d(glow.act(3), glow.act(4), glow.act(5))
            property color uColA: glow.look.colA
            property color uColB: glow.look.colB
        }

        Particles {
            id: particles
            anchors.fill: parent
            visible: !glow.rim && glow.presence > 0.001 && glow.look.particles !== "off"
            opacity: glow.presence
            look: glow.look
            rects: glow.rects
            targets: glow.look.target === "all" ? [0, 1, 2, 3, 4, 5] : [0]
            glyphs: glow.glyphs
            time: glow.time
            level: glow.level
            emitting: glow.want
            rounding: glow.rounding
        }

        // Rim: four 1 px lines at the screen edge, lit while listening.
        Item {
            anchors.fill: parent
            visible: glow.rim && glow.presence > 0.001
            opacity: glow.presence * (0.3 + 0.55 * glow.glowLevel)
            Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: glow.ink }
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: glow.ink }
            Rectangle { anchors { top: parent.top; bottom: parent.bottom; left: parent.left } width: 1; color: glow.ink }
            Rectangle { anchors { top: parent.top; bottom: parent.bottom; right: parent.right } width: 1; color: glow.ink }
        }
    }
}
