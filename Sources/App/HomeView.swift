import SwiftUI
import PhotosUI

struct CardIcon: View {
    let card: Card
    var size: CGFloat = 26
    var body: some View {
        Image(systemName: Palette.icons.contains(card.icon) ? card.icon : "note.text")
            .font(.system(size: size * 0.72, weight: .semibold))
            .foregroundColor(Palette.accent(card.color))
            .frame(width: size + 12, height: size + 12)
            .background(Palette.accent(card.color).opacity(0.16))
            .cornerRadius((size + 12) / 3)
    }
}

// Colocación densa en rejilla de 2 columnas: 1x1, 2x1, 1x2.
struct GridMetrics {
    let maxW: CGFloat
    let gap: CGFloat = 12
    var cw: CGFloat { (maxW - 32 - gap) / 2 }
    func size(for shape: String) -> CGSize {
        switch shape {
        case "wide": return CGSize(width: 2 * cw + gap, height: cw)
        case "tall": return CGSize(width: cw, height: 2 * cw + gap)
        default: return CGSize(width: cw, height: cw)
        }
    }
    func place(_ cards: [Card]) -> (origins: [String: CGPoint], height: CGFloat) {
        var occ = Set<Int>()
        var origins: [String: CGPoint] = [:]
        var maxRow = 0
        for card in cards {
            let (rows, cols): (Int, Int) = card.size == "wide" ? (1, 2) : card.size == "tall" ? (2, 1) : (1, 1)
            var r = 0
            outer: while true {
                for c in 0...(2 - cols) {
                    var ok = true
                    for rr in r..<(r + rows) { for cc in c..<(c + cols) where occ.contains(rr * 2 + cc) { ok = false } }
                    if ok {
                        for rr in r..<(r + rows) { for cc in c..<(c + cols) { occ.insert(rr * 2 + cc) } }
                        origins[card.id] = CGPoint(x: 16 + CGFloat(c) * (cw + gap), y: 6 + CGFloat(r) * (cw + gap))
                        maxRow = max(maxRow, r + rows)
                        break outer
                    }
                }
                r += 1
                if r > 500 { break }
            }
        }
        return (origins, 6 + CGFloat(maxRow) * cw + CGFloat(max(maxRow - 1, 0)) * gap + 130)
    }
}

