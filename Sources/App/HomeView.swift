import SwiftUI
import LocalAuthentication

enum Bio {
    static func unlock(reason: String = "Desbloquea la nota", _ done: @escaping (Bool) -> Void) {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            done(true)
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }
}

struct GridMetrics {
    let maxW: CGFloat
    let gap: CGFloat = 12
    var cw: CGFloat { (maxW - 32 - gap) / 2 }
    var u: CGFloat { (cw - gap) / 2 }

    func size(for shape: String) -> CGSize {
        switch shape {
        case "wide": return CGSize(width: 2 * cw + gap, height: cw)
        case "tall": return CGSize(width: cw, height: 2 * cw + gap)
        default: return CGSize(width: cw, height: cw)
        }
    }

    /// Colocación densa: cada tarjeta en el primer hueco libre, de arriba abajo.
    func place(_ cards: [Card]) -> (origins: [String: CGPoint], height: CGFloat) {
        var occ = Set<Int>()
        var origins: [String: CGPoint] = [:]
        var maxRow = 0
        for card in cards {
            let (rows, cols): (Int, Int) = card.size == "wide" ? (2, 2) : card.size == "tall" ? (4, 1) : (2, 1)
            var r = 0
            outer: while true {
                for c in 0...(2 - cols) {
                    var ok = true
                    for rr in r..<(r + rows) { for cc in c..<(c + cols) { if occ.contains(rr * 2 + cc) { ok = false } } }
                    if ok {
                        for rr in r..<(r + rows) { for cc in c..<(c + cols) { occ.insert(rr * 2 + cc) } }
                        origins[card.id] = CGPoint(x: 16 + CGFloat(c) * (cw + gap), y: 6 + CGFloat(r) * (u + gap))
                        maxRow = max(maxRow, r + rows)
                        break outer
                    }
                }
                r += 1
                if r > 500 { break }
            }
        }
        let h = 6 + CGFloat(maxRow) * u + CGFloat(max(maxRow - 1, 0)) * gap + 110
        return (origins, h)
    }
}

