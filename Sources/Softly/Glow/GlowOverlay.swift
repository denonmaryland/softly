import AppKit
import DictationCore

/// Recording glow: light that rises inside the window you are dictating into
/// while Softly listens, swelling with your voice. Omarchy's glow
/// (Linux/plugin/glow/Glow.qml) on the Mac: the same looks, shader, timing and
/// springs, in a click-through panel above your windows and below the pill.
@MainActor
final class GlowOverlay {
    static let shared = GlowOverlay()

    private var panel: NSPanel?
    private var metal: GlowMetalView?
    private var particles: GlowParticlesView?

    private var want = false
    private var levelSource: () -> Double = { 0 }
    private var presence = Tween(0)
    private var wantedAt = 0.0
    private var lastTick = 0.0
    private var time = 0.0
    private var level = 0.0, levelVel = 0.0
    private var glowLevel = 0.0, glowVel = 0.0
    private var rects: [CGRect] = []       // shader: points, y up
    private var rectsDown: [CGRect] = []   // particles: points, y down
    private var screen: NSScreen?
    private var geometryTimer: Timer?
    /// Shuffle: the look on screen, and whether it has been seen yet.
    private(set) var lookID = Settings.glowLook
    private var shown = false

    private static let easeOut = CubicBezier(0.23, 1, 0.32, 1)
    private static let dissolve = CubicBezier(0.4, 0, 0.2, 1)
    private static var radius: Double {
        if #available(macOS 26, *) { return 16 }
        return 10
    }

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    /// The look to draw: the chosen one, or under shuffle the one picked for
    /// this dictation, at the strength and reach the user tuned theirs to.
    private var look: GlowLook? {
        let looks = GlowLooks.shared
        guard Settings.glowShuffle else { return looks.look(Settings.glowLook) }
        return looks.look(lookID)
    }

    /// `Softly --glow-live`: the real overlay for two seconds on a made-up voice, then a report.
    func liveCheck() {
        GlowRenderer.shared.prepare()
        Task { @MainActor in
            for _ in 0..<300 where GlowRenderer.shared.pipeline == nil { try? await Task.sleep(for: .milliseconds(50)) }
            ensurePanel()
            metal?.framebufferOnly = false
            metal?.measure = true
            let begun = now
            start { 0.05 * (0.6 + 0.4 * sin((ProcessInfo.processInfo.systemUptime - begun) * 5)) }
            try? await Task.sleep(for: .milliseconds(2000))
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
            print("front app: \(front)")
            print("screen: \(screen.map { NSStringFromRect($0.frame) } ?? "none"), panel: \(panel.map { NSStringFromRect($0.frame) } ?? "none"), visible: \(panel?.isVisible ?? false)")
            print("glow rect (y up): \(rects.map { NSStringFromRect($0) })")
            print("look: \(look?.name ?? "none"), presence: \(String(format: "%.2f", presence.value(at: now))), level: \(String(format: "%.2f", glowLevel))")
            print("frames drawn: \(metal?.framesDrawn ?? 0) in 2 s, lit share of screen at peak: \(String(format: "%.1f%%", (metal?.peakCoverage ?? 0) * 100))")
            stop()
            try? await Task.sleep(for: .milliseconds(700))
            print("after stop: visible \(panel?.isVisible ?? false), drawing \(!(metal?.isPaused ?? true))")
            exit(0)
        }
    }

    /// Compiles the shader in the background so the first dictation shows at once.
    func warmUp() {
        GlowRenderer.shared.prepare()
        if Settings.glowShuffle { pickShuffle() }
    }

