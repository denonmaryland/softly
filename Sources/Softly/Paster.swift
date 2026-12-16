import AppKit
import CoreGraphics

/// Puts the transcript on the clipboard and sends ⌘V to the frontmost app.
/// Like the Linux helper, the transcript stays on the clipboard afterwards,
/// so it can be pasted again if the field didn't accept it.
@MainActor
enum Paster {
    nonisolated private static let vKey: CGKeyCode = 9 // kVK_ANSI_V
    nonisolated private static let returnKey: CGKeyCode = 36 // kVK_Return

    /// Pastes `text`, then presses Return when `submit` is set (the spoken
    /// "submit"). Empty text with submit just presses Return.
    /// Reports shortcut dispatch, not whether the destination accepted it.
    @discardableResult
    static func paste(_ text: String, submit: Bool = false) -> Bool {
        guard !text.isEmpty else {
            return submit && send(returnKey)
        }
        let board = NSPasteboard.general
        board.clearContents()
        // The write is synchronous. Never paste stale contents if it fails.
        guard board.setString(text, forType: .string), send(vKey, flags: .maskCommand) else { return false }
        if submit { after(0.12) { _ = send(returnKey) } }
        return true
    }

    nonisolated private static func send(_ key: CGKeyCode, flags: CGEventFlags = []) -> Bool {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}
