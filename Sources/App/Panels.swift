import SwiftUI
import UniformTypeIdentifiers

// MARK: - Compartir archivo

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - Cajón lateral

struct DrawerView: View {
    @Binding var p: CGFloat
    let dark: Bool
    let openCard: (String) -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width * 0.82, 330)
            ZStack(alignment: .leading) {
                Color.black.opacity(0.25 * p)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation(Anim.easeShort) { p = 0 } }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Notas")
                        .font(AppFont.jostTitle(26))
                        .foregroundColor(Theme.fg(dark))
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(store.cards.indices, id: \.self) { i in
                                let c = store.cards[i]
                                Button(action: {
                                    withAnimation(Anim.easeShort) { p = 0 }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { openCard(c.id) }
                                }) {
                                    HStack(spacing: 12) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(Theme.accent(c.color))
                                            .frame(width: 5)
                                            .frame(maxHeight: .infinity)
                                        CardIcon(card: c, accent: Theme.accent(c.color), size: 20)
                                        Text(c.title)
                                            .font(AppFont.body(16, weight: .semibold))
                                            .foregroundColor(Theme.fg(dark))
                                            .lineLimit(1)
                                        Spacer()
                                        if !c.isNote {
                                            Text("\(c.openCount)")
                                                .font(AppFont.body(14, weight: .semibold))
                                                .foregroundColor(Theme.mut(dark))
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(Color.gray.opacity(0.08))
                                    .cornerRadius(18)
                                }
                                .buttonStyle(.plain)
                                .opacity(min(1, max(0, p * 1.5 - 0.2 - Double(i) * 0.02)))
                            }
                        }
                    }
                    Spacer()
                }
                .padding(.top, 60)
                .padding(.horizontal, 14)
                .frame(width: w)
                .frame(maxHeight: .infinity)
                .background(Theme.bg2(dark).opacity(0.97))
                .ignoresSafeArea()
                .offset(x: (p - 1) * (w + 40))
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { v in
                            if v.translation.width < 0, abs(v.translation.width) > abs(v.translation.height) {
                                p = max(0, min(1, 1 + v.translation.width / w))
                            }
                        }
                        .onEnded { _ in
                            withAnimation(Anim.easeShort) { p = p > 0.6 ? 1 : 0 }
                        }
                )
            }
        }
        .allowsHitTesting(p > 0.01)
    }
}

// MARK: - Búsqueda

struct SearchPane: View {
    let dark: Bool
    var initialQuery: String = ""
    let close: () -> Void
    let openCard: (String) -> Void

    @EnvironmentObject var store: Store
    @EnvironmentObject var ai: AIController

    @State private var q = ""
    @State private var aiAnswer: String? = nil
    @State private var aiHits: [(cardId: String, itemId: String?)] = []
    @State private var aiState: Int = 0  // 0 nada, 1 cargando, 2 error
    @FocusState private var focused: Bool

    struct LocalHit: Identifiable {
        let id = UUID()
        let card: Card
        let snippet: String
        let itemId: String?
    }

