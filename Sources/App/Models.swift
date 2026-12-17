import SwiftUI

struct SubItem: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var text: String
    var done = false
}

struct Item: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var text: String
    var done = false
    var sub: [SubItem] = []
}

struct Block: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var type: String            // text | image | link | video
    var text: String? = nil
    var file: String? = nil     // id de foto o vídeo guardado
    var url: String? = nil
    var title: String? = nil
}

struct Card: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var title: String
    var icon: String = "note.text"   // SF Symbol, lo pone la IA y se puede editar
    var color: String = "sky"
    var size: String = "sq"          // sq 1x1 | wide 2x1 | tall 1x2
    var kind: String = "list"        // list | note
    var items: [Item] = []
    var blocks: [Block] = []
    var isDraft: Bool? = nil       // solo mientras se crea desde +
    var hasDraftContent: Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return (!title.isEmpty && title != "Nueva" && title != "Sin título") || !items.isEmpty || blocks.contains {
            if $0.type == "text" { return !($0.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return $0.file != nil || $0.url != nil
        }
    }
    var isNote: Bool { kind == "note" }
    var openCount: Int { items.filter { !$0.done }.count }
}

enum Palette {
    // clave: [fondo claro, fondo oscuro, acento]
    static let colors: [String: [String]] = [
        "peach": ["ffe8cc", "3d2c17", "ff9500"],
        "rose":  ["ffd9dc", "3d2025", "ff3b30"],
        "mint":  ["d3f2dc", "1e3527", "34c759"],
        "sky":   ["d6eaff", "1d3049", "007aff"],
        "lilac": ["e6dcff", "2e2647", "af52de"],
        "lemon": ["fff3b8", "3a3517", "e6b800"],
        "sand":  ["ece7df", "33302b", "8e8e93"],
        "coral": ["ffdccb", "3d271c", "ff6b35"]
    ]
    static let keys = ["peach", "rose", "mint", "sky", "lilac", "lemon", "sand", "coral"]
    static let icons = ["sun.max.fill", "cart.fill", "house.fill", "briefcase.fill", "note.text",
                        "target", "book.fill", "lightbulb.fill", "receipt.fill", "gift.fill",
                        "airplane", "fork.knife", "dumbbell.fill", "pawprint.fill", "leaf.fill",
                        "eurosign.circle.fill", "phone.fill", "film.fill", "heart.fill", "cross.case.fill",
                        "wrench.and.screwdriver.fill", "graduationcap.fill", "music.note", "camera.fill",
                        "video.fill", "link", "star.fill", "calendar", "person.2.fill", "baby.carriage.fill",
                        "flame.fill", "sparkles"]
    static func bg(_ key: String, dark: Bool) -> Color {
        let c = colors[key] ?? colors["sky"]!
        return Color(hex: dark ? c[1] : c[0])
    }
    static func accent(_ key: String) -> Color {
        Color(hex: (colors[key] ?? colors["sky"]!)[2])
    }
}

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xff) / 255,
                  green: Double((v >> 8) & 0xff) / 255,
                  blue: Double(v & 0xff) / 255)
    }
}

enum Txt {
    static func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
    }
    static func isURL(_ t: String) -> Bool {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.contains(" ") || s.contains("\n") { return false }
        let l = s.lowercased()
        return l.hasPrefix("http://") || l.hasPrefix("https://") || l.hasPrefix("www.")
    }
    static func fixURL(_ t: String) -> String {
        let l = t.lowercased()
        return (l.hasPrefix("http://") || l.hasPrefix("https://")) ? t : "https://" + t
    }
    static func domain(_ u: String) -> String {
        guard let url = URL(string: fixURL(u)), var h = url.host else { return u }
        if h.hasPrefix("www.") { h = String(h.dropFirst(4)) }
        return h
    }
    static func isVideoURL(_ t: String) -> Bool {
        let l = t.lowercased()
        return l.contains("youtube.com") || l.contains("youtu.be") || l.contains("vimeo.com")
            || l.contains("tiktok.com") || l.hasSuffix(".mp4") || l.hasSuffix(".mov")
            || l.contains(".mp4?") || l.contains(".mov?")
    }
}

/// Al insertar un solo salto de línea se conserva la marca de la lista.
/// No toca el texto normal, los pegados ni las sustituciones de varias letras.
enum ListContinuation {
    static func applying(to next: String, previous: String) -> String {
        let old = Array(previous), new = Array(next)
        guard new.count == old.count + 1 else { return next }
        var at = 0
        while at < old.count && old[at] == new[at] { at += 1 }
        guard new[at] == "\n", old[at...].elementsEqual(new[(at + 1)...]) else { return next }
        let before = String(new[..<at])
        let after = String(new[(at + 1)...])
        let line = before.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        let content = line.dropFirst(indent.count)
        guard let mark = content.first, mark == "-" || mark == "•",
              content.count == 1 || content.dropFirst().first == " " else { return next }
        if content.dropFirst().allSatisfy({ $0.isWhitespace }) {
            // Enter sobre una marca vacía termina la lista.
            return String(before.dropLast(line.count)) + (after.isEmpty ? "" : after)
        }
        return before + "\n" + indent + String(mark) + " " + after
    }
}
