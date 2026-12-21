import SwiftUI
import UIKit
import Security

// Clave de Gemini: solo en el llavero del dispositivo.
enum Keychain {
    private static let service = "com.pradaxa.notas"
    private static let account = "gemini"
    static func geminiKey() -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let d = out as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }
    static func saveGeminiKey(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        if key.isEmpty { return }
        var add = q
        add[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var cards: [Card] = []
    @Published var toast: String? = nil
    private var pendingDraftItems: [String: String] = [:]
    private var undoSnapshot: Data? = nil
    private var noteUndo: (before: [Card], after: [Card])?
    private var noteUndoExpiry: Task<Void, Never>?
    private var toastTask: Task<Void, Never>? = nil

    private var baseDir: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var folder = "Notas"
        #if targetEnvironment(simulator)
        if let id = ProcessInfo.processInfo.environment["NOTAS_UI_TEST_STORE"], let uuid = UUID(uuidString: id) {
            folder = "NotasUITest-" + uuid.uuidString
        }
        #endif
        let b = support.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
        return b
    }
    private var dataFile: URL { baseDir.appendingPathComponent("data.json") }
    private func mediaDir(_ name: String) -> URL {
        let d = baseDir.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    func imageURL(_ id: String) -> URL { mediaDir("images").appendingPathComponent(id + ".jpg") }
    func videoURL(_ id: String) -> URL { mediaDir("videos").appendingPathComponent(id + ".mp4") }
    func image(_ id: String) -> UIImage? { UIImage(contentsOfFile: imageURL(id).path) }

    func load() {
        if let data = try? Data(contentsOf: dataFile),
           let decoded = try? JSONDecoder().decode([Card].self, from: data) {
            cards = decoded.filter { $0.isDraft != true || $0.hasDraftContent }.map { original in
                var card = original
                card.isDraft = nil
                return card
            }
            if cards != decoded { save() }
        } else {
            cards = [
                Card(title: "Hoy", icon: "sun.max.fill", color: "peach", size: "wide", kind: "list",
                     items: [Item(text: "Probar la caja de IA de abajo")]),
                Card(title: "Compra", icon: "cart.fill", color: "mint", size: "sq", kind: "list",
                     items: [Item(text: "Leche"), Item(text: "Pan")]),
                Card(title: "Ideas", icon: "lightbulb.fill", color: "lilac", size: "sq", kind: "note",
                     blocks: [Block(type: "text", text: "Dile a la IA qué quieres anotar y ella lo coloca.")])
            ]
            save()
        }
    }

    func save() {
        guard let data = try? JSONEncoder().encode(cards) else { return }
        do { try data.write(to: dataFile, options: .atomic) }
        catch { showToast("No hay espacio para guardar") }
    }

    func card(_ id: String) -> Card? { cards.first { $0.id == id } }
    private func idx(_ id: String) -> Int? { cards.firstIndex { $0.id == id } }

    // MARK: Toast con deshacer
    func showToast(_ text: String, undo: Bool = false) {
        if undo { undoSnapshot = try? JSONEncoder().encode(cards) }
        toastTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { toast = text }
        let duration: UInt64 = noteUndo != nil ? 20_000_000_000 : 3_200_000_000
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: duration)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
                self?.undoSnapshot = nil
            }
        }
    }
    var canUndo: Bool { undoSnapshot != nil || noteUndo != nil }
    func runUndo() {
        if let undo = noteUndo {
            guard cards == undo.after else {
                expireNoteUndo()
                showToast("Ya hay cambios posteriores. No se deshizo la operación")
                return
            }
            guard writeCards(undo.before) else { return }
            noteUndoExpiry?.cancel()
            noteUndo = nil
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { cards = undo.before }
            showToast("Cambio deshecho")
            return
        }
        guard let snap = undoSnapshot,
              let restored = try? JSONDecoder().decode([Card].self, from: snap) else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { cards = restored }
        undoSnapshot = nil
        toast = nil
        save()
    }
    func snapshot() -> Data? { try? JSONEncoder().encode(cards) }

    private func writeCards(_ proposed: [Card]) -> Bool {
        do {
            let data = try JSONEncoder().encode(proposed)
            try data.write(to: dataFile, options: .atomic)
            return true
        } catch {
            showToast("No pude guardar el cambio")
            return false
        }
    }

    func applyNoteChange(_ change: NoteChange) -> Bool {
        guard let source = idx(change.source.id), cards[source] == change.source else { return false }
        var proposed = cards
        if let destination = change.destination {
            guard let target = idx(destination.id), target != source, cards[target] == destination else { return false }
            var usedBlocks = Set(proposed[target].blocks.map(\.id))
            proposed[target].blocks += change.source.blocks.map { old in
                var block = old
                if !usedBlocks.insert(block.id).inserted {
                    block.id = UUID().uuidString
                    usedBlocks.insert(block.id)
                }
                return block
            }
            var usedItems = Set(proposed[target].items.map(\.id))
            proposed[target].items += change.source.items.map { old in
                var item = old
                if !usedItems.insert(item.id).inserted {
                    item.id = UUID().uuidString
                    usedItems.insert(item.id)
                }
                return item
            }
        }
        proposed.remove(at: source)
        guard writeCards(proposed) else { return false }
        expireNoteUndo()
        undoSnapshot = nil
        noteUndo = (cards, proposed)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { cards = proposed }
        showToast(change.isDeletion ? "Nota borrada" : "Notas fusionadas")
        noteUndoExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            self?.expireNoteUndo()
        }
        return true
    }
    private func expireNoteUndo() {
        noteUndoExpiry?.cancel()
        guard let before = noteUndo?.before else { return }
        noteUndo = nil
        // Solo suelta adjuntos que antes estaban referenciados y ya no usa ninguna nota.
        let live = Set(cards.flatMap(\.blocks).compactMap { $0.file })
        for block in before.flatMap(\.blocks) {
            guard let file = block.file, UUID(uuidString: file) != nil, !live.contains(file) else { continue }
            if block.type == "image" { try? FileManager.default.removeItem(at: imageURL(file)) }
            if block.type == "video" { try? FileManager.default.removeItem(at: videoURL(file)) }
        }
    }

    // MARK: Tarjetas
    @discardableResult
    func makeCard(title: String, icon: String?, color: String?, size: String?, kind: String?, isDraft: Bool = false) -> Card {
        let c = Card(title: String(title.prefix(40)).isEmpty ? "Nueva" : String(title.prefix(40)),
                     icon: Palette.icons.contains(icon ?? "") ? icon! : "note.text",
                     color: Palette.colors[color ?? ""] != nil ? color! : Palette.keys[cards.count % Palette.keys.count],
                     size: ["sq", "wide", "tall"].contains(size ?? "") ? size! : "sq",
                     kind: kind == "note" ? "note" : "list", isDraft: isDraft ? true : nil)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { cards.append(c) }
        save()
        return c
    }
    func stageDraftItem(cardId: String, text: String) {
        if card(cardId)?.isDraft == true { pendingDraftItems[cardId] = text }
    }
    func discardEmptyDraft(id: String) {
        let pending = pendingDraftItems.removeValue(forKey: id)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let i = idx(id), cards[i].isDraft == true else { return }
        if !pending.isEmpty { cards[i].items.append(Item(text: pending)) }
        if cards[i].hasDraftContent { cards[i].isDraft = nil }
        else { cards.remove(at: i) }
        save()
    }
    func updateCard(id: String, title: String? = nil, icon: String? = nil, color: String? = nil, size: String? = nil, animateSize: Bool = true) {
        guard let i = idx(id) else { return }
        if let t = title { cards[i].title = t.isEmpty ? "Sin título" : t }
        if let ic = icon, Palette.icons.contains(ic) { cards[i].icon = ic }
        if let c = color, Palette.colors[c] != nil { cards[i].color = c }
        if let s = size, ["sq", "wide", "tall"].contains(s) {
            if animateSize {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { cards[i].size = s }
            } else {
                cards[i].size = s
            }
        }
        save()
    }
    func convertKind(id: String, to kind: String) {
        guard let i = idx(id), cards[i].kind != kind else { return }
        if kind == "note" {
            let t = cards[i].items.map { item in
                var s = item.text
                if !item.sub.isEmpty { s += "\n" + item.sub.map { "  - " + $0.text }.joined(separator: "\n") }
                return s
            }.joined(separator: "\n")
            cards[i].kind = "note"
            if !t.isEmpty { cards[i].blocks.insert(Block(type: "text", text: t), at: 0) }
            cards[i].items = []
        } else {
            let lines = cards[i].blocks.filter { $0.type == "text" }
                .flatMap { ($0.text ?? "").split(separator: "\n").map(String.init) }
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            cards[i].kind = "list"
            cards[i].items = lines.map { Item(text: $0) }
            cards[i].blocks = cards[i].blocks.filter { $0.type != "text" }
        }
        save()
    }
    func deleteCard(id: String) {
        if let c = card(id) {
            for b in c.blocks {
                if b.type == "image", let f = b.file { try? FileManager.default.removeItem(at: imageURL(f)) }
                if b.type == "video", let f = b.file { try? FileManager.default.removeItem(at: videoURL(f)) }
            }
        }
        let before = snapshot()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { cards.removeAll { $0.id == id } }
        save()
        undoSnapshot = before
        showToast("Nota eliminada")
    }
    func moveCard(from: Int, to: Int, animate: Bool = true) {
        guard from != to, cards.indices.contains(from), cards.indices.contains(to) else { return }
        var reordered = cards
        let moved = reordered.remove(at: from)
        reordered.insert(moved, at: to)
        if animate { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { cards = reordered } }
        else { cards = reordered }
        save()
    }

    // MARK: Elementos de lista
    @discardableResult
    func addItem(cardId: String, text: String, sub: [String] = []) -> Item? {
        guard let i = idx(cardId) else { return nil }
        let item = Item(text: text, sub: sub.map { SubItem(text: $0) })
        withAnimation(.easeOut(duration: 0.25)) { cards[i].items.append(item) }
        save()
        return item
    }
    func reorderItems(cardId: String, ids: [String], done: Bool) {
        guard let index = idx(cardId), !cards[index].isNote else { return }
        let items = cards[index].items
        let slots = items.indices.filter { items[$0].done == done }
        let oldIDs = slots.map { items[$0].id }
        guard ids != oldIDs, ids.count == oldIDs.count, Set(ids) == Set(oldIDs) else { return }
        let byID = Dictionary(slots.map { (items[$0].id, items[$0]) }, uniquingKeysWith: { first, _ in first })
        var proposed = cards
        for (slot, id) in zip(slots, ids) {
            guard let item = byID[id] else { return }
            proposed[index].items[slot] = item
        }
        if writeCards(proposed) { cards = proposed }
    }

    func toggleItem(cardId: String, itemId: String) {
        guard let i = idx(cardId), let j = cards[i].items.firstIndex(where: { $0.id == itemId }) else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { cards[i].items[j].done.toggle() }
        save()
    }
    func toggleSub(cardId: String, itemId: String, subId: String) {
        guard let i = idx(cardId), let j = cards[i].items.firstIndex(where: { $0.id == itemId }),
              let k = cards[i].items[j].sub.firstIndex(where: { $0.id == subId }) else { return }
        cards[i].items[j].sub[k].done.toggle()
        save()
    }
    func renameItem(cardId: String, itemId: String, text: String) {
        guard let i = idx(cardId), let j = cards[i].items.firstIndex(where: { $0.id == itemId }) else { return }
        cards[i].items[j].text = text
        save()
    }
    func addSub(cardId: String, itemId: String, text: String) {
        guard let i = idx(cardId), let j = cards[i].items.firstIndex(where: { $0.id == itemId }) else { return }
        cards[i].items[j].sub.append(SubItem(text: text))
        save()
    }
    func deleteItem(cardId: String, itemId: String) {
        guard let i = idx(cardId) else { return }
        withAnimation(.easeOut(duration: 0.25)) { cards[i].items.removeAll { $0.id == itemId } }
        save()
    }
    func deleteSub(cardId: String, itemId: String, subId: String) {
        guard let i = idx(cardId), let j = cards[i].items.firstIndex(where: { $0.id == itemId }) else { return }
        cards[i].items[j].sub.removeAll { $0.id == subId }
        save()
    }

    // MARK: Bloques de nota
    func addBlock(cardId: String, block: Block) {
        guard let i = idx(cardId) else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            let count = cards[i].blocks.count
            cards[i].blocks.removeAll {
                $0.type == "text" && ($0.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && count > 1
            }
            cards[i].blocks.append(block)
        }
        save()
    }
    func updateTextBlock(cardId: String, blockId: String, text: String) {
        guard let i = idx(cardId), let j = cards[i].blocks.firstIndex(where: { $0.id == blockId }) else { return }
        cards[i].blocks[j].text = text
        save()
    }
    func updateOrStartTextBlock(cardId: String, block: Block, text: String) {
        guard let c = card(cardId) else { return }
        if c.blocks.contains(where: { $0.id == block.id }) {
            updateTextBlock(cardId: cardId, blockId: block.id, text: text)
        } else if !text.isEmpty, c.isNote {
            var starter = block
            starter.text = text
            addBlock(cardId: cardId, block: starter)
        }
    }
    func deleteBlock(cardId: String, blockId: String) {
        guard let i = idx(cardId) else { return }
        if let b = cards[i].blocks.first(where: { $0.id == blockId }), let f = b.file {
            if b.type == "image" { try? FileManager.default.removeItem(at: imageURL(f)) }
            if b.type == "video" { try? FileManager.default.removeItem(at: videoURL(f)) }
        }
        withAnimation(.easeOut(duration: 0.25)) { cards[i].blocks.removeAll { $0.id == blockId } }
        save()
    }
    @discardableResult
    func addPhoto(cardId: String, image: UIImage) -> String? {
        guard let data = Self.shrink(image) else { return nil }
        let id = UUID().uuidString
        do { try data.write(to: imageURL(id), options: .atomic) }
        catch { showToast("No pude guardar la foto"); return nil }
        addBlock(cardId: cardId, block: Block(id: id, type: "image", file: id))
        return id
    }
    @discardableResult
    func addVideoFile(cardId: String, data: Data) -> String? {
        let id = UUID().uuidString
        do { try data.write(to: videoURL(id), options: .atomic) }
        catch { showToast("No pude guardar el vídeo"); return nil }
        addBlock(cardId: cardId, block: Block(id: id, type: "video", file: id))
        return id
    }
    static func shrink(_ image: UIImage, maxSide: CGFloat = 1400) -> Data? {
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let img = UIGraphicsImageRenderer(size: target).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return img.jpegData(compressionQuality: 0.8)
    }

    // MARK: Contexto para la IA
    func ctxJSON() -> String {
        let arr: [[String: Any]] = cards.map { c in
            var o: [String: Any] = ["id": c.id, "titulo": c.title, "tipo": c.isNote ? "nota" : "lista",
                                    "tamano": c.size, "color": c.color, "icono": c.icon]
            if c.isNote {
                o["bloques"] = c.blocks.map { b -> [String: Any] in
                    var x: [String: Any] = ["id": b.id,
                        "tipo": b.type == "image" ? "foto" : b.type == "video" ? "video" : b.type == "link" ? "enlace" : "texto"]
                    if b.type == "text" { x["texto"] = String((b.text ?? "").prefix(500)) }
                    if b.type == "link" || b.type == "video" { x["texto"] = b.url ?? "vídeo guardado" }
                    return x
                }
            } else {
                o["elementos"] = c.items.map { i -> [String: Any] in
                    var x: [String: Any] = ["id": i.id, "texto": i.text, "hecho": i.done]
                    if !i.sub.isEmpty { x["sub"] = i.sub.map { ["texto": $0.text, "hecho": $0.done] } }
                    return x
                }
            }
            return o
        }
        guard let data = try? JSONSerialization.data(withJSONObject: arr) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    static var todayES: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEEE d 'de' MMMM 'de' yyyy"
        return f.string(from: Date())
    }
}