    var localHits: [LocalHit] {
        let n = Txt.norm(q.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !n.isEmpty else { return [] }
        var out: [LocalHit] = []
        for c in store.cards {
            if Txt.norm(c.title).contains(n) {
                out.append(LocalHit(card: c, snippet: c.title, itemId: nil))
            }
            for b in c.blocks {
                let t = b.type == "text" ? (b.text ?? "") : (b.type == "link" || b.type == "video") ? ((b.title ?? "") + " " + (b.url ?? "") + " vídeo") : (b.desc ?? "")
                if !t.isEmpty, Txt.norm(t).contains(n) {
                    out.append(LocalHit(card: c, snippet: String(t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90)), itemId: b.id))
                }
            }
            for i in c.items {
                if Txt.norm(i.text).contains(n) {
                    out.append(LocalHit(card: c, snippet: i.text, itemId: i.id))
                }
                for s in i.sub where Txt.norm(s.text).contains(n) {
                    out.append(LocalHit(card: c, snippet: s.text, itemId: i.id))
                }
            }
        }
        return out
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture { close() }
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Text("🔍")
                        TextField("Busca en tus notas", text: $q)
                            .font(AppFont.body(16))
                            .foregroundColor(Theme.fg(dark))
                            .focused($focused)
                            .submitLabel(.search)
                            .onSubmit { runAI() }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.6))
                    .cornerRadius(99)
                    Button(action: close) {
                        Text("✕")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Theme.fg(dark))
                            .frame(width: 40, height: 40)
                            .background(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.6))
                            .cornerRadius(20)
                    }
                }
                Button(action: runAI) {
                    Text("✦ Buscar con IA")
                        .font(AppFont.body(15, weight: .bold))
                        .foregroundColor(Theme.bg1(dark))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.fg(dark))
                        .cornerRadius(99)
                }
                ScrollView {
                    VStack(spacing: 8) {
                        if aiState == 1 {
                            HStack { Text("✦ Buscando"); DotsView() }
                                .font(AppFont.body(15, weight: .semibold))
                                .foregroundColor(Theme.fg(dark))
                                .padding(.vertical, 14)
                        } else if aiState == 2 {
                            Text("No pude conectar con la IA.")
                                .font(AppFont.body(15))
                                .foregroundColor(Theme.fg(dark).opacity(0.5))
                                .padding(.vertical, 14)
                        }
                        if let a = aiAnswer, !a.isEmpty {
                            Text(a)
                                .font(AppFont.body(15, weight: .semibold))
                                .foregroundColor(Theme.fg(dark))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(dark ? Color.white.opacity(0.08) : Color.white.opacity(0.55))
                                .cornerRadius(16)
                        }
                        ForEach(aiHits.indices, id: \.self) { i in
                            if let c = store.card(aiHits[i].cardId) {
                                hitButton(c, snippet: snippetFor(c, itemId: aiHits[i].itemId))
                            }
                        }
                        ForEach(localHits) { h in
                            hitButton(h.card, snippet: h.snippet)
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 60)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background(dark).opacity(0.97).ignoresSafeArea())
        }
        .onAppear { if !initialQuery.isEmpty { q = initialQuery; runAI() } else { focused = true } }
        .transition(.opacity)
    }

    func snippetFor(_ c: Card, itemId: String?) -> String {
        guard let iid = itemId else { return c.title }
        if let i = c.items.first(where: { $0.id == iid }) { return i.text }
        if let b = c.blocks.first(where: { $0.id == iid }) {
            if b.type == "image" { return "🖼️ " + (b.desc ?? "Foto") }
            if b.type == "link" || b.type == "video" { return "🎬 " + (b.url ?? "Vídeo guardado") }
            return String((b.text ?? "").prefix(90))
        }
        return c.title
    }

    func hitButton(_ c: Card, snippet: String) -> some View {
        Button(action: {
            close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { openCard(c.id) }
        }) {
            VStack(alignment: .leading, spacing: 3) {
                Text(c.title)
                    .font(AppFont.body(14, weight: .bold))
                    .foregroundColor(Theme.fg(dark))
                Text(snippet)
                    .font(AppFont.body(14))
                    .foregroundColor(Theme.fg(dark).opacity(0.6))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(dark ? Color.white.opacity(0.08) : Color.white.opacity(0.55))
            .cornerRadius(16)
        }
        .buttonStyle(.plain)
    }

    func runAI() {
        let v = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        if Keychain.geminiKey().isEmpty {
            store.showToast("Falta la clave de Gemini")
            return
        }
        aiState = 1
        aiAnswer = nil
        aiHits = []
        Task {
            do {
                let r = try await ai.aiSearch(v)
                aiAnswer = r.answer
                aiHits = r.hits
                aiState = 0
            } catch {
                aiState = 2
            }
        }
    }
}

// MARK: - Ajustes

struct SettingsPane: View {
    let dark: Bool
    let close: () -> Void

    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme

    @State private var key = ""
    @State private var keyMsg = ""
    @State private var exportItem: ShareItem? = nil
    @State private var showImporter = false
    @State private var bkMsg = ""

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture { close() }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("Ajustes")
                            .font(AppFont.jostTitle(28))
                            .foregroundColor(Theme.fg(dark))
                        Spacer()
                        Button(action: close) {
                            Text("✕")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(Theme.fg(dark))
                                .frame(width: 40, height: 40)
                                .background(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.6))
                                .cornerRadius(20)
                        }
                    }
                    GroupBox(label: Text("✦ IA (Gemini)").font(AppFont.body(16, weight: .bold))) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("La IA usa tu clave de Gemini. Se guarda solo en este iPhone y no va a ningún otro sitio.")
                                .font(AppFont.body(14))
                                .foregroundColor(Theme.fg(dark).opacity(0.7))
                            SecureField("Pega aquí tu clave", text: $key)
                                .font(AppFont.body(15))
                                .padding(12)
                                .background(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.6))
                                .cornerRadius(14)
                            HStack(spacing: 10) {
                                Button("Guardar") {
                                    Keychain.saveGeminiKey(key.trimmingCharacters(in: .whitespacesAndNewlines))
                                    keyMsg = key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Clave borrada" : "Guardada ✓"
                                }
                                .buttonStyle(SheetButtonStyle(primary: true, dark: dark))
                                Button("Probar") { testKey() }
                                    .buttonStyle(SheetButtonStyle(primary: false, dark: dark))
                            }
                            if !keyMsg.isEmpty {
                                Text(keyMsg)
                                    .font(AppFont.body(13, weight: .semibold))
                                    .foregroundColor(Theme.fg(dark).opacity(0.7))
                            }
                        }
                        .padding(.top, 6)
                    }
                    GroupBox(label: Text("💾 Copia de seguridad").font(AppFont.body(16, weight: .bold))) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Tus notas solo viven en este móvil. Exporta un archivo de vez en cuando por si lo pierdes.")
                                .font(AppFont.body(14))
                                .foregroundColor(Theme.fg(dark).opacity(0.7))
                            HStack(spacing: 10) {
                                Button("Exportar") {
                                    if let u = store.exportFile() { exportItem = ShareItem(url: u) }
                                }
                                    .buttonStyle(SheetButtonStyle(primary: true, dark: dark))
                                Button("Importar") { showImporter = true }
                                    .buttonStyle(SheetButtonStyle(primary: false, dark: dark))
                            }
                            if !bkMsg.isEmpty {
                                Text(bkMsg)
                                    .font(AppFont.body(13, weight: .semibold))
                                    .foregroundColor(Theme.fg(dark).opacity(0.7))
                            }
                        }
                        .padding(.top, 6)
                    }
                    GroupBox(label: Text("🌓 Apariencia").font(AppFont.body(16, weight: .bold))) {
                        HStack {
                            Text("Modo oscuro")
                                .font(AppFont.body(15))
                                .foregroundColor(Theme.fg(dark))
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { settings.effectiveDark(system: scheme) },
                                set: { _ in settings.toggle(system: scheme) }
                            ))
                            .labelsHidden()
                        }
                        .padding(.top, 6)
                    }
                    Text("Notas · v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1")")
                        .font(AppFont.body(13))
                        .foregroundColor(Theme.mut(dark))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)
                }
                .padding(18)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background(dark).opacity(0.97).ignoresSafeArea())
        }
        .onAppear { key = Keychain.geminiKey() }
        .sheet(item: $exportItem) { item in ShareSheet(items: [item.url]) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                bkMsg = store.importFile(url) ? "Importada ✓" : "Ese archivo no vale"
            case .failure:
                bkMsg = "No se pudo abrir el archivo"
            }
        }
        .transition(.opacity)
    }

    func testKey() {
        Keychain.saveGeminiKey(key.trimmingCharacters(in: .whitespacesAndNewlines))
        keyMsg = "Probando…"
        Task {
            do {
                _ = try await Gemini.call(parts: [["text": "Responde {\"ok\":true}"]], system: "Responde solo JSON.")
                keyMsg = "Funciona ✓"
            } catch GeminiError.badKey(_) {
                keyMsg = "Clave no válida"
            } catch {
                keyMsg = "No se pudo conectar"
            }
        }
    }
}

struct SheetButtonStyle: ButtonStyle {
    let primary: Bool
    let dark: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.body(14, weight: .bold))
            .foregroundColor(primary ? Theme.bg1(dark) : Theme.fg(dark))
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(primary ? Theme.fg(dark) : (dark ? Color.white.opacity(0.12) : Color.white.opacity(0.6)))
            .cornerRadius(99)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

// MARK: - Editar tarjeta

struct EditSheet: View {
    let cardId: String
    let dark: Bool
    let close: () -> Void
    let onDelete: (String) -> Void

    @EnvironmentObject var store: Store

    var card: Card? { store.card(cardId) }

