import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xff) / 255
        let g = Double((v >> 8) & 0xff) / 255
        let b = Double(v & 0xff) / 255
        self.init(red: r, green: g, blue: b)
    }
}

/// Ajustes de apariencia. 0 = automático (sistema), 1 = claro, 2 = oscuro.
final class AppSettings: ObservableObject {
    @Published var darkMode: Int {
        didSet { UserDefaults.standard.set(darkMode, forKey: "notas.dark") }
    }
    init() {
        self.darkMode = UserDefaults.standard.integer(forKey: "notas.dark")
    }
    func effectiveDark(system: ColorScheme) -> Bool {
        switch darkMode {
        case 1: return false
        case 2: return true
        default: return system == .dark
        }
    }
    func toggle(system: ColorScheme) {
        let now = effectiveDark(system: system)
        darkMode = now ? 1 : 2
    }
}

enum Theme {
    // Plano y nativo: colores del sistema, sin degradado ni cristal.
    static func bg1(_ dark: Bool) -> Color { Color(uiColor: .systemGroupedBackground) }
    static func bg2(_ dark: Bool) -> Color { Color(uiColor: .secondarySystemGroupedBackground) }
    static func bg3(_ dark: Bool) -> Color { Color(uiColor: .tertiarySystemGroupedBackground) }
    static func fg(_ dark: Bool) -> Color { Color(uiColor: .label) }
    static func mut(_ dark: Bool) -> Color { Color(uiColor: .secondaryLabel) }
    static func line(_ dark: Bool) -> Color { Color(uiColor: .separator) }
    static func glass(_ dark: Bool) -> Color { Color(uiColor: .secondarySystemGroupedBackground) }
    static func background(_ dark: Bool) -> Color { Color(uiColor: .systemGroupedBackground) }
    static func cardColors(_ key: String, dark: Bool) -> (bg: Color, accent: Color) {
        let c = Palette.colors[key] ?? Palette.colors["peach"]!
        return (Color(hex: dark ? c[1] : c[0]), Color(hex: c[2]))
    }
    static func accent(_ key: String) -> Color {
        let c = Palette.colors[key] ?? Palette.colors["peach"]!
        return Color(hex: c[2])
    }
    static func cardText(_ dark: Bool) -> Color { Color(uiColor: .label) }
}

enum AppFont {
    // SF del sistema en toda la UI.
    static func jostTitle(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }
    static func jost(_ size: CGFloat) -> Font { .system(size: size, weight: .medium) }
    static func body(_ size: CGFloat, weight: UIFont.Weight = .regular) -> Font {
        let w: Font.Weight = weight == .bold || weight == .heavy ? .bold : weight == .semibold ? .semibold : weight == .medium ? .medium : .regular
        return .system(size: size, weight: w)
    }
}

enum Anim {
    static let ease = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.5)
    static let easeShort = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.35)
    static let spring = Animation.timingCurve(0.34, 1.56, 0.64, 1, duration: 0.45)
}
