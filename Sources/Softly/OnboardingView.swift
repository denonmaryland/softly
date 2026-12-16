import AppKit
import SwiftUI

/// The four setup steps a fresh install walks through, in order.
enum OnboardingStep: Int, CaseIterable, Identifiable {
    case welcome, model, permissions, tryIt

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .model: return "Speech model"
        case .permissions: return "Permissions"
        case .tryIt: return "Try it"
        }
    }
}

/// First-run setup, shown in the main window in place of its screens: a
/// rail of steps on the left, one step on the right, Back and Continue at
/// the bottom. Same Gallery language as the rest of the window.
@MainActor
struct OnboardingView: View {
    @ObservedObject var state: AppState
    var scrolls = true

    var body: some View {
        HStack(spacing: 0) {
            StepRail(state: state)
                .frame(width: 220)
            Rectangle().fill(Gallery.hairline).frame(width: 1)
            VStack(spacing: 0) {
                Group {
                    if scrolls {
                        ScrollView { page }
                    } else {
                        page.frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle().fill(Gallery.hairline).frame(height: 1)
                StepFooter(state: state)
            }
        }
        .background(Gallery.page)
        .frame(minWidth: 860, minHeight: 600)
    }

    private var page: some View {
        Group {
            switch state.setupStep {
            case .welcome: WelcomeStep(state: state)
            case .model: ModelStep(state: state)
            case .permissions: PermissionsStep(state: state)
            case .tryIt: TryItStep(state: state)
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .padding(.horizontal, 56)
        .padding(.top, 44)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Rail

private struct StepRail: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            HStack(spacing: 10) {
                Circle().fill(Gallery.cobalt).frame(width: 22, height: 22)
                Text("Softly")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(-0.4)
            }
            .padding(.leading, 14)

            VStack(alignment: .leading, spacing: 6) {
                Text("SETUP")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 14)
                    .padding(.bottom, 6)
                ForEach(OnboardingStep.allCases) { step in
                    Button { state.setupStep = step } label: {
                        HStack(spacing: 10) {
                            StepMark(number: step.rawValue + 1, done: done(step), current: step == state.setupStep)
                            Text(step.title)
                                .font(.system(size: 15, weight: step == state.setupStep ? .semibold : .regular))
                                .foregroundStyle(step == state.setupStep ? Color.primary : Color.secondary)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 5)
                        .padding(.leading, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 6) {
                Text("You can change everything later.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                CobaltLink(title: "Skip setup", weight: .regular, action: state.finishSetup)
            }
            .padding(.leading, 14)
        }
        .padding(.top, 52)
        .padding(.leading, 14)
        .padding(.trailing, 20)
        .padding(.bottom, 28)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func done(_ step: OnboardingStep) -> Bool {
        switch step {
        case .welcome: return state.setupStep.rawValue > 0
        case .model: return state.setupModel == state.speechModel && SpeechModel.current.isDownloaded
        case .permissions: return state.microphoneGranted && state.inputMonitoringGranted && state.accessibilityGranted
        case .tryIt: return false
        }
    }
}

/// A numbered circle; a check once the step is done.
private struct StepMark: View {
    let number: Int
    let done: Bool
    let current: Bool

    var body: some View {
        ZStack {
            if done {
                Circle().fill(Gallery.ready)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle().stroke(current ? Gallery.cobalt : Gallery.hairline, lineWidth: current ? 1.5 : 1)
                Text("\(number)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(current ? Gallery.cobalt : Color.secondary)
            }
        }
        .frame(width: 20, height: 20)
    }
}

// MARK: Footer

/// Back on the left; the step's one main action on the right.
private struct StepFooter: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 20) {
            if state.setupStep != .welcome {
                CobaltLink(title: "Back", weight: .regular) { move(-1) }
            }
            Spacer(minLength: 0)
            if let note {
                Text(note)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            if let skip {
                CobaltLink(title: skip, weight: .regular) { move(1) }
            }
            PrimaryButton(title: primary, enabled: primaryEnabled, action: primaryAction)
        }
        .padding(.horizontal, 56)
        .padding(.vertical, 18)
    }

    private var permissionsDone: Bool {
        state.microphoneGranted && state.inputMonitoringGranted && state.accessibilityGranted
    }

    private var primary: String {
        switch state.setupStep {
        case .welcome: return "Get started"
        case .model: return modelOnDisk || downloading ? "Continue" : "Download and continue"
        case .permissions, .tryIt: return state.setupStep == .tryIt ? "Done" : "Continue"
        }
    }

    private var primaryEnabled: Bool {
        state.setupStep == .permissions ? permissionsDone : true
    }

    private var note: String? {
        switch state.setupStep {
        case .model where downloading: return "Keeps downloading while you go on"
        default: return nil
        }
    }

    private var skip: String? {
        state.setupStep == .permissions && !permissionsDone ? "Do this later" : nil
    }

    private var modelOnDisk: Bool { SpeechModel.with(id: state.setupModel).isDownloaded }
    private var downloading: Bool {
        guard state.downloadingModel == state.setupModel else { return false }
        if case .downloading = state.modelDownload { return true }
        return state.modelDownload == .verifying
    }

    private func primaryAction() {
        switch state.setupStep {
        case .model:
            if state.speechModel != state.setupModel || !modelOnDisk || state.downloadingModel != nil {
                state.chooseModel(state.setupModel)
            }
            move(1)
        case .tryIt:
            if state.setupOpenAtLogin != state.openAtLogin { state.setOpenAtLogin(state.setupOpenAtLogin) }
            state.finishSetup()
        default:
            move(1)
        }
    }

    private func move(_ by: Int) {
        if let next = OnboardingStep(rawValue: state.setupStep.rawValue + by) { state.setupStep = next }
    }
}

private struct PrimaryButton: View {
    let title: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.vertical, 9)
                .padding(.horizontal, 18)
                .background(Capsule().fill(Gallery.cobalt))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.4)
        .disabled(!enabled)
        .keyboardShortcut(.defaultAction)
    }
}

// MARK: 1 · Welcome

private struct WelcomeStep: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "Talk, and it types.",
                       subtitle: "Softly turns what you say into text in any app. It runs entirely on this Mac: no account, and nothing you say leaves it.")

            GallerySection(title: "How it works", first: true) {
                VStack(spacing: 0) {
                    HowRow(number: 1, text: state.tapToStart ? "Tap" : "Hold", key: state.hotkey.label, after: "in any app you can type in.")
                        .padding(.top, -14)
                    HowRow(number: 2, text: "Say what you want to write, the way you'd say it.")
                    HowRow(number: 3, text: state.tapToStart ? "Tap" : "Release", key: state.hotkey.label,
                           after: state.tapToStart ? "again. The words appear where your cursor is." : "to type the words where your cursor is.", last: true)
                }
            }

            GallerySection(title: "Setup", detail: "About two minutes.") {
                Text("Pick a speech model to download, give Softly three permissions macOS asks for, then try it once.")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct HowRow: View {
    let number: Int
    let text: String
    var key: String? = nil
    var after: String? = nil
    var last = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("\(number)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Gallery.cobalt)
                    .frame(width: 16, alignment: .leading)
                Text(text).font(.system(size: 15))
                if let key { Keycap(label: key) }
                if let after {
                    Text(after)
                        .font(.system(size: 15))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            if !last {
                Rectangle().fill(Gallery.hairline).frame(height: 1)
            }
        }
    }
}

// MARK: 2 · Speech model

private struct ModelStep: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "Pick a speech model",
                       subtitle: "It downloads once, then works on this Mac even without internet. You can switch any time under Speech.")

            GallerySection(title: "Model", detail: "Both are free and private.", first: true) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 14) {
                        ModelCard(model: .recommended, badge: "Recommended",
                                  detail: SpeechModel.recommended == .fast
                                    ? "Smallest download. Runs locally on your Intel processor and works well for short messages."
                                    : "English. Writes while you talk, so the text is there the moment you stop. Tidies ums and false starts.",
                                  selected: state.setupModel == SpeechModel.recommended.id) {
                            state.setupModel = SpeechModel.recommended.id
                        }
                        ModelCard(model: .balanced, badge: nil,
                                  detail: "Good with everyday speech. Supports English and other languages.",
                                  selected: state.setupModel == SpeechModel.balanced.id) {
                            state.setupModel = SpeechModel.balanced.id
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    status
                }
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        let chosen = SpeechModel.with(id: state.setupModel)
        if state.downloadingModel == chosen.id {
            switch state.modelDownload {
            case .downloading(let progress):
                HStack(spacing: 10) {
                    ProgressView(value: progress).tint(Gallery.cobalt)
                    Text("\(Int(progress * 100))%").font(.system(size: 13)).monospacedDigit()
                    CobaltLink(title: "Cancel", weight: .regular, action: state.cancelDownload)
                }
            case .verifying:
                Text("Checking the download…").font(.system(size: 13)).foregroundStyle(.secondary)
            case .failed(let message):
                HStack(spacing: 10) {
                    Text("Download failed: \(message)")
                        .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(2)
                    CobaltLink(title: "Try again") { state.chooseModel(chosen.id) }
                }
            case .idle:
                EmptyView()
            }
        } else if chosen.isDownloaded {
            Label("\(chosen.name) downloaded", systemImage: "checkmark")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Gallery.ready)
        }
    }
}