struct HomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ai: AIController
    @EnvironmentObject var settings: AppSettings
    @Environment(\.colorScheme) var systemScheme

    @State private var editing = false
    @State private var openCardId: String? = nil
    @State private var sheetCardId: String? = nil
    @State private var searchOpen = false
    @State private var searchQuery = ""
    @State private var settingsOpen = false
    @State private var viewerImg: String? = nil
    @Namespace private var ns

    @State private var drawerP: CGFloat = 0
    @State private var splash = true

    @State private var draggingId: String? = nil
    @State private var dragPoint: CGPoint = .zero
    @State private var dragBefore: Data? = nil

    @State private var gripId: String? = nil
    @State private var gripSize: CGSize = .zero
    @State private var gripBefore: Data? = nil
    @State private var gripMoved = false

    var dark: Bool { settings.effectiveDark(system: systemScheme) }
    var busyUI: Bool { openCardId != nil || searchOpen || settingsOpen || sheetCardId != nil || viewerImg != nil }

    var body: some View {
        GeometryReader { geo in
            let maxW = min(geo.size.width, 560)
            let m = GridMetrics(maxW: maxW)
            let placed = m.place(store.cards)
            ZStack(alignment: .top) {
                Theme.background(dark).ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                    ScrollView {
                        ZStack(alignment: .topLeading) {
                            Color.clear
                                .frame(width: maxW, height: placed.height)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if editing { withAnimation(Anim.spring) { editing = false } }
                                }
                            ForEach(store.cards) { card in
                                cellView(card, m: m, origins: placed.origins)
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
                    if ai.pillOn { ThinkingPill() }
                    DockView(dark: dark) { q in searchQuery = q; withAnimation(Anim.easeShort) { searchOpen = true } }
                }
                .zIndex(5)

                if let oid = openCardId, store.card(oid) != nil {
                    DetailView(cardId: oid, ns: ns, dark: dark,
                               onClose: { withAnimation(Anim.ease) { openCardId = nil } },
                               onEdit: { id in sheetCardId = id },
                               onViewImage: { img in viewerImg = img })
                    .zIndex(10)
                }

                DrawerView(p: $drawerP, dark: dark, openCard: { id in openCard(id) })
                    .zIndex(20)

                if searchOpen {
                    SearchPane(dark: dark, initialQuery: searchQuery, close: { withAnimation(Anim.easeShort) { searchOpen = false } },
                               openCard: { id in openCard(id) })
                    .zIndex(30)
                }
                if settingsOpen {
                    SettingsPane(dark: dark, close: { withAnimation(Anim.easeShort) { settingsOpen = false } })
                        .zIndex(30)
                }
                if let sid = sheetCardId, store.card(sid) != nil {
                    EditSheet(cardId: sid, dark: dark,
                              close: { withAnimation(Anim.easeShort) { sheetCardId = nil } },
                              onDelete: { id in
                                  withAnimation(Anim.easeShort) { sheetCardId = nil }
                                  if openCardId == id {
                                      withAnimation(Anim.ease) { openCardId = nil }
                                      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { store.deleteCard(id: id) }
                                  } else {
                                      store.deleteCard(id: id)
                                  }
                              })
                    .zIndex(40)
                }
                if let img = viewerImg {
                    ImageViewer(imgId: img, dark: dark) { withAnimation(Anim.easeShort) { viewerImg = nil } }
                        .zIndex(50)
                }

                if let t = store.toast {
                    ToastView(msg: t, dark: dark)
                        .zIndex(60)
                }

                if splash {
                    ZStack {
                        Theme.background(dark).ignoresSafeArea()
                        HStack(spacing: 14) {
                            Image("LaunchIcon")
                                .resizable()
                                .frame(width: 54, height: 54)
                                .cornerRadius(13)
                            Text("Notas")
                                .font(AppFont.jostTitle(44))
                                .foregroundColor(Theme.fg(dark))
                        }
                    }
                    .zIndex(100)
                    .transition(.opacity)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            withAnimation(.easeOut(duration: 0.4)) { splash = false }
                        }
                    }
                }
            }
            .simultaneousGesture(drawerEdgeDrag)
        }
    }

    // MARK: - Barra superior

    var topBar: some View {
        HStack(spacing: 10) {
            Button(action: { withAnimation(Anim.easeShort) { drawerP = 1 } }) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Theme.fg(dark))
                    .frame(width: 40, height: 40)
            }
            Text("Notas")
                .font(AppFont.jostTitle(36))
                .foregroundColor(Theme.fg(dark))
                .frame(maxWidth: .infinity, alignment: .leading)
            if editing {
                Button("Listo") { withAnimation(Anim.spring) { editing = false } }
                    .font(AppFont.body(16, weight: .bold))
                    .foregroundColor(Theme.fg(dark))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Theme.glass(dark))
                    .cornerRadius(99)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button(action: { withAnimation(Anim.easeShort) { searchOpen = true } }) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(Theme.fg(dark))
                        .frame(width: 40, height: 40)
                }
                Button(action: { withAnimation(Anim.easeShort) { settingsOpen = true } }) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(Theme.fg(dark))
                        .frame(width: 40, height: 40)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
    }

    // MARK: - Gesto del cajón (borde izquierdo)

    var drawerEdgeDrag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { v in
                guard !busyUI else { return }
                guard v.startLocation.x < 24, v.translation.width > 0,
                      abs(v.translation.width) > abs(v.translation.height) * 1.2 else { return }
                let w = min(UIScreen.main.bounds.width * 0.82, 330)
                drawerP = max(0, min(1, v.translation.width / w))
            }
            .onEnded { _ in
                withAnimation(Anim.easeShort) { drawerP = drawerP > 0.35 ? 1 : 0 }
            }
    }

    // MARK: - Tarjeta

    func cellView(_ card: Card, m: GridMetrics, origins: [String: CGPoint]) -> some View {
        let origin = origins[card.id] ?? .zero
        let placedSize = m.size(for: card.size)
        let isGrip = gripId == card.id
        let size = isGrip ? gripSize : placedSize
        let isDragging = draggingId == card.id
        let isOpen = openCardId == card.id
        let (bg, accent) = Theme.cardColors(card.color, dark: dark)

        return CardCell(card: card, dark: dark, editing: editing,
                        unlocked: store.unlockedIds.contains(card.id),
                        bg: bg, accent: accent, ns: ns, image: previewImage(card),
                        onDelete: { store.deleteCard(id: card.id) },
                        grip: gripView(card, m: m))
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .scaleEffect(isDragging ? 1.06 : 1)
        .shadow(color: isDragging ? Color.black.opacity(0.25) : .clear, radius: 20, y: 12)
        .position(x: isDragging ? dragPoint.x : origin.x + size.width / 2,
                  y: isDragging ? dragPoint.y : origin.y + size.height / 2)
        .zIndex(isDragging ? 20 : 0)
        .opacity(isOpen ? 0 : 1)
        .modifier(Wiggle(active: editing && !isDragging))
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        .gesture(reorderDrag(card), isEnabled: editing)
        .onTapGesture {
            if editing {
                sheetCardId = card.id
            } else {
                openCard(card.id)
            }
        }
        .onLongPressGesture(minimumDuration: 0.45) {
            if !editing {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                withAnimation(Anim.spring) { editing = true }
            }
        }
    }

    func previewImage(_ card: Card) -> UIImage? {
        guard card.isNote, let b = card.blocks.first(where: { $0.type == "image" }), let img = b.img else { return nil }
        return store.image(img)
    }

    // MARK: - Reordenar

    func reorderDrag(_ card: Card) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("grid"))
            .onChanged { v in
                if draggingId == nil {
                    draggingId = card.id
                    dragBefore = store.snapshot()
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                guard draggingId == card.id else { return }
                dragPoint = v.location
                // objetivo bajo el dedo
                let m = GridMetrics(maxW: min(UIScreen.main.bounds.width, 560))
                let placed = m.place(store.cards)
                for other in store.cards where other.id != card.id {
                    if let o = placed.origins[other.id] {
                        let s = m.size(for: other.size)
                        let f = CGRect(origin: o, size: s)
                        if f.contains(v.location), let from = store.cards.firstIndex(where: { $0.id == card.id }),
                           let to = store.cards.firstIndex(where: { $0.id == other.id }), from != to {
                            store.moveCard(from: from, to: to)
                            break
                        }
                    }
                }
            }
            .onEnded { _ in
                let changed = store.snapshot() != dragBefore
                withAnimation(Anim.spring) {
                    draggingId = nil
                }
                if changed {
                    let before = dragBefore
                    store.showToast("Tarjeta movida") { [weak store] in store?.restore(before) }
                }
                dragBefore = nil
            }
    }

    // MARK: - Asa de tamaño

    func gripView(_ card: Card, m: GridMetrics) -> some View {
        Circle()
            .fill(dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10))
            .frame(width: 30, height: 30)
            .overlay(
                Image(systemName: "arrow.down.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(dark ? .white.opacity(0.8) : .black.opacity(0.5))
            )
            .contentShape(Circle())
            .opacity(editing && draggingId == nil ? 1 : 0)
            .scaleEffect(editing && draggingId == nil ? 1 : 0.4)
            .allowsHitTesting(editing && draggingId == nil)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("grid"))
                    .onChanged { v in
                        guard editing else { return }
                        if gripId == nil {
                            gripId = card.id
                            gripSize = m.size(for: card.size)
                            gripBefore = store.snapshot()
                            gripMoved = false
                        }
                        guard gripId == card.id else { return }
                        if !gripMoved, abs(v.translation.width) + abs(v.translation.height) > 8 { gripMoved = true }
                        guard gripMoved else { return }
                        let base = m.size(for: card.size)
                        let wmax = 2 * m.cw + m.gap
                        let hs = m.cw
                        let ht = 2 * m.cw + m.gap
                        let w = max(m.cw * 0.9, min(wmax, base.width + v.translation.width))
                        let h = max(hs * 0.9, min(ht, base.height + v.translation.height))
                        gripSize = CGSize(width: w, height: h)
                        let wantW = w > m.cw + (m.cw + m.gap) * 0.5
                        let wantH = h > hs + (ht - hs) * 0.5
                        var shape = "sq"
                        if wantW && wantH {
                            shape = (w - m.cw) / (m.cw + m.gap) >= (h - hs) / (ht - hs) ? "wide" : "tall"
                        } else if wantW { shape = "wide" } else if wantH { shape = "tall" }
                        if shape != card.size {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            store.updateCard(id: card.id, size: shape)
                            gripSize = m.size(for: shape)
                        }
                    }
                    .onEnded { _ in
                        guard gripId == card.id else { return }
                        let moved = gripMoved
                        let before = gripBefore
                        if !moved {
                            let seq = ["sq", "wide", "tall"]
                            let next = seq[((seq.firstIndex(of: card.size) ?? 0) + 1) % 3]
                            store.updateCard(id: card.id, size: next)
                        }
                        withAnimation(Anim.easeShort) {
                            gripId = nil
                            gripSize = .zero
                            gripMoved = false
                            gripBefore = nil
                        }
                        if store.snapshot() != before {
                            store.showToast("Forma cambiada") { [weak store] in store?.restore(before) }
                        }
                    }
            )
    }

    // MARK: - Abrir

    func openCard(_ id: String) {
        guard let c = store.card(id) else { return }
        if c.locked && !store.unlockedIds.contains(id) {
            Bio.unlock { ok in
                if ok {
                    store.unlockedIds.insert(id)
                    withAnimation(Anim.ease) { openCardId = id }
                }
            }
        } else {
            withAnimation(Anim.ease) { openCardId = id }
        }
    }
}

