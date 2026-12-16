import AppKit
import CoreGraphics

/// Global key handling through a Quartz event tap.
///
/// Trigger: the chosen key alone, Right Option by default (F9 is a media key
/// on Mac keyboards, so a function key is opt-in). Esc is swallowed only
/// while the pill is showing, so apps get it otherwise. Typing any key while
/// the trigger is held (an Option shortcut or accented character) is
/// reported as a chord so a stray recording can be discarded.
@MainActor
final class HotkeyMonitor {
    static let escapeKeyCode: Int64 = 53      // kVK_Escape

    enum Capture { case key(Hotkey), unsupported, cancelled }

    var hotkey: Hotkey = .current {
        didSet { tapState.set { $0.hotkey = hotkey; $0.triggerDown = false } }
    }
    var onPress: () -> Void = {}
    var onRelease: () -> Void = {}
    var onChord: () -> Void = {}
    /// Called on the main thread when Esc is swallowed.
    var onEscape: () -> Void = {}
    /// Esc is swallowed (and onEscape called) only while this is true: the
    /// pill is showing. Kept up to date by the delegate.
    var swallowEscape = false {
        didSet { tapState.set { $0.swallowEscape = swallowEscape } }
    }
    /// While set, the next key pressed is handed here instead of dictating.
    var onCapture: ((Capture) -> Void)? {
        didSet { tapState.set { $0.capturing = onCapture != nil } }
    }

    private var tap: CFMachPort?
    /// What the tap thread reads. The tap runs on its own thread so typing
    /// anywhere on the Mac never waits for Softly's main thread.
    private let tapState = TapState()

    var isRunning: Bool { tap != nil }

    init() {
        tapState.set { $0.hotkey = hotkey }
        tapState.monitor = self
    }

    /// Fails until Input Monitoring and Accessibility are granted.
    func start() -> Bool {
        if tap != nil { return true }
        let mask = (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
            | (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: hotkeyTapCallback,
            userInfo: Unmanaged.passUnretained(tapState).toOpaque()
        ) else { return false }
        tapState.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
        }
        thread.name = "Softly hotkey tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        self.tap = tap
        return true
    }

    // Called on the main thread by the tap thread, never inside the tap.
    fileprivate func deliver(_ event: TapEvent) {
        switch event {
        case .press: onPress()
        case .release: onRelease()
        case .chord: onChord()
        case .escape: onEscape()
        case .capture(let result):
            guard let capture = onCapture else { return }
            onCapture = nil
            capture(result)
        }
    }

    /// Shift, Caps Lock, Fn and the left-hand modifiers: not usable alone.
    fileprivate static let otherModifiers: Set<Int64> = [55, 56, 57, 58, 59, 60, 63]
}

fileprivate enum TapEvent { case press, release, chord, escape, capture(HotkeyMonitor.Capture) }

/// The tap thread's copy of what it needs, behind a lock. It decides on its
/// own whether to swallow a key, then posts what happened to the main thread.
private final class TapState: @unchecked Sendable {
    struct Values {
        var hotkey: Hotkey = .current
        var capturing = false
        var swallowEscape = false
        var triggerDown = false
    }

    private let lock = NSLock()
    private var values = Values()
    var tap: CFMachPort?
    weak var monitor: HotkeyMonitor?

    func set(_ change: (inout Values) -> Void) {
        lock.lock(); defer { lock.unlock() }
        change(&values)
    }

    private func post(_ event: TapEvent) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.monitor?.deliver(event) }
        }
    }

    /// Returns true to swallow the event.
    func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        lock.lock(); defer { lock.unlock() }
        let hotkey = values.hotkey
        switch type {
        case .flagsChanged:
            if values.capturing {
                if let key = Hotkey.with(keyCode: code), let mask = key.deviceMask {
                    if event.flags.rawValue & mask != 0 { values.capturing = false; post(.capture(.key(key))) }
                } else if HotkeyMonitor.otherModifiers.contains(code) {
                    values.capturing = false
                    post(.capture(.unsupported))
                }
                return false
            }
            guard let mask = hotkey.deviceMask, code == hotkey.keyCode else { return false }
            trigger(event.flags.rawValue & mask != 0)
        case .keyDown:
            if values.capturing {
                values.capturing = false
                if code == HotkeyMonitor.escapeKeyCode { post(.capture(.cancelled)) }
                else if let key = Hotkey.with(keyCode: code), !key.isModifier { post(.capture(.key(key))) }
                else { post(.capture(.unsupported)) }
                return true
            }
            if code == HotkeyMonitor.escapeKeyCode, values.swallowEscape {
                post(.escape)
                return true
            }
            if !hotkey.isModifier && code == hotkey.keyCode {
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { trigger(true) }
                return true
            }
            if values.triggerDown { post(.chord) }
        case .keyUp:
            if !hotkey.isModifier && code == hotkey.keyCode {
                trigger(false)
                return true
            }
        default:
            break
        }
        return false
    }

    /// Lock held by the caller.
    private func trigger(_ down: Bool) {
        guard down != values.triggerDown else { return }
        values.triggerDown = down
        post(down ? .press : .release)
    }
}

/// Runs on the tap's own thread.
private func hotkeyTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let state = Unmanaged<TapState>.fromOpaque(refcon).takeUnretainedValue()
    return state.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
}
