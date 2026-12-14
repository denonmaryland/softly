import AppKit
import SwiftUI

/// The Look page's glow section: on or off, a live preview, shuffle, and the
/// 51 looks Omarchy has, in its categories.
@MainActor
struct GlowSettings: View {
    @ObservedObject var state: AppState

    private let columns = [GridItem(.adaptive(minimum: 128, maximum: 150), spacing: 4, alignment: .leading)]

    var body: some View {
        GallerySection(title: "Screen glow", detail: "Light rises inside the window you’re talking to, with your voice.") {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 24) {
                    Text(state.glowEnabled ? "On while Softly listens." : "Off: only the pill shows.")
                        .font(.system(size: 14))
                    Spacer(minLength: 0)
                    GallerySwitch(label: "Screen glow", isOn: $state.glowEnabled)
                }
                if state.glowEnabled {
                    GlowPreview(lookID: state.glowLook)
                        .frame(height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    HStack(spacing: 24) {
                        Text(state.glowShuffle
                             ? "Shuffle: a different look every time you dictate, as bright as the one below."
                             : "Shuffle looks")
                            .font(.system(size: 14))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        GallerySwitch(label: "Shuffle looks", isOn: $state.glowShuffle)
                    }
                    ForEach(GlowLooks.shared.categories) { category in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(category.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
                                ForEach(GlowLooks.shared.entries.filter { $0.category == category.id }) { look in
                                    lookButton(look)
                                }
                            }
                        }
                    }
                    CobaltLink(title: "Play preview", action: state.previewPill)
                }
            }
        }
    }

    private func lookButton(_ look: GlowLookEntry) -> some View {
        let selected = look.id == state.glowLook
        return Button {
            state.glowLook = look.id
        } label: {
            HStack(spacing: 8) {
                Text(look.icon.isEmpty ? "◌" : look.icon)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 22)
                    .foregroundStyle(.secondary)
                Text(look.name)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Gallery.cobalt.opacity(0.09) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(look.name) glow")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The chosen look drawn live inside a dark stand-in window, breathing as if
/// someone were talking.
struct GlowPreview: NSViewRepresentable {
    let lookID: String

    func makeNSView(context: Context) -> GlowPreviewView { GlowPreviewView() }
    func updateNSView(_ view: GlowPreviewView, context: Context) { view.lookID = lookID }
}

final class GlowPreviewView: NSView {
    var lookID = "milk"
    private let metal = GlowMetalView()
    private let begun = ProcessInfo.processInfo.systemUptime

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0x0d / 255, green: 0x12 / 255, blue: 0x1c / 255, alpha: 1).cgColor
        metal.preferredFramesPerSecond = 30
        addSubview(metal)
        metal.frameSource = { [weak self] in MainActor.assumeIsolated { self?.glowFrame() } }
        MainActor.assumeIsolated { GlowRenderer.shared.prepare() }
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        metal.frame = bounds
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        metal.isPaused = window == nil
    }

    @MainActor private func glowFrame() -> GlowFrame? {
        guard let look = GlowLooks.shared.look(lookID) else { return nil }
        let t = ProcessInfo.processInfo.systemUptime - begun
        let level = 0.55 + 0.25 * sin(t * 2.1) * sin(t * 0.7)
        return GlowFrame(look: look, rects: [CGRect(origin: .zero, size: bounds.size)], time: t,
                         level: level, cover: 1, radius: 12, opacity: 1, cellScale: 0.8)
    }
}
