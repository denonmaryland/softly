import AppKit
import DictationCore
import SwiftUI

/// Recording-only indicator. Order out synchronously when capture ends.
@MainActor
final class PillModel: ObservableObject {
    /// Panel ordered in. Drives the frame clock; not touched every frame.
    @Published private(set) var onScreen = false

    private(set) var previewing = false

    var presence = Tween(0)
    var hover = Tween(0)
    var pressScale = Tween(1)
    var glyph = GlyphMotion()

    private(set) var waveform = Waveform()
    private(set) var phase: Double = 0
    private(set) var elapsed = 0
    private var startedAt: Double = 0
    private var lastFrame: Double?
    private var hovering = false
    private var levelTimer: Timer?

    /// Live microphone RMS, provided by the engine.
    var levelSource: () -> Double = { 0 }
    var onCancelClick: () -> Void = {}
    var onScreenChange: (Bool) -> Void = { _ in }
    /// Pointer location in pill coordinates, or nil when outside the panel.
    var pointerLocation: () -> CGPoint? = { nil }

    static var now: Double { ProcessInfo.processInfo.systemUptime }

    var timerText: String { "\(elapsed / 60):" + String(format: "%02d", elapsed % 60) }

    private var animated: Bool { onScreen }

    // MARK: Session

    func beginSession(preview: Bool = false) {
        previewing = preview
        waveform.reset()
        startedAt = Self.now
        lastFrame = nil
        elapsed = 0
        hover.snap(to: 0)
        pressScale.snap(to: 1)
        glyph.set(.none, animated: false, now: startedAt)
        presence = Tween(0.5)
        presence.animate(to: 1, duration: 0.10, curve: Curve.outCubic, now: startedAt)
        if !onScreen {
            onScreen = true
            onScreenChange(true)
        }
        startLevelTimer()
    }

    func hide() {
        guard onScreen else { return }
        previewing = false
        levelTimer?.invalidate()
        levelTimer = nil
        onScreen = false
        onScreenChange(false)
    }

    // MARK: Clock

    private func startLevelTimer() {
        guard levelTimer == nil else { return }
        let timer = Timer(timeInterval: Waveform.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickLevels() }
        }
        RunLoop.main.add(timer, forMode: .common)
        levelTimer = timer
    }

    private func tickLevels() {
        var rms = levelSource()
        if previewing {
            // Speech-like fake level so the look can be checked without the mic.
            rms = 0.004 + 0.09 * pow(abs(sin(phase * 3.1) * sin(phase * 0.7 + 0.6)), 1.2) * Double.random(in: 0...1)
        }
        waveform.tick(rms: rms, transcribing: false, jitter: Double.random(in: 0...1))
        elapsed = Int(Self.now - startedAt)
    }

    /// Called once per displayed frame by the view: advances the clock and
    /// samples every animated value.
    func nextFrame() -> PillFrame {
        let now = Self.now
        let dt = min(0.1, max(0, now - (lastFrame ?? now)))
        lastFrame = now
        phase += dt
        waveform.frame(dt: dt)
        updateHover(now: now)
        return PillFrame(
            presence: presence.value(at: now),
            hover: hover.value(at: now), pressScale: pressScale.value(at: now),
            envelope: waveform.envelope, shown: waveform.shown,
            timerText: timerText, glyphLines: glyph.lines(at: now), glyphStroke: glyph.stroke(at: now)
        )
    }

    // MARK: Pointer

    private func updateHover(now: Double) {
        let inside = pointerLocation().map { PillGeometry.clockRect.contains($0) } ?? false
        hovering = inside && onScreen
        let target: Double = hovering ? 1 : 0
        if target != hover.target {
            hover.set(target, animated: animated, duration: 0.14, curve: Curve.inOutCubic, now: now)
        }
        glyph.set(hovering ? .cross : .none, animated: animated, now: now)
    }

    func pointerDown(at point: CGPoint) {
        guard PillGeometry.clockRect.contains(point) else { return }
        pressScale.animate(to: 0.97, duration: 0.14, curve: Curve.outCubic, now: Self.now)
    }

    func pointerUp(at point: CGPoint, startedAt start: CGPoint) {
        pressScale.animate(to: 1, duration: 0.14, curve: Curve.outCubic, now: Self.now)
        let rect = PillGeometry.clockRect
        if rect.contains(point), rect.contains(start), onScreen {
            onCancelClick()
        }
    }
}

/// Fixed geometry of the Linux pill, in points.
enum PillGeometry {
    static let panelSize = CGSize(width: 189, height: 64)
    static let pebble = CGRect(x: 18, y: 15.85, width: 153, height: 32.3)
    static let groove = CGRect(x: 5.25, y: (32.3 - 22) / 2, width: 107, height: 22)
    /// Timer / glyph / cancel target, in panel coordinates.
    static let clockRect = CGRect(x: pebble.minX + 112, y: pebble.minY, width: 41, height: pebble.height)
    /// Space between the pill and the Dock / screen edge.
    static let bottomMargin: CGFloat = 14
}
