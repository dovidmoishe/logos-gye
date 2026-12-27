import AppKit
import CoreText
import SwiftUI

/// The iPhone app's palette and type, adapted to Mac conventions: system font for chrome,
/// Urbanist for display titles and New York (serif) for Scripture.
enum Theme {
    static let lilac = adaptive(light: (0.37, 0.28, 0.47), dark: (0.80, 0.70, 0.92))
    static let plum = Color(red: 0.18, green: 0.02, blue: 0.30)
    static let paper = adaptive(light: (0.982, 0.977, 0.963), dark: (0.115, 0.113, 0.12))
    static let card = adaptive(light: (1, 1, 1), dark: (0.17, 0.165, 0.18))
    static let selection = adaptive(light: (0.37, 0.28, 0.47), dark: (0.80, 0.70, 0.92)).opacity(0.14)

    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        hasUrbanist ? .custom("Urbanist-SemiBold", size: size, relativeTo: style) : .system(size: size, weight: .semibold, design: .rounded)
    }

    static func scripture(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .serif) }

    static func color(_ highlight: HighlightColor) -> Color {
        let rgb = highlight.rgb
        return Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    /// Highlight fill behind text: soft enough to keep black or white text readable in both appearances.
    static func fill(_ highlight: HighlightColor, dark: Bool) -> Color { color(highlight).opacity(dark ? 0.34 : 0.42) }

    private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }

    private(set) static var hasUrbanist = false

    static func registerFonts() {
        guard let url = Bundle.main.url(forResource: "Urbanist-SemiBold", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        hasUrbanist = NSFont(name: "Urbanist-SemiBold", size: 12) != nil
    }

    static func horizon(_ index: Int) -> NSImage? {
        Bundle.main.url(forResource: "horizon_\(abs(index) % 6)", withExtension: "jpg").flatMap(NSImage.init(contentsOf:))
    }

    static func applyAppearance(_ value: String) {
        switch value {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}
