import SwiftUI
import UIKit

struct ToastMsg: Equatable {
    let id = UUID()
    let text: String
    let canUndo: Bool
    static func == (a: ToastMsg, b: ToastMsg) -> Bool { a.id == b.id }
}

@MainActor
final class Store: ObservableObject {
    @Published var cards: [Card] = []
    @Published var toast: ToastMsg? = nil
    /// Tarjetas bloqueadas que ya se han desbloqueado con Face ID en esta sesión.
    @Published var unlockedIds: Set<String> = []

    private var undoClosure: (() -> Void)? = nil
    private var toastTask: Task<Void, Never>? = nil

    // MARK: - Archivos

    private var baseDir: URL {
        let b = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notas", isDirectory: true)
        try? FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
        return b
    }
    private var dataFile: URL { baseDir.appendingPathComponent("data.json") }
    var imgDir: URL {
        let d = baseDir.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    func imgURL(_ id: String) -> URL { imgDir.appendingPathComponent(id + ".jpg") }
    func image(_ id: String) -> UIImage? { UIImage(contentsOfFile: imgURL(id).path) }

    @discardableResult
    func saveImage(_ data: Data, id: String) -> Bool {
        do { try data.write(to: imgURL(id), options: .atomic); return true } catch { return false }
    }
    func deleteImage(_ id: String) { try? FileManager.default.removeItem(at: imgURL(id)) }
    var videoDir: URL {
        let d = baseDir.appendingPathComponent("videos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    func videoURL(_ id: String) -> URL { videoDir.appendingPathComponent(id + ".mp4") }
    @discardableResult
    func saveVideo(_ data: Data, id: String) -> Bool {
        do { try data.write(to: videoURL(id), options: .atomic); return true } catch { return false }
    }
    func deleteVideo(_ id: String) { try? FileManager.default.removeItem(at: videoURL(id)) }
    @discardableResult
    func addVideoFile(cardId: String, data: Data) -> String? {
        let id = Uid.make()
        guard saveVideo(data, id: id) else { showToast("No pude guardar el vídeo"); return nil }
        addBlock(cardId: cardId, block: Block(id: id, type: "video", img: id))
        return id
    }

    // MARK: - Carga y guardado

    func load() {
        if let data = try? Data(contentsOf: dataFile),
           let d = try? JSONDecoder().decode(AppData.self, from: data) {
            cards = d.cards
        } else {
            seed()
        }
        for i in cards.indices { ensureBlocks(&cards[i]) }
        resetRecurring()
    }

    func save() {
        guard let data = try? JSONEncoder().encode(AppData(cards: cards)) else { return }
        do { try data.write(to: dataFile, options: .atomic) }
        catch { showToast("No hay espacio para guardar") }
    }

    func seed() {
        cards = [
            Card(title: "Hoy", emoji: "☀️", color: "peach", size: "wide", kind: "list", items: [
                Item(text: "Enviar la actualización semanal"),
                Item(text: "Revisar la propuesta", sub: [
                    SubItem(text: "Comprobar las fechas"),
                    SubItem(text: "Añadir comentarios")
                ])
            ]),
            Card(title: "Compra", emoji: "🛒", color: "mint", size: "sq", kind: "list", items: [
                Item(text: "Leche"), Item(text: "Pan")
            ]),
            Card(title: "A largo plazo", emoji: "🧭", color: "lilac", size: "sq", kind: "list", items: [])
        ]
        save()
    }

    func card(_ id: String) -> Card? { cards.first(where: { $0.id == id }) }
    private func idx(_ id: String) -> Int? { cards.firstIndex(where: { $0.id == id }) }

    // MARK: - Migración (como ensureBlocks de la web)

    func ensureBlocks(_ c: inout Card) {
        if c.isNote {
            if c.blocks.isEmpty && !c.items.isEmpty {
                let t = c.items.map { $0.text }.joined(separator: "\n")
                if !t.isEmpty { c.blocks = [Block(type: "text", text: t)] }
                c.items = []
            }
        }
    }

    // MARK: - Toast + deshacer

    func showToast(_ text: String, undo: (() -> Void)? = nil) {
        toastTask?.cancel()
        undoClosure = undo
        withAnimation(Anim.spring) { toast = ToastMsg(text: text, canUndo: undo != nil) }
        let current = toast
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.toast == current else { return }
                withAnimation(Anim.spring) { self.toast = nil }
                self.undoClosure = nil
            }
        }
    }

    func runUndo() {
        toastTask?.cancel()
        let u = undoClosure
        withAnimation(Anim.spring) { toast = nil }
        undoClosure = nil
        u?()
    }

    func snapshot() -> Data? { try? JSONEncoder().encode(cards) }

    func restore(_ data: Data?) {
        guard let data, let d = try? JSONDecoder().decode([Card].self, from: data) else { return }
        withAnimation(Anim.ease) { cards = d }
        save()
    }

    // MARK: - Recurrentes

    private func periodKey(_ r: String, _ t: Date) -> String {
        let cal = Calendar.current
        switch r {
        case "daily":
            return cal.dateComponents([.year, .month, .day], from: t).description
        case "monthly":
            let c = cal.dateComponents([.year, .month], from: t)
            return "\(c.year ?? 0)-\(c.month ?? 0)"
        default: // weekly: lunes de la semana
            var comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: t)
            comps.weekday = 2
            let monday = cal.date(from: comps) ?? t
            return "\(Int(monday.timeIntervalSince1970))"
        }
    }