    var body: some View {
        if let card = card {
            ZStack {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                VStack(spacing: 14) {
                    Text("Editar tarjeta")
                        .font(AppFont.body(18, weight: .bold))
                        .foregroundColor(Theme.fg(dark))
                    field("Título") {
                        TextField("Título", text: Binding(
                            get: { card.title },
                            set: { store.updateCard(id: card.id, title: $0) }
                        ))
                        .font(AppFont.body(16))
                        .foregroundColor(Theme.fg(dark))
                        .padding(12)
                        .background(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.6))
                        .cornerRadius(14)
                    }
                    field("Icono") {
                        VStack(spacing: 8) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Palette.icons, id: \.self) { ic in
                                        Button(action: { store.updateCard(id: card.id, icon: ic) }) {
                                            Image(systemName: ic)
                                                .font(.system(size: 18, weight: .semibold))
                                                .foregroundColor(Theme.accent(card.color))
                                                .frame(width: 40, height: 40)
                                                .background(Theme.accent(card.color).opacity(card.icon == ic ? 0.28 : 0.12))
                                                .cornerRadius(12)
                                        }
                                    }
                                }
                            }
                            TextField("Icono", text: Binding(
                                get: { card.emoji },
                                set: { store.updateCard(id: card.id, emoji: $0, clearIcon: true) }
                            ))
                            .font(.system(size: 22))
                            .multilineTextAlignment(.center)
                            .foregroundColor(Theme.fg(dark))
                            .padding(8)
                            .background(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.6))
                            .cornerRadius(14)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Palette.emojis, id: \.self) { e in
                                        Button(action: { store.updateCard(id: card.id, emoji: e, clearIcon: true) }) {
                                            Text(e).font(.system(size: 22))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    field("Color") {
                        HStack(spacing: 10) {
                            ForEach(Palette.keys, id: \.self) { k in
                                let (bg, _) = Theme.cardColors(k, dark: false)
                                Button(action: { store.updateCard(id: card.id, color: k) }) {
                                    Circle()
                                        .fill(bg)
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().stroke(Theme.fg(dark), lineWidth: card.color == k ? 2.5 : 0))
                                }
                            }
                        }
                    }
                    field("Tamaño") {
                        segment(options: [("sq", "1×1"), ("wide", "2×1"), ("tall", "1×2")], current: card.size) { v in
                            store.updateCard(id: card.id, size: v)
                        }
                    }
                    field("Tipo") {
                        segment(options: [("list", "Lista"), ("note", "Nota")], current: card.kind) { v in
                            store.convertKind(id: card.id, to: v)
                        }
                    }
                    field("Bloqueo") {
                        HStack {
                            Image(systemName: card.locked ? "lock.fill" : "lock.open")
                                .foregroundColor(Theme.fg(dark))
                            Text(card.locked ? "Bloqueada con Face ID" : "Sin bloqueo")
                                .font(AppFont.body(15))
                                .foregroundColor(Theme.fg(dark))
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { card.locked },
                                set: { want in
                                    if want {
                                        store.setLocked(id: card.id, locked: true)
                                        store.unlockedIds.remove(card.id)
                                    } else {
                                        Bio.unlock(reason: "Quita el bloqueo de la nota") { ok in
                                            if ok { store.setLocked(id: card.id, locked: false) }
                                        }
                                    }
                                }
                            ))
                            .labelsHidden()
                        }
                    }
                    HStack(spacing: 10) {
                        Button("Eliminar") { onDelete(card.id) }
                            .buttonStyle(DangerButtonStyle(dark: dark))
                        Spacer()
                        Button("Listo") { close() }
                            .buttonStyle(SheetButtonStyle(primary: true, dark: dark))
                    }
                    .padding(.top, 4)
                }
                .padding(20)
                .frame(maxWidth: 420)
                .background(Theme.bg2(dark))
                .cornerRadius(24)
                .shadow(color: Color.black.opacity(0.25), radius: 30, y: 10)
                .padding(24)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }

    func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(AppFont.body(13, weight: .bold))
                .foregroundColor(Theme.mut(dark))
            content()
        }
    }

    func segment(options: [(String, String)], current: String, action: @escaping (String) -> Void) -> some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { opt in
                Button(action: { action(opt.0) }) {
                    Text(opt.1)
                        .font(AppFont.body(14, weight: .semibold))
                        .foregroundColor(Theme.fg(dark))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(current == opt.0 ? (dark ? Color(hex: "3a342e") : Color.white.opacity(0.85)) : Color.clear)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
        .cornerRadius(13)
    }
}

struct DangerButtonStyle: ButtonStyle {
    let dark: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.body(14, weight: .bold))
            .foregroundColor(Color(hex: "d9453a"))
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Color(hex: "d9453a").opacity(0.12))
            .cornerRadius(99)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

// MARK: - Visor de imagen

struct ImageViewer: View {
    let imgId: String
    let dark: Bool
    let close: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack {
            Color.black.opacity(0.85)
                .ignoresSafeArea()
            if let img = store.image(imgId) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .padding(20)
            }
        }
        .onTapGesture { close() }
        .transition(.opacity)
    }
}
