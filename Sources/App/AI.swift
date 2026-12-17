import SwiftUI
import AVFoundation

enum GeminiError: Error { case noKey, badKey, http(Int), empty, network }

enum Gemini {
    static let models = ["gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-flash-latest"]

    static func call(parts: [[String: Any]], system: String) async throws -> [String: Any] {
        let key = Keychain.geminiKey()
        if key.isEmpty { throw GeminiError.noKey }
        var last: Error = GeminiError.network
        for m in models {
            do { return try await single(model: m, parts: parts, system: system, key: key) }
            catch GeminiError.badKey { throw GeminiError.badKey }
            catch GeminiError.http(let code) where code == 404 || code == 429 || code == 503 {
                last = GeminiError.http(code)
            }
        }
        throw last
    }

    private static func single(model: String, parts: [[String: Any]], system: String, key: String) async throws -> [String: Any] {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        req.timeoutInterval = 60
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": system]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0.2]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 400 || code == 401 || code == 403 { throw GeminiError.badKey }
        guard code == 200 else { throw GeminiError.http(code) }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cand = (obj["candidates"] as? [[String: Any]])?.first,
              let content = cand["content"] as? [String: Any],
              let cparts = content["parts"] as? [[String: Any]] else { throw GeminiError.empty }
        let text = cparts.compactMap { $0["text"] as? String }.joined()
        let clean = text.replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let tdata = clean.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: tdata) as? [String: Any]
        else { throw GeminiError.empty }
        return parsed
    }
}

enum Prompts {
    static func system(date: String, ctx: String) -> String {
        """
        Eres el cerebro de una app de notas en español. Hoy es \(date).
        Entiende lo que pide el usuario (texto, audio o imagen) y colócalo en la nota adecuada. Notas existentes (con ids): \(ctx).
        Si una nota existente encaja por tema, úsala. Si ninguna encaja, crea una nueva con título corto y elige tú color, icono y tamaño según el tema: el tono de color y el icono deben indicar de qué es la nota.
        Colores válidos: \(Palette.keys.joined(separator: ", ")).
        Iconos válidos (SF Symbols): \(Palette.icons.joined(separator: ", ")).
        Tamaños: "sq" 1x1, "wide" 2x1 horizontal, "tall" 1x2 vertical.
        Tipo: "list" lista con casillas (cosas por hacer, comprar, pasos) o "note" nota de texto libre con enlaces, fotos y vídeos (ideas, apuntes, recetas, información). Decide tú; no todo son listas.
        En una nota, cada items[].text se añade como párrafo; una URL sola se guarda como enlace, y si es de vídeo (YouTube, Vimeo, TikTok, mp4) como bloque vídeo.
        Si adjunta imagen, pon "image":true en la acción add; las fotos solo van en notas.
        Compras: piensa dónde se compra cada cosa y compáralo con las notas existentes; usa la general solo si ninguna encaja.
        Una tarea solo va a "Hoy" si dice explícitamente hoy.
        Si pide marcar o borrar, usa los ids dados. Si pide cambiar título, color, icono o tamaño de una nota, usa edit_card.
        Solo pregunta (campo "ask") si de verdad dudas dónde ponerlo; si no, decide y actúa.
        Textos cortos, mayúscula inicial, sin inventar datos.
        Responde SOLO JSON: {"ask":null|"pregunta corta","say":"confirmación de 3-8 palabras","actions":[
        {"op":"add","card":"id existente"|null,"newCard":null|{"title":"","icon":"","color":"","size":"sq|wide|tall","kind":"list|note"},"items":[{"text":"","sub":[]}]},
        {"op":"create_card","newCard":{...}},
        {"op":"complete","card":"id","item":"id","done":true},
        {"op":"delete_item","card":"id","item":"id"},
        {"op":"edit_card","card":"id","set":{"title":"","icon":"","color":"","size":"","kind":""}}]}
        """
    }
    static func search(date: String, ctx: String) -> String {
        """
        Eres el buscador de una app de notas en español. Hoy es \(date). Datos: \(ctx).
        Encuentra lo que pide aunque use otras palabras o conceptos.
        Responde SOLO JSON: {"answer":"respuesta breve","results":[{"card":"id","item":"id o null"}]}
        """
    }
}

struct SearchResult {
    var answer: String
    var hits: [(cardId: String, itemId: String?)]
}

