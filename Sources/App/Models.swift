import Foundation

struct SubItem: Codable, Identifiable, Equatable {
    var id: String = Uid.make()
    var text: String
    var done: Bool = false
}

struct Item: Codable, Identifiable, Equatable {
    var id: String = Uid.make()
    var text: String
    var done: Bool = false
    var doneAt: Double? = nil
    var sub: [SubItem] = []
    var repeatKind: String? = nil

    enum CodingKeys: String, CodingKey { case id, text, done, doneAt, sub, repeatKind = "repeat" }

    init(id: String = Uid.make(), text: String, done: Bool = false, doneAt: Double? = nil, sub: [SubItem] = [], repeatKind: String? = nil) {
        self.id = id; self.text = text; self.done = done; self.doneAt = doneAt; self.sub = sub; self.repeatKind = repeatKind
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? Uid.make()
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        done = (try? c.decode(Bool.self, forKey: .done)) ?? false
        doneAt = try? c.decode(Double.self, forKey: .doneAt)
        sub = (try? c.decode([SubItem].self, forKey: .sub)) ?? []
        repeatKind = try? c.decode(String.self, forKey: .repeatKind)
    }
}

struct Block: Codable, Identifiable, Equatable {
    var id: String = Uid.make()
    var type: String            // text | image | link | video
    var text: String? = nil
    var img: String? = nil
    var url: String? = nil
    var title: String? = nil
    var desc: String? = nil
}

struct Card: Codable, Identifiable, Equatable {
    var id: String = Uid.make()
    var title: String
    var emoji: String
    var icon: String? = nil   // SF Symbol; nil = usar emoji (datos antiguos)
    var color: String
    var size: String            // sq | wide | tall
    var kind: String            // list | note
    var items: [Item] = []
    var blocks: [Block] = []
    var locked: Bool = false

    init(id: String = Uid.make(), title: String, emoji: String, color: String, size: String, kind: String, items: [Item] = [], blocks: [Block] = [], locked: Bool = false, icon: String? = nil) {
        self.id = id; self.title = title; self.emoji = emoji; self.icon = icon; self.color = color; self.size = size; self.kind = kind; self.items = items; self.blocks = blocks; self.locked = locked
    }

    enum CodingKeys: String, CodingKey { case id, title, emoji, icon, color, size, kind, items, blocks, locked }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? Uid.make()
        title = (try? c.decode(String.self, forKey: .title)) ?? "Sin título"
        emoji = (try? c.decode(String.self, forKey: .emoji)) ?? "📝"
        icon = try? c.decode(String.self, forKey: .icon)
        color = (try? c.decode(String.self, forKey: .color)) ?? "peach"
        size = (try? c.decode(String.self, forKey: .size)) ?? "sq"
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "list"
        items = (try? c.decode([Item].self, forKey: .items)) ?? []
        blocks = (try? c.decode([Block].self, forKey: .blocks)) ?? []
        locked = (try? c.decode(Bool.self, forKey: .locked)) ?? false
    }

    var isNote: Bool { kind == "note" }
    var openCount: Int { items.filter { !$0.done }.count }
}

struct AppData: Codable {
    var cards: [Card]
}

enum Uid {
    static func make() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var s = ""
        for _ in 0..<9 { s.append(chars[Int.random(in: 0..<chars.count)]) }
        return s
    }
}

enum Palette {
    // clave: [claro, oscuro, acento] en hex
    static let colors: [String: [String]] = [
        "peach": ["ffe8cc", "3d2c17", "ff9500"],
        "rose": ["ffd9dc", "3d2025", "ff3b30"],
        "mint": ["d3f2dc", "1e3527", "34c759"],
        "sky": ["d6eaff", "1d3049", "007aff"],
        "lilac": ["e6dcff", "2e2647", "af52de"],
        "lemon": ["fff3b8", "3a3517", "ffcc00"],
        "sand": ["ece7df", "33302b", "8e8e93"],
        "coral": ["ffdccb", "3d271c", "ff6b35"]
    ]
    static let keys = ["peach", "rose", "mint", "sky", "lilac", "lemon", "sand", "coral"]
    static let icons = ["sun.max.fill","cart.fill","house.fill","briefcase.fill","note.text","target","book.fill","lightbulb.fill","receipt.fill","gift.fill","airplane","fork.knife","dumbbell.fill","pawprint.fill","leaf.fill","eurosign.circle.fill","phone.fill","film.fill","sparkles","heart.fill","cross.case.fill","wrench.and.screwdriver.fill","graduationcap.fill","music.note","camera.fill","video.fill","link","star.fill","calendar","person.2.fill","baby.carriage.fill","cart.badge.plus","flame.fill"]
    static let emojis = ["☀️", "🛒", "🧭", "💼", "📝", "🏠", "🎯", "📚", "💡", "🧾", "🎁", "✈️", "🍽️", "💪", "🐶", "🌱", "💶", "📞", "🎬", "🧹"]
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
        return l.contains("youtube.com") || l.contains("youtu.be") || l.contains("vimeo.com") || l.contains("tiktok.com") || l.hasSuffix(".mp4") || l.hasSuffix(".mov") || l.contains(".mp4?") || l.contains(".mov?")
    }
    static func firstEmoji(_ s: String, fallback: String = "📝") -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let g = trimmed.first(where: { !$0.isWhitespace }) else { return fallback }
        return String(g)
    }
}