// MARK: - Wiggle

struct Wiggle: ViewModifier {
    let active: Bool
    @State private var phase = false
    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(active ? (phase ? 1.3 : -1.3) : 0))
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: active)
            .onChange(of: active) { a in
                if a {
                    withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true).delay(Double.random(in: 0..<0.28))) {
                        phase = true
                    }
                } else {
                    withAnimation(.default) { phase = false }
                }
            }
    }
}

// MARK: - Icono de nota (SF Symbol de la IA o emoji antiguo)
struct CardIcon: View {
    let card: Card
    let accent: Color
    var size: CGFloat = 26
    var body: some View {
        if let icon = card.icon, Palette.icons.contains(icon) {
            Image(systemName: icon)
                .font(.system(size: size * 0.72, weight: .semibold))
                .foregroundColor(accent)
                .frame(width: size + 10, height: size + 10)
                .background(accent.opacity(0.16))
                .cornerRadius((size + 10) / 3)
        } else {
            Text(card.emoji).font(.system(size: size))
        }
    }
}

// MARK: - Celda de tarjeta

struct CardCell< Grip: View>: View {
    let card: Card
    let dark: Bool
    let editing: Bool
    let unlocked: Bool
    let bg: Color
    let accent: Color
    let ns: Namespace.ID
    let image: UIImage?
    let onDelete: () -> Void
    let grip: Grip