struct HomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ai: AIController
    @Environment(\.colorScheme) var scheme
    var dark: Bool { scheme == .dark }

    @State private var editing = false
    @State private var openId: String? = nil
    @State private var editId: String? = nil
    @State private var searchQuery: String? = nil
    @State private var settingsOpen = false
    @State private var draggingId: String? = nil
    @State private var dragPoint: CGPoint = .zero

    var body: some View {
        GeometryReader { geo in
            let maxW = min(geo.size.width, 560)
            let m = GridMetrics(maxW: maxW)
            let placed = m.place(store.cards)
            ZStack(alignment: .top) {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                VStack(spacing: 0) {
                    topBar
                    ScrollView {
                        ZStack(alignment: .topLeading) {
                            Color.clear.frame(width: maxW, height: placed.height)
                                .contentShape(Rectangle())
                                .onTapGesture { if editing { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { editing = false } } }
                            ForEach(store.cards) { card in
                                cell(card, m: m, origins: placed.origins)
                            }
                        }
                        .coordinateSpace(name: "grid")
                        .frame(width: maxW, height: placed.height)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollDisabled(editing)
                }
                VStack {
                    Spacer()
                    if ai.busy {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(ai.pillText.isEmpty ? "Pensando…" : ai.pillText)
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                        .cornerRadius(99)
                        .overlay(RoundedRectangle(cornerRadius: 99).stroke(Color(uiColor: .separator), lineWidth: 1))
                        .padding(.bottom, 8)
                    }
                    DockView { q in searchQuery = q }
                }
                if let toast = store.toast {
                    HStack(spacing: 14) {
                        Text(toast).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        if store.canUndo {
                            Button("Deshacer") { store.runUndo() }
                                .font(.system(size: 14, weight: .bold))
                        }
                    }
                    .foregroundColor(Color(uiColor: .systemBackground))
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background(Color(uiColor: .label))
                    .cornerRadius(99)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 150)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .sheet(item: Binding(get: { openId.map { SheetId(id: $0) } }, set: { openId = $0?.id })) { s in
            DetailView(cardId: s.id)
        }
        .sheet(item: Binding(get: { editId.map { SheetId(id: $0) } }, set: { editId = $0?.id })) { s in
            EditSheet(cardId: s.id)
        }
        .sheet(item: Binding(get: { searchQuery.map { SheetId(id: $0) } }, set: { searchQuery = $0?.id })) { s in
            SearchView(initialQuery: s.id) { id in
                searchQuery = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openId = id }
            }
        }
        .sheet(isPresented: $settingsOpen) { SettingsView() }
    }

    var topBar: some View {
        HStack(spacing: 8) {
            Text("Notas")
                .font(.system(size: 34, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
            if editing {
                Button("Listo") { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { editing = false } }
                    .font(.system(size: 16, weight: .semibold))
                    .frame(minHeight: 44)
            } else {
                Button(action: { _ = store.makeCard(title: "Nueva", icon: "note.text", color: nil, size: "sq", kind: "list") }) {
                    Image(systemName: "plus").font(.system(size: 19, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                Button(action: { settingsOpen = true }) {
                    Image(systemName: "gearshape").font(.system(size: 19, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
            }
        }
        .foregroundColor(Color(uiColor: .label))
        .padding(.horizontal, 16)
        .frame(height: 54)
    }

    func cell(_ card: Card, m: GridMetrics, origins: [String: CGPoint]) -> some View {
        let origin = origins[card.id] ?? .zero
        let size = m.size(for: card.size)
        let dragging = draggingId == card.id
        return CardCell(card: card, dark: dark, editing: editing,
                        onDelete: { store.deleteCard(id: card.id) },
                        onCycleSize: {
                            let seq = ["sq", "wide", "tall"]
                            let next = seq[((seq.firstIndex(of: card.size) ?? 0) + 1) % 3]
                            store.updateCard(id: card.id, size: next)
                        })
            .frame(width: size.width, height: size.height)
            .scaleEffect(dragging ? 1.05 : 1)
            .shadow(color: dragging ? .black.opacity(0.25) : .clear, radius: 18, y: 10)
            .position(x: dragging ? dragPoint.x : origin.x + size.width / 2,
                      y: dragging ? dragPoint.y : origin.y + size.height / 2)
            .zIndex(dragging ? 20 : 0)
            .modifier(Wiggle(active: editing && !dragging))
            .gesture(reorderDrag(card), isEnabled: editing)
            .onTapGesture {
                if editing { editId = card.id } else { openId = card.id }
            }
            .onLongPressGesture(minimumDuration: 0.45) {
                if !editing {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { editing = true }
                }
            }
    }

    func reorderDrag(_ card: Card) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("grid"))
            .onChanged { v in
                if draggingId == nil {
                    draggingId = card.id
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                guard draggingId == card.id else { return }
                dragPoint = v.location
                let m = GridMetrics(maxW: min(UIScreen.main.bounds.width, 560))
                let placed = m.place(store.cards)
                for other in store.cards where other.id != card.id {
                    if let o = placed.origins[other.id],
                       CGRect(origin: o, size: m.size(for: other.size)).contains(v.location),
                       let from = store.cards.firstIndex(where: { $0.id == card.id }),
                       let to = store.cards.firstIndex(where: { $0.id == other.id }), from != to {
                        store.moveCard(from: from, to: to)
                        break
                    }
                }
            }
            .onEnded { _ in
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { draggingId = nil }
            }
    }
}

struct SheetId: Identifiable { let id: String }

struct Wiggle: ViewModifier {
    let active: Bool
    @State private var phase = false
    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(active ? (phase ? 1.2 : -1.2) : 0))
            .onChange(of: active) { a in
                if a {
                    withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true)
                        .delay(Double.random(in: 0..<0.25))) { phase = true }
                } else {
                    withAnimation(.default) { phase = false }
                }
            }
    }
}

struct CardCell: View {
    let card: Card
    let dark: Bool
    let editing: Bool
    let onDelete: () -> Void
    let onCycleSize: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Palette.bg(card.color, dark: dark))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    CardIcon(card: card)
                    Spacer()
                    Text("\(card.isNote ? card.blocks.count : card.openCount)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(uiColor: .secondaryLabel))
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(Color(uiColor: .systemBackground).opacity(0.55))
                        .cornerRadius(99)
                        .opacity(editing ? 0 : 1)
                }
                Text(card.title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Color(uiColor: .label))
                    .lineLimit(1)
                    .padding(.top, 8).padding(.bottom, 6)
                preview
                Spacer(minLength: 0)
            }
            .padding(14)
            if editing {
                Button(action: onCycleSize) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(uiColor: .label))
                        .frame(width: 34, height: 34)
                        .background(Color(uiColor: .systemBackground).opacity(0.75))
                        .cornerRadius(17)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(8)
            }
        }
        .overlay(alignment: .topTrailing) {
            if editing {
                Button(action: onDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 26, height: 26)
                        .background(Color.black.opacity(0.55))
                        .cornerRadius(13)
                }
                .padding(8)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder var preview: some View {
        if card.isNote {
            let text = card.blocks.filter { $0.type == "text" }.map { $0.text ?? "" }
                .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            let links = card.blocks.filter { $0.type == "link" }
            let videos = card.blocks.filter { $0.type == "video" }
            let image = card.blocks.first { $0.type == "image" }?.file.flatMap { store.image($0) }
            VStack(alignment: .leading, spacing: 3) {
                if !text.isEmpty {
                    Text(text).font(.system(size: 13)).foregroundColor(Color(uiColor: .secondaryLabel))
                        .lineLimit(image != nil ? 2 : 5)
                }
                if let first = links.first, let url = first.url {
                    Label(Txt.domain(url) + (links.count > 1 ? " +\(links.count - 1)" : ""), systemImage: "link")
                        .font(.system(size: 13)).foregroundColor(Color(uiColor: .secondaryLabel)).lineLimit(1)
                }
                if !videos.isEmpty {
                    Label("Vídeo\(videos.count > 1 ? " ×\(videos.count)" : "")", systemImage: "play.rectangle.fill")
                        .font(.system(size: 13)).foregroundColor(Color(uiColor: .secondaryLabel))
                }
                if text.isEmpty && links.isEmpty && videos.isEmpty && image == nil {
                    Text("Vacía").font(.system(size: 13)).foregroundColor(Color(uiColor: .tertiaryLabel))
                }
                if let image {
                    Spacer(minLength: 4)
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(maxWidth: .infinity).frame(height: 80)
                        .clipped().cornerRadius(14)
                }
            }
        } else {
            let open = card.items.filter { !$0.done }
            VStack(alignment: .leading, spacing: 4) {
                if open.isEmpty {
                    Text(card.items.isEmpty ? "Vacía" : "Todo hecho")
                        .font(.system(size: 13)).foregroundColor(Color(uiColor: .tertiaryLabel))
                } else {
                    ForEach(open.prefix(12)) { item in
                        HStack(spacing: 6) {
                            Circle().stroke(Color(uiColor: .tertiaryLabel), lineWidth: 1.6)
                                .frame(width: 10, height: 10)
                            Text(item.text).font(.system(size: 13))
                                .foregroundColor(Color(uiColor: .secondaryLabel)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Caja IA: Anotar / Buscar
struct DockView: View {
    var onSearch: (String) -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var ai: AIController
    @State private var mode = 0
    @State private var text = ""
    @State private var photoItem: PhotosPickerItem? = nil
    @StateObject private var recorder = VoiceRecorder()

    var canSend: Bool {
        let t = mode == 0 ? ai.draftText : text
        return !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || (mode == 0 && (ai.attach != nil || ai.draftHasVideo))
    }

    var body: some View {
        VStack(spacing: 8) {
            Picker("", selection: $mode) {
                Label("Anotar", systemImage: "square.and.pencil").tag(0)
                Label("Buscar", systemImage: "magnifyingglass").tag(1)
            }
            .pickerStyle(.segmented)
            if mode == 0 && ai.draftHasVideo {
                HStack(spacing: 8) {
                    Image(systemName: "video.fill")
                    Text("Vídeo adjunto").font(.system(size: 14, weight: .medium))
                    Spacer()
                    Button(action: { ai.clearDraftVideo() }) {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .cornerRadius(16)
            }
            if recorder.recording {
                HStack(spacing: 12) {
                    Button(action: { recorder.stop(send: false) }) {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }
                    Circle().fill(Color.red).frame(width: 10, height: 10)
                    Text("Grabando \(recorder.seconds / 60):\(String(format: "%02d", recorder.seconds % 60))")
                        .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    Spacer()
                    Button(action: { recorder.stop(send: true) }) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.green).cornerRadius(22)
                    }
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 54)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .cornerRadius(24)
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color(uiColor: .separator), lineWidth: 1))
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    HStack(alignment: .bottom, spacing: 2) {
                        if mode == 0 { photoButton }
                        TextField(mode == 0 ? "Escribe o dicta…" : "Busca con IA…",
                                  text: mode == 0 ? $ai.draftText : $text, axis: .vertical)
                            .font(.system(size: 16))
                            .lineLimit(1...5)
                            .padding(.horizontal, 8).padding(.vertical, 14)
                        if canSend {
                            Button(action: send) {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(Color(uiColor: .systemBackground))
                                    .frame(width: 40, height: 40)
                                    .background(Color(uiColor: .label)).cornerRadius(20)
                            }
                            .padding(.bottom, 6).padding(.trailing, 4)
                        }
                    }
                    .frame(minHeight: 52)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .cornerRadius(24)
                    .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color(uiColor: .separator), lineWidth: 1))
                    if mode == 0 {
                        Button(action: startRecording) {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 20))
                                .foregroundColor(Color(uiColor: .systemBackground))
                                .frame(width: 52, height: 52)
                                .background(Color(uiColor: .label)).cornerRadius(26)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .animation(.easeOut(duration: 0.2), value: mode)
        .onAppear {
            recorder.onFinish = { b64 in
                if let b64 { ai.submit(text: "", audio: ("audio/wav", b64)) }
                else { store.showToast("Muy corto, inténtalo otra vez") }
            }
        }
    }

    var photoButton: some View {
        Group {
            if let img = ai.attach {
                Button(action: { ai.clearAttach() }) {
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: 40, height: 40).clipped().cornerRadius(20)
                }
                .padding(.bottom, 6).padding(.leading, 6)
            } else {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(Color(uiColor: .secondaryLabel))
                        .frame(width: 40, height: 40)
                }
                .padding(.bottom, 6).padding(.leading, 6)
                .onChange(of: photoItem) { item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) { ai.setAttach(img) }
                        photoItem = nil
                    }
                }
            }
        }
    }

    func send() {
        if mode == 1 {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            text = ""
            if !t.isEmpty { onSearch(t) }
        } else {
            // El borrador se limpia solo si la IA lo coloca bien.
            ai.submit(text: ai.draftText)
        }
    }
    func startRecording() {
        if Keychain.geminiKey().isEmpty {
            store.showToast("Falta tu clave de Gemini, ponla en Ajustes")
            return
        }
        recorder.requestPermission { ok in
            if ok {
                if !recorder.start() { store.showToast("No pude grabar") }
            } else {
                store.showToast("No tengo permiso del micrófono")
            }
        }
    }
}

// MARK: - Buscar
struct SearchView: View {
    let initialQuery: String
    var openCard: (String) -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var ai: AIController
    @Environment(\.dismiss) var dismiss
    @State private var q = ""
    @State private var answer: String? = nil
    @State private var hits: [(cardId: String, itemId: String?)] = []
    @State private var state = 0

    var localHits: [(card: Card, snippet: String)] {
        let n = Txt.norm(q.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !n.isEmpty else { return [] }
        var out: [(Card, String)] = []
        for c in store.cards {
            if Txt.norm(c.title).contains(n) { out.append((c, c.title)) }
            for b in c.blocks {
                let t = b.type == "text" ? (b.text ?? "") : ((b.title ?? "") + " " + (b.url ?? ""))
                if !t.trimmingCharacters(in: .whitespaces).isEmpty, Txt.norm(t).contains(n) {
                    out.append((c, String(t.prefix(90))))
                }
            }
            for i in c.items where Txt.norm(i.text).contains(n) { out.append((c, i.text)) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                if state == 1 {
                    HStack { ProgressView(); Text("Buscando con IA…") }
                } else if state == 2 {
                    Text("No pude conectar con la IA.").foregroundColor(.secondary)
                }
                if let answer, !answer.isEmpty {
                    Section { Text(answer).font(.system(size: 15, weight: .semibold)) }
                }
                if !hits.isEmpty {
                    Section("Con IA") {
                        ForEach(hits.indices, id: \.self) { i in
                            if let c = store.card(hits[i].cardId) {
                                hitRow(c, snippet: snippet(c, itemId: hits[i].itemId))
                            }
                        }
                    }
                }
                if !localHits.isEmpty {
                    Section("En tus notas") {
                        ForEach(localHits.indices, id: \.self) { i in
                            hitRow(localHits[i].card, snippet: localHits[i].snippet)
                        }
                    }
                }
            }
            .navigationTitle("Buscar")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $q, prompt: "Busca en tus notas")
            .onSubmit(of: .search) { runAI() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Buscar con IA") { runAI() }.disabled(q.isEmpty)
                }
            }
            .onAppear {
                q = initialQuery
                if !initialQuery.isEmpty { runAI() }
            }
        }
    }

    func snippet(_ c: Card, itemId: String?) -> String {
        guard let itemId else { return c.title }
        if let i = c.items.first(where: { $0.id == itemId }) { return i.text }
        if let b = c.blocks.first(where: { $0.id == itemId }) {
            return b.type == "text" ? String((b.text ?? "").prefix(90)) : (b.url ?? "Vídeo guardado")
        }
        return c.title
    }
    func hitRow(_ c: Card, snippet: String) -> some View {
        Button(action: { openCard(c.id) }) {
            HStack(spacing: 12) {
                CardIcon(card: c, size: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(uiColor: .label))
                    Text(snippet).font(.system(size: 14))
                        .foregroundColor(Color(uiColor: .secondaryLabel)).lineLimit(2)
                }
            }
        }
    }
    func runAI() {
        let v = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        if Keychain.geminiKey().isEmpty {
            state = 2
            answer = "Falta tu clave de Gemini en Ajustes. La búsqueda de abajo sí funciona sin clave."
            return
        }
        state = 1
        Task {
            do {
                let r = try await ai.aiSearch(v)
                answer = r.answer
                hits = r.hits
                state = 0
            } catch { state = 2 }
        }
    }
}

// MARK: - Editar nota
struct EditSheet: View {
    let cardId: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    var card: Card? { store.card(cardId) }

    var body: some View {
        NavigationStack {
            if let card {
                Form {
                    Section("Título") {
                        TextField("Título", text: Binding(
                            get: { card.title },
                            set: { store.updateCard(id: card.id, title: $0) }))
                    }
                    Section("Icono") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                            ForEach(Palette.icons, id: \.self) { ic in
                                Button(action: { store.updateCard(id: card.id, icon: ic) }) {
                                    Image(systemName: ic)
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundColor(Palette.accent(card.color))
                                        .frame(width: 44, height: 44)
                                        .background(Palette.accent(card.color)
                                            .opacity(card.icon == ic ? 0.3 : 0.12))
                                        .cornerRadius(12)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Section("Color") {
                        HStack(spacing: 10) {
                            ForEach(Palette.keys, id: \.self) { k in
                                Button(action: { store.updateCard(id: card.id, color: k) }) {
                                    Circle().fill(Palette.bg(k, dark: false))
                                        .frame(width: 34, height: 34)
                                        .overlay(Circle().stroke(Palette.accent(k),
                                                                 lineWidth: card.color == k ? 3 : 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Section("Tamaño") {
                        Picker("", selection: Binding(
                            get: { card.size },
                            set: { store.updateCard(id: card.id, size: $0) })) {
                            Text("1×1").tag("sq")
                            Text("2×1").tag("wide")
                            Text("1×2").tag("tall")
                        }
                        .pickerStyle(.segmented)
                    }
                    Section("Tipo") {
                        Picker("", selection: Binding(
                            get: { card.kind },
                            set: { store.convertKind(id: card.id, to: $0) })) {
                            Text("Lista").tag("list")
                            Text("Nota").tag("note")
                        }
                        .pickerStyle(.segmented)
                    }
                    Section {
                        Button("Eliminar nota", role: .destructive) {
                            store.deleteCard(id: card.id)
                            dismiss()
                        }
                    }
                }
                .navigationTitle("Editar")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Listo") { dismiss() }.fontWeight(.semibold)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Ajustes
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var key = ""
    @State private var msg = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Clave de Gemini", text: $key)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                    Button("Guardar y probar") { testKey() }
                    if !msg.isEmpty { Text(msg).font(.system(size: 14)).foregroundColor(.secondary) }
                } header: {
                    Text("IA (Gemini)")
                } footer: {
                    Text("Tu clave se guarda solo en el llavero de este iPhone. Sin clave, la app funciona a mano y la IA avisa.")
                }
                Section("Datos") {
                    Text("\(store.cards.count) notas, guardadas solo en este iPhone.")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo") { dismiss() }.fontWeight(.semibold)
                }
            }
            .onAppear { key = Keychain.geminiKey() }
        }
    }
    func testKey() {
        Keychain.saveGeminiKey(key.trimmingCharacters(in: .whitespacesAndNewlines))
        msg = "Probando…"
        Task {
            do {
                _ = try await Gemini.call(parts: [["text": "Responde {\"ok\":true}"]],
                                          system: "Responde solo JSON.")
                msg = "Funciona ✓"
            } catch GeminiError.badKey {
                msg = "Clave no válida"
            } catch GeminiError.noKey {
                msg = "Pega tu clave primero"
            } catch {
                msg = "No se pudo conectar"
            }
        }
    }
}
