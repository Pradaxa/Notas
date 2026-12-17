import SwiftUI
import UIKit

enum GeminiError: Error {
    case noKey
    case badKey(String)
    case http(Int)
    case empty
    case network(String)
}

enum Gemini {
    static let models = ["gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-flash-latest"]

    static func call(parts: [[String: Any]], system: String) async throws -> [String: Any] {
        let key = Keychain.geminiKey()
        if key.isEmpty { throw GeminiError.noKey }
        var last: Error = GeminiError.network("fail")
        for m in models {
            do {
                return try await single(model: m, parts: parts, system: system, key: key)
            } catch GeminiError.badKey(let msg) {
                throw GeminiError.badKey(msg)
            } catch GeminiError.http(let code) where code == 404 || code == 503 || code == 429 {
                last = GeminiError.http(code)
                continue
            } catch {
                last = error
            }
        }
        throw last
    }

    private static func single(model: String, parts: [[String: Any]], system: String, key: String) async throws -> [String: Any] {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!
        var req = URLRequest(url: url, timeoutInterval: 25)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0.2]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 400 || code == 403 {
            let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let msg = ((j?["error"] as? [String: Any])?["message"] as? String) ?? "\(code)"
            throw GeminiError.badKey(msg)
        }
        if code == 404 || code == 503 || code == 429 { throw GeminiError.http(code) }
        guard code == 200 else { throw GeminiError.http(code) }
        guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cands = j["candidates"] as? [[String: Any]], let first = cands.first,
              let content = first["content"] as? [String: Any],
              let cparts = content["parts"] as? [[String: Any]] else { throw GeminiError.empty }
        let text = cparts.compactMap { $0["text"] as? String }.joined()
        if text.isEmpty { throw GeminiError.empty }
        let cleaned = text.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
        guard let tdata = cleaned.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: tdata)) as? [String: Any] else { throw GeminiError.empty }
        return obj
    }
}

@MainActor
final class AIController: ObservableObject {
    @Published var busy = false
    @Published var pillOn = false
    @Published var pillText = "Pensando"
    @Published var pillAsk = false
    @Published var attach: UIImage? = nil
    private(set) var attachData: Data? = nil

    private var pendingAsk: (ask: String, orig: String)? = nil
    private var askTask: Task<Void, Never>? = nil

    let store: Store
    init(store: Store) { self.store = store }

    func setAttach(_ image: UIImage) {
        attach = image
        attachData = Store.shrink(image, maxSide: 1280, quality: 0.82)
    }
    func clearAttach() {
        attach = nil
        attachData = nil
    }

    private func thinking(_ on: Bool, text: String = "Pensando") {
        pillAsk = false
        pillText = text
        withAnimation(Anim.spring) { pillOn = on }
    }