    func start(level: @escaping () -> Double) {
        guard Settings.glowEnabled else { return }
        levelSource = level
        if Settings.glowShuffle {
            // Back-to-back dictations: a new look when the last one had mostly faded.
            if shown && presence.value(at: now) < 0.25 { pickShuffle() }
            shown = true
        }
        want = true
        wantedAt = now
        refreshGeometry()
        ensurePanel()
        guard let panel, let screen else { return }
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: false) }
        layoutContent()
        panel.orderFrontRegardless()
        presence.animate(to: 1, duration: 0.21, curve: Self.easeOut, now: now)
        lastTick = now
        metal?.isPaused = false
        geometryTimer?.invalidate()
        // Resizes and focus changes: a slow poll while the glow is up.
        let timer = Timer(timeInterval: 0.6, repeats: true) { _ in
            MainActor.assumeIsolated { GlowOverlay.shared.refreshGeometry() }
        }
        RunLoop.main.add(timer, forMode: .common)
        geometryTimer = timer
    }

    func stop() {
        guard want else { return }
        want = false
        geometryTimer?.invalidate()
        geometryTimer = nil
        // Lingers a beat and dissolves evenly while the light sinks (Glow.qml).
        presence.animate(to: 0, duration: 0.42, curve: Self.dissolve, now: now)
    }

    private func pickShuffle() {
        let ids = GlowLooks.shared.ids.filter { $0 != lookID }
        if let next = ids.randomElement() { lookID = next }
    }

    // MARK: Frames

    /// The "I'm listening" bloom: up to 0.62 in 150 ms, back to 0 over 720 ms.
    private func kick(at t: Double) -> Double {
        guard want else { return 0 }
        let e = t - wantedAt
        if e < 0.15 { return 0.62 * Self.easeOut(e / 0.15) }
        if e < 0.87 { return 0.62 * (1 - Curve.outCubic((e - 0.15) / 0.72)) }
        return 0
    }

    private func nextFrame() -> GlowFrame? {
        let t = now
        var dt = t - lastTick
        lastTick = t
        dt = max(0, min(0.05, dt))
        time += dt
        let target = want ? min(1, sqrt(max(0, levelSource())) * 2.2) : 0
        // Damped springs (ratio 0.82): rising quicker than falling, like a VU meter.
        func spring(_ x: Double, _ v: Double, _ to: Double, _ wUp: Double, _ wDown: Double) -> (Double, Double) {
            let w = to > x ? wUp : wDown, z = 0.82
            let nv = v + (w * w * (to - x) - 2 * z * w * v) * dt
            return (x + nv * dt, nv)
        }
        var r = spring(level, levelVel, target, 30, 11)
        level = clamp01(r.0); levelVel = r.1
        r = spring(glowLevel, glowVel, max(level, kick(at: t)), 16, 6)
        glowLevel = clamp01(r.0); glowVel = r.1
        if glowLevel <= 0 || glowLevel >= 1 { glowVel = 0 }

        let p = presence.value(at: t)
        guard let look else { return nil }
        if let particles {
            particles.look = look
            particles.rects = rectsDown
            particles.time = time
            particles.level = level
            particles.emitting = want
            particles.rounding = Self.radius
            particles.alphaValue = p
            if look.particles != "off" || particles.count > 0 { particles.advance(dt) }
        }
        if !want && !presence.isAnimating(at: t) && p <= 0.001 {
            Task { @MainActor in GlowOverlay.shared.finish() }
        }
        return GlowFrame(look: look, rects: rects, time: time, level: glowLevel,
                         radius: Self.radius, opacity: p)
    }

    /// Faded out: stop drawing, take the panel away, and line up the next shuffled look.
    private func finish() {
        guard !want, presence.value(at: now) <= 0.001 else { return }
        metal?.isPaused = true
        panel?.orderOut(nil)
        particles?.reset()
        if Settings.glowShuffle && shown { pickShuffle() }
    }

    // MARK: Where the window is

    /// The frontmost app's front window (bounds need no permission), else the
    /// whole screen under the pointer.
    private func refreshGeometry() {
        let me = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var window: CGRect?
        if let front, front != me,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in list {
                guard (info[kCGWindowLayer as String] as? Int) == 0,
                      (info[kCGWindowOwnerPID as String] as? Int32) == front,
                      ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0,
                      let b = info[kCGWindowBounds as String] as? [String: Double],
                      let w = b["Width"], let h = b["Height"], w > 40, h > 40 else { continue }
                // Global top-left coordinates to Cocoa's bottom-left.
                window = CGRect(x: b["X"] ?? 0, y: primaryHeight - (b["Y"] ?? 0) - h, width: w, height: h)
                break
            }
        }
        let mouse = NSEvent.mouseLocation
        let target = window.map { CGPoint(x: $0.midX, y: $0.midY) } ?? mouse
        let screen = NSScreen.screens.first { NSMouseInRect(target, $0.frame, false) }
            ?? NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let screen else { return }
        let sf = screen.frame
        var local = (window ?? sf).offsetBy(dx: -sf.minX, dy: -sf.minY)
        local = local.intersection(CGRect(origin: .zero, size: sf.size))
        if local.isNull || local.width < 2 || local.height < 2 { local = CGRect(origin: .zero, size: sf.size) }
        rects = [local]
        rectsDown = [CGRect(x: local.minX, y: sf.height - local.maxY, width: local.width, height: local.height)]
        if self.screen !== screen {
            self.screen = screen
            if let panel, want {
                panel.setFrame(sf, display: false)
                layoutContent()
            }
        }
    }

    // MARK: The panel

    private func ensurePanel() {
        guard panel == nil else { return }
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        // Above every window and the menu bar, below the pill (.statusBar).
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let root = NSView()
        root.wantsLayer = true
        let metal = GlowMetalView()
        metal.frameSource = { MainActor.assumeIsolated { GlowOverlay.shared.nextFrame() } }
        let particles = GlowParticlesView()
        particles.wantsLayer = true
        root.addSubview(metal)
        root.addSubview(particles)
        panel.contentView = root
        self.panel = panel
        self.metal = metal
        self.particles = particles
    }

    private func layoutContent() {
        guard let root = panel?.contentView else { return }
        root.frame = CGRect(origin: .zero, size: panel?.frame.size ?? .zero)
        metal?.frame = root.bounds
        particles?.frame = root.bounds
    }
}
