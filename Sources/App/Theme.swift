import SwiftUI
import UIKit
import CoreText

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
    static func bg1(_ dark: Bool) -> Color { dark ? Color(hex: "141211") : Color(hex: "f8f2e9") }
    static func bg2(_ dark: Bool) -> Color { dark ? Color(hex: "17130f") : Color(hex: "f6ebdd") }
    static func bg3(_ dark: Bool) -> Color { dark ? Color(hex: "2b1d15") : Color(hex: "f2cfb0") }
    static func fg(_ dark: Bool) -> Color { dark ? Color(hex: "f4eee6") : Color(hex: "1c1a17") }
    static func mut(_ dark: Bool) -> Color { dark ? Color(hex: "a3998c") : Color(hex: "7d7468") }
    static func line(_ dark: Bool) -> Color { dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07) }
    static func glass(_ dark: Bool) -> Color { dark ? Color(red: 38/255, green: 33/255, blue: 29/255).opacity(0.6) : Color(red: 1, green: 251/255, blue: 245/255).opacity(0.62) }

    static func background(_ dark: Bool) -> LinearGradient {
        LinearGradient(colors: [bg1(dark), bg2(dark), bg3(dark)], startPoint: .top, endPoint: .bottom)
    }

    /// (fondo tarjeta, acento) según modo
    static func cardColors(_ key: String, dark: Bool) -> (bg: Color, accent: Color) {
        let c = Palette.colors[key] ?? Palette.colors["peach"]!
        return (Color(hex: dark ? c[1] : c[0]), Color(hex: c[2]))
    }
    static func accent(_ key: String) -> Color {
        let c = Palette.colors[key] ?? Palette.colors["peach"]!
        return Color(hex: c[2])
    }

    static func cardText(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.92) : Color(red: 40/255, green: 30/255, blue: 20/255)
    }
}

enum AppFont {
    static func jostTitle(_ size: CGFloat) -> Font {
        Font(UIFont(name: "Jost-BoldItalic", size: size) ?? .italicSystemFont(ofSize: size))
    }
    static func jost(_ size: CGFloat) -> Font {
        Font(UIFont(name: "Jost-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium))
    }
    static func body(_ size: CGFloat, weight: UIFont.Weight = .regular) -> Font {
        if weight == .regular, let f = UIFont(name: "HankenGrotesk-Regular", size: size) {
            return Font(f)
        }
        return Font(UIFont(name: "HankenGrotesk-Regular", size: size).map { $0.withWeight(weight) } ?? .systemFont(ofSize: size, weight: weight))
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        guard weight != .regular else { return self }
        // Hanken Grotesk empaquetada es variable (400-800): pedir la instancia por variación.
        let ct = CTFontCreateWithName(fontName as CFString, pointSize, nil)
        guard let list = CTFontCopyVariationAxes(ct) as? [[CFString: Any]] else {
            return .systemFont(ofSize: pointSize, weight: weight)
        }
        var axes: [CFNumber: CFNumber] = [:]
        for a in list {
            let name = a[kCTFontVariationAxisNameKey] as? String ?? ""
            guard name == "Weight" || list.count == 1,
                  let axisId = a[kCTFontVariationAxisIdentifierKey] as? Int else { continue }
            let lo = (a[kCTFontVariationAxisMinimumValueKey] as? Double) ?? 400
            let hi = (a[kCTFontVariationAxisMaximumValueKey] as? Double) ?? 800
            let target = Double(weightToCss(weight))
            axes[axisId as CFNumber] = min(max(target, lo), hi) as CFNumber
        }
        guard !axes.isEmpty else { return .systemFont(ofSize: pointSize, weight: weight) }
        let desc = CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: axes] as CFDictionary)
        let varied = CTFontCreateCopyWithAttributes(ct, pointSize, nil, desc)
        return varied as UIFont
    }
    func weightToCss(_ w: UIFont.Weight) -> Int {
        switch w {
        case .ultraLight: return 100
        case .thin: return 200
        case .light: return 300
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy: return 800
        case .black: return 900
        default: return 400
        }
    }
}

enum Anim {
    static let ease = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.5)
    static let easeShort = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.35)
    static let spring = Animation.timingCurve(0.34, 1.56, 0.64, 1, duration: 0.45)
}