// MARK: - Exportar / importar (JSON con fotos y vídeos dentro)
struct ExportDoc: Codable {
    var version = 1
    var cards: [Card]
    var media: [String: String] = [:]   // id -> base64
}
extension Store {
    func exportData() -> Data? {
        var media: [String: String] = [:]
        for c in cards { for b in c.blocks {
            if b.type == "image", let f = b.file, let d = try? Data(contentsOf: imageURL(f)) {
                media[f] = d.base64EncodedString()
            }
            if b.type == "video", let f = b.file, let d = try? Data(contentsOf: videoURL(f)) {
                media[f] = d.base64EncodedString()
            }
        } }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(ExportDoc(cards: cards, media: media))
    }
    @discardableResult
    func importData(_ data: Data) -> Bool {
        if let doc = try? JSONDecoder().decode(ExportDoc.self, from: data) {
            return applyImport(cards: doc.cards, media: doc.media)
        }
        // Formato viejo v2: {app, v, exportado, cards:[{emoji,...}], images:{id:b64}}
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawCards = obj["cards"] as? [[String: Any]] else { return false }
        let images = obj["images"] as? [String: String] ?? [:]
        let emojiIcon: [String: String] = [
            "☀️": "sun.max.fill", "🌞": "sun.max.fill", "🛒": "cart.fill", "🏠": "house.fill",
            "💼": "briefcase.fill", "📝": "note.text", "🎯": "target", "📚": "book.fill",
            "💡": "lightbulb.fill", "🧾": "receipt.fill", "🎁": "gift.fill", "✈️": "airplane",
            "🍽️": "fork.knife", "🏋️": "dumbbell.fill", "🐾": "pawprint.fill", "🌿": "leaf.fill",
            "💶": "eurosign.circle.fill", "📞": "phone.fill", "🎬": "film.fill", "❤️": "heart.fill",
            "🏥": "cross.case.fill", "🔧": "wrench.and.screwdriver.fill", "🎓": "graduationcap.fill",
            "🎵": "music.note", "📷": "camera.fill", "🎥": "video.fill", "🔗": "link",
            "⭐": "star.fill", "📅": "calendar", "👶": "baby.carriage.fill", "🔥": "flame.fill",
            "✨": "sparkles", "🍼": "baby.carriage.fill", "💊": "cross.case.fill", "🚗": "car.fill"
        ]
        var cards: [Card] = []
        for rc in rawCards {
            var card = Card(title: rc["title"] as? String ?? "Sin título")
            if let id = rc["id"] as? String { card.id = id }
            let emoji = rc["emoji"] as? String ?? ""
            card.icon = emojiIcon[emoji] ?? (Palette.icons.contains(rc["icon"] as? String ?? "") ? (rc["icon"] as? String)! : "note.text")
            if let c = rc["color"] as? String, Palette.keys.contains(c) { card.color = c }
            if let z = rc["size"] as? String, ["sq", "wide", "tall"].contains(z) { card.size = z }
            if let k = rc["kind"] as? String, ["list", "note"].contains(k) { card.kind = k }
            if let items = rc["items"] as? [[String: Any]] {
                card.items = items.compactMap { ri in
                    guard let text = ri["text"] as? String else { return nil }
                    var item = Item(text: text, done: ri["done"] as? Bool ?? false)
                    if let id = ri["id"] as? String { item.id = id }
                    if let subs = ri["sub"] as? [[String: Any]] {
                        item.sub = subs.compactMap { rs in
                            guard let st = rs["text"] as? String else { return nil }
                            return SubItem(text: st, done: rs["done"] as? Bool ?? false)
                        }
                    }
                    return item
                }
            }
            if let blocks = rc["blocks"] as? [[String: Any]] {
                card.blocks = blocks.compactMap { rb in
                    guard let type = rb["type"] as? String else { return nil }
                    var b = Block(type: type, text: rb["text"] as? String,
                                  file: rb["file"] as? String ?? rb["image"] as? String,
                                  url: rb["url"] as? String, title: rb["title"] as? String)
                    if let id = rb["id"] as? String { b.id = id }
                    return b
                }
            }
            if card.blocks.isEmpty, let text = rc["text"] as? String, !text.isEmpty {
                card.kind = "note"; card.blocks = [Block(type: "text", text: text)]
            }
            cards.append(card)
        }
        guard !cards.isEmpty else { return false }
        return applyImport(cards: cards, media: images)
    }
    private func applyImport(cards newCards: [Card], media: [String: String]) -> Bool {
        for (id, b64) in media {
            guard let d = Data(base64Encoded: b64) else { continue }
            let isVideo = newCards.contains { $0.blocks.contains { $0.file == id && $0.type == "video" } }
            try? d.write(to: isVideo ? videoURL(id) : imageURL(id), options: .atomic)
        }
        let before = snapshot()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { cards = newCards }
        save()
        undoSnapshot = before
        showToast("Notas importadas")
        return true
    }
}