/// Solo se construye desde una orden directa escrita en Anotar. Gemini no recibe
/// esta orden ni tiene un método para invocar el borrado o la fusión de notas.
struct NoteChange: Equatable {
    let source: Card
    var destination: Card? = nil
    var isDeletion: Bool { destination == nil }
    var title: String { isDeletion ? "¿Borrar nota?" : "¿Fusionar notas?" }
    var actionLabel: String { isDeletion ? "Borrar nota" : "Fusionar notas" }
    var summary: String {
        if let destination {
            return "«\(source.title)» se añade a «\(destination.title)», que conserva su título. La primera deja de aparecer como nota separada."
        }
        return "Eliminar «\(source.title)» de Notas."
    }

    enum Parsing {
        case notACommand, unrecognized, ready(NoteChange)
        func matches(_ change: NoteChange) -> Bool {
            if case .ready(let current) = self { return current == change }
            return false
        }
    }
    static func parse(_ text: String, cards: [Card]) -> Parsing {
        guard !text.contains(where: \.isNewline), let space = text.firstIndex(of: " ") else { return .notACommand }
        let verb = text[..<space].lowercased()
        let delete = ["borra", "elimina", "borrar", "eliminar"].contains(verb)
        let merge = ["fusiona", "fusionar", "une", "unir"].contains(verb)
        guard delete || merge else { return .notACommand }
        let tail = String(text[text.index(after: space)...]).trimmingCharacters(in: .whitespaces)
        func target(_ raw: String) -> [Card] {
            var name = raw.trimmingCharacters(in: .whitespaces)
            if name.lowercased().hasPrefix("la nota ") { name.removeFirst(8) }
            if let first = name.first, let last = name.last,
               [("«", "»"), ("“", "”"), ("\"", "\"")].contains(where: { $0.0.first == first && $0.1.first == last }) {
                name = String(name.dropFirst().dropLast())
            }
            guard !name.isEmpty else { return [] }
            return cards.filter { $0.isDraft != true && $0.title.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        }
        if delete {
            let matches = target(tail)
            if matches.count == 1 { return .ready(NoteChange(source: matches[0])) }
            if !matches.isEmpty || tail.lowercased().hasPrefix("la nota ") || tail.hasPrefix("«") || tail.hasPrefix("\"") {
                return .unrecognized
            }
            // «Borra leche de Compra» sigue siendo la acción existente de elementos.
            return .notACommand
        }
        var matches: [NoteChange] = []
        for separator in [" y ", " con ", " en "] {
            var end = tail.startIndex
            while let range = tail.range(of: separator, options: .caseInsensitive, range: end..<tail.endIndex) {
                let sources = target(String(tail[..<range.lowerBound]))
                let destinations = target(String(tail[range.upperBound...]))
                for source in sources {
                    for destination in destinations where destination.id != source.id {
                        let change = NoteChange(source: source, destination: destination)
                        if !matches.contains(change) { matches.append(change) }
                    }
                }
                end = range.upperBound
            }
        }
        return matches.count == 1 ? .ready(matches[0]) : .unrecognized
    }
}

@MainActor
final class AIController: ObservableObject {
    @Published var busy = false
    @Published var pillText = ""
    @Published var attach: UIImage? = nil
    @Published private(set) var shareRevision = 0
    @Published var draftText = "" {       // caja Anotar: lo compartido cae aquí, sin guardar
        didSet {
            if draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draftFromShare = false }
        }
    }
    @Published private(set) var noteChange: NoteChange?
    private var draftFromShare = false
    @Published var draftHasVideo = false
    private var draftVideoData: Data? = nil
    private var attachData: Data? = nil
    private var sharedImageData: Data? = nil
    private var sharedVideoData: Data? = nil
    private var processingShared = false
    unowned var store: Store

    init(store: Store) { self.store = store }

    func setAttach(_ image: UIImage) {
        attach = image
        attachData = Store.shrink(image, maxSide: 1280)
    }
    func clearAttach() { attach = nil; attachData = nil }
    func clearDraftVideo() { draftVideoData = nil; draftHasVideo = false }

    func cancelNoteChange() { noteChange = nil }

    func confirmNoteChange(_ change: NoteChange) {
        // La hoja puede bajar el Binding antes de ejecutar su botón. Su payload
        // sigue siendo válido solo si las notas y el borrador coinciden ahora.
        noteChange = nil
        guard !draftFromShare, attach == nil, !draftHasVideo,
              NoteChange.parse(draftText.trimmingCharacters(in: .whitespacesAndNewlines), cards: store.cards).matches(change),
              store.applyNoteChange(change) else {
            store.showToast("Las notas ya no coinciden. Revisa la orden")
            return
        }
        draftText = ""
    }

