import ServiceManagement

/// Opening Softly when you log in, through the system's login items list
/// (System Settings › General › Login Items shows it as well).
@MainActor
enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns whether it took; the system may refuse, for example when the
    /// app runs from a disk image instead of Applications.
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Softly: login item \(on ? "register" : "unregister") failed: \(error)")
        }
        return enabled == on
    }
}
