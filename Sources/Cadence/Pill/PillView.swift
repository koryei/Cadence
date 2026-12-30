import SwiftUI

/// Applies the user's display preferences to the pill.
struct PillView: View {
    let model: PillModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        PillContent(model: model, reduceMotion: reduceMotion, isOpaque: reduceTransparency)
    }
}

struct PillContent: View {
    let model: PillModel
    let reduceMotion: Bool
    let isOpaque: Bool

    var body: some View {
        content
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 16)
            // One size for the usual steps, so the pill does not jump about.
            .frame(minWidth: 136, minHeight: 38)
            .modifier(PillSurface(isOpaque: isOpaque))
            .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: model.phase)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .listening:
            HStack(spacing: 10) {
                Waveform(levels: model.levels, isStill: reduceMotion)
                if model.isHandsFree {
                    Text("Tap to finish").foregroundStyle(.secondary)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Listening")
        case .processing:
            HStack(spacing: 8) {
                if reduceMotion {
                    Image(systemName: "ellipsis")
                } else {
                    ProgressView().controlSize(.small)
                }
                Text("Processing")
            }
        case .message(let message):
            HStack(spacing: 8) {
                Image(systemName: message.tone.symbol)
                    .foregroundStyle(message.tone.color)
                    .accessibilityHidden(true)
                Text(message.title)
                if let detail = message.detail {
                    Text(detail).fontWeight(.regular).foregroundStyle(.secondary)
                }
            }
        }
    }
}

extension PillMessage.Tone {
    fileprivate var symbol: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .neutral: "clock.arrow.circlepath"
        case .problem: "exclamationmark.triangle.fill"
        }
    }
    fileprivate var color: Color {
        switch self {
        case .success: .green
        case .neutral: .secondary
        case .problem: .orange
        }
    }
}

/// The latest second of sound, newest on the right.
struct Waveform: View {
    let levels: [Float]
    /// For Reduce Motion: nothing travels, the bars rise and fall in place.
    let isStill: Bool

    private let barWidth: CGFloat = 2.5
    private let gap: CGFloat = 2.5
    private let height: CGFloat = 22

    var body: some View {
        Canvas { context, size in
            for (index, level) in shown.enumerated() {
                // A quiet bar is a dot, so the pill visibly waits for a voice.
                let length = barWidth + CGFloat(level) * (size.height - barWidth)
                let bar = CGRect(
                    x: CGFloat(index) * (barWidth + gap), y: (size.height - length) / 2,
                    width: barWidth, height: length)
                context.fill(
                    Path(roundedRect: bar, cornerRadius: barWidth / 2), with: .style(.primary))
            }
        }
        .frame(width: CGFloat(levels.count) * (barWidth + gap) - gap, height: height)
    }

    private var shown: [Float] {
        guard isStill else { return levels }
        return levels.map { _ in (levels.suffix(4).max() ?? 0) * 0.6 }
    }
}

/// Glass on macOS 26 and later, the closest older material before that, and a
/// plain background for people who prefer less transparency.
private struct PillSurface: ViewModifier {
    let isOpaque: Bool

    func body(content: Content) -> some View {
        if isOpaque {
            content
                .background(Color(nsColor: .windowBackgroundColor), in: .capsule)
                .overlay(Capsule().strokeBorder(.primary.opacity(0.25)))
        } else if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(HUDMaterial().clipShape(.capsule))
                .overlay(Capsule().strokeBorder(.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        }
    }
}

/// Blurs what is behind the panel, which SwiftUI's own materials do not do
/// reliably in a transparent window.
private struct HUDMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