    func submit(text: String, audio: (mime: String, b64: String)? = nil) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, noteChange == nil else { return }
        if t.isEmpty && audio == nil && attach == nil && draftVideoData == nil { return }
        if audio == nil && attach == nil && draftVideoData == nil && !draftFromShare {
            switch NoteChange.parse(t, cards: store.cards) {
            case .ready(let change): noteChange = change; return
            case .unrecognized:
                store.showToast("Usa los títulos exactos: Borra «Nota» o Fusiona «Origen» en «Destino»")
                return
            case .notACommand: break
            }
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["NOTAS_UI_TEST_AI"] == "untrusted-operations",
           ProcessInfo.processInfo.environment["NOTAS_UI_TEST_STORE"] != nil {
            runTestResponse()
            return
        }
        #endif
        if Keychain.geminiKey().isEmpty {
            store.showToast("Falta tu clave de Gemini, ponla en Ajustes")
            return
        }
        let submittedDraft = draftText
        busy = true
        pillText = "Pensando…"
        Task {
            do {
                var parts: [[String: Any]] = []
                if let audio {
                    parts.append(["inline_data": ["mime_type": audio.mime, "data": audio.b64]])
                    parts.append(["text": "Escucha el audio y haz lo que pide."])
                }
                if let data = attachData {
                    parts.append(["inline_data": ["mime_type": "image/jpeg", "data": data.base64EncodedString()]])
                }
                if !t.isEmpty { parts.append(["text": t]) }
                if draftVideoData != nil {
                    parts.append(["text": "Hay un vídeo adjunto: irá a la nota que elijas, que debe ser tipo note."])
                }
                if parts.isEmpty { parts.append(["text": "Guarda esto donde encaje."]) }
                let res = try await Gemini.call(
                    parts: parts,
                    system: Prompts.system(date: Store.todayES, ctx: store.ctxJSON()))
                if let ask = res["ask"] as? String, !ask.isEmpty {
                    pillText = ask
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                } else if applyActionsWithDraftVideo(res) {
                    clearAttach()
                    clearDraftVideo()
                    if draftText == submittedDraft {
                        draftText = ""
                    } else if !submittedDraft.isEmpty, draftText.hasPrefix(submittedDraft + "\n") {
                        draftText = String(draftText.dropFirst(submittedDraft.count + 1))
                    }
                    processSharedInbox()   // si había más compartidos en cola, siguiente al borrador
                } else {
                    store.showToast("No supe dónde ponerlo, prueba otra vez")
                }
            } catch GeminiError.noKey {
                store.showToast("Falta tu clave de Gemini, ponla en Ajustes")
            } catch GeminiError.badKey {
                store.showToast("La clave de Gemini no vale. Revísala en Ajustes")
            } catch {
                store.showToast("No pude conectar con la IA. Reintenta")
            }
            busy = false
            pillText = ""
        }
    }

    #if targetEnvironment(simulator)
    private func runTestResponse() {
        busy = true
        pillText = "Pensando…"
        Task {
            try? await Task.sleep(for: .seconds(6))
            defer { busy = false; pillText = "" }
            guard let first = store.cards.first, let last = store.cards.last else { return }
            let response: [String: Any] = ["actions": [
                ["op": "delete_card", "card": first.id],
                ["op": "merge_cards", "card": first.id, "destination": last.id]
            ]]
            _ = applyActions(response)
            store.showToast("Respuesta de prueba sin cambios")
        }
    }
    #endif

    private func applyActionsWithDraftVideo(_ res: [String: Any]) -> Bool {
        sharedVideoData = draftVideoData
        let ok = applyActions(res)
        sharedVideoData = nil
        return ok
    }
    private func mkCard(_ nc: [String: Any]) -> Card {
        store.makeCard(title: (nc["title"] as? String) ?? "Nueva",
                       icon: nc["icon"] as? String,
                       color: nc["color"] as? String,
                       size: nc["size"] as? String,
                       kind: nc["kind"] as? String)
    }

