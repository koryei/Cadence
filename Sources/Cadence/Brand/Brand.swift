import AppKit
import SwiftUI

/// Cadence's look, as described in site/brand/README.md: black, cream and one orange,
/// with liquid metal for the rest of the colour. It is always dark.
enum Brand {
    static let ink = Color(red: 7 / 255, green: 8 / 255, blue: 15 / 255)
    static let cream = Color(red: 255 / 255, green: 240 / 255, blue: 220 / 255)
    static let orange = Color(red: 255 / 255, green: 143 / 255, blue: 43 / 255)
    static let blue = Color(red: 31 / 255, green: 75 / 255, blue: 255 / 255)
    static let red = Color(red: 232 / 255, green: 56 / 255, blue: 44 / 255)
    /// Cream, dimmed, for text that explains.
    static let quiet = Color(red: 189 / 255, green: 178 / 255, blue: 166 / 255)
    /// Cards and fields: ink, one step lighter.
    static let raised = Color(red: 24 / 255, green: 24 / 255, blue: 31 / 255)
    static let line = cream.opacity(0.2)

    static func title(_ size: CGFloat) -> Font { .custom("HostGrotesk-Medium", size: size) }
    static let body = Font.custom("HostGrotesk-Regular", size: 14)
    static let strong = Font.custom("HostGrotesk-SemiBold", size: 14)
    static let small = Font.custom("HostGrotesk-Regular", size: 12.5)

    /// Call before the first window. Without the typeface macOS uses its own.
    @MainActor static func prepare(fonts folder: URL?) {
        // The parts macOS draws itself, such as a selected row, take this colour. The
        // number is macOS's name for orange, and it is stored for Cadence only.
        UserDefaults.standard.set(1, forKey: "AppleAccentColor")
        guard let folder else { return }
        let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)
        for file in files ?? [] where file.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
    }
}

extension View {
    /// The look every window starts from.
    func branded() -> some View {
        font(Brand.body)
            .foregroundStyle(Brand.cream, Brand.quiet, Brand.line)
            .tint(Brand.orange)
            .preferredColorScheme(.dark)
    }

    /// A card: a raised surface with rounded corners.
    func card(radius: CGFloat = 14) -> some View {
        background(Brand.raised, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Brand.line))
    }
}

/// Cream for the one button that leads on, outlined for the others. Both fill with
/// liquid under the pointer, as on the website.
struct BrandButtonStyle: ButtonStyle {
    var isPrimary = false
    var isLarge = false

    func makeBody(configuration: Configuration) -> some View {
        BrandButton(configuration: configuration, isPrimary: isPrimary, isLarge: isLarge)
    }
}

private struct BrandButton: View {
    let configuration: ButtonStyle.Configuration
    let isPrimary: Bool
    let isLarge: Bool
    @State private var isFilled = false
    /// Where the pointer came in, from 0 on the left to 1 on the right.
    @State private var origin = 0.5
    @State private var width: CGFloat = 1
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isLarge ? 12 : 8)
        configuration.label
            .font(.custom("HostGrotesk-SemiBold", size: isLarge ? 15 : 13))
            .padding(.horizontal, isLarge ? 22 : 12)
            .frame(minHeight: isLarge ? 42 : 28)
            .foregroundStyle(isPrimary || isFilled ? Brand.ink : Brand.cream)
            .background {
                ZStack {
                    isPrimary ? Brand.cream : Brand.ink
                    LiquidFill(isFilled: isFilled, origin: origin, reduceMotion: reduceMotion)
                }
                .clipShape(shape)
            }
            .overlay { if !isPrimary { shape.strokeBorder(Brand.line) } }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.2), value: isFilled)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = max(1, $0) }
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    guard isEnabled, !isFilled else { return }
                    origin = min(1, max(0, point.x / width))
                    isFilled = true
                case .ended: isFilled = false
                }
            }
    }
}

/// Four drops that grow from one point, each a little behind the last. The orange one
/// stays.
private struct LiquidFill: View {
    let isFilled: Bool
    let origin: Double
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { box in
            let drops = reduceMotion ? [Brand.orange] : [Brand.blue, Brand.cream, Brand.red, Brand.orange]
            ForEach(Array(drops.enumerated()), id: \.offset) { index, color in
                Circle()
                    .fill(color)
                    .frame(width: box.size.width * 2.4, height: box.size.width * 2.4)
                    .position(x: box.size.width * origin, y: box.size.height)
                    .scaleEffect(isFilled ? 1 : 0, anchor: UnitPoint(x: origin, y: 1))
                    .animation(
                        reduceMotion
                            ? nil
                            : .smooth(duration: isFilled ? 0.8 : 0.45)
                                .delay(Double(isFilled ? index : 3 - index) * (isFilled ? 0.08 : 0.04)),
                        value: isFilled)
            }
        }
        .accessibilityHidden(true)
    }
}

extension ButtonStyle where Self == BrandButtonStyle {
    static var brand: BrandButtonStyle { BrandButtonStyle() }
    static var brandPrimary: BrandButtonStyle { BrandButtonStyle(isPrimary: true) }
}

/// A text field on a raised surface, with an orange edge while typing.
struct BrandFieldStyle: ViewModifier {
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(Brand.raised, in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isFocused ? Brand.orange : Brand.line, lineWidth: isFocused ? 2 : 1)
            }
    }
}

/// Shown where a list has nothing in it yet.
struct EmptyNote: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(Brand.title(20))
            Text(text).foregroundStyle(Brand.quiet)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .accessibilityElement(children: .combine)
    }
}