private struct ModelCard: View {
    let model: SpeechModel
    let badge: String?
    let detail: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(selected ? Gallery.cobalt : Color.secondary)
                    Text(model.name).font(.system(size: 16, weight: .semibold))
                    if let badge {
                        Text(badge)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Gallery.cobalt)
                            .padding(.vertical, 2)
                            .padding(.horizontal, 7)
                            .background(Capsule().stroke(Gallery.cobalt.opacity(0.5), lineWidth: 1))
                    }
                    Spacer(minLength: 0)
                }
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxHeight: .infinity, alignment: .top)
                Text(model.isDownloaded ? "On this Mac" : "\(model.sizeMB) MB download")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Gallery.cobalt.opacity(0.06) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(selected ? Gallery.cobalt : Gallery.hairline, lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: 3 · Permissions

private struct PermissionsStep: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "Three permissions",
                       subtitle: "macOS asks before any app can hear you or type for you. Each of these has one job.")

            GallerySection(title: "Allow", detail: "This page updates by itself as each one is switched on.", first: true) {
                VStack(spacing: 0) {
                    PermissionRow(name: "Microphone", why: "To hear you while you dictate.",
                                  granted: state.microphoneGranted) {
                        Permissions.askForMicrophone { state.poll() }
                    }
                    .padding(.top, -14)
                    PermissionRow(name: "Input Monitoring",
                                  why: "To notice when you tap \(state.hotkey.label). Nothing you type is kept.",
                                  granted: state.inputMonitoringGranted,
                                  action: Permissions.askForInputMonitoring)
                    PermissionRow(name: "Accessibility", why: "To paste the words where your cursor is.",
                                  granted: state.accessibilityGranted, last: true,
                                  action: Permissions.askForAccessibility)
                }
            }

            if state.needsRelaunch {
                GallerySection(title: "One restart", detail: "macOS only lets Softly hear the key after it opens again.") {
                    HStack(spacing: 16) {
                        Text("Both are on. Restart Softly to finish; setup comes back at this step.")
                            .font(.system(size: 14))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        CobaltLink(title: "Restart Softly", weight: .semibold, action: state.relaunch)
                    }
                }
            } else {
                GallerySection(title: "In System Settings", detail: nil) {
                    VStack(alignment: .leading, spacing: 10) {
                        Tip(text: "Find Softly in the list and switch it on. macOS may ask for your password or Touch ID.")
                        Tip(text: "If macOS offers to Quit & Reopen Softly, say yes. Setup picks up right here.")
                        Tip(text: "Then come back to this window.")
                    }
                }
            }
        }
    }
}

