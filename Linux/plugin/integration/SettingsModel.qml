import QtQuick
import Quickshell
import Quickshell.Io
import "../glow/Looks.js" as Looks
import "../Themes.js" as Themes

// Softly's settings as a model, for a settings app that hosts Softly as one of
// its pages (DeNon's denon.settings "Dictation" page loads this file by URL).
// It is the same mechanism the bar popover uses: helpers/control.py reads and
// writes ~/.config/omarchy/softly.json and Voxtype's config, and every command
// answers with the full state. Nothing polls: the state is read when the model
// is created and after each command; only a running model download is
// re-read, once a second, until it ends.
//
//   Loader { source: ".../io.github.denonmaryland.softly/integration/SettingsModel.qml" }
//   model.state.vocabulary, model.send(["set", "sounds", "false"]), model.copy(text)
//
// `state` is control.py's JSON (see state() there). Recent dictations are in
// state.recent for the page that lists them; this model never writes them
// anywhere and copies them only through wl-copy's stdin.
Item {
  id: model
  visible: false

  readonly property string pluginDir: decodeURIComponent(Qt.resolvedUrl("..").toString().replace(/^(file|qs):\/\//, "")).replace(/\/$/, "")
  readonly property string helper: pluginDir + "/helpers/control.py"

  property var state: ({})
  property bool loaded: false
  property string message: ""
  property var pending: []
  readonly property bool busy: reader.running || writer.running || pending.length > 0

  // ---- derived, for convenience -------------------------------------------------
  readonly property var looks: Looks.LOOKS
  readonly property var lookOrder: Looks.ORDER
  readonly property var lookCategories: Looks.CATEGORIES
  readonly property var pillStyles: Themes.list
  function resolveLook(config) { return Looks.resolve(config) }
  readonly property var glow: state.glow || ({ enabled: true, style: "glow", look: "milk", custom: false, overrides: {} })
  readonly property var resolvedGlow: Looks.resolve({ look: glow.look, overrides: glow.overrides || {} })
  readonly property string hotkey: state.setup && state.setup.hotkey ? state.setup.hotkey : ""
  function keyLabel(id) {
    return ({ "Alt_R": "Right Alt", "Alt_L": "Left Alt", "Super_R": "Right Super", "Control_R": "Right Ctrl", "Shift_R": "Right Shift" })[id] || id
  }
  readonly property var hotkeyChoices: ["F9", "Alt_R", "Control_R", "Super_R", "F8", "F10", "F11", "F12"]
  // Colour pairs offered for tuning a look (the same as the popover's).
  readonly property var colourPairs: [
    { a: "#eef4ff", b: "#6f9bff" }, { a: "#fff1c9", b: "#c8891e" }, { a: "#ffe3ec", b: "#ff3d7f" },
    { a: "#b8ffe2", b: "#7a5cff" }, { a: "#ffd9a8", b: "#ff4d2e" }, { a: "#d4ffbf", b: "#1fd46b" }
  ]

  // ---- commands -------------------------------------------------------------------
  function refresh() { if (!busy) reader.running = true }
  function send(args) { message = ""; pending = pending.concat([args]); drain() }
  function drain() {
    if (writer.running || reader.running || !pending.length) return
    const args = pending[0]
    pending = pending.slice(1)
    writer.command = ["/usr/bin/python", helper].concat(args)
    writer.running = true
  }
  function receive(text) {
    try {
      const s = JSON.parse(text)
      state = s
      loaded = true
      if (s.errors && s.errors.length) message = s.errors.join("\n")
    } catch (e) { message = "Could not read Softly's settings." }
  }
  // Plays the pill and the glow without opening the microphone.
  function preview() { Quickshell.execDetached(["omarchy-shell", "io.github.denonmaryland.softly", "preview"]) }
  // Text goes to wl-copy on stdin, never on a command line.
  function copy(text) {
    if (copier.running) copier.running = false
    copier.text = String(text)
    copier.running = true
  }
  // A look copied from the Glow Lab, checked by control.py before it is saved.
  function importLook(text) {
    if (importer.running) return
    importer.text = String(text).slice(0, 65536)
    importer.running = true
  }

  Component.onCompleted: refresh()

  Process {
    id: reader
    command: ["/usr/bin/python", model.helper, "state"]
    stdout: StdioCollector { onStreamFinished: model.receive(text) }
    onExited: Qt.callLater(model.drain)
  }
  Process {
    id: writer
    stdout: StdioCollector { onStreamFinished: model.receive(text) }
    onExited: (code) => {
      if (code !== 0 && model.message === "") model.message = "Could not save that."
      Qt.callLater(model.drain)
    }
  }
  Process {
    id: copier
    property string text: ""
    command: ["wl-copy"]
    stdinEnabled: true
    onStarted: { write(text); text = ""; stdinEnabled = false }
    onExited: stdinEnabled = true
  }
  Process {
    id: importer
    property string text: ""
    command: ["/usr/bin/python", model.helper, "glow", "import"]
    stdinEnabled: true
    onStarted: { write(text); text = ""; stdinEnabled = false }
    stdout: StdioCollector { onStreamFinished: model.receive(text) }
    onExited: stdinEnabled = true
  }
  // A model download reports progress in its state; re-read only while one runs.
  Timer {
    interval: 1000; repeat: true
    running: !!(model.state.download && model.state.download.phase !== "failed")
    onTriggered: model.refresh()
  }
}
