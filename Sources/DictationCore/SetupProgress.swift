import Foundation

/// Survives the restart macOS can require during permission setup. The
/// requested model is separate from the working model until verification.
public struct SetupProgress {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var finished: Bool { defaults.bool(forKey: "onboarded") }

    /// Only a working install from before setup existed can skip it.
    /// An explicit rerun must resume even when it is still on Welcome.
    public var canSkipOnUpgrade: Bool {
        defaults.object(forKey: "onboarded") == nil && step == 0 && pendingModel == nil
    }

    public var step: Int {
        get { defaults.integer(forKey: "onboardingStep") }
        nonmutating set { defaults.set(newValue, forKey: "onboardingStep") }
    }

    public var pendingModel: String? {
        get { defaults.string(forKey: "onboardingModel") }
        nonmutating set { defaults.set(newValue, forKey: "onboardingModel") }
    }

    public var openAtLogin: Bool {
        get { defaults.object(forKey: "onboardingLogin") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "onboardingLogin") }
    }

    public func restart(openAtLogin: Bool) {
        defaults.set(false, forKey: "onboarded")
        step = 0
        pendingModel = nil
        self.openAtLogin = openAtLogin
    }

    public func finish() {
        defaults.set(true, forKey: "onboarded")
        step = 0
        pendingModel = nil
        defaults.removeObject(forKey: "onboardingLogin")
    }
}
