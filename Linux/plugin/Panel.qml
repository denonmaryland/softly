import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Themes.js" as Themes
import "glow/Looks.js" as Looks
import "glow"

// Softly settings: the Linux counterpart of the Mac app's window,
// in Omarchy's own idiom (a bar icon and a popover). Sounds and fixes live
// in ~/.config/omarchy/softly.json, read live by Service.qml and by
// ~/.local/bin/softly-fix; the vocabulary is Voxtype's
// whisper.initial_prompt and the speech model its whisper.model, both
// written through helpers/control.py, which restarts the daemon.
Panel {
  id: root
  moduleName: "io.github.denonmaryland.softly"
  ipcTarget: "io.github.denonmaryland.softly.settings"
  manageIpc: false
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property string family: bar ? bar.fontFamily : Style.font.family
  readonly property string pluginDir: decodeURIComponent(Qt.resolvedUrl(".").toString().replace(/^(file|qs):\/\//, "")).replace(/\/$/, "")
  readonly property string helper: pluginDir + "/helpers/control.py"

  property bool loaded: false
  property bool sounds: true
  property bool pauseMedia: true
  property string pillTheme: "omarchy"
  property bool tapToStart: true
  property bool pill: true
  property bool submitWord: false
  property bool scratchThat: true
  // The pill follows Omarchy by default; the fixed styles are for the Mac and
  // Windows apps mostly, so the grid stays folded away until asked for.
  property bool stylesOpen: false
  // Recording glow (glow/Looks.js), stored in softly.json "glow".
  property bool glowEnabled: true
  property string glowLook: "milk"
  property bool glowShuffle: false
  property bool glowCustom: false
  property var glowOverrides: ({})
  readonly property var glowResolved: Looks.resolve({ look: glowLook, overrides: glowOverrides })
  readonly property string glowName: Looks.LOOKS[glowLook] ? Looks.LOOKS[glowLook].name : "Milk"

  // ---------- Stage layout: a compact card by the bar, or a wide window (E) ----------
  property bool expanded: false
  property bool expandedRead: false
  property bool wideSetting: false

  // ---------- Solid Glass (optional) ----------
  // While the material is on (its tokens file says so), the compact popover
  // is the T1 quick card (GlassCard.qml) in the material's colours, and
  // "Dictation settings" opens the denon.settings Dictation page when that is
  // installed. Without either, nothing changes.
  property var sg: ({})
  readonly property bool glass: sg.enabled === true
  readonly property bool cardMode: glass && !expanded
  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy-solid-glass/tokens.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { const t = JSON.parse(text()); root.sg = t && t.version === 1 ? t : ({}) } catch (e) { root.sg = ({}) } }
    onLoadFailed: root.sg = ({})
  }
  property bool settingsApp: false
  FileView {
    path: root.pluginDir + "/../denon.settings/manifest.json"
    printErrors: false
    onLoaded: root.settingsApp = true
    onLoadFailed: root.settingsApp = false
  }
  property string microphone: "Microphone"
  function openSettings(route) {
    if (settingsApp) {
      Quickshell.execDetached(["omarchy-shell", "denon.settings", "page", "dictation" + (route ? "/" + route : "")])
      close()
    } else {
      if (route === "keys") page = "recent"
      expanded = true
    }
  }
  readonly property real sidebarWidth: Style.space(352)
  readonly property var tabs: [{ id: "glow", label: "Glow" }, { id: "pill", label: "Pill" }, { id: "voice", label: "Voice" },
                               { id: "words", label: "Words" }, { id: "recent", label: "Recent" }]
  function toggleExpanded() {
    expanded = !expanded
    send(["set", "wide", expanded ? "true" : "false"])
  }
  FontLoader { id: serifFont; source: Qt.resolvedUrl("fonts/InstrumentSerif-Regular.ttf") }
  readonly property string serif: serifFont.status === FontLoader.Ready ? serifFont.name : "Noto Serif"
  readonly property string statusShort: !loaded ? "CHECKING"
    : setup && !setup.complete ? "NOT SET UP"
    : daemon === "recording" || daemon === "streaming" ? "LISTENING"
    : daemon === "transcribing" ? "WRITING"
    : omarchyMode && omarchyBackendName && omarchyBackendName !== "Voxtype" ? "READY · " + omarchyBackendName.toUpperCase()
    : service !== "active" ? (engine === "softly" ? "ENGINE OFF" : "VOXTYPE OFF")
    : "READY · " + (omarchyMode ? "OMARCHY KEYS" : hotkeyLabel.toUpperCase())

  // The gallery: a category filter, a search, and a keyboard focus.
  property string galleryCat: "all"
  property string galleryQuery: ""
  property int galleryFocus: -1
  readonly property var galleryIds: Looks.ORDER.filter(id => (galleryCat === "all" || Looks.LOOKS[id].cat === galleryCat)
    && (!galleryQuery || Looks.LOOKS[id].name.toLowerCase().indexOf(galleryQuery.toLowerCase()) >= 0))
  function catCount(cat) { return cat === "all" ? Looks.ORDER.length : Looks.ORDER.filter(id => Looks.LOOKS[id].cat === cat).length }
  function catName(cat) { const c = Looks.CATEGORIES.find(x => x.id === cat); return c ? c.name : "" }

  // Previews breathe with a pretend voice while the panel is open.
  property real demoTime: 0
  property real demoLevel: 0.5
  FrameAnimation {
    running: root.opened && !root.cardMode
    onTriggered: {
      const dt = Math.min(0.05, frameTime)
      root.demoTime += dt
      const t = root.demoTime
      const speaking = (t % 5.6) < 4.2
      const syl = 0.5 + 0.5 * Math.sin(t * 11 + Math.sin(t * 2.3) * 2)
      const word = 0.5 + 0.5 * Math.sin(t * 3.7 + 1.3)
      const target = speaking ? Math.min(1, 0.4 + 0.55 * syl * word) : 0.22
      root.demoLevel += (target - root.demoLevel) * (1 - Math.exp(-dt * (target > root.demoLevel ? 7 : 2.2)))
      heroSurface.advance(dt)
    }
  }

  // Tuning writes overrides on top of the chosen look; Reset drops them.
  function tuneGlow(key, value) {
    const o = Object.assign({}, glowOverrides); o[key] = value; glowOverrides = o
    glowCustom = true
    message = ""
    send(["glow", "set", key, String(value)])
  }
  function tuneColours(pair) {
    const o = Object.assign({}, glowOverrides); o.colA = pair.a; o.colB = pair.b; o.pColor = pair.a; glowOverrides = o
    glowCustom = true
    send(["glow", "set", "colA", pair.a]); send(["glow", "set", "colB", pair.b]); send(["glow", "set", "pColor", pair.a])
  }
  function resetTune() { glowOverrides = ({}); glowCustom = false; send(["glow", "look", glowLook]) }
  readonly property var colourPairs: [
    { a: "#eef4ff", b: "#6f9bff" }, { a: "#fff1c9", b: "#c8891e" }, { a: "#ffe3ec", b: "#ff3d7f" },
    { a: "#b8ffe2", b: "#7a5cff" }, { a: "#ffd9a8", b: "#ff4d2e" }, { a: "#d4ffbf", b: "#1fd46b" }
  ]
  readonly property string pillThemeName: Themes.named(pillTheme).name
  property var vocabulary: []
  property string service: "unknown"
  // "softly" while the Instant model records with Softly's own engine.
  property string engine: "voxtype"
  readonly property string engineName: engine === "softly" ? "Softly's engine" : "Voxtype"
  property string daemon: "unknown"
  property string model: ""
  property string speechModel: ""  // fast | balanced | accurate, "" for a model Softly did not pick
  property var models: []          // [{id, name, detail, sizeMB, downloaded}]
  property var download: null      // {id, phase, progress, error} while a model downloads
  property var fixes: []           // [{from, to}]
  property string language: "en"
  property var languages: []       // [{code, name}]
  property bool langsOpen: false
  // The tab: glow, pill, voice (model, keys, language, switches), words or recent.
  property string page: "glow"
  // The voice tab is short enough to show its key and language choices unfolded.
  onPageChanged: if (page === "voice") { keysOpen = true; langsOpen = true }
  readonly property string languageName: (languages.find(l => l.code === language) || { name: language }).name
  property string heardDraft: ""
  property string typedDraft: ""
  property var recent: []       // [{text, at}], newest first
  property string version: ""
  property var setup: null      // {paste, voxtype, hypr, complete, hotkey, voxtypeInstalled, overlayOff}
  property bool setupRetry: false
  readonly property string hotkey: String(setting("hotkey", "F9") || "F9")
  // Hyprland key names read badly in sentences; name the common modifiers.
  readonly property string hotkeyLabel: ({ "Alt_R": "Right Alt", "Alt_L": "Left Alt", "Super_R": "Right Super", "Control_R": "Right Ctrl", "Shift_R": "Right Shift" })[hotkey] || hotkey
  // Keys that work on their own; any other Hyprland key name can still be set
  // with `omarchy bar set io.github.denonmaryland.softly hotkey <key>`.
  readonly property var hotkeyChoices: [
    { id: "F9", label: "F9" }, { id: "Alt_R", label: "Right Alt" }, { id: "Control_R", label: "Right Ctrl" }, { id: "Super_R", label: "Right Super" },
    { id: "F8", label: "F8" }, { id: "F10", label: "F10" }, { id: "F11", label: "F11" }, { id: "F12", label: "F12" }
  ]
  property bool keysOpen: false
  // Omarchy 4.5 binds dictation keys of its own (Alt + Space, Right Alt).
  // "softly" (the default) takes them back for Softly's key; "omarchy" leaves
  // them in charge and Softly binds none. Offered only where Omarchy has them.
  property string dictationMode: "softly"
  property var omarchyDictation: null   // null before Omarchy 4.5; else {backend, installed}
  readonly property bool omarchyMode: dictationMode === "omarchy" && !!omarchyDictation
  readonly property string omarchyBackendName: !omarchyDictation || !omarchyDictation.backend ? ""
    : ({ "voxtype": "Voxtype", "superwhisper": "Superwhisper" })[omarchyDictation.backend] || omarchyDictation.backend
  readonly property string omarchyKeysText: "Alt + Space, or hold Right Alt"
  readonly property bool setUp: !!(setup && setup.complete)
  property var update: null     // {current, latest, available, url} or {error}
  property bool checkingUpdate: false
  property string message: ""
  property var pending: []     // helper commands waiting their turn
  property string draft: ""
  // Keyboard rows: 0 sounds · 1 tap to start · 2 dictation key · 3 pill style (Enter opens, left/right picks) · 4 add field · 5 preview · 6+ words.
  property int cursor: 0
  readonly property int wordRow0: 6
  readonly property int rowCount: wordRow0 + vocabulary.length

  readonly property bool busy: readProc.running || writeProc.running || pending.length > 0
  readonly property string statusText: setup && !setup.complete ? "Not set up on this machine yet"
    : omarchyMode && !omarchyBackendName ? "Omarchy dictation has no app yet · Setup › Defaults › Dictation"
    : omarchyMode && !omarchyDictation.installed ? omarchyBackendName + " is not installed · Setup › Defaults › Dictation"
    : omarchyMode && omarchyDictation.backend !== "voxtype" ? "Omarchy's keys run " + omarchyBackendName + " · the pill is for Voxtype"
    : service !== "active" ? engineName + " is not running"
    : daemon === "recording" || daemon === "streaming" ? "Recording…"
    : daemon === "transcribing" ? "Transcribing…"
    : daemon === "idle" && omarchyMode ? "Ready · Omarchy's keys: " + omarchyKeysText
    : daemon === "idle" ? (tapToStart ? "Ready · tap " + hotkeyLabel + " to start, tap again to finish" : "Ready · hold " + hotkeyLabel + " while you talk") : "Starting…"

  function alphaOf(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function refresh() { if (!busy) readProc.running = true }
  function receive(text) {
    try {
      const s = JSON.parse(text)
      loaded = true
      sounds = s.sounds !== false
      pauseMedia = s.pauseMedia !== false
      pillTheme = s.pillTheme || "omarchy"
      tapToStart = s.tapToStart !== false
      submitWord = s.submitWord === true
      scratchThat = s.scratchThat !== false
      pill = s.pill !== false
      vocabulary = s.vocabulary || []
      service = s.service || "unknown"
      engine = s.engine === "softly" ? "softly" : "voxtype"
      daemon = s.daemon || "unknown"
      model = s.model || ""
      speechModel = s.speechModel || ""
      models = s.models || []
      download = s.download || null
      fixes = s.replacements || []
      language = s.language || "en"
      languages = s.languages || []
      recent = s.recent || []
      version = s.version || ""
      setup = s.setup || null
      if (message.indexOf("Setting up") === 0)
        setupRetry = !!(s.errors && s.errors.length) || !(setup && setup.complete)
      dictationMode = s.dictationMode === "omarchy" ? "omarchy" : "softly"
      omarchyDictation = s.omarchyDictation || null
      if (s.glow) { glowEnabled = s.glow.enabled !== false; glowLook = s.glow.look || "milk"; glowShuffle = s.glow.shuffle === true; glowCustom = s.glow.custom === true; const o = s.glow.overrides || ({}); if (JSON.stringify(o) !== JSON.stringify(glowOverrides)) glowOverrides = o }
      wideSetting = s.panelWide === true
      microphone = typeof s.microphone === "string" ? s.microphone : "Microphone"
      if (!expandedRead) { expandedRead = true; expanded = s.panelWide === true && !glass; if (setup && !setup.complete) page = "recent" }
      if (s.update) { update = s.update; checkingUpdate = false }
      if (s.errors && s.errors.length) message = s.errors.join("\n")
      else if (message.indexOf("Saving") === 0) message = "Saved · " + engineName + " restarted"
      else if (message.indexOf("Setting up") === 0) message = !(setup && setup.complete) ? "Setup did not finish" : omarchyMode ? "Set up · Omarchy's keys start dictation" : "Set up · hold " + hotkey + " to dictate"
      else if (message.indexOf("Removing") === 0) message = "Softly's setup was removed"
      else if (message.indexOf("Switching model") === 0 || message.indexOf("Switching language") === 0) message = download ? "" : "Saved · " + engineName + " restarted"
      else if (message.indexOf("Switching") === 0) message = ""
    } catch (e) { message = "Could not read dictation settings." }
  }
  function send(args) { pending = pending.concat([args]); drain() }
  function drain() {
    if (writeProc.running || readProc.running || !pending.length) return
    const args = pending[0]
    pending = pending.slice(1)
    writeProc.command = ["/usr/bin/python", helper].concat(args)
    writeProc.running = true
  }
  function setSounds(on) {
    sounds = on
    message = ""
    send(["set", "sounds", on ? "true" : "false"])
  }
  function setPauseMedia(on) {
    pauseMedia = on
    message = ""
    send(["set", "pause-media", on ? "true" : "false"])
  }
  function setTap(on) {
    tapToStart = on
    message = ""
    send(["set", "tap", on ? "true" : "false"])
  }
  function setPill(on) {
    pill = on
    message = ""
    send(["set", "pill", on ? "true" : "false"])
    previewDelay.restart()
  }
  function setSubmit(on) {
    submitWord = on
    message = ""
    send(["set", "submit", on ? "true" : "false"])
  }
  function setScratch(on) {
    scratchThat = on
    message = ""
    send(["set", "scratch", on ? "true" : "false"])
  }
  function setTheme(id) {
    if (id === pillTheme) return
    pillTheme = id
    message = ""
    send(["set", "theme", id])
    // Service.qml picks the file up live; show it on screen straight away.
    previewDelay.restart()
  }
  function setGlow(on) {
    glowEnabled = on
    message = ""
    send(["glow", on ? "on" : "off"])
    if (on) previewDelay.restart()
  }
  function setGlowShuffle(on) {
    glowShuffle = on
    message = ""
    send(["glow", "shuffle", on ? "on" : "off"])
  }
  function setGlowLook(id) {
    if (id === glowLook && !glowCustom) { previewDelay.restart(); return }
    glowLook = id
    glowCustom = false
    glowOverrides = ({})
    message = ""
    send(["glow", "look", id])
    previewDelay.restart()
  }
  // The Glow Lab's Copy settings puts the look on the clipboard as JSON;
  // control.py checks every value before saving it.
  function pasteGlow() {
    if (pasteProc.running) return
    message = ""
    pasteProc.running = true
  }
  function setHotkey(id) {
    if (id === hotkey) return
    message = setUp ? "Switching to " + (({ "Alt_R": "Right Alt", "Super_R": "Right Super", "Control_R": "Right Ctrl" })[id] || id) + "…" : ""
    send(["hotkey", id])
  }
  function setMode(id) {
    if (id === dictationMode) return
    dictationMode = id
    message = setUp ? "Switching dictation keys…" : ""
    send(["mode", id, hotkey])
  }
  function stepHotkey(dx) {
    let i = 0
    for (let k = 0; k < hotkeyChoices.length; k++) if (hotkeyChoices[k].id === hotkey) i = k
    setHotkey(hotkeyChoices[(i + dx + hotkeyChoices.length) % hotkeyChoices.length].id)
  }
  function stepTheme(dx) {
    let i = 0
    for (let k = 0; k < Themes.list.length; k++) if (Themes.list[k].id === pillTheme) i = k
    setTheme(Themes.list[(i + dx + Themes.list.length) % Themes.list.length].id)
  }
  Timer { id: previewDelay; interval: 250; onTriggered: root.preview() }
  function addWord() {
    const w = draft.trim()
    if (!w) return
    wordField.text = ""
    draft = ""
    message = "Saving and restarting " + engineName + "…"
    send(["add", w])
  }
  function removeWord(w) {
    message = "Saving and restarting " + engineName + "…"
    send(["remove", w])
  }
  function chooseModel(id) {
    if (id === speechModel && !download) return
    const m = models.find(x => x.id === id)
    message = m && m.downloaded ? "Switching model…" : ""
    send(["model", id])
  }
  function chooseLanguage(code) {
    if (code === language) return
    language = code
    message = "Switching language and restarting " + engineName + "…"
    send(["language", code])
  }
  function cancelDownload() { download = null; send(["cancel-download"]) }
  function addFix() {
    const heard = heardDraft.trim()
    if (!heard) return
    const typed = typedDraft.trim()
    heardField.text = ""; typedField.text = ""
    heardDraft = ""; typedDraft = ""
    message = ""
    send(["fix-add", heard, typed])
  }
  function removeFix(heard) { message = ""; send(["fix-remove", heard]) }
  function preview() { Quickshell.execDetached(["omarchy-shell", "io.github.denonmaryland.softly", "preview"]) }
  // The text goes to wl-copy on stdin, never on its command line, where other
  // local accounts could read a private dictation from the process list.
  function copyText(t) {
    if (copyProc.running) copyProc.running = false
    copyProc.pending = t
    copyProc.running = true
    message = "Copied"
  }
  function clearRecent() { recent = []; send(["clear-recent"]) }
  function runSetup() { message = "Setting up… Voxtype restarts and Hyprland reloads."; send(["setup", hotkey]) }
  function removeSetup() { message = "Removing Softly's setup…"; send(["teardown"]) }
  function checkUpdate() { checkingUpdate = true; update = null; send(["check-update"]) }
  function installUpdate() { message = "Updating with omarchy plugin update…"; send(["update"]) }
  readonly property string updateLabel: checkingUpdate ? "Checking…"
    : !update ? "Check for updates"
    : update.error ? "Try again"
    : update.available ? "Update to " + update.latest
    : "Up to date"
  function ago(at) {
    const s = Math.max(0, Math.floor(Date.now() / 1000 - at))
    return s < 60 ? "just now" : s < 3600 ? Math.floor(s / 60) + " min ago" : s < 86400 ? Math.floor(s / 3600) + " h ago" : "earlier"
  }
  function activate() {
    if (cursor === 0) setSounds(!sounds)
    else if (cursor === 1) setTap(!tapToStart)
    else if (cursor === 2) keysOpen = !keysOpen
    else if (cursor === 3) stylesOpen = !stylesOpen
    else if (cursor === 4) wordField.forceActiveFocus()
    else if (cursor === 5) preview()
    else if (cursor - wordRow0 < vocabulary.length) removeWord(vocabulary[cursor - wordRow0])
  }
  onRowCountChanged: if (cursor >= rowCount) cursor = Math.max(0, rowCount - 1)
  Component.onCompleted: refresh()
  onOpenedChanged: {
    if (opened) { message = ""; expanded = glass ? false : wideSetting; refresh(); poll.restart() }
    else { poll.stop(); stylesOpen = false; keysOpen = false; langsOpen = false; galleryFocus = -1; keyboard.forceActiveFocus() }
  }

  // Daemon state changes outside this panel; keep the status line honest while it is open.
  Timer { id: poll; interval: 2000; repeat: true; onTriggered: root.refresh() }

  IpcHandler {
    target: "io.github.denonmaryland.softly.settings"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    // Opens on a tab: glow, pill, voice, words or recent (main and settings still work).
    function show(name: string): void { root.page = ({ main: "glow", settings: "voice" })[name] || name; root.open() }
    function expand(on: bool): void { if (root.expanded !== on) root.toggleExpanded() }
    // UI checks only: draw the Solid Glass card in one state (idle, listening,
    // processing, done, error) without the microphone. "done" shows a stand-in
    // line, never a real dictation.
    function face(name: string): void { glassCard.stage(name) }
    function state(): string {
      return JSON.stringify({loaded: root.loaded, hotkey: root.hotkey, keysOpen: root.keysOpen, sounds: root.sounds, tapToStart: root.tapToStart, pillTheme: root.pillTheme, vocabulary: root.vocabulary,
                             service: root.service, daemon: root.daemon, model: root.model, message: root.message})
    }
  }
  Process {
    id: copyProc
    property string pending: ""
    command: ["wl-copy"]
    stdinEnabled: true
    onStarted: { write(pending); pending = ""; stdinEnabled = false }
    onExited: stdinEnabled = true
  }

  Process {
    id: readProc
    command: ["/usr/bin/python", root.helper, "state"]
    stdout: StdioCollector { onStreamFinished: root.receive(text) }
    onExited: Qt.callLater(root.drain)
  }
  Process {
    id: pasteProc
    command: ["sh", "-c", "wl-paste --no-newline 2>/dev/null | head -c 65536 | /usr/bin/python \"$1\" glow import", "sh", root.helper]
    stdout: StdioCollector { onStreamFinished: { root.receive(text); if (!root.message) { root.message = "Glow look pasted"; root.previewDelay.restart() } } }
  }
  Process {
    id: writeProc
    stdout: StdioCollector { onStreamFinished: root.receive(text) }
    onExited: function(code, status) {
      if (code !== 0 && root.message.indexOf("Could not") < 0) root.message = "Could not save. Reopen this panel to retry."
      Qt.callLater(root.drain)
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰍬"
    tooltipText: "Softly · sounds, vocabulary & status"
    onPressed: if (!(root.popup && root.popup.commitHover(root))) root.toggle()
  }

  // The popup host is Omarchy's stock card, or the frosted host from the
  // denon.bar plugin when that is installed. The content is reparented into
  // whichever loads (hosts/*.qml).
  property bool hostChosen: false
  property bool useGlassHost: false
  readonly property var popup: hostLoader.item
  readonly property Item keyboardItem: keyboard
  readonly property real contentImplicitHeight: cardMode ? glassCard.implicitHeight : side.implicitHeight + Style.space(12) + (page === "glow" ? galleryCol.implicitHeight : content.implicitHeight)
  FileView {
    path: root.pluginDir + "/../denon.bar/panels/PopupPanel.qml"
    printErrors: false
    onLoaded: { root.useGlassHost = true; root.hostChosen = true }
    onLoadFailed: root.hostChosen = true
  }
  onHostChosenChanged: hostLoader.setSource(useGlassHost ? "hosts/GlassHost.qml" : "hosts/StockHost.qml",
                                            { softly: root, anchorItem: button, bar: root.bar })
  Loader { id: hostLoader }
  Item { id: parking; visible: false; width: Style.space(420); height: Style.space(700) }

    PanelKeyCatcher {
      id: keyboard
      parent: root.popup ? root.popup.slot : parking
      anchors.fill: parent
      blocked: wordField.activeFocus || heardField.activeFocus || typedField.activeFocus || searchField.activeFocus
      onCloseRequested: root.close()
      onTabRequested: function(direction) { if (!root.cardMode) root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (root.cardMode) return
        if (root.page === "glow") {
          const n = root.galleryIds.length
          if (!n) return
          const from = root.galleryFocus < 0 ? Math.max(0, root.galleryIds.indexOf(root.glowLook)) : root.galleryFocus
          root.galleryFocus = Math.max(0, Math.min(n - 1, from + dx + dy * grid.cols))
          grid.positionViewAtIndex(root.galleryFocus, GridView.Contain)
          return
        }
        if (dy) root.cursor = Math.max(0, Math.min(root.rowCount - 1, root.cursor + dy))
        else if (dx && root.cursor === 3 && root.stylesOpen) root.stepTheme(dx)
        else if (dx && root.cursor === 2 && root.keysOpen && !root.omarchyMode) root.stepHotkey(dx)
      }
      onActivateRequested: {
        if (root.cardMode) return
        if (root.page === "glow") { if (root.galleryFocus >= 0 && root.galleryIds[root.galleryFocus]) root.setGlowLook(root.galleryIds[root.galleryFocus]) }
        else root.activate()
      }
      onTextKey: function(text, modifiers) {
        if (root.cardMode) { if (text === "p" || text === "P") root.preview(); return }
        if (text === "e" || text === "E") root.toggleExpanded()
        else if (text === "/" && root.page === "glow" && root.expanded) searchField.forceActiveFocus()
        else if (text >= "1" && text <= "5") root.page = root.tabs[Number(text) - 1].id
        else if (text === "p" || text === "P") root.preview()
      }

      // ---------- Stage: hero + tabs (+ tuning in the wide window) ----------
      GlassCard {
        id: glassCard
        visible: root.cardMode
        width: parent.width
        softly: root
        sg: root.sg
      }

      Column {
        id: side
        visible: !root.cardMode
        x: 0; y: 0
        width: root.expanded ? root.sidebarWidth : parent.width
        spacing: Style.space(12)

        // The current look, drawn live by the same shader as the real glow.
        Item {
          id: hero
          width: parent.width
          height: Style.space(root.expanded ? 196 : 188)
          GlowSurface {
            id: heroSurface
            anchors.fill: parent
            look: root.glowResolved
            time: root.demoTime
            level: root.demoLevel
            radius: Style.space(14)
            cellScale: 0.75
            particles: root.glowEnabled
            opacity: root.glowEnabled ? 1 : 0.3
          }
          Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: parent.height * 0.55; radius: Style.space(14)
            gradient: Gradient {
              GradientStop { position: 0; color: "transparent" }
              GradientStop { position: 1; color: Qt.rgba(0.04, 0.06, 0.09, 0.6) }
            }
          }
          Rectangle { anchors.fill: parent; radius: Style.space(14); color: "transparent"; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.1) }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            enabled: root.service === "active" && root.daemon === "idle"
            onClicked: root.preview()
          }
          Rectangle {
            x: Style.space(12); y: Style.space(12)
            height: Style.space(24); width: statusRow.implicitWidth + Style.space(18); radius: height / 2
            color: Qt.rgba(0.04, 0.06, 0.09, 0.62)
            Row {
              id: statusRow
              anchors.centerIn: parent
              spacing: Style.space(7)
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(7); height: width; radius: width / 2
                color: root.statusShort === "LISTENING" ? "#ffb45c" : root.statusShort.indexOf("READY") === 0 ? "#7bd88f" : "#8c98ae"
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.statusShort
                color: "#e8edf5"
                font.family: root.family; font.pixelSize: Style.font.caption - 1; font.weight: Font.DemiBold; font.letterSpacing: 0.8
              }
            }
          }
          Rectangle {
            anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Style.space(12)
            height: Style.space(24); width: expandRow.implicitWidth + Style.space(18); radius: height / 2
            color: Qt.rgba(0.04, 0.06, 0.09, expandMouse.containsMouse ? 0.8 : 0.62)
            Row {
              id: expandRow
              anchors.centerIn: parent
              spacing: Style.space(6)
              Text { anchors.verticalCenter: parent.verticalCenter; text: root.expanded ? "󰊔" : "󰊓"; color: "#e8edf5"; font.family: root.family; font.pixelSize: Style.font.caption }
              Text { anchors.verticalCenter: parent.verticalCenter; text: root.expanded ? "Compact" : "Expand"; color: "#e8edf5"; font.family: root.family; font.pixelSize: Style.font.caption }
            }
            MouseArea { id: expandMouse; anchors.fill: parent; anchors.margins: -Style.space(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleExpanded() }
          }
          Column {
            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: Style.space(14)
            spacing: Style.space(1)
            Text {
              text: root.glowEnabled ? "RECORDING GLOW" : "RECORDING GLOW · OFF"
              color: Qt.rgba(0.91, 0.93, 0.96, 0.75)
              font.family: root.family; font.pixelSize: Style.font.caption - 1; font.weight: Font.DemiBold; font.letterSpacing: 1.4
            }
            Row {
              spacing: Style.space(10)
              Text {
                text: root.glowName
                color: "#f4f7fb"
                font.family: root.serif; font.pixelSize: Style.space(root.expanded ? 46 : 42)
              }
              Text {
                visible: root.glowCustom
                y: parent.height - height - Style.space(9)
                text: "tuned"
                color: Qt.rgba(0.91, 0.93, 0.96, 0.7)
                font.family: root.family; font.pixelSize: Style.font.caption; font.italic: true
              }
            }
          }
        }

        // Five tabs; 1–5 jump straight to one.
        Rectangle {
          width: parent.width
          height: Style.space(38)
          radius: Style.space(11)
          color: root.alphaOf(root.fg, 0.05)
          border.width: 1; border.color: root.alphaOf(root.fg, 0.09)
          Row {
            anchors.fill: parent; anchors.margins: Style.space(3)
            spacing: Style.space(2)
            Repeater {
              model: root.tabs
              delegate: Rectangle {
                id: tabItem
                required property var modelData
                readonly property bool on: root.page === modelData.id
                width: (parent.width - 4 * Style.space(2)) / 5
                height: parent.height
                radius: Style.space(8)
                color: on ? root.alphaOf(root.fg, 0.13) : (tabMouse.containsMouse ? root.alphaOf(root.fg, 0.06) : "transparent")
                Text {
                  anchors.centerIn: parent
                  text: tabItem.modelData.label
                  color: root.fg
                  opacity: tabItem.on ? 1 : 0.62
                  font.family: root.family; font.pixelSize: Style.font.caption + 1
                  font.weight: tabItem.on ? Font.DemiBold : Font.Normal
                }
                MouseArea { id: tabMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.page = tabItem.modelData.id }
              }
            }
          }
        }

        // Tune this look (wide window, Glow tab): overrides on top of the look.
        Column {
          visible: root.expanded && root.page === "glow"
          width: parent.width
          spacing: Style.space(10)
          topPadding: Style.space(2)
          Item {
            width: parent.width; height: tuneHead.implicitHeight
            Text { id: tuneHead; text: "TUNE THIS LOOK"; color: root.fg; opacity: 0.55; font.family: root.family; font.pixelSize: Style.font.caption - 1; font.weight: Font.DemiBold; font.letterSpacing: 1.2 }
            Text {
              anchors.right: parent.right
              visible: root.glowCustom
              text: "Reset"
              color: root.accent
              font.family: root.family; font.pixelSize: Style.font.caption
              MouseArea { anchors.fill: parent; anchors.margins: -Style.space(4); cursorShape: Qt.PointingHandCursor; onClicked: root.resetTune() }
            }
          }
          TuneSlider { width: parent.width; label: "Strength"; key: "strength"; value: root.glowResolved.strength; maximum: 1.6 }
          TuneSlider {
            width: parent.width; label: "Reach"; key: "reach"; value: root.glowResolved.reach; maximum: 1
            valueText: value < 0.12 ? "Edge" : value > 0.88 ? "Whole window" : value.toFixed(2)
          }
          Row {
            spacing: Style.space(8)
            Text { width: Style.space(66); anchors.verticalCenter: parent.verticalCenter; text: "Colour"; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body }
            Repeater {
              model: root.colourPairs
              delegate: Rectangle {
                id: swatchDot
                required property var modelData
                readonly property bool on: String(root.glowResolved.colA).toLowerCase() === modelData.a
                width: Style.space(24); height: width; radius: width / 2
                gradient: Gradient {
                  GradientStop { position: 0; color: swatchDot.modelData.a }
                  GradientStop { position: 1; color: swatchDot.modelData.b }
                }
                border.width: on ? 2 : 0
                border.color: root.fg
                MouseArea { anchors.fill: parent; anchors.margins: -Style.space(2); cursorShape: Qt.PointingHandCursor; onClicked: root.tuneColours(swatchDot.modelData) }
              }
            }
          }
          Row {
            spacing: Style.space(6)
            Text { width: Style.space(66); anchors.verticalCenter: parent.verticalCenter; text: "Texture"; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body }
            Repeater {
              model: [{ id: "smooth", label: "Smooth" }, { id: "grain", label: "Grain" }, { id: "dither", label: "Dither" }, { id: "ascii", label: "@ascii" }]
              delegate: ChoiceChip {
                required property var modelData
                label: modelData.label
                on: root.glowResolved.tex === modelData.id
                onPicked: root.tuneGlow("tex", modelData.id)
              }
            }
          }
          Text { text: "Glows from"; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body }
          Row {
            width: parent.width
            spacing: Style.space(8)
            Repeater {
              model: [{ id: "bottom", label: "Bottom" }, { id: "sides", label: "Sides" }, { id: "all", label: "All edges" }]
              delegate: Rectangle {
                id: edgeTile
                required property var modelData
                required property int index
                readonly property bool on: root.glowResolved.edges === modelData.id
                width: (parent.width - 2 * Style.space(8)) / 3
                height: Style.space(58)
                radius: Style.space(10)
                color: on ? root.alphaOf(root.fg, 0.1) : "transparent"
                border.width: 1
                border.color: on ? root.accent : root.alphaOf(root.fg, 0.14)
                Column {
                  anchors.centerIn: parent
                  spacing: Style.space(6)
                  Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Style.space(44); height: Style.space(28); radius: Style.space(5)
                    color: "transparent"
                    border.width: 1.5; border.color: root.alphaOf(root.fg, 0.55)
                    clip: true
                    Rectangle {
                      visible: edgeTile.index === 0
                      anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 2
                      height: parent.height * 0.55; radius: Style.space(3)
                      gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: root.alphaOf(root.accent, 0.95) } }
                    }
                    Rectangle {
                      visible: edgeTile.index === 1
                      anchors.fill: parent; anchors.margins: 2; radius: Style.space(3)
                      gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: root.alphaOf(root.accent, 0.8) } GradientStop { position: 0.35; color: "transparent" } GradientStop { position: 0.65; color: "transparent" } GradientStop { position: 1; color: root.alphaOf(root.accent, 0.8) } }
                    }
                    Rectangle {
                      visible: edgeTile.index === 2
                      anchors.fill: parent; anchors.margins: 2; radius: Style.space(3)
                      color: "transparent"; border.width: Style.space(4); border.color: root.alphaOf(root.accent, 0.7)
                    }
                  }
                  Text { anchors.horizontalCenter: parent.horizontalCenter; text: edgeTile.modelData.label; color: root.fg; opacity: edgeTile.on ? 1 : 0.65; font.family: root.family; font.pixelSize: Style.font.caption }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.tuneGlow("edges", edgeTile.modelData.id) }
              }
            }
          }
        }
      }

      // Wide window: the main switches sit at the foot of the sidebar.
      Column {
        visible: root.expanded
        x: 0
        width: root.sidebarWidth
        anchors.bottom: parent.bottom
        spacing: Style.space(7)
        Rectangle { width: parent.width; height: 1; color: root.alphaOf(root.fg, 0.1) }
        QuickToggles { width: parent.width }
      }

      // ---------- Glow tab: every look, live ----------
      Item {
        id: gallery
        visible: root.page === "glow" && !root.cardMode
        x: root.expanded ? root.sidebarWidth + Style.space(24) : 0
        y: root.expanded ? 0 : side.height + Style.space(12)
        width: parent.width - x
        height: parent.height - y

        Column {
          id: galleryCol
          width: parent.width
          spacing: Style.space(12)

          Item {
            visible: root.expanded
            width: parent.width
            height: Style.space(52)
            Column {
              anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)
              Text { text: "Looks"; color: root.fg; font.family: root.family; font.pixelSize: Style.space(28); font.weight: Font.Bold; font.letterSpacing: -0.4 }
              Text { text: root.glowShuffle ? "Shuffle is on · a different one of the " + Looks.ORDER.length + " glows every time you dictate" : Looks.ORDER.length + " glows · click one to keep it and see it on your desktop"; color: root.fg; opacity: 0.55; font.family: root.family; font.pixelSize: Style.font.caption }
            }
            // Shuffle: a random look every dictation instead of the one picked here.
            Rectangle {
              id: shuffleChip
              anchors.right: searchBox.left; anchors.rightMargin: Style.space(8); anchors.verticalCenter: parent.verticalCenter
              width: shuffleText.implicitWidth + Style.space(28); height: Style.space(36); radius: Style.space(10)
              color: root.glowShuffle ? root.alphaOf(root.accent, 0.22) : (shuffleMouse.containsMouse ? root.alphaOf(root.fg, 0.08) : root.alphaOf(root.fg, 0.05))
              border.width: 1; border.color: root.glowShuffle ? root.accent : root.alphaOf(root.fg, 0.12)
              Text {
                id: shuffleText
                anchors.centerIn: parent
                text: "󰒟  Shuffle"
                color: root.fg; opacity: root.glowShuffle ? 1 : 0.75
                font.family: root.family; font.pixelSize: Style.font.body
                font.weight: root.glowShuffle ? Font.DemiBold : Font.Normal
              }
              MouseArea { id: shuffleMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.setGlowShuffle(!root.glowShuffle) }
            }
            Rectangle {
              id: searchBox
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              width: Style.space(260); height: Style.space(36); radius: Style.space(10)
              color: root.alphaOf(root.fg, 0.05)
              border.width: 1; border.color: searchField.activeFocus ? root.accent : root.alphaOf(root.fg, 0.12)
              Text { x: Style.space(12); anchors.verticalCenter: parent.verticalCenter; text: "󰍉"; color: root.fg; opacity: 0.55; font.family: root.family; font.pixelSize: Style.font.body }
              TextInput {
                id: searchField
                x: Style.space(34); width: parent.width - x - Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                color: root.fg; font.family: root.family; font.pixelSize: Style.font.body
                clip: true
                onTextChanged: { root.galleryQuery = text; root.galleryFocus = -1 }
                Keys.onEscapePressed: { text = ""; keyboard.forceActiveFocus() }
                Keys.onReturnPressed: keyboard.forceActiveFocus()
                Text { visible: !searchField.text; text: "Search looks"; color: root.fg; opacity: 0.45; font: searchField.font }
              }
            }
          }

          SwitchRow {
            visible: !root.expanded
            width: parent.width
            title: "Shuffle looks"
            caption: "A different glow at random every time you dictate"
            checked: root.glowShuffle
            onToggled: root.setGlowShuffle(!root.glowShuffle)
          }

          // Categories
          Flickable {
            width: parent.width
            height: Style.space(30)
            contentWidth: chipRow.implicitWidth
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Row {
              id: chipRow
              spacing: Style.space(6)
              Repeater {
                model: [{ id: "all", name: "All" }].concat(Looks.CATEGORIES)
                delegate: Rectangle {
                  id: catChip
                  required property var modelData
                  readonly property bool on: root.galleryCat === modelData.id
                  height: Style.space(30); radius: height / 2
                  width: catText.implicitWidth + Style.space(24)
                  color: on ? root.alphaOf(root.accent, 0.22) : (catMouse.containsMouse ? root.alphaOf(root.fg, 0.07) : "transparent")
                  border.width: 1; border.color: on ? root.accent : root.alphaOf(root.fg, 0.14)
                  Text {
                    id: catText
                    anchors.centerIn: parent
                    text: (root.expanded || catChip.modelData.id === "all" ? catChip.modelData.name : catChip.modelData.name.split(" ")[0]) + "  " + root.catCount(catChip.modelData.id)
                    color: root.fg
                    opacity: catChip.on ? 1 : 0.75
                    font.family: root.family; font.pixelSize: Style.font.caption
                    font.weight: catChip.on ? Font.DemiBold : Font.Normal
                  }
                  MouseArea { id: catMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.galleryCat = catChip.modelData.id; root.galleryFocus = -1 } }
                }
              }
            }
          }

          GridView {
            id: grid
            width: parent.width
            readonly property int cols: root.expanded ? Math.max(3, Math.floor(width / Style.space(210))) : 3
            readonly property real thumbH: Math.round((cellWidth - Style.space(12)) * 0.6)
            cellWidth: Math.floor(width / cols)
            cellHeight: thumbH + Style.space(36)
            height: root.expanded
              ? Math.max(cellHeight, gallery.height - y - wideFooter.height - galleryCol.spacing - pasteLink.height - galleryCol.spacing)
              : Math.round(cellHeight * 2.35)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 0
            model: root.galleryIds
            delegate: Item {
              id: tile
              required property string modelData
              required property int index
              readonly property var lk: Looks.LOOKS[modelData]
              readonly property bool selected: root.glowLook === modelData
              readonly property bool focusedKey: root.galleryFocus === index
              width: grid.cellWidth
              height: grid.cellHeight
              Column {
                x: Style.space(6)
                width: parent.width - Style.space(12)
                spacing: Style.space(7)
                Item {
                  width: parent.width
                  height: grid.thumbH
                  GlowSurface {
                    id: tileSurface
                    anchors.fill: parent
                    look: tile.lk
                    time: root.demoTime
                    level: tileMouse.containsMouse ? root.demoLevel : 0.45 + 0.35 * root.demoLevel
                    radius: Style.space(10)
                    cellScale: Math.max(0.4, width / Style.space(620))
                    particles: tileMouse.containsMouse
                  }
                  FrameAnimation { running: tileMouse.containsMouse && root.opened; onTriggered: tileSurface.advance(Math.min(0.05, frameTime)) }
                  Rectangle {
                    anchors.fill: parent; anchors.margins: -Style.space(3)
                    radius: Style.space(13)
                    color: "transparent"
                    border.width: tile.selected ? 2 : (tileMouse.containsMouse || tile.focusedKey ? 1.5 : 0)
                    border.color: tile.selected ? root.accent : root.alphaOf(root.fg, 0.55)
                  }
                  Rectangle {
                    visible: tile.selected
                    anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Style.space(7)
                    width: Style.space(20); height: width; radius: width / 2
                    color: root.accent
                    Text { anchors.centerIn: parent; text: "󰄬"; color: "#0b1018"; font.family: root.family; font.pixelSize: Style.font.caption }
                  }
                }
                Item {
                  width: parent.width
                  height: tileName.implicitHeight
                  Text {
                    id: tileName
                    width: parent.width - tileCat.implicitWidth - Style.space(6)
                    elide: Text.ElideRight
                    text: tile.lk.name
                    color: root.fg
                    opacity: tile.selected ? 1 : 0.85
                    font.family: root.family; font.pixelSize: Style.font.caption + 1
                    font.weight: tile.selected ? Font.DemiBold : Font.Normal
                  }
                  Text {
                    id: tileCat
                    visible: root.expanded
                    anchors.right: parent.right; anchors.baseline: tileName.baseline
                    text: root.catName(tile.lk.cat).split(" ")[0]
                    color: root.fg; opacity: 0.45
                    font.family: root.family; font.pixelSize: Style.font.caption - 1
                  }
                }
              }
              MouseArea {
                id: tileMouse
                anchors.fill: parent
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                enabled: root.loaded
                onClicked: { root.galleryFocus = tile.index; root.setGlowLook(tile.modelData) }
              }
            }
          }

          // Compact card: the three main switches as one row.
          QuickToggles { visible: !root.expanded; width: parent.width }

          Text {
            id: pasteLink
            width: parent.width
            text: root.message ? root.message : "Paste a look from the Glow Lab"
            color: root.message ? root.fg : root.accent
            opacity: pasteMouse.containsMouse ? 1 : 0.8
            elide: Text.ElideRight
            font.family: root.family; font.pixelSize: Style.font.caption
            MouseArea { id: pasteMouse; anchors.fill: parent; anchors.margins: -Style.space(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; enabled: root.loaded; onClicked: root.pasteGlow() }
          }

          Item {
            id: wideFooter
            visible: root.expanded
            width: parent.width
            height: visible ? Style.space(28) : 0
            Rectangle { width: parent.width; height: 1; color: root.alphaOf(root.fg, 0.1) }
            Text {
              anchors.left: parent.left; anchors.bottom: parent.bottom
              text: root.loaded ? root.statusText : "Checking…"
              color: root.fg; opacity: 0.55
              font.family: root.family; font.pixelSize: Style.font.caption
            }
            Text {
              anchors.right: parent.right; anchors.bottom: parent.bottom
              text: "/ search   ←→ browse   ↵ keep   P preview   E compact"
              color: root.fg; opacity: 0.45
              font.family: "JetBrains Mono"; font.pixelSize: Style.font.caption - 1
            }
          }
        }
      }

      // The popover is capped at the screen's height; the rest scrolls.
      Flickable {
        id: scroller
        visible: root.page !== "glow" && !root.cardMode
        x: root.expanded ? root.sidebarWidth + Style.space(24) : 0
        y: root.expanded ? 0 : side.height + Style.space(12)
        width: parent.width - x
        height: parent.height - y
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

      Column {
        id: content
        width: scroller.width
        spacing: Style.space(12)

        // ---------- Sub-page title, with the way back ----------
        Column {
          visible: false
          width: parent.width
          spacing: Style.space(3)
          Text {
            text: "‹ Softly"
            color: root.accent
            font.family: root.family; font.pixelSize: Style.font.caption; font.weight: Font.DemiBold
            MouseArea { anchors.fill: parent; anchors.margins: -Style.space(6); cursorShape: Qt.PointingHandCursor; onClicked: root.page = "main" }
          }
          Text {
            text: root.page === "words" ? "Words" : "Key, language & pill"
            color: root.fg; font.family: root.family; font.pixelSize: Style.font.title; font.bold: true
          }
        }

        // ---------- Header: title and live status ----------
        Column {
          visible: false
          width: parent.width
          spacing: Style.space(3)
          Text {
            text: "Softly"
            color: root.fg
            font.family: root.family
            font.pixelSize: Style.font.title
            font.bold: true
          }
          Row {
            spacing: Style.space(7)
            Rectangle {
              width: Style.space(7); height: width; radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: root.service !== "active" ? root.alphaOf(root.fg, 0.35)
                   : root.daemon === "idle" ? root.accent : root.fg
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: root.loaded ? root.statusText : "Checking…"
              color: root.fg
              opacity: 0.75
              font.family: root.family
              font.pixelSize: Style.font.caption
            }
          }
        }


        // ---------- Set up: three writes, each with consent and a backup ----------
        Column {
          visible: (root.loaded && root.setup && (root.setupRetry || !root.setup.complete || root.setup.stale || (root.setup.hotkey && root.setup.hotkey !== root.hotkey)))
          width: parent.width
          spacing: Style.space(8)
          Text {
            text: root.setupRetry ? "RETRY SETUP" : !root.setUp ? "SET UP" : root.setup.hotkey && root.setup.hotkey !== root.hotkey ? "NEW KEY" : "UPDATE"
            color: root.fg; opacity: 0.6
            font.family: root.family; font.pixelSize: Style.font.caption; font.weight: Font.DemiBold
          }
          Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: root.setupRetry
              ? "Setup did not finish. Apply again to retry; Voxtype restarts to load its settings."
              : root.setUp && root.setup.hotkey && root.setup.hotkey !== root.hotkey
              ? "The dictation key in Softly's settings is " + root.hotkey + ", but Hyprland is set up for " + root.setup.hotkey + "."
              : root.setUp
              ? "Softly's Hyprland module (~/.config/hypr/softly.lua) was written by an earlier version or for the other dictation keys setting. Apply rewrites it; Voxtype restarts and Hyprland reloads."
              : "Softly writes three things on this machine, each backed up first: the paste helper to ~/.local/bin, Voxtype's output settings (clipboard through that helper, its own overlay off), and ~/.config/hypr/softly.lua " + (root.omarchyMode ? "(Esc to cancel; Omarchy's own keys start dictation)" : "for the " + root.hotkey + " key") + ", loaded by one marked line at the end of hyprland.lua. Remove it any time from this panel."
            color: root.fg; opacity: 0.7
            font.family: root.family; font.pixelSize: Style.font.caption
          }
          Column {
            visible: !root.setUp
            spacing: Style.space(2)
            Repeater {
              model: [["paste", "Paste helper"], ["voxtype", "Voxtype output"], ["hypr", "Hyprland key"]]
              delegate: Text {
                required property var modelData
                text: (root.setup && root.setup[modelData[0]] ? "󰄬  " : "○  ") + modelData[1]
                color: root.fg; opacity: root.setup && root.setup[modelData[0]] ? 0.9 : 0.55
                font.family: root.family; font.pixelSize: Style.font.caption
              }
            }
          }
          Text {
            visible: root.setup && !root.setup.voxtypeInstalled
            width: parent.width; wrapMode: Text.WordWrap
            text: "Voxtype is not installed. Install it first from Omarchy's menu (" + (root.omarchyDictation ? "Setup › Defaults › Dictation › Voxtype" : "Install › AI › Dictation") + "), then set up Softly."
            color: root.fg; opacity: 0.8
            font.family: root.family; font.pixelSize: Style.font.caption
          }
          Text {
            visible: !!(root.setup && root.setup.voxtypeInstalled && !root.setup.overlayOff)
            width: parent.width; wrapMode: Text.WordWrap
            text: "Seeing two recording indicators? Set up Softly to turn off Voxtype's overlay and use just Softly's pill."
            color: root.fg; opacity: 0.8
            font.family: root.family; font.pixelSize: Style.font.caption
          }
          Button {
            text: !root.setUp ? "Set up Softly" : root.omarchyMode ? "Apply" : "Apply " + root.hotkey
            foreground: root.fg
            fontFamily: root.family
            bordered: true
            active: true
            enabled: !root.busy && root.setup && root.setup.voxtypeInstalled
            onClicked: root.runSetup()
          }
        }

        PanelSeparator { visible: (root.loaded && root.setup && !root.setup.complete); foreground: root.fg }


        // ---------- Speech model: three sizes of the same engine ----------
        Column {
          visible: root.page === "voice"
          width: parent.width
          spacing: Style.space(8)
          Column {
            width: parent.width
            spacing: Style.space(2)
            Item {
              width: parent.width
              height: modelTitle.implicitHeight
              Text { id: modelTitle; text: "Model"; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body; font.weight: Font.DemiBold }
              Text {
                anchors.right: parent.right; anchors.baseline: modelTitle.baseline
                text: root.speechModel === "parakeet" ? "Detects language" : root.speechModel === "instant" ? "English" : root.languageName
                color: root.fg; opacity: langLinkMouse.containsMouse ? 0.9 : 0.55
                font.family: root.family; font.pixelSize: Style.font.caption
                // Language lives further down this tab; unfold it and bring it into view.
                MouseArea { id: langLinkMouse; anchors.fill: parent; anchors.margins: -Style.space(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onClicked: { root.langsOpen = true; scroller.contentY = Math.max(0, Math.min(languageBlock.y, scroller.contentHeight - scroller.height)) } }
              }
            }
            // Only when there is something to say: a failure, a model Softly
            // did not pick, or Parakeet's missing vocabulary hints.
            Text {
              readonly property string note: root.download && root.download.phase === "failed" ? "Download failed · " + (root.download.error || "try again")
                : root.speechModel === "" && root.model ? root.model.replace(/^ggml-/, "").replace(/\.bin$/, "") + " · set in Voxtype"
                : root.speechModel === "parakeet" ? "Vocabulary hints don't apply to Parakeet; fixes do."
                : ""
              visible: note.length > 0
              width: parent.width; wrapMode: Text.WordWrap
              text: note
              color: root.alphaOf(root.fg, 0.5); font.family: root.family; font.pixelSize: Style.font.caption
            }
          }
          Row {
            id: modelChips
            width: parent.width
            spacing: Style.space(6)
            readonly property real cell: Math.floor((width - (root.models.length - 1) * spacing) / Math.max(1, root.models.length))
            Repeater {
              model: root.models
              delegate: Rectangle {
                id: mchip
                required property var modelData
                readonly property bool selected: modelData.id === root.speechModel
                readonly property bool fetching: !!(root.download && root.download.id === modelData.id && root.download.phase !== "failed")
                width: modelChips.cell; height: Style.space(42); radius: Style.space(8)
                color: root.alphaOf(root.fg, mchipMouse.containsMouse ? 0.1 : 0.05)
                border.width: selected ? 2 : 1
                border.color: selected ? root.accent : root.alphaOf(root.fg, 0.14)
                Column {
                  anchors.centerIn: parent
                  spacing: Style.space(1)
                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: mchip.modelData.name
                    color: root.fg
                    opacity: mchip.selected ? 1 : 0.8
                    font.family: root.family; font.pixelSize: Style.font.caption
                    font.weight: mchip.selected ? Font.DemiBold : Font.Normal
                  }
                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: mchip.fetching ? (root.download.phase === "verifying" ? "Verifying…" : Math.round((root.download.progress || 0) * 100) + "% · cancel")
                      : mchip.selected ? "In use"
                      : mchip.modelData.downloaded ? "Ready"
                      : mchip.modelData.sizeMB + " MB"
                    color: root.fg
                    opacity: 0.5
                    font.family: root.family; font.pixelSize: Style.font.caption - 1
                  }
                }
                MouseArea {
                  id: mchipMouse
                  anchors.fill: parent
                  hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  enabled: root.loaded && !root.busy
                  onClicked: mchip.fetching ? root.cancelDownload() : root.chooseModel(mchip.modelData.id)
                }
              }
            }
          }
        }


        SwitchRow {
          visible: root.page === "voice"
          width: parent.width
          title: "Play sounds"
          caption: "A subtle cue when recording starts and ends"
          checked: root.sounds
          focusRing: root.cursor === 0
          onToggled: root.setSounds(!root.sounds)
          onHoveredIn: root.cursor = 0
        }


        SwitchRow {
          visible: root.page === "voice"
          width: parent.width
          title: "Pause media while dictating"
          caption: "Music and videos pause when you start talking and resume when you stop"
          checked: root.pauseMedia
          onToggled: root.setPauseMedia(!root.pauseMedia)
        }


        SwitchRow {
          // Omarchy's own keys toggle (Alt + Space) and hold (Right Alt) without Softly.
          visible: root.page === "voice" && !root.omarchyMode
          width: parent.width
          title: "Tap to start and stop"
          caption: root.tapToStart ? "Tap once, talk, tap again to finish. Holding still works." : "Off: hold " + root.hotkeyLabel + " while you talk, let go to finish"
          checked: root.tapToStart
          focusRing: root.cursor === 1
          onToggled: root.setTap(!root.tapToStart)
          onHoveredIn: root.cursor = 1
        }


        SwitchRow {
          visible: root.page === "voice"
          width: parent.width
          title: "Say “submit” to send"
          caption: "End with “submit” and Softly presses Enter after pasting"
          checked: root.submitWord
          enabled: !root.busy
          onToggled: root.setSubmit(!root.submitWord)
        }

        SwitchRow {
          visible: root.page === "voice"
          width: parent.width
          title: "Say “scratch that” to undo"
          caption: "Drops the sentence you just said, and what comes after takes its place"
          checked: root.scratchThat
          enabled: !root.busy
          onToggled: root.setScratch(!root.scratchThat)
        }


        // ---------- Recent dictations (runtime only; gone at logout) ----------
        Column {
          visible: root.page === "recent"
          width: parent.width
          spacing: Style.space(8)
          Item {
            width: parent.width
            height: recentHead.implicitHeight
            Text {
              id: recentHead
              text: "RECENT"
              color: root.fg
              opacity: 0.6
              font.family: root.family
              font.pixelSize: Style.font.caption
              font.weight: Font.DemiBold
            }
            Text {
              anchors.right: parent.right
              visible: root.recent.length > 0
              text: "Clear"
              color: root.fg
              opacity: clearMouse.containsMouse ? 0.9 : 0.5
              font.family: root.family
              font.pixelSize: Style.font.caption
              MouseArea { id: clearMouse; anchors.fill: parent; anchors.margins: -Style.space(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.clearRecent() }
            }
          }
          Text {
            visible: root.loaded && root.recent.length === 0
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Nothing dictated yet this session. The last few transcripts show here so you can copy them again."
            color: root.fg
            opacity: 0.6
            font.family: root.family
            font.pixelSize: Style.font.caption
          }
          Repeater {
            model: root.recent
            delegate: Item {
              required property var modelData
              required property int index
              width: content.width
              height: entry.implicitHeight + Style.space(index === 0 ? 10 : 6)
              Column {
                id: entry
                anchors.left: parent.left
                anchors.right: copyButton.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)
                Text {
                  width: parent.width
                  text: modelData.text
                  color: root.fg
                  opacity: index === 0 ? 1 : 0.8
                  wrapMode: index === 0 ? Text.WordWrap : Text.NoWrap
                  elide: Text.ElideRight
                  maximumLineCount: index === 0 ? 4 : 1
                  font.family: root.family
                  font.pixelSize: index === 0 ? Style.font.body : Style.font.caption
                }
                Text {
                  visible: index === 0
                  text: root.ago(modelData.at)
                  color: root.fg
                  opacity: 0.5
                  font.family: root.family
                  font.pixelSize: Style.font.caption
                }
              }
              PanelActionButton {
                id: copyButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰆏"
                tooltipText: "Copy"
                foreground: root.fg
                fontFamily: root.family
                fontSize: Style.font.caption
                onClicked: root.copyText(modelData.text)
              }
            }
          }
        }


        // ---------- The two sub-pages ----------
        Column {
          visible: false
          width: parent.width
          LinkRow { width: parent.width; title: "Words & fixes"; detail: String(root.vocabulary.length + root.fixes.length); onClicked: root.page = "words" }
          LinkRow { width: parent.width; title: "Key, language & pill"; detail: (root.omarchyMode ? "Omarchy keys" : root.hotkeyLabel) + " · " + root.languageName; onClicked: root.page = "settings" }
        }

        Item {
          visible: root.page === "recent"
          width: parent.width
          height: Math.max(versionText.implicitHeight, updateButton.implicitHeight)
          Text {
            id: versionText
            anchors.left: parent.left
            anchors.right: updateButton.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: "Softly " + root.version + (root.model ? " · " + root.model.replace(/^ggml-/, "").replace(/\.bin$/, "") + " · local" : "")
                  + (root.update && root.update.error ? " · " + root.update.error : "")
            color: root.fg
            opacity: 0.6
            font.family: root.family
            font.pixelSize: Style.font.caption
          }
          Button {
            id: updateButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.updateLabel
            foreground: root.fg
            fontFamily: root.family
            fontSize: Style.font.caption
            bordered: true
            active: !!(root.update && root.update.available)
            enabled: !root.checkingUpdate && !root.busy
            onClicked: root.update && root.update.available ? root.installUpdate() : root.checkUpdate()
          }
        }

        // ---------- Dictation keys: Softly's, or Omarchy 4.5's own ----------
        Column {
          visible: root.page === "voice" && !!root.omarchyDictation
          width: parent.width
          spacing: Style.space(8)
          Column {
            width: parent.width
            spacing: Style.space(2)
            Text { text: "Dictation keys"; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body }
            Text {
              width: parent.width; wrapMode: Text.WordWrap
              text: root.omarchyMode
                ? "Omarchy's " + root.omarchyKeysText + " run " + (root.omarchyBackendName || "the app picked in Setup › Defaults › Dictation") + "; Softly binds no key." + (root.omarchyDictation && root.omarchyDictation.backend === "voxtype" ? " The pill still shows while Voxtype listens." : "")
                : "Softly's key drives Voxtype. Omarchy's own " + root.omarchyKeysText + " are switched off so dictation never starts twice."
              color: root.alphaOf(root.fg, 0.5); font.family: root.family; font.pixelSize: Style.font.caption
            }
          }
          Flow {
            id: modeChips
            width: parent.width
            spacing: Style.space(6)
            readonly property real cell: Math.floor((width - spacing) / 2)
            Repeater {
              model: [{ id: "softly", label: "Softly" }, { id: "omarchy", label: "Omarchy dictation" }]
              delegate: Rectangle {
                id: modeChip
                required property var modelData
                readonly property bool selected: modelData.id === root.dictationMode
                width: modeChips.cell; height: Style.space(28); radius: Style.space(8)
                color: root.alphaOf(root.fg, modeMouse.containsMouse ? 0.1 : 0.05)
                border.width: selected ? 2 : 1
                border.color: selected ? root.accent : root.alphaOf(root.fg, 0.14)
                Text {
                  anchors.centerIn: parent
                  text: modeChip.modelData.label
                  color: root.fg
                  opacity: modeChip.selected ? 1 : 0.75
                  font.family: root.family; font.pixelSize: Style.font.caption
                  font.weight: modeChip.selected ? Font.DemiBold : Font.Normal
                }
                MouseArea {
                  id: modeMouse
                  anchors.fill: parent
                  hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  enabled: !root.busy && root.loaded
                  onClicked: root.setMode(modeChip.modelData.id)
                }
              }
            }
          }
        }


        // ---------- Dictation key: a short list that works on its own ----------
        Column {
          visible: root.page === "voice" && !root.omarchyMode
          width: parent.width
          spacing: Style.space(8)
          Item {
            width: parent.width
            height: keyText.implicitHeight
            Column {
              id: keyText
              width: parent.width - keyLink.implicitWidth - Style.space(12)
              spacing: Style.space(2)
              Text { text: "Dictation key"; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body; font.weight: root.cursor === 2 ? Font.DemiBold : Font.Normal }
              Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: root.hotkeyLabel + (root.setUp || !root.setup ? (root.tapToStart ? " · tap or hold it" : " · hold it while you talk") : " · applied when you set up Softly")
                color: root.alphaOf(root.fg, 0.5); font.family: root.family; font.pixelSize: Style.font.caption
              }
            }
            Text {
              id: keyLink
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              text: root.keysOpen ? "Done" : "Change"
              color: root.fg
              opacity: keyMouse.containsMouse || root.cursor === 2 ? 0.9 : 0.5
              font.family: root.family; font.pixelSize: Style.font.caption
              MouseArea {
                id: keyMouse
                anchors.fill: parent; anchors.margins: -Style.space(4)
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                enabled: root.loaded
                onEntered: root.cursor = 2
                onClicked: root.keysOpen = !root.keysOpen
              }
            }
          }
          Flow {
            id: keyChips
            visible: root.keysOpen
            width: parent.width
            spacing: Style.space(6)
            readonly property real cell: Math.floor((width - 3 * spacing) / 4)
            Repeater {
              model: root.hotkeyChoices
              delegate: Rectangle {
                id: chip
                required property var modelData
                readonly property bool selected: modelData.id === root.hotkey
                width: keyChips.cell; height: Style.space(28); radius: Style.space(8)
                color: root.alphaOf(root.fg, chipMouse.containsMouse ? 0.1 : 0.05)
                border.width: selected ? 2 : 1
                border.color: selected ? root.accent : root.alphaOf(root.fg, 0.14)
                Text {
                  anchors.centerIn: parent
                  text: chip.modelData.label
                  color: root.fg
                  opacity: chip.selected ? 1 : 0.75
                  font.family: root.family; font.pixelSize: Style.font.caption
                  font.weight: chip.selected ? Font.DemiBold : Font.Normal
                }
                MouseArea {
                  id: chipMouse
                  anchors.fill: parent
                  hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  enabled: !root.busy
                  onEntered: root.cursor = 2
                  onClicked: root.setHotkey(chip.modelData.id)
                }
              }
            }
          }
        }


        // ---------- Language: English, detect, or one of the common ones ----------
        Column {
          id: languageBlock
          visible: root.page === "voice"
          width: parent.width
          spacing: Style.space(8)
          Item {
            width: parent.width
            height: langText.implicitHeight
            Column {
              id: langText
              width: parent.width - langLink.implicitWidth - Style.space(12)
              spacing: Style.space(2)
              Text { text: "Language"; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body }
              Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: root.speechModel === "parakeet" ? "Parakeet detects the language itself"
                  : root.speechModel === "instant" ? "Instant is English only · another language switches to Balanced"
                  : root.languageName + (root.language === "en" ? "" : " · uses the multilingual model")
                color: root.alphaOf(root.fg, 0.5); font.family: root.family; font.pixelSize: Style.font.caption
              }
            }
            Text {
              id: langLink
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              text: root.langsOpen ? "Done" : "Change"
              color: root.fg
              opacity: langMouse.containsMouse ? 0.9 : 0.5
              font.family: root.family; font.pixelSize: Style.font.caption
              MouseArea {
                id: langMouse
                anchors.fill: parent; anchors.margins: -Style.space(4)
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                enabled: root.loaded
                onClicked: root.langsOpen = !root.langsOpen
              }
            }
          }
          Flow {
            id: langChips
            visible: root.langsOpen
            width: parent.width
            spacing: Style.space(6)
            readonly property real cell: Math.floor((width - 2 * spacing) / 3)
            Repeater {
              model: root.languages
              delegate: Rectangle {
                id: lchip
                required property var modelData
                readonly property bool selected: modelData.code === root.language
                width: modelData.code === "auto" ? langChips.cell * 2 + langChips.spacing : langChips.cell
                height: Style.space(28); radius: Style.space(8)
                color: root.alphaOf(root.fg, lchipMouse.containsMouse ? 0.1 : 0.05)
                border.width: selected ? 2 : 1
                border.color: selected ? root.accent : root.alphaOf(root.fg, 0.14)
                Text {
                  anchors.centerIn: parent
                  text: lchip.modelData.name
                  color: root.fg
                  opacity: lchip.selected ? 1 : 0.75
                  font.family: root.family; font.pixelSize: Style.font.caption
                  font.weight: lchip.selected ? Font.DemiBold : Font.Normal
                }
                MouseArea {
                  id: lchipMouse
                  anchors.fill: parent
                  hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  enabled: !root.busy
                  onClicked: root.chooseLanguage(lchip.modelData.code)
                }
              }
            }
          }
        }


        // ---------- Pill: optional; off, the glow alone shows Softly is listening ----------
        SwitchRow {
          visible: root.page === "pill"
          width: parent.width
          title: "Show pill"
          caption: root.pill ? "The capsule with the waveform and timer, at the bottom of the screen" : "Off · the recording glow and sounds show that Softly is listening"
          checked: root.pill
          onToggled: root.setPill(!root.pill)
        }

        // ---------- Pill style: Omarchy's theme or a fixed look ----------
        Column {
          visible: root.page === "pill" && root.pill
          width: parent.width
          spacing: Style.space(8)
          Item {
            width: parent.width
            height: styleText.implicitHeight
            Column {
              id: styleText
              width: parent.width - styleLink.implicitWidth - Style.space(12)
              spacing: Style.space(2)
              Text { text: "Pill style"; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body; font.weight: root.cursor === 3 ? Font.DemiBold : Font.Normal }
              Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: root.pillTheme === "omarchy" ? "Follows your Omarchy theme" : root.pillThemeName + " · a fixed look, whatever the theme"
                color: root.alphaOf(root.fg, 0.5); font.family: root.family; font.pixelSize: Style.font.caption
              }
            }
            Text {
              id: styleLink
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              text: root.stylesOpen ? "Done" : "Change"
              color: root.fg
              opacity: styleMouse.containsMouse || root.cursor === 3 ? 0.9 : 0.5
              font.family: root.family; font.pixelSize: Style.font.caption
              MouseArea {
                id: styleMouse
                anchors.fill: parent; anchors.margins: -Style.space(4)
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                enabled: root.loaded
                onEntered: root.cursor = 3
                onClicked: root.stylesOpen = !root.stylesOpen
              }
            }
          }
          Flow {
            id: swatches
            visible: root.stylesOpen
            width: parent.width
            spacing: Style.space(6)
            readonly property real cell: Math.floor((width - 3 * spacing) / 4)
            Repeater {
              model: Themes.list
              delegate: Item {
                id: swatch
                required property var modelData
                readonly property bool selected: modelData.id === root.pillTheme
                readonly property color bg: modelData.background || Commons.Color.background
                readonly property color ink: modelData.foreground || Commons.Color.foreground
                readonly property color glow: modelData.accent || Commons.Color.accent
                readonly property bool light: bg.hslLightness > 0.5
                width: swatches.cell
                height: swatchColumn.implicitHeight
                Column {
                  id: swatchColumn
                  width: parent.width
                  spacing: Style.space(4)
                  Rectangle {
                    width: parent.width; height: Style.space(26); radius: Style.space(8)
                    color: "transparent"
                    border.width: swatch.selected || (root.cursor === 3 && swatchMouse.containsMouse) ? 2 : 0
                    border.color: swatch.selected ? root.accent : root.alphaOf(root.fg, 0.4)
                    Rectangle {
                      id: cap
                      anchors.centerIn: parent
                      width: parent.width - Style.space(8); height: Style.space(18); radius: height / 2
                      border.width: 1
                      border.color: Qt.rgba(0, 0, 0, swatch.light ? 0.12 : 0.4)
                      gradient: Gradient {
                        GradientStop { position: 0; color: Qt.lighter(swatch.bg, swatch.light ? 1.03 : 1.13) }
                        GradientStop { position: 1; color: Qt.darker(swatch.bg, 1.1) }
                      }
                      Rectangle {
                        x: 3; y: 3; width: parent.width - 16; height: parent.height - 6; radius: height / 2
                        color: swatch.light ? Qt.darker(swatch.bg, 1.12) : Qt.darker(swatch.bg, 1.5)
                        Rectangle {
                          anchors.fill: parent; radius: height / 2
                          gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.alpha(swatch.glow, 0) }
                            GradientStop { position: 0.5; color: Qt.alpha(swatch.glow, 0.55) }
                            GradientStop { position: 1; color: Qt.alpha(swatch.glow, 0) }
                          }
                        }
                        Row {
                          anchors.centerIn: parent
                          spacing: 2
                          Repeater {
                            model: [3, 6, 9, 5, 7, 4]
                            delegate: Rectangle {
                              required property var modelData
                              anchors.verticalCenter: parent.verticalCenter
                              width: 1.5; height: modelData; radius: 0.75
                              color: swatch.ink
                            }
                          }
                        }
                      }
                      Rectangle {
                        anchors.right: parent.right; anchors.rightMargin: 5
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3; height: 3; radius: 1.5
                        color: Qt.alpha(swatch.ink, 0.76)
                      }
                    }
                  }
                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: swatch.modelData.name
                    color: root.fg
                    opacity: swatch.selected ? 0.95 : 0.6
                    font.family: root.family; font.pixelSize: Style.font.caption
                    font.weight: swatch.selected ? Font.DemiBold : Font.Normal
                  }
                }
                MouseArea {
                  id: swatchMouse
                  anchors.fill: parent
                  hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  enabled: root.loaded
                  onEntered: root.cursor = 3
                  onClicked: root.setTheme(swatch.modelData.id)
                }
              }
            }
          }
        }


        // ---------- Footer: preview and model ----------
        Button {
          visible: root.page === "pill"
          text: root.pill ? "Preview pill and glow" : "Preview glow"
          foreground: root.fg
          fontFamily: root.family
          bordered: true
          hasCursor: root.cursor === 5
          enabled: root.service === "active" && root.daemon === "idle"
          onClicked: root.preview()
          onHovered: function(h) { if (h) root.cursor = 5 }
        }

        Text {
          visible: (root.page === "recent") && (root.setUp)
          text: "Remove Softly's setup from this machine"
          color: root.fg
          opacity: removeMouse.containsMouse ? 0.9 : 0.45
          font.family: root.family
          font.pixelSize: Style.font.caption
          MouseArea { id: removeMouse; anchors.fill: parent; anchors.margins: -Style.space(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.removeSetup() }
        }

        // ---------- Vocabulary ----------
        Column {
          visible: root.page === "words"
          width: parent.width
          spacing: Style.space(3)
          Text {
            text: "VOCABULARY"
            color: root.fg
            opacity: 0.6
            font.family: root.family
            font.pixelSize: Style.font.caption
            font.weight: Font.DemiBold
          }
          Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Names Softly gets wrong. Saved to Voxtype on this machine; the daemon restarts after each change."
            color: root.fg
            opacity: 0.6
            font.family: root.family
            font.pixelSize: Style.font.caption
          }
        }

        Row {
          visible: root.page === "words"
          width: parent.width
          spacing: Style.space(8)
          TextField {
            id: wordField
            width: parent.width - addButton.width - parent.spacing
            foreground: root.fg
            placeholderText: "Add a word or name"
            hasCursor: root.cursor === 4 && !activeFocus
            onTextChanged: root.draft = text
            onAccepted: root.addWord()
            onActiveFocusChanged: if (activeFocus) root.cursor = 4
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) { keyboard.forceActiveFocus(); event.accepted = true }
            }
          }
          Button {
            id: addButton
            anchors.verticalCenter: parent.verticalCenter
            text: "Add"
            foreground: root.fg
            fontFamily: root.family
            bordered: true
            enabled: root.draft.trim().length > 0 && !root.busy
            onClicked: root.addWord()
          }
        }

        // Vocabulary as chips; × removes one.
        Flow {
          visible: root.page === "words" && root.vocabulary.length > 0
          width: parent.width
          spacing: Style.space(6)
          Repeater {
            model: root.vocabulary
            delegate: Rectangle {
              id: chip
              required property string modelData
              width: chipRow.implicitWidth + Style.space(18); height: Style.space(26); radius: height / 2
              color: root.alphaOf(root.fg, chipX.containsMouse ? 0.12 : 0.07)
              Row {
                id: chipRow
                anchors.centerIn: parent
                spacing: Style.space(6)
                Text { text: chip.modelData; color: root.fg; font.family: root.family; font.pixelSize: Style.font.caption + 1; anchors.verticalCenter: parent.verticalCenter }
                Text {
                  text: "×"; color: root.fg; opacity: chipX.containsMouse ? 0.9 : 0.45
                  font.family: root.family; font.pixelSize: Style.font.caption + 1; anchors.verticalCenter: parent.verticalCenter
                  MouseArea { id: chipX; anchors.fill: parent; anchors.margins: -Style.space(5); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; enabled: !root.busy; onClicked: root.removeWord(chip.modelData) }
                }
              }
            }
          }
        }

        Text {
          visible: (root.page === "words") && (root.loaded && root.vocabulary.length === 0)
          text: "No words yet. Softly uses its defaults."
          color: root.fg
          opacity: 0.6
          font.family: root.family
          font.pixelSize: Style.font.caption
        }


        PanelSeparator { visible: root.page === "words"; foreground: root.fg }


        // ---------- Fixes: "when Softly hears this, type that" ----------
        Column {
          visible: root.page === "words"
          width: parent.width
          spacing: Style.space(3)
          Text {
            text: "FIXES"
            color: root.fg
            opacity: 0.6
            font.family: root.family
            font.pixelSize: Style.font.caption
            font.weight: Font.DemiBold
          }
          Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: "When Softly hears the left side, it types the right. Leave the right empty to drop a word, like “um”. Applied straight away."
            color: root.fg
            opacity: 0.6
            font.family: root.family
            font.pixelSize: Style.font.caption
          }
        }

        Row {
          visible: root.page === "words"
          width: parent.width
          spacing: Style.space(6)
          TextField {
            id: heardField
            width: (parent.width - fixAddButton.width - arrowText.width - 3 * parent.spacing) / 2
            foreground: root.fg
            placeholderText: "Heard"
            onTextChanged: root.heardDraft = text
            onAccepted: typedField.forceActiveFocus()
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) { keyboard.forceActiveFocus(); event.accepted = true }
            }
          }
          Text {
            id: arrowText
            anchors.verticalCenter: parent.verticalCenter
            text: "→"
            color: root.fg; opacity: 0.5
            font.family: root.family; font.pixelSize: Style.font.body
          }
          TextField {
            id: typedField
            width: heardField.width
            foreground: root.fg
            placeholderText: "Type"
            onTextChanged: root.typedDraft = text
            onAccepted: root.addFix()
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) { keyboard.forceActiveFocus(); event.accepted = true }
            }
          }
          Button {
            id: fixAddButton
            anchors.verticalCenter: parent.verticalCenter
            text: "Add"
            foreground: root.fg
            fontFamily: root.family
            bordered: true
            enabled: root.heardDraft.trim().length > 0 && !root.busy
            onClicked: root.addFix()
          }
        }

        Column {
          visible: root.page === "words"
          width: parent.width
          spacing: 0
          Repeater {
            model: root.fixes
            delegate: Item {
              required property var modelData
              width: content.width
              height: Style.space(20)
              Text {
                anchors.left: parent.left
                anchors.right: fixRemove.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: parent.modelData.from + "  →  " + (parent.modelData.to || "(removed)")
                color: root.fg
                font.family: root.family
                font.pixelSize: Style.font.body
              }
              PanelActionButton {
                id: fixRemove
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰅖"
                tooltipText: "Remove"
                foreground: root.fg
                fontFamily: root.family
                fontSize: Style.font.caption
                enabled: !root.busy
                onClicked: root.removeFix(parent.modelData.from)
              }
            }
          }
        }

        Text {
          visible: (root.page === "words") && (root.loaded && root.fixes.length === 0)
          text: "No fixes yet."
          color: root.fg
          opacity: 0.6
          font.family: root.family
          font.pixelSize: Style.font.caption
        }


        Text {
          visible: root.message.length > 0
          width: parent.width
          wrapMode: Text.WordWrap
          text: root.message
          color: root.fg
          opacity: 0.75
          font.family: root.family
          font.pixelSize: Style.font.caption
        }

      }
      }
    }

  // A row that opens a sub-page: title on the left, a count or summary and › on the right.
  // Glow, pill and sounds on or off, as one row of three.
  component QuickToggles: Row {
    spacing: Style.space(8)
    Repeater {
      model: [{ id: "glow", on: root.glowEnabled, label: root.glowEnabled ? "Glow on" : "Glow off" },
              { id: "pill", on: root.pill, label: root.pill ? "Pill on" : "Pill off" },
              { id: "sounds", on: root.sounds, label: root.sounds ? "Sounds on" : "Sounds off" }]
      delegate: Rectangle {
        id: quick
        required property var modelData
        width: (parent.width - 2 * Style.space(8)) / 3
        height: Style.space(36); radius: Style.space(10)
        color: modelData.on ? root.alphaOf(root.accent, 0.16) : (quickMouse.containsMouse ? root.alphaOf(root.fg, 0.06) : "transparent")
        border.width: modelData.on ? 0 : 1; border.color: root.alphaOf(root.fg, 0.14)
        Row {
          anchors.centerIn: parent
          spacing: Style.space(8)
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(8); height: width; radius: width / 2
            color: quick.modelData.on ? root.accent : "transparent"
            border.width: quick.modelData.on ? 0 : 1.5; border.color: root.alphaOf(root.fg, 0.5)
          }
          Text { anchors.verticalCenter: parent.verticalCenter; text: quick.modelData.label; color: root.fg; opacity: quick.modelData.on ? 1 : 0.6; font.family: root.family; font.pixelSize: Style.font.caption }
        }
        MouseArea {
          id: quickMouse
          anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          enabled: root.loaded
          onClicked: quick.modelData.id === "glow" ? root.setGlow(!root.glowEnabled) : quick.modelData.id === "pill" ? root.setPill(!root.pill) : root.setSounds(!root.sounds)
        }
      }
    }
  }

  // A labelled slider that saves one glow setting when released.
  component TuneSlider: Column {
    id: tune
    property string label: ""
    property string key: ""
    property real value: 0
    property real maximum: 1
    property string valueText: value.toFixed(2)
    spacing: Style.space(4)
    Item {
      width: parent.width; height: tuneLabel.implicitHeight
      Text { id: tuneLabel; text: tune.label; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body }
      Text { anchors.right: parent.right; anchors.baseline: tuneLabel.baseline; text: tune.valueText; color: root.fg; opacity: 0.55; font.family: "JetBrains Mono"; font.pixelSize: Style.font.caption }
    }
    PanelSlider {
      width: parent.width
      bar: root.bar
      value: tune.value
      minimum: 0
      maximum: tune.maximum
      step: 0.01
      onReleased: function(v) { root.tuneGlow(tune.key, Math.round(v * 100) / 100) }
    }
  }

  // A small pick-one chip.
  component ChoiceChip: Rectangle {
    id: cc
    property string label: ""
    property bool on: false
    signal picked()
    height: Style.space(28); radius: Style.space(8)
    width: ccText.implicitWidth + Style.space(20)
    color: on ? root.alphaOf(root.fg, 0.13) : (ccMouse.containsMouse ? root.alphaOf(root.fg, 0.06) : "transparent")
    border.width: on ? 0 : 1; border.color: root.alphaOf(root.fg, 0.14)
    Text { id: ccText; anchors.centerIn: parent; text: cc.label; color: root.fg; opacity: cc.on ? 1 : 0.7; font.family: cc.label.charAt(0) === "@" ? "JetBrains Mono" : root.family; font.pixelSize: Style.font.caption }
    MouseArea { id: ccMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; enabled: root.loaded; onClicked: cc.picked() }
  }

  component LinkRow: Item {
    id: link
    property string title: ""
    property string detail: ""
    signal clicked()
    height: Style.space(40)
    Rectangle { width: parent.width; height: 1; color: root.alphaOf(root.fg, 0.12) }
    Text {
      anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
      text: link.title
      color: root.fg; font.family: root.family; font.pixelSize: Style.font.body
    }
    Text {
      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
      text: link.detail + "  ›"
      color: root.fg; opacity: linkMouse.containsMouse ? 0.9 : 0.55
      font.family: root.family; font.pixelSize: Style.font.caption
    }
    MouseArea { id: linkMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: link.clicked() }
  }

  component Switch: Rectangle {
    id: sw
    property bool checked: false
    property bool focusRing: false
    signal toggled()
    signal hoveredIn()
    width: Style.space(32); height: Style.space(18); radius: height / 2
    color: checked ? root.accent : root.alphaOf(root.fg, 0.16)
    border.width: focusRing ? 2 : 0
    border.color: root.alphaOf(root.fg, 0.7)
    opacity: enabled ? 1 : 0.45
    Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Rectangle {
      width: parent.height - Style.space(4); height: width; radius: width / 2
      y: Style.space(2)
      x: sw.checked ? parent.width - width - Style.space(2) : Style.space(2)
      color: "white"
      Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }
    MouseArea {
      anchors.fill: parent; anchors.margins: -Style.space(5)
      hoverEnabled: true; cursorShape: Qt.PointingHandCursor
      enabled: sw.enabled && root.loaded
      onClicked: sw.toggled()
      onEntered: sw.hoveredIn()
    }
  }

  component SwitchRow: Item {
    id: row
    property string title: ""
    property string caption: ""
    property bool checked: false
    property bool focusRing: false
    signal toggled()
    signal hoveredIn()
    height: Math.max(rowText.implicitHeight, rowSwitch.height)
    Column {
      id: rowText
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - rowSwitch.width - Style.space(12)
      spacing: Style.space(2)
      Text { text: row.title; color: root.fg; font.family: root.family; font.pixelSize: Style.font.body; font.weight: row.focusRing ? Font.DemiBold : Font.Normal }
      Text { width: parent.width; wrapMode: Text.WordWrap; text: row.caption; color: root.alphaOf(root.fg, 0.5); font.family: root.family; font.pixelSize: Style.font.caption }
    }
    Switch {
      id: rowSwitch
      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
      checked: row.checked
      enabled: row.enabled
      focusRing: row.focusRing
      onToggled: row.toggled()
      onHoveredIn: row.hoveredIn()
    }
  }
}