    private func showAsk(_ q: String) {
        askTask?.cancel()
        pillText = q
        pillAsk = true
        withAnimation(Anim.spring) { pillOn = true }
        askTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 40_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.pendingAsk != nil else { return }
                self.pendingAsk = nil
                withAnimation(Anim.spring) { self.pillOn = false }
            }
        }
    }

    func submit(text: String, audio: (mime: String, b64: String)? = nil) {
        if busy { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty && audio == nil && attach == nil { return }
        if Keychain.geminiKey().isEmpty {
            store.showToast("Falta la clave de Gemini, ponla en Ajustes")
            return
        }
        busy = true
        thinking(true, text: audio != nil ? "Escuchando" : "Pensando")

        var msg = t
        var orig = t
        if let p = pendingAsk {
            msg = "(Antes preguntaste: \"\(p.ask)\". Mensaje original: \"\(p.orig)\". Respuesta del usuario: \"\(t)\")"
            orig = p.orig
        }
        var parts: [[String: Any]] = []
        if !msg.isEmpty { parts.append(["text": "Mensaje del usuario: " + msg]) }
        if let a = audio {
            parts.append(["text": "Esto es una nota de voz del usuario, entiéndela:"])
            parts.append(["inline_data": ["mime_type": a.mime, "data": a.b64]])
        }
        if let data = attachData {
            parts.append(["text": "Imagen adjunta del usuario:"])
            parts.append(["inline_data": ["mime_type": "image/jpeg", "data": data.base64EncodedString()]])
        }
        let origFinal = orig.isEmpty ? (audio != nil ? "(nota de voz)" : t) : orig

        Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await Gemini.call(parts: parts, system: Prompts.system(date: Store.todayES, ctx: self.store.ctxJSON(), colors: Palette.keys.joined(separator: ", ")))
                self.pendingAsk = nil
                if let ask = res["ask"] as? String, !ask.isEmpty,
                   (res["actions"] as? [[String: Any]] ?? []).isEmpty {
                    self.busy = false
                    self.pendingAsk = (ask, origFinal)
                    self.showAsk(ask)
                    return
                }
                self.thinking(false)
                let ok = self.applyActions(res)
                if !ok { self.store.showToast((res["say"] as? String) ?? "No encontré qué añadir") }
                self.clearAttach()
                self.indexImages()
            } catch GeminiError.noKey {
                self.thinking(false)
                self.store.showToast("Falta la clave de Gemini")
            } catch GeminiError.badKey(_) {
                self.thinking(false)
                self.store.showToast("La clave de Gemini no vale. Revísala en Ajustes")
            } catch {
                self.thinking(false)
                self.store.showToast("No pude conectar con la IA. Reintenta")
            }
            self.busy = false
            if self.pendingAsk == nil {
                withAnimation(Anim.spring) { self.pillOn = false }
            }
        }
    }

    private func mkCardFrom(_ nc: [String: Any]) -> Card {
        store.makeCard(
            title: (nc["title"] as? String) ?? "Nueva",
            emoji: (nc["emoji"] as? String) ?? "📝",
            color: nc["color"] as? String,
            size: nc["size"] as? String,
            kind: nc["kind"] as? String,
            icon: nc["icon"] as? String
        )
    }

    @discardableResult
    func applyActions(_ res: [String: Any]) -> Bool {
        let before = store.snapshot()
        var n = 0
        for a in (res["actions"] as? [[String: Any]] ?? []) {
            guard let op = a["op"] as? String else { continue }
            switch op {
            case "create_card":
                _ = mkCardFrom(a["newCard"] as? [String: Any] ?? [:])
                n += 1
            case "add":
                var target: Card? = nil
                if let cid = a["card"] as? String { target = store.card(cid) }
                if target == nil {
                    var nc = a["newCard"] as? [String: Any] ?? [:]
                    if nc["title"] == nil { nc["title"] = "Notas" }
                    target = mkCardFrom(nc)
                }
                guard var card = target else { continue }
                if (a["image"] as? Bool) == true, let data = attachData {
                    if !card.isNote {
                        var nc = a["newCard"] as? [String: Any] ?? [:]
                        if nc["title"] == nil { nc["title"] = "Fotos"; nc["emoji"] = "🖼️" }
                        nc["kind"] = "note"
                        card = mkCardFrom(nc)
                    }
                    let iid = Uid.make()
                    if store.saveImage(data, id: iid) {
                        store.addBlock(cardId: card.id, block: Block(id: iid, type: "image", img: iid))
                        n += 1
                    }
                }
                for it in (a["items"] as? [[String: Any]] ?? []) {
                    guard let text = it["text"] as? String, !text.isEmpty else { continue }
                    if card.isNote {
                        if Txt.isURL(text) {
                            let u = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.addBlock(cardId: card.id, block: Block(type: Txt.isVideoURL(u) ? "video" : "link", url: Txt.fixURL(u), title: it["title"] as? String))
                        } else if let last = store.card(card.id)?.blocks.last, last.type == "text", let lt = last.text, !lt.isEmpty {
                            store.updateTextBlock(cardId: card.id, blockId: last.id, text: lt + "\n" + text)
                        } else if let last = store.card(card.id)?.blocks.last, last.type == "text" {
                            store.updateTextBlock(cardId: card.id, blockId: last.id, text: text)
                        } else {
                            store.addBlock(cardId: card.id, block: Block(type: "text", text: text))
                        }
                    } else {
                        let subs = (it["sub"] as? [Any])?.compactMap { $0 as? String } ?? []
                        _ = store.addItem(cardId: card.id, text: text, sub: subs, repeatKind: it["repeat"] as? String)
                    }
                    n += 1
                }
            case "complete":
                if let cid = a["card"] as? String, let iid = a["item"] as? String,
                   let c = store.card(cid), c.items.contains(where: { $0.id == iid }) {
                    let want = (a["done"] as? Bool) ?? true
                    if let item = c.items.first(where: { $0.id == iid }), item.done != want {
                        store.toggleItem(cardId: cid, itemId: iid)
                    }
                    n += 1
                }
            case "delete_item":
                if let cid = a["card"] as? String, let iid = a["item"] as? String,
                   let c = store.card(cid), c.items.contains(where: { $0.id == iid }) {
                    if let ci = store.cards.firstIndex(where: { $0.id == cid }) {
                        store.cards[ci].items.removeAll { $0.id == iid }
                        store.save()
                    }
                    n += 1
                }
            case "edit_card":
                if let cid = a["card"] as? String, let set = a["set"] as? [String: Any], store.card(cid) != nil {
                    store.updateCard(id: cid,
                                     title: set["title"] as? String,
                                     emoji: set["emoji"] as? String,
                                     color: set["color"] as? String,
                                     size: set["size"] as? String,
                                     icon: set["icon"] as? String)
                    if let k = set["kind"] as? String, k == "list" || k == "note" {
                        store.convertKind(id: cid, to: k)
                    }
                    n += 1
                }
            default:
                break
            }
        }
        if n == 0 { return false }
        store.save()
        let say = (res["say"] as? String) ?? "Añadido"
        store.showToast(say) { [weak self] in self?.store.restore(before) }
        return true
    }

    // MARK: - Indexar fotos (descripción para la búsqueda)

    func indexImages(max: Int = 6) {
        guard !Keychain.geminiKey().isEmpty else { return }
        let blocks = store.cards.flatMap { c -> [Block] in c.blocks }
        let filtered = blocks.filter { b in b.type == "image" && (b.desc ?? "").isEmpty }
        let todo = filtered.prefix(max)
        guard !todo.isEmpty else { return }
        Task {
            for b in todo {
                guard let imgId = b.img, let data = try? Data(contentsOf: store.imgURL(imgId)) else { continue }
                let parts: [[String: Any]] = [
                    ["inline_data": ["mime_type": "image/jpeg", "data": data.base64EncodedString()]],
                    ["text": "Describe esta imagen para poder encontrarla después con una búsqueda."]
                ]
                if let res = try? await Gemini.call(parts: parts, system: Prompts.describeSystem),
                   let d = res["d"] as? String {
                    store.setBlockDesc(blockId: b.id, desc: String(d.prefix(600)))
                }
            }
        }
    }

    // MARK: - Bandeja de Compartir y Atajos

    func processInbox() {
        let items = Shared.takeInbox()
        guard !items.isEmpty else { return }
        Task {
            for it in items {
                let text = (it["text"] as? String) ?? ""
                if let b64 = it["image"] as? String, let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                    setAttach(img)
                }
                if text.isEmpty && attach == nil { continue }
                submit(text: text)
                while busy { try? await Task.sleep(nanoseconds: 300_000_000) }
                clearAttach()
            }
        }
    }

    // MARK: - Búsqueda con IA

    struct SearchResult {
        var answer: String?
        var hits: [(cardId: String, itemId: String?)]
    }

    func aiSearch(_ q: String) async throws -> SearchResult {
        let res = try await Gemini.call(parts: [["text": "Búsqueda del usuario: " + q]], system: Prompts.search(date: Store.todayES, ctx: store.ctxJSON()))
        let answer = res["answer"] as? String
        let hits = (res["results"] as? [[String: Any]] ?? []).compactMap { r -> (String, String?)? in
            guard let c = r["card"] as? String else { return nil }
            return (c, r["item"] as? String)
        }
        return SearchResult(answer: answer, hits: hits)
    }
}