    var lockedHidden: Bool { card.locked && !unlocked }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(bg)
                .matchedGeometryEffect(id: card.id, in: ns)
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Theme.line(dark), lineWidth: 1))

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    CardIcon(card: card, accent: accent)
                    Spacer()
                    if lockedHidden {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Theme.cardText(dark).opacity(0.6))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                            .cornerRadius(99)
                    } else {
                        Text("\(card.isNote ? card.blocks.count : card.openCount)")
                            .font(AppFont.jost(12))
                            .foregroundColor(dark ? Color(hex: "e8ded0") : Color(hex: "4a4036"))
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                            .cornerRadius(99)
                            .opacity(editing ? 0 : 1)
                            .scaleEffect(editing ? 0.6 : 1)
                    }
                }
                Text(card.title)
                    .font(AppFont.jostTitle(20))
                    .foregroundColor(Theme.cardText(dark))
                    .lineLimit(1)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

                if lockedHidden {
                    Spacer()
                    HStack {
                        Spacer()
                        Image(systemName: "lock.fill")
                            .font(.system(size: 22))
                            .foregroundColor(Theme.cardText(dark).opacity(0.45))
                        Spacer()
                    }
                    Spacer()
                } else {
                    preview
                            ], startPoint: .top, endPoint: .bottom)
                        )
                }
            }
            .padding(16)

            grip
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(10)
        }
        .overlay(alignment: .topTrailing) {
            if editing {
                Button(action: onDelete) {
                    Text("✕")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 26, height: 26)
                        .background(Color.black.opacity(0.55))
                        .cornerRadius(13)
                }
                .padding(8)
                .transition(.scale.combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    var preview: some View {
        if card.isNote {
            notePreview
        } else {
            listPreview
        }
    }

    var notePreview: some View {
        let text = card.blocks.filter { $0.type == "text" }.map { $0.text ?? "" }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let links = card.blocks.filter { $0.type == "link" }
        let videos = card.blocks.filter { $0.type == "video" }
        return VStack(alignment: .leading, spacing: 3) {
            if !text.isEmpty {
                Text(String(text.prefix(900)))
                    .font(AppFont.jost(13))
                    .lineSpacing(3)
                    .foregroundColor(dark ? Color.white.opacity(0.7) : Color(red: 40/255, green: 30/255, blue: 20/255).opacity(0.75))
                    .lineLimit(image != nil ? 2 : nil)
                    .multilineTextAlignment(.leading)
            }
            if let first = links.first, let url = first.url {
                Text("🔗 \(Txt.domain(url))\(links.count > 1 ? " +\(links.count - 1)" : "")")
                    .font(AppFont.jost(13))
                    .foregroundColor(dark ? Color.white.opacity(0.7) : Color(red: 40/255, green: 30/255, blue: 20/255).opacity(0.75))
                    .lineLimit(1)
            }
            if !videos.isEmpty {
                Text("🎬 Vídeo\(videos.count > 1 ? " ×\(videos.count)" : "")")
                    .font(AppFont.jost(13))
                    .foregroundColor(Theme.mut(dark))
                    .lineLimit(1)
            }
            if text.isEmpty && links.isEmpty && videos.isEmpty && image == nil {
                Text("Vacía")
                    .font(AppFont.jost(13))
                    .opacity(0.5)
            }
            if let img = image {
                Spacer(minLength: 4)
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 90)
                    .clipped()
                    .cornerRadius(16)
            }
            Spacer(minLength: 0)
        }
    }

    var listPreview: some View {
        let open = card.items.filter { !$0.done }
        return VStack(alignment: .leading, spacing: 3) {
            if open.isEmpty {
                Text(card.items.isEmpty ? "Vacía" : "Todo hecho ✓")
                    .font(AppFont.jost(13))
                    .opacity(0.5)
            } else {
                ForEach(open.prefix(40)) { i in
                    HStack(spacing: 6) {
                        Circle()
                            .stroke(Theme.cardText(dark).opacity(0.55), lineWidth: 1.6)
                            .frame(width: 10, height: 10)
                        Text(i.text)
                            .font(AppFont.jost(13))
                            .lineLimit(1)
                            .foregroundColor(dark ? Color.white.opacity(0.7) : Color(red: 40/255, green: 30/255, blue: 20/255).opacity(0.75))
                        Spacer(minLength: 0)
                    }
                    ForEach(i.sub.prefix(40)) { s in
                        HStack(spacing: 6) {
                            Circle()
                                .stroke(Theme.cardText(dark).opacity(0.55), lineWidth: 1.6)
                                .frame(width: 8, height: 8)
                            Text(s.text)
                                .font(AppFont.jost(12))
                                .lineLimit(1)
                                .foregroundColor(dark ? Color.white.opacity(0.7) : Color(red: 40/255, green: 30/255, blue: 20/255).opacity(0.75))
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 16)
                        .opacity(0.8)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}