    func resetRecurring() {
        var changed = false
        let now = Date()
        for ci in cards.indices {
            for ii in cards[ci].items.indices {
                let i = cards[ci].items[ii]
                if let rep = i.repeatKind, i.done, let doneAt = i.doneAt {
                    let d = Date(timeIntervalSince1970: doneAt / 1000)
                    if periodKey(rep, d) != periodKey(rep, now) {
                        cards[ci].items[ii].done = false
                        cards[ci].items[ii].doneAt = nil
                        for si in cards[ci].items[ii].sub.indices { cards[ci].items[ii].sub[si].done = false }
                        changed = true
                    }
                }
            }
        }
        if changed { save() }
    }

    // MARK: - Elementos de lista

    @discardableResult
    func addItem(cardId: String, text: String, sub: [String] = [], repeatKind: String? = nil) -> Item? {
        guard let ci = idx(cardId) else { return nil }
        let item = Item(text: text, sub: sub.map { SubItem(text: $0) }, repeatKind: repeatKind)
        cards[ci].items.append(item)
        save()
        return item
    }

    func toggleItem(cardId: String, itemId: String, fromSub: Bool = false) {
        guard let ci = idx(cardId), let ii = cards[ci].items.firstIndex(where: { $0.id == itemId }) else { return }
        withAnimation(Anim.easeShort) {
            cards[ci].items[ii].done.toggle()
            cards[ci].items[ii].doneAt = cards[ci].items[ii].done ? Date().timeIntervalSince1970 * 1000 : nil
            if cards[ci].items[ii].done && !fromSub {
                for si in cards[ci].items[ii].sub.indices { cards[ci].items[ii].sub[si].done = true }
            }
        }
        save()
    }

