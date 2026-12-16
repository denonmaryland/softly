import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics

@MainActor
enum Permissions {
    static var microphoneGranted: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    /// Not asked yet: the system prompt can still be shown.
    static var microphoneUndecided: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
    }

    static func requestMicrophone(then done: @escaping @MainActor () -> Void = {}) {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else { return }
        AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in done() } }
    }

    /// Setup's buttons: the system prompt the first time, System Settings after
    /// (macOS shows each prompt only once).
    static func askForMicrophone(then done: @escaping @MainActor () -> Void) {
        if microphoneUndecided { requestMicrophone(then: done) } else { openSettings("Privacy_Microphone") }
    }

    static func askForInputMonitoring() {
        if !Settings.askedInputMonitoring {
            Settings.askedInputMonitoring = true
            if !CGRequestListenEventAccess() { return }
        }
        openSettings("Privacy_ListenEvent")
    }

    static func askForAccessibility() {
        if !Settings.askedAccessibility {
            Settings.askedAccessibility = true
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) { return }
        }
        openSettings("Privacy_Accessibility")
    }

    /// The hotkey tap needs Input Monitoring; posting ⌘V and swallowing Esc need Accessibility.
    static var keyboardGranted: Bool { inputMonitoringGranted && accessibilityGranted }
    static var inputMonitoringGranted: Bool { CGPreflightListenEventAccess() }
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    static func requestKeyboard() {
        Settings.askedInputMonitoring = true
        Settings.askedAccessibility = true
        if !CGPreflightListenEventAccess() { _ = CGRequestListenEventAccess() }
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