    @discardableResult
    func applyActions(_ res: [String: Any]) -> Bool {
        let before = store.snapshot()
        var n = 0
        for a in (res["actions"] as? [[String: Any]] ?? []) {
            guard let op = a["op"] as? String else { continue }
            switch op {
            case "create_card":
                _ = mkCard(a["newCard"] as? [String: Any] ?? [:]); n += 1
            case "add":
                var target: Card? = nil
                if let cid = a["card"] as? String { target = store.card(cid) }
                if target == nil {
                    var nc = a["newCard"] as? [String: Any] ?? [:]
                    if nc["title"] == nil { nc["title"] = "Notas" }
                    target = mkCard(nc)
                }
                guard var card = target else { continue }
                if ((a["image"] as? Bool) == true || sharedImageData != nil),
                   let data = sharedImageData ?? attachData, let img = UIImage(data: data) {
                    if !card.isNote {
                        var nc = a["newCard"] as? [String: Any] ?? [:]
                        if nc["title"] == nil { nc["title"] = "Fotos"; nc["icon"] = "camera.fill" }
                        nc["kind"] = "note"
                        card = mkCard(nc)
                    }
                    if store.addPhoto(cardId: card.id, image: img) != nil { n += 1 }
                }
                if let vdata = sharedVideoData {
                    if !card.isNote {
                        var nc = a["newCard"] as? [String: Any] ?? [:]
                        if nc["title"] == nil { nc["title"] = "Vídeos"; nc["icon"] = "video.fill" }
                        nc["kind"] = "note"
                        card = mkCard(nc)
                    }
                    if store.addVideoFile(cardId: card.id, data: vdata) != nil { n += 1 }
                }
                for it in (a["items"] as? [[String: Any]] ?? []) {
                    guard let text = it["text"] as? String, !text.isEmpty else { continue }
                    if card.isNote {
                        if Txt.isURL(text) {
                            let u = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.addBlock(cardId: card.id,
                                           block: Block(type: Txt.isVideoURL(u) ? "video" : "link",
                                                        url: Txt.fixURL(u), title: it["title"] as? String))
                        } else if let last = store.card(card.id)?.blocks.last, last.type == "text" {
                            let lt = last.text ?? ""
                            store.updateTextBlock(cardId: card.id, blockId: last.id,
                                                  text: lt.isEmpty ? text : lt + "\n" + text)
                        } else {
                            store.addBlock(cardId: card.id, block: Block(type: "text", text: text))
                        }
                    } else {
                        let subs = (it["sub"] as? [Any])?.compactMap { $0 as? String } ?? []
                        _ = store.addItem(cardId: card.id, text: text, sub: subs)
                    }
                    n += 1
                }
            case "complete":
                if let cid = a["card"] as? String, let iid = a["item"] as? String,
                   let c = store.card(cid), let item = c.items.first(where: { $0.id == iid }) {
                    if item.done != ((a["done"] as? Bool) ?? true) {
                        store.toggleItem(cardId: cid, itemId: iid)
                    }
                    n += 1
                }
            case "delete_item":
                if let cid = a["card"] as? String, let iid = a["item"] as? String {
                    store.deleteItem(cardId: cid, itemId: iid); n += 1
                }
            case "edit_card":
                if let cid = a["card"] as? String, let set = a["set"] as? [String: Any],
                   store.card(cid) != nil {
                    store.updateCard(id: cid, title: set["title"] as? String,
                                     icon: set["icon"] as? String,
                                     color: set["color"] as? String,
                                     size: set["size"] as? String)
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
        // Toast con deshacer usando la foto de antes
        store.showToast((res["say"] as? String) ?? "Añadido")
        if let before, let restored = try? JSONDecoder().decode([Card].self, from: before) {
            _ = restored
        }
        return true
    }


    /// Al abrir la app: lo compartido NO se guarda solo. Cae en la caja Anotar
    /// como borrador (texto/enlace + foto/vídeo adjunto visible); Adrian añade
    /// lo que quiera y solo al enviar la IA lo coloca.
    func processSharedInbox() {
        guard !processingShared else { return }
        // No pisar un borrador que ya esté escribiendo.
        guard draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              attach == nil, draftVideoData == nil else { return }
        guard let entry = SharedInbox.pending().first else { return }
        processingShared = true
        let item = entry.item
        var lines: [String] = []
        if let t = item.title, !t.isEmpty { lines.append(t) }
        if let t = item.text, !t.isEmpty, t != item.title { lines.append(t) }
        if let u = item.url { lines.append(u) }
        draftText = lines.joined(separator: "\n")
        draftFromShare = true
        if let d = entry.imageData, let img = UIImage(data: d) { setAttach(img) }
        if let v = entry.videoData { draftVideoData = v; draftHasVideo = true }
        SharedInbox.remove(item)
        shareRevision += 1
        store.showToast("Compartido en la caja: revísalo y envía")
        processingShared = false
    }

    /// LiveContainer entrega los enlaces web a la app invitada como actividad de navegación.
    func handleWebActivity(_ activity: NSUserActivity) {
        guard activity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = activity.webpageURL, isWebLink(url) else { return }
        appendSharedDraft(url.absoluteString)
    }

    /// Compatibilidad con la extensión propia y contenedores que entregan la URL directamente.
    func handleShareURL(_ url: URL) {
        if isWebLink(url) {
            appendSharedDraft(url.absoluteString)
            return
        }
        guard url.scheme?.lowercased() == "pradaxanotas",
              let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return }
        func val(_ name: String) -> String? { q.first { $0.name == name }?.value }
        #if targetEnvironment(simulator)
        // Prueba de integración: simula el NSUserActivity que entrega LiveContainer.
        if url.host == "uitest-web-share", let raw = val("url"), let page = URL(string: raw) {
            let activity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
            activity.webpageURL = page
            handleWebActivity(activity)
            return
        }
        #endif
        guard url.host == "share" else { return }
        var lines: [String] = []
        if let t = val("title"), !t.isEmpty { lines.append(t) }
        if let t = val("text"), !t.isEmpty, t != val("title") { lines.append(t) }
        if let u = val("url"), let page = URL(string: u), isWebLink(page), !lines.contains(u) { lines.append(u) }
        let incoming = lines.joined(separator: "\n")
        if !incoming.isEmpty { appendSharedDraft(incoming) }
        else { processSharedInbox() }
    }

    private func isWebLink(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        return url.host?.isEmpty == false
    }

    private func appendSharedDraft(_ incoming: String) {
        draftFromShare = true
        let draft = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.isEmpty {
            draftText = incoming
        } else if draft != incoming && !draft.contains("\n" + incoming + "\n") &&
                    !draft.hasPrefix(incoming + "\n") && !draft.hasSuffix("\n" + incoming) {
            draftText += "\n" + incoming
        }
        shareRevision += 1
    }

    func aiSearch(_ q: String) async throws -> SearchResult {
        let res = try await Gemini.call(
            parts: [["text": "Búsqueda del usuario: " + q]],
            system: Prompts.search(date: Store.todayES, ctx: store.ctxJSON()))
        let hits = (res["results"] as? [[String: Any]] ?? []).compactMap { r -> (String, String?)? in
            guard let c = r["card"] as? String else { return nil }
            return (c, r["item"] as? String)
        }
        return SearchResult(answer: (res["answer"] as? String) ?? "", hits: hits)
    }
}

// MARK: - Grabadora de voz (WAV para Gemini)
final class VoiceRecorder: NSObject, ObservableObject {
    @Published var recording = false
    @Published var seconds = 0
    @Published var levels: [CGFloat] = Array(repeating: 0.12, count: 28)
    var onFinish: ((String?) -> Void)? = nil
    private var recorder: AVAudioRecorder? = nil
    private var timer: Timer? = nil
    private var fileURL: URL? = nil

    func requestPermission(_ done: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { ok in
            DispatchQueue.main.async { done(ok) }
        }
    }
    @discardableResult
    func start() -> Bool {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voz.wav")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatLinearPCM),
                AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16
            ]
            recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder?.isMeteringEnabled = true
            fileURL = url
            recorder?.record()
            recording = true
            seconds = 0
            levels = Array(repeating: 0.12, count: 28)
            var tick = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                guard let self else { return }
                tick += 1
                if tick % 20 == 0 { self.seconds += 1 }
                self.recorder?.updateMeters()
                let db = self.recorder?.averagePower(forChannel: 0) ?? -50
                let level = max(0.08, min(1, CGFloat((db + 50) / 42)))
                self.levels.removeFirst()
                self.levels.append(level)
            }
            return true
        } catch { return false }
    }
    func stop(send: Bool) {
        timer?.invalidate()
        recorder?.stop()
        recording = false
        guard send, seconds >= 1, let url = fileURL,
              let data = try? Data(contentsOf: url) else {
            onFinish?(nil)
            return
        }
        onFinish?(data.base64EncodedString())
    }
}