private struct PermissionRow: View {
    let name: String
    let why: String
    let granted: Bool
    var last = false
    let action: () -> Void

    var body: some View {
        GalleryRow(title: name, subtitle: why, divider: !last) {
            if granted {
                Label("Allowed", systemImage: "checkmark")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Gallery.ready)
            } else {
                CobaltLink(title: "Allow…", weight: .semibold, action: action)
            }
        }
    }
}

private struct Tip: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(Color.secondary.opacity(0.6)).frame(width: 4, height: 4)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: 4 · Try it

private struct TryItStep: View {
    @ObservedObject var state: AppState
    @State private var practice = ""
    /// Check both the new dictation and its paste into the practice box.
    @State private var before: UUID?
    @State private var opened = false

    private var worked: Bool {
        opened && state.recent.first.map { $0.id != before && practice.contains($0.text) } == true
    }

    private var instruction: String {
        if worked { return "Softly works anywhere you can type. Press Done to finish." }
        if state.tapToStart {
            return "Click the box below, tap \(state.hotkey.label), say a sentence, then tap \(state.hotkey.label) again."
        }
        return "Click the box below, hold \(state.hotkey.label) while you say a sentence, then release it."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: worked ? "That's it." : "Try it", subtitle: instruction)

            GallerySection(title: "Practice", first: true, aside: AnyView(
                HStack(spacing: 8) {
                    Keycap(label: state.hotkey.label)
                    Text(state.tapToStart ? "tap or hold" : "hold")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            )) {
                VStack(alignment: .leading, spacing: 10) {
                    box
                    if state.needsRelaunch {
                        CobaltLink(title: "Restart Softly to enable the shortcut", action: state.relaunch)
                    } else if case .failed = state.modelDownload {
                        CobaltLink(title: "Download failed. Return to speech models") { state.setupStep = .model }
                    } else if state.modelStatus == .missingModel && state.modelDownload == .idle {
                        CobaltLink(title: "Choose a speech model to download") { state.setupStep = .model }
                    } else if !state.ready {
                        Text(state.statusLine)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            GallerySection(title: "Good to know") {
                VStack(alignment: .leading, spacing: 10) {
                    if state.tapToStart { Tip(text: "Or hold \(state.hotkey.label) while you talk, and let go to finish.") }
                    Tip(text: "Esc throws a recording away. Nothing is typed.")
                    if state.scratchThat { Tip(text: "Say “scratch that” to take back the sentence you just said.") }
                    Tip(text: "Softly lives in the menu bar, so you can close this window.")
                }
            }

            GallerySection(title: "Open at login", detail: "So the key works after a restart.") {
                HStack {
                    Text("Start Softly when you log in")
                        .font(.system(size: 15))
                    Spacer(minLength: 0)
                    GallerySwitch(label: "Open at login", isOn: $state.setupOpenAtLogin)
                }
            }
        }
        .onAppear {
            before = state.recent.first?.id
            opened = true
        }
    }

    private var box: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $practice)
                .font(.system(size: 15))
                .scrollContentBackground(.hidden)
            if practice.isEmpty {
                Text("Click here, \(state.tapToStart ? "tap" : "hold") \(state.hotkey.label) and say something…")
                    .font(.system(size: 15))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .frame(height: 112)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Gallery.well))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(worked ? Gallery.ready.opacity(0.7) : Color.clear, lineWidth: 1.5)
        )
    }
}