    func toggleSub(cardId: String, itemId: String, subId: String) {
        guard let ci = idx(cardId), let ii = cards[ci].items.firstIndex(where: { $0.id == itemId }),
              let si = cards[ci].items[ii].sub.firstIndex(where: { $0.id == subId }) else { return }
        withAnimation(Anim.easeShort) { cards[ci].items[ii].sub[si].done.toggle() }
        save()
        if cards[ci].items[ii].sub.allSatisfy({ $0.done }) && !cards[ci].items[ii].done && !cards[ci].items[ii].sub.isEmpty {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                await MainActor.run { self?.toggleItem(cardId: cardId, itemId: itemId, fromSub: true) }
            }
        }
    }

    func subAdd(cardId: String, itemId: String, text: String) {
        guard let ci = idx(cardId), let ii = cards[ci].items.firstIndex(where: { $0.id == itemId }) else { return }
        withAnimation(Anim.easeShort) { cards[ci].items[ii].sub.append(SubItem(text: text)) }
        save()
    }

    func renameItem(cardId: String, itemId: String, text: String) {
        guard let ci = idx(cardId), let ii = cards[ci].items.firstIndex(where: { $0.id == itemId }),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        cards[ci].items[ii].text = text
        save()
    }

    func cycleRepeat(cardId: String, itemId: String) {
        guard let ci = idx(cardId), let ii = cards[ci].items.firstIndex(where: { $0.id == itemId }) else { return }
        let seq: [String?] = [nil, "daily", "weekly", "monthly"]
        let cur = cards[ci].items[ii].repeatKind
        let i0 = seq.firstIndex(where: { $0 == cur }) ?? 0
        let next = seq[(i0 + 1) % seq.count]
        withAnimation(Anim.easeShort) { cards[ci].items[ii].repeatKind = next }
        save()
    }

    func deleteItem(cardId: String, itemId: String) {
        guard let ci = idx(cardId) else { return }
        let before = snapshot()
        withAnimation(Anim.easeShort) { cards[ci].items.removeAll { $0.id == itemId } }
        save()
        showToast("Elemento eliminado") { [weak self] in self?.restore(before) }
    }

    func deleteSub(cardId: String, itemId: String, subId: String) {
        guard let ci = idx(cardId), let ii = cards[ci].items.firstIndex(where: { $0.id == itemId }) else { return }
        let before = snapshot()
        withAnimation(Anim.easeShort) { cards[ci].items[ii].sub.removeAll { $0.id == subId } }
        save()
        showToast("Subtarea eliminada") { [weak self] in self?.restore(before) }
    }

    // MARK: - Bloques de nota

    func addBlock(cardId: String, block: Block) {
        guard let ci = idx(cardId) else { return }
        ensureBlocks(&cards[ci])
        let count = cards[ci].blocks.count
        withAnimation(Anim.easeShort) {
            // quitar bloques de texto vacíos sobrantes
            cards[ci].blocks.removeAll { $0.type == "text" && ($0.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && count > 1 }
            cards[ci].blocks.append(block)
        }
        save()
    }

    func updateTextBlock(cardId: String, blockId: String, text: String) {
        guard let ci = idx(cardId), let bi = cards[ci].blocks.firstIndex(where: { $0.id == blockId }) else { return }
        cards[ci].blocks[bi].text = text
        save()
    }

    func deleteBlock(cardId: String, blockId: String, isImage: Bool) {
        guard let ci = idx(cardId) else { return }
        let before = snapshot()
        if let b = cards[ci].blocks.first(where: { $0.id == blockId }), let img = b.img {
            if b.type == "image" { deleteImage(img) }
            if b.type == "video" { deleteVideo(img) }
        }
        withAnimation(Anim.easeShort) { cards[ci].blocks.removeAll { $0.id == blockId } }
        save()
        showToast(isImage ? "Foto eliminada" : "Eliminado") { [weak self] in self?.restore(before) }
    }

    @discardableResult
    func addPhoto(cardId: String, image: UIImage) -> String? {
        guard let data = Self.shrink(image, maxSide: 1400, quality: 0.8) else { return nil }
        let id = Uid.make()
        guard saveImage(data, id: id) else { showToast("No pude guardar la foto"); return nil }
        addBlock(cardId: cardId, block: Block(id: id, type: "image", img: id))
        return id
    }

    static func shrink(_ image: UIImage, maxSide: CGFloat, quality: CGFloat) -> Data? {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let r = UIGraphicsImageRenderer(size: target)
        let img = r.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return img.jpegData(compressionQuality: quality)
    }

    // MARK: - Tarjetas

    @discardableResult
    func makeCard(title: String, emoji: String, color: String?, size: String?, kind: String?, icon: String? = nil) -> Card {
        let color = Palette.colors[color ?? ""] != nil ? color! : Palette.keys[cards.count % Palette.keys.count]
        let c = Card(
            title: String(title.prefix(40)),
            emoji: Txt.firstEmoji(emoji),
            color: color,
            size: ["sq", "wide", "tall"].contains(size ?? "") ? size! : "sq",
            kind: kind == "note" ? "note" : "list",
            icon: Palette.icons.contains(icon ?? "") ? icon : nil
        )
        withAnimation(Anim.ease) { cards.append(c) }
        save()
        return c
    }

    func updateCard(id: String, title: String? = nil, emoji: String? = nil, color: String? = nil, size: String? = nil, icon: String? = nil, clearIcon: Bool = false) {
        guard let ci = idx(id) else { return }
        if let t = title { cards[ci].title = t.isEmpty ? "Sin título" : t }
        if let e = emoji { cards[ci].emoji = Txt.firstEmoji(e) }
        if let c = color, Palette.colors[c] != nil { cards[ci].color = c }
        if let s = size, ["sq", "wide", "tall"].contains(s) { cards[ci].size = s }
        if clearIcon { cards[ci].icon = nil }
        if let ic = icon, Palette.icons.contains(ic) { cards[ci].icon = ic }
        save()
    }

    func setLocked(id: String, locked: Bool) {
        guard let ci = idx(id) else { return }
        cards[ci].locked = locked
        save()
    }

    func setBlockDesc(blockId: String, desc: String) {
        for ci in cards.indices {
            if let bi = cards[ci].blocks.firstIndex(where: { $0.id == blockId }) {
                cards[ci].blocks[bi].desc = desc
                save()
                return
            }
        }
    }

    // MARK: - Exportar / importar

    func exportFile() -> URL? {
        var images: [String: String] = [:]
        for c in cards {
            for b in c.blocks where b.type == "image" {
                if let img = b.img, let data = try? Data(contentsOf: imgURL(img)) {
                    images[img] = "data:image/jpeg;base64," + data.base64EncodedString()
                }
            }
        }
        var videos: [String: String] = [:]
        for c in cards {
            for b in c.blocks where b.type == "video" {
                if let vid = b.img, let data = try? Data(contentsOf: videoURL(vid)) {
                    videos[vid] = "data:video/mp4;base64," + data.base64EncodedString()
                }
            }
        }
        guard let cardsData = try? JSONEncoder().encode(cards),
              let cardsObj = try? JSONSerialization.jsonObject(with: cardsData) else { return nil }
        let obj: [String: Any] = [
            "app": "notas",
            "v": 2,
            "exportado": ISO8601DateFormatter().string(from: Date()),
            "cards": cardsObj,
            "images": images,
            "videos": videos
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: .prettyPrinted) else { return nil }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("notas-\(df.string(from: Date())).json")
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }

    @discardableResult
    func importFile(_ url: URL) -> Bool {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cardsArr = obj["cards"] else { return false }
        let before = snapshot()
        // imágenes embebidas como data URL
        if let images = obj["images"] as? [String: String] {
            for (imgId, dataURL) in images {
                guard let comma = dataURL.firstIndex(of: ",") else { continue }
                let b64 = String(dataURL[dataURL.index(after: comma)...])
                if let d = Data(base64Encoded: b64) { _ = saveImage(d, id: imgId) }
            }
        }
        if let videos = obj["videos"] as? [String: String] {
            for (vid, dataURL) in videos {
                guard let comma = dataURL.firstIndex(of: ",") else { continue }
                let b64 = String(dataURL[dataURL.index(after: comma)...])
                if let d = Data(base64Encoded: b64) { _ = saveVideo(d, id: vid) }
            }
        }
        guard let cardsData = try? JSONSerialization.data(withJSONObject: cardsArr),
              let imported = try? JSONDecoder().decode([Card].self, from: cardsData) else { return false }
        cards = imported
        for i in cards.indices { ensureBlocks(&cards[i]) }
        save()
        showToast("Copia importada")
        _ = before
        return true
    }

    func convertKind(id: String, to kind: String) {
        guard let ci = idx(id), cards[ci].kind != kind else { return }
        ensureBlocks(&cards[ci])
        if kind == "note" {
            let t = cards[ci].items.map { i in
                var s = i.text
                if !i.sub.isEmpty { s += "\n" + i.sub.map { "  - " + $0.text }.joined(separator: "\n") }
                return s
            }.joined(separator: "\n")
            cards[ci].kind = "note"
            if !t.isEmpty { cards[ci].blocks.insert(Block(type: "text", text: t), at: 0) }
            cards[ci].items = []
        } else {
            let lines = cards[ci].blocks.filter { $0.type == "text" }
                .flatMap { ($0.text ?? "").split(separator: "\n").map(String.init) }
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            cards[ci].kind = "list"
            cards[ci].items = lines.map { Item(text: $0) }
            cards[ci].blocks = cards[ci].blocks.filter { $0.type != "text" }
        }
        save()
    }

    func deleteCard(id: String) {
        let before = snapshot()
        if let c = card(id) {
            for b in c.blocks { if let img = b.img {
                if b.type == "image" { deleteImage(img) }
                if b.type == "video" { deleteVideo(img) }
            } }
        }
        withAnimation(Anim.ease) { cards.removeAll { $0.id == id } }
        save()
        showToast("Tarjeta eliminada") { [weak self] in self?.restore(before) }
    }

    func moveCard(from: Int, to: Int) {
        guard from != to, cards.indices.contains(from), cards.indices.contains(to) else { return }
        withAnimation(Anim.ease) {
            let c = cards.remove(at: from)
            cards.insert(c, at: to)
        }
        save()
    }

    // MARK: - Contexto para la IA

    func ctxJSON() -> String {
        let arr: [[String: Any]] = cards.map { c in
            var o: [String: Any] = [
                "id": c.id,
                "titulo": c.title,
                "tipo": c.isNote ? "nota" : "lista",
                "tamano": c.size,
                "color": c.color
            ]
            if c.isNote {
                o["bloques"] = c.blocks.map { b -> [String: Any] in
                    var x: [String: Any] = ["id": b.id, "tipo": b.type == "image" ? "foto" : b.type == "video" ? "video" : b.type == "link" ? "enlace" : "texto"]
                    if b.type == "text" { x["texto"] = String((b.text ?? "").prefix(500)) }
                    if b.type == "link" || b.type == "video" { x["texto"] = b.url ?? "vídeo guardado" }
                    if b.type == "image" { x["descripcion"] = b.desc ?? "" }
                    return x
                }
            } else {
                o["elementos"] = c.items.map { i -> [String: Any] in
                    var x: [String: Any] = ["id": i.id, "texto": i.text, "hecho": i.done]
                    if let r = i.repeatKind { x["repite"] = r }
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
