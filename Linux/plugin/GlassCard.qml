import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

// The Solid Glass quick card (Paper "T1 · Dictation card"): one card, five
// states. Shown by Panel.qml in place of the classic popover while the Solid
// Glass material is on (~/.local/state/omarchy-solid-glass/tokens.json);
// colours come from those tokens, so the card follows the theme and needs no
// other plugin. Nothing here runs while the card is closed: the state file
// watch, the clock and the waveform all stop with it.
//
// The waveform is a drawing of listening, not the voice: the microphone level
// lives in Service.qml and is never shared with the popover.
Item {
  id: card
  property var softly: null
  property var sg: ({})
  readonly property bool open: !!softly && softly.opened

  implicitWidth: 296
  implicitHeight: body.implicitHeight + 8

  // ---- colours (Paper T1, from the material's tokens) -------------------------
  function tok(name, fallback) { return typeof sg[name] === "string" && sg[name] !== "" ? sg[name] : fallback }
  readonly property bool light: sg.mode === "light"
  readonly property color face: light ? "#f9fafc" : "#242424"
  readonly property color tone: light ? "#292e38" : "#ffffff"
  readonly property color text: tok("foreground", "#fafafa")
  readonly property color muted: tok("mutedFg", "#a4a4a4")
  readonly property color soft: Qt.tint(face, Qt.alpha(text, light ? 0.86 : 0.84))
  readonly property color faint: Qt.tint(face, Qt.alpha(text, light ? 0.55 : 0.53))
  readonly property color idleDot: Qt.tint(face, Qt.alpha(text, light ? 0.35 : 0.41))
  readonly property color well: light ? "#1a1f2d4c" : tok("wellShade", "#61000000")
  readonly property color wellRing: light ? Qt.alpha(tone, 0.10) : tok("wellRim", "#17ffffff")
  readonly property color hairline: Qt.alpha(tone, 0.08)
  readonly property color hover: Qt.alpha(tone, light ? 0.07 : 0.06)
  readonly property color glassFill: tok("state", "#12ffffff")
  readonly property color glassRim: light ? tok("stateEdge", "#0fffffff") : tok("stateRim", "#1cffffff")
  readonly property color ink: tok("primary", "#ebebeb")
  readonly property color inkFg: tok("primaryFg", "#121212")
  readonly property color brand: tok("brand", "#54d2a4")
  readonly property color done: tok("done", "#449df0")
  readonly property color danger: tok("destructive", "#ff6467")
  readonly property string font: sg.font ? sg.font : "Geist"
  readonly property string mono: "Geist Mono"

  // ---- live dictation state: Voxtype's one-word state file, only while open ---
  property string live: "idle"
  property string phase: "idle"         // idle | listening | processing | done
  property double startedAt: 0
  property int elapsed: 0
  FileView {
    path: card.open ? (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/voxtype/state" : ""
    watchChanges: card.open
    printErrors: false
    onFileChanged: reload()
    onLoaded: card.track(String(text() || "").trim().slice(0, 16) || "idle")
    onLoadFailed: card.track("idle")
  }
  function track(next) {
    const was = live
    live = next
    if (next === "recording" || next === "streaming") {
      if (phase !== "listening") { startedAt = Date.now(); elapsed = 0 }
      phase = "listening"
    } else if (next === "transcribing") {
      phase = "processing"
    } else if (was === "transcribing" && phase === "processing") {
      phase = "done"
      refreshSoon.restart()
    } else if (phase !== "done") phase = "idle"
  }
  onOpenChanged: if (!open) { phase = "idle"; live = "idle"; pick = ""; staged = "" }
  // UI checks (Panel IPC "face"): one state drawn with stand-in values; no
  // microphone, no transcript.
  property string staged: ""
  function stage(name) {
    staged = ["listening", "processing", "done", "error"].indexOf(name) >= 0 ? name : ""
    phase = staged === "error" || staged === "" ? "idle" : staged
    startedAt = Date.now(); elapsed = staged === "" ? 0 : 7
  }
  Timer { id: refreshSoon; interval: 700; onTriggered: if (card.softly) card.softly.refresh() }
  Timer {
    interval: 1000; repeat: true
    running: card.open && card.phase === "listening"
    onTriggered: card.elapsed = Math.floor((Date.now() - card.startedAt) / 1000)
  }
  function clock(s) { return Math.floor(s / 60) + ":" + (s % 60).toString().padStart(2, "0") }

  // ---- what the card says ------------------------------------------------------
  readonly property bool loaded: !!softly && softly.loaded
  readonly property string problem: staged === "error" ? "mic" : !loaded ? ""
    : softly.setup && !softly.setup.complete ? "setup"
    : softly.service !== "active" && !softly.omarchyMode ? "service"
    : softly.microphone === "" ? "mic" : ""
  readonly property string face_: phase !== "idle" ? phase : problem !== "" ? "error" : "idle"
  readonly property var latest: staged !== "" ? (staged === "done" ? { text: "A stand-in line for a finished dictation" } : null) : softly && softly.recent && softly.recent.length ? softly.recent[0] : null
  readonly property string statusText: face_ === "listening" ? "Listening"
    : face_ === "processing" ? "Transcribing"
    : face_ === "done" ? "Done"
    : face_ === "error" ? (problem === "mic" ? "No microphone" : problem === "setup" ? "Not set up" : "Off")
    : loaded ? "Ready" : "Checking"
  readonly property color statusColor: face_ === "listening" || face_ === "processing" ? brand
    : face_ === "done" ? done : face_ === "error" ? danger : idleDot
  readonly property string keyId: softly ? ((softly.setup && softly.setup.hotkey) || softly.hotkey) : ""
  readonly property string keyLabel: ({ "Alt_R": "Right Alt", "Alt_L": "Left Alt", "Super_R": "Right Super", "Control_R": "Right Ctrl", "Shift_R": "Right Shift" })[keyId] || keyId
  readonly property var model_: softly && softly.models ? softly.models.find(m => m.id === softly.speechModel) : null
  readonly property string modelName: model_ ? model_.name : (softly && softly.model ? "Custom" : "—")
  readonly property string micName: softly && softly.microphone ? softly.microphone : "None"
  readonly property string micShort: micName.replace(/ microphone$/, "")
  property string pick: ""             // the row whose choices are open: model | language

  // ---- the waveform: 26 bars, shaped like Paper's ------------------------------
  readonly property var shape: [8, 14, 22, 30, 18, 36, 48, 28, 40, 50, 34, 46, 26, 38, 50, 30, 20, 34, 44, 24, 16, 28, 36, 18, 10, 6]
  property var bars: shape.map(v => v / 56)
  Timer {
    interval: 90; repeat: true
    running: card.open && card.phase === "listening"
    onTriggered: card.bars = card.shape.map((v, i) => Math.max(0.08, Math.min(1, v / 56 * (0.55 + 0.6 * Math.random()))))
  }
  onPhaseChanged: if (phase !== "listening") bars = shape.map(v => v / 56)

  function run(argv) { Quickshell.execDetached(argv) }
  function cancel() { run(["omarchy-shell", "io.github.denonmaryland.softly", "cancel"]) }

  // ---- pieces ---------------------------------------------------------------
  component Icon: Shape {
    id: icon
    property string path: ""
    property color color: card.muted
    property real size: 16
    property real stroke: 1.8
    width: size; height: size
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      scale: Qt.size(icon.size / 24, icon.size / 24)
      strokeColor: icon.color
      strokeWidth: icon.stroke
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      joinStyle: ShapePath.RoundJoin
      PathSvg { path: icon.path }
    }
  }
  readonly property string iBolt: "M13 3 5 13.5h6L10 21l8-10.5h-6z"
  readonly property string iMic: "M12 3a3 3 0 0 0-3 3v5a3 3 0 0 0 6 0V6a3 3 0 0 0-3-3zM6 11a6 6 0 0 0 12 0M12 17v4"
  readonly property string iMicOff: "M3 3l18 18M9 9v2a3 3 0 0 0 5.1 2.1M15 10V6a3 3 0 0 0-5.7-1.3M6 11a6 6 0 0 0 9.9 4.6M18 11a6 6 0 0 1-.6 2.6M12 17v4"
  readonly property string iGlobe: "M12 3.5a8.5 8.5 0 1 0 0 17a8.5 8.5 0 1 0 0-17M3.5 12h17M12 3.5c2.6 2.4 2.6 14.6 0 17M12 3.5c-2.6 2.4-2.6 14.6 0 17"
  readonly property string iDown: "m6 9 6 6 6-6"
  readonly property string iRight: "m9 6 6 6-6 6"
  readonly property string iCopy: "M9 9h10v10H9zM5 15V5h10"

  component Label: Text {
    property bool strong: false
    color: strong ? card.soft : card.muted
    font.family: card.font
    font.pixelSize: 13
    font.weight: strong ? Font.Medium : Font.Normal
    textFormat: Text.PlainText
    elide: Text.ElideRight
  }
  component Button: Rectangle {
    id: btn
    property string label: ""
    property bool primary: false
    property string icon: ""
    signal clicked()
    height: 34; radius: 11
    color: primary ? (btnMouse.containsMouse ? (card.light ? "#000000" : "#ffffff") : card.ink)
                   : (btnMouse.containsMouse ? Qt.alpha(card.tone, card.light ? 0.13 : 0.11) : card.glassFill)
    border.width: 1
    border.color: primary ? Qt.alpha(card.ink, 0) : card.glassRim
    Row {
      anchors.centerIn: parent
      spacing: 7
      Icon { visible: btn.icon !== ""; anchors.verticalCenter: parent.verticalCenter; path: btn.icon; size: 14; color: btn.primary ? card.inkFg : card.soft }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: btn.label
        color: btn.primary ? card.inkFg : card.text
        font.family: card.font; font.pixelSize: 13; font.weight: Font.Medium
      }
    }
    MouseArea { id: btnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: btn.clicked() }
  }
  component Stage: Rectangle {
    width: parent.width; height: 92; radius: 14
    color: card.well
    border.width: 1; border.color: card.wellRing
  }
  component Footer: Item {
    id: foot
    property string icon: ""
    property string label: ""
    property bool chevron: false
    property bool cancel: false
    signal clicked()
    width: parent.width; height: 18
    Icon { id: footIcon; x: 8; visible: foot.icon !== ""; anchors.verticalCenter: parent.verticalCenter; path: foot.icon }
    Label {
      x: foot.icon !== "" ? 32 : 8
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - x - 8 - (foot.cancel ? cancelRow.implicitWidth + 12 : 0) - (foot.chevron ? 22 : 0)
      text: foot.label
      color: footMouse.containsMouse && foot.chevron ? card.text : card.muted
    }
    Row {
      id: cancelRow
      visible: foot.cancel
      anchors.right: parent.right; anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      spacing: 8
      Text { anchors.verticalCenter: parent.verticalCenter; text: "Cancel"; color: cancelMouse.containsMouse ? card.text : card.muted; font.family: card.font; font.pixelSize: 13 }
      Text { anchors.verticalCenter: parent.verticalCenter; text: "Esc"; color: card.faint; font.family: card.mono; font.pixelSize: 11 }
    }
    MouseArea { id: cancelMouse; visible: foot.cancel; anchors.fill: cancelRow; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.cancel() }
    Icon { visible: foot.chevron; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; path: card.iRight; size: 14; stroke: 2; color: card.faint }
    MouseArea { id: footMouse; visible: foot.chevron; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: foot.clicked() }
  }
  component Wave: Row {
    id: wave
    property color color: card.ink
    property real h: 36
    spacing: 3
    height: h
    Repeater {
      model: card.bars
      Rectangle {
        required property real modelData
        width: 3; radius: 1.5
        height: Math.max(3, wave.h * modelData)
        anchors.verticalCenter: parent.verticalCenter
        color: wave.color
      }
    }
  }

  // ---- the card ---------------------------------------------------------------
  Column {
    id: body
    x: 4; y: 4
    width: parent.width - 8
    spacing: 16

    // Header: title, dot, status.
    Item {
      width: parent.width; height: 22
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: "Dictation"
        color: card.text
        font.family: card.font; font.pixelSize: 17; font.weight: Font.Medium; font.letterSpacing: -0.17
      }
      Row {
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        Rectangle { width: 7; height: 7; radius: 3.5; color: card.statusColor; anchors.verticalCenter: parent.verticalCenter }
        Text { text: card.statusText; color: card.muted; font.family: card.font; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
      }
    }

    // ---------- Idle ----------
    Stage {
      visible: card.face_ === "idle"
      Column {
        anchors.centerIn: parent
        spacing: 10
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 10
          Label { anchors.verticalCenter: parent.verticalCenter; text: card.softly && card.softly.omarchyMode ? "Press" : card.softly && card.softly.tapToStart ? "Tap" : "Hold" }
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: 28; radius: 9
            width: keyText.implicitWidth + 20
            color: card.glassFill
            border.width: 1; border.color: card.glassRim
            Text {
              id: keyText
              anchors.centerIn: parent
              text: card.softly && card.softly.omarchyMode ? "Alt Space" : (card.keyLabel || "—")
              color: card.text
              font.family: card.mono; font.pixelSize: 13; font.weight: Font.Medium
            }
          }
          Label { anchors.verticalCenter: parent.verticalCenter; text: "to talk" }
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: card.softly && card.softly.tapToStart ? "Tap again to finish, or hold while you talk" : "Release to finish"
          color: card.faint; font.family: card.font; font.pixelSize: 12
        }
      }
    }
    Column {
      visible: card.face_ === "idle"
      width: parent.width
      spacing: 2
      Repeater {
        model: [{ id: "model", icon: card.iBolt, label: "Speech model", value: card.modelName, menu: true },
                { id: "mic", icon: card.iMic, label: "Microphone", value: card.micName, menu: false },
                { id: "language", icon: card.iGlobe, label: "Language", value: card.softly ? card.softly.languageName : "", menu: true }]
        Column {
          id: rowCol
          required property var modelData
          width: parent.width
          Rectangle {
            width: parent.width; height: 34; radius: 11
            color: rowMouse.containsMouse && rowCol.modelData.menu ? card.hover : "transparent"
            Icon { x: 8; anchors.verticalCenter: parent.verticalCenter; path: rowCol.modelData.icon }
            Label { x: 34; anchors.verticalCenter: parent.verticalCenter; strong: true; text: rowCol.modelData.label; width: parent.width - 34 - valueText.width - 16 - (rowCol.modelData.menu ? 20 : 0) }
            Label {
              id: valueText
              anchors.right: parent.right; anchors.rightMargin: rowCol.modelData.menu ? 28 : 8
              anchors.verticalCenter: parent.verticalCenter
              text: rowCol.modelData.value
              width: Math.min(implicitWidth, 150)
            }
            Icon { visible: rowCol.modelData.menu; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; path: card.iDown; size: 12; stroke: 2.2; color: card.faint }
            MouseArea {
              id: rowMouse
              anchors.fill: parent
              enabled: rowCol.modelData.menu && card.loaded
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: card.pick = card.pick === rowCol.modelData.id ? "" : rowCol.modelData.id
            }
          }
          // The row's choices, folded open under it.
          Flow {
            visible: card.pick === rowCol.modelData.id
            x: 34; width: parent.width - 42
            topPadding: 4; bottomPadding: 6
            spacing: 6
            Repeater {
              model: !card.softly ? [] : rowCol.modelData.id === "model"
                ? card.softly.models.map(m => ({ id: m.id, text: m.name + (m.downloaded ? "" : " ↓"), on: m.id === card.softly.speechModel }))
                : card.softly.languages.slice(0, 12).map(l => ({ id: l.code, text: l.name, on: l.code === card.softly.language }))
              Rectangle {
                required property var modelData
                height: 28; radius: 9
                width: choiceText.implicitWidth + 20
                color: modelData.on ? card.glassFill : choiceMouse.containsMouse ? card.hover : "transparent"
                border.width: modelData.on ? 1 : 0; border.color: card.glassRim
                Text { id: choiceText; anchors.centerIn: parent; text: modelData.text; color: modelData.on ? card.text : card.muted; font.family: card.font; font.pixelSize: 12; font.weight: modelData.on ? Font.Medium : Font.Normal }
                MouseArea {
                  id: choiceMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (rowCol.modelData.id === "model") card.softly.chooseModel(modelData.id)
                    else card.softly.chooseLanguage(modelData.id)
                    card.pick = ""
                  }
                }
              }
            }
          }
        }
      }
    }

    // ---------- Listening / processing ----------
    Stage {
      visible: card.face_ === "listening" || card.face_ === "processing"
      Column {
        anchors.centerIn: parent
        spacing: 12
        Wave {
          anchors.horizontalCenter: parent.horizontalCenter
          h: card.face_ === "processing" ? 36 : 56
          color: card.face_ === "processing" ? card.idleDot : card.ink
        }
        Rectangle {
          visible: card.face_ === "processing"
          anchors.horizontalCenter: parent.horizontalCenter
          width: 154; height: 4; radius: 2; clip: true
          color: Qt.alpha(card.tone, 0.08)
          Rectangle {
            id: sweep
            width: 60; height: 4; radius: 2
            color: card.ink
            NumberAnimation on x {
              running: card.open && card.face_ === "processing"
              from: -60; to: 154; duration: 1100; loops: Animation.Infinite
              easing.type: Easing.InOutCubic
            }
          }
        }
      }
    }
    Row {
      visible: card.face_ === "listening" || card.face_ === "processing"
      x: 8; spacing: 10
      Text {
        text: card.clock(card.elapsed)
        color: card.face_ === "processing" ? card.faint : card.text
        font.family: card.mono; font.pixelSize: 26; font.weight: Font.Medium; font.letterSpacing: -0.52
        font.features: { "tnum": 1 }
      }
      Label {
        anchors.baseline: parent.children[0].baseline
        text: card.face_ === "processing" ? "Turning speech into text"
          : card.softly && card.softly.tapToStart ? "Tap " + card.keyLabel + " to finish" : "Release to finish"
      }
    }

    // ---------- Done ----------
    Rectangle {
      visible: card.face_ === "done"
      width: parent.width; height: 92; radius: 14
      color: card.glassFill
      border.width: 1; border.color: card.glassRim
      Column {
        x: 16; width: parent.width - 32
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        Text {
          width: parent.width
          text: card.latest ? String(card.latest.text) : "On the clipboard"
          textFormat: Text.PlainText
          color: card.text
          maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
          font.family: card.font; font.pixelSize: 15; font.weight: Font.Medium
        }
        Text {
          text: card.latest ? String(card.latest.text).split(/\s+/).filter(w => w).length + " words · " + card.clock(card.elapsed) : card.clock(card.elapsed)
          color: card.faint; font.family: card.mono; font.pixelSize: 11
        }
      }
    }
    Row {
      visible: card.face_ === "done"
      width: parent.width; spacing: 8
      Button { width: (parent.width - 8) / 2; label: "Copy"; icon: card.iCopy; enabled: !!card.latest; onClicked: if (card.latest) card.softly.copyText(String(card.latest.text)) }
      Button { width: (parent.width - 8) / 2; label: "Done"; primary: true; onClicked: card.phase = "idle" }
    }

    // ---------- Error ----------
    Stage {
      visible: card.face_ === "error"
      Row {
        x: 16; width: parent.width - 32
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14
        Icon { anchors.verticalCenter: parent.verticalCenter; path: card.problem === "mic" ? card.iMicOff : card.iBolt; size: 20; color: card.muted }
        Column {
          width: parent.width - 34
          anchors.verticalCenter: parent.verticalCenter
          spacing: 4
          Text {
            text: card.problem === "mic" ? "Nothing to listen with" : card.problem === "setup" ? "Not set up on this computer" : "Dictation is off"
            color: card.text; font.family: card.font; font.pixelSize: 13; font.weight: Font.Medium
          }
          Text {
            width: parent.width; wrapMode: Text.Wrap
            text: card.problem === "mic" ? "No microphone found. Plug one in or pick another in sound settings."
              : card.problem === "setup" ? "Set up writes the paste helper and the key binding."
              : "The speech service is stopped. Start it for this session."
            color: card.muted; font.family: card.font; font.pixelSize: 13; lineHeight: 18; lineHeightMode: Text.FixedHeight
          }
        }
      }
    }
    Row {
      visible: card.face_ === "error" && card.problem !== "mic"
      width: parent.width; spacing: 8
      Button {
        width: parent.width; primary: true
        label: card.problem === "setup" ? "Set up" : "Start dictation"
        onClicked: card.problem === "setup" ? card.softly.runSetup() : card.softly.send(["service", "start"])
      }
    }

    Rectangle { width: parent.width; height: 1; color: card.hairline }

    Footer {
      visible: card.face_ === "idle" || card.face_ === "error"
      label: "Dictation settings"
      chevron: true
      onClicked: card.softly.openSettings("")
    }
    Footer {
      visible: card.face_ === "listening"
      icon: card.iMic
      label: card.micShort + " · " + card.modelName
      cancel: true
    }
    Footer {
      visible: card.face_ === "processing"
      icon: card.iBolt
      label: card.modelName + " · stays on this computer"
      cancel: true
    }
    Footer {
      visible: card.face_ === "done"
      label: "Recent dictations"
      chevron: true
      onClicked: card.softly.openSettings("keys")
    }
  }
}
