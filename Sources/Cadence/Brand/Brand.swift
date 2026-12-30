import AppKit
import SwiftUI

/// Cadence's look, as described in site/brand/README.md: black, cream and one orange,
/// with liquid metal for the rest of the colour. It is always dark.
enum Brand {
    static let ink = Color(red: 7 / 255, green: 8 / 255, blue: 15 / 255)
    static let cream = Color(red: 255 / 255, green: 240 / 255, blue: 220 / 255)
    static let orange = Color(red: 255 / 255, green: 143 / 255, blue: 43 / 255)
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

/// Cream for the one button that leads on, outlined for the others.
struct BrandButtonStyle: ButtonStyle {
    var isPrimary = false
    var isLarge = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: isLarge ? 12 : 8)
        configuration.label
            .font(.custom("HostGrotesk-SemiBold", size: isLarge ? 15 : 13))
            .padding(.horizontal, isLarge ? 22 : 12)
            .frame(minHeight: isLarge ? 42 : 28)
            .foregroundStyle(isPrimary ? Brand.ink : Brand.cream)
            .background(isPrimary ? Brand.cream : Brand.ink, in: shape)
            .overlay { if !isPrimary { shape.strokeBorder(Brand.line) } }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
