import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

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


// Liquid Glass con fallback: cristal real en iOS 26, material translúcido antes.
struct GlassSurface: ViewModifier {
    var radius: CGFloat = 24
    var tint: Color = .white
    var tintOpacity: Double = 0.35
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .background(tint.opacity(tintOpacity), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .glassEffect(.regular.tint(tint.opacity(0.25)), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(LinearGradient(colors: [.white.opacity(0.65), .white.opacity(0.08)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 1)
                )
        } else {
            content
                .background(.ultraThinMaterial)
                .background(tint.opacity(tintOpacity))
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(LinearGradient(colors: [.white.opacity(0.65), .white.opacity(0.08)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 1)
                )
        }
    }
}
extension View {
    func glassSurface(radius: CGFloat = 24, tint: Color = .white, tintOpacity: Double = 0.35) -> some View {
        modifier(GlassSurface(radius: radius, tint: tint, tintOpacity: tintOpacity))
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
    @State private var menuOpen = false
    @State private var drawerDrag: CGFloat = 0
    @State private var keyboardOpen = false
    @State private var resizingId: String? = nil
    @State private var resizeDelta: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            let maxW = min(geo.size.width, 560)
            let m = GridMetrics(maxW: maxW)
            let placed = m.place(store.cards)
            ZStack(alignment: .top) {
                (editing ? Color(hex: "241a12") : dark ? Color(hex: "1c1410") : Color(uiColor: .systemGroupedBackground))
                    .ignoresSafeArea()
                    .animation(.easeOut(duration: 0.3), value: editing)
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
                if keyboardOpen {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        }
                        .padding(.bottom, 190)
                }
                VStack(spacing: 2) {
                    Spacer()
                    if ai.busy {
                        SiriThinking(text: ai.pillText.isEmpty ? "Pensando…" : ai.pillText)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if let toast = store.toast {
                        HStack(spacing: 14) {
                            Text(toast).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            if store.canUndo {
                                Button("Deshacer") { store.runUndo() }
                                    .font(.system(size: 14, weight: .bold))
                            }
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 18).padding(.vertical, 11)
                        .background(Color(hex: "f7f5ef"))
                        .cornerRadius(99)
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    DockView(keyboardOpen: $keyboardOpen) { q in searchQuery = q }
                }
                // Cajón hamburguesa de verdad: entra desde la izquierda,
                // se abre deslizando desde el borde y se cierra igual.
                if menuOpen || drawerDrag > 0 {
                    Color.black.opacity(0.45 * min(1, (menuOpen ? 1 : drawerDrag / 280)))
                        .ignoresSafeArea()
                        .onTapGesture { withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { menuOpen = false; drawerDrag = 0 } }
                    NotesDrawer(openCard: { id in
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { menuOpen = false }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openId = id }
                    })
                    .frame(width: 300)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .offset(x: (menuOpen ? 0 : -300) + (menuOpen ? min(0, drawerDrag) : max(0, drawerDrag)))
                    .gesture(DragGesture(minimumDistance: 6)
                        .onChanged { v in drawerDrag = v.translation.width }
                        .onEnded { v in
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) {
                                if v.translation.width < -70 { menuOpen = false }
                                drawerDrag = 0
                            }
                        })
                }
                // Borde izquierdo: deslizar abre el cajón.
                Color.clear.frame(width: 22).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 12)
                        .onChanged { v in if !menuOpen && v.translation.width > 0 { drawerDrag = min(v.translation.width, 300) } }
                        .onEnded { v in
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) {
                                if v.translation.width > 70 { menuOpen = true }
                                drawerDrag = 0
                            }
                        })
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
            if editing {
                Spacer()
                Button("Listo") { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { editing = false } }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(minHeight: 44)
            } else {
                Button(action: { withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { menuOpen = true } }) {
                    Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .glassSurface(radius: 22, tint: .white, tintOpacity: 0.28)
                }
                Spacer()
                Button(action: {
                    let c = store.makeCard(title: "Nueva", icon: "note.text", color: nil, size: "sq", kind: "list")
                    openId = c.id
                }) {
                    Image(systemName: "plus").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .glassSurface(radius: 22, tint: .white, tintOpacity: 0.28)
                }
                Button(action: { settingsOpen = true }) {
                    Image(systemName: "gearshape").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .glassSurface(radius: 22, tint: .white, tintOpacity: 0.28)
                }
            }
        }
        .foregroundColor(editing ? .white : Color(uiColor: .label))
        .padding(.horizontal, 12)
        .frame(height: 54)
    }

    func cell(_ card: Card, m: GridMetrics, origins: [String: CGPoint]) -> some View {
        let origin = origins[card.id] ?? .zero
        let base = m.size(for: card.size)
        let resizing = resizingId == card.id
        // Mientras arrastra la esquina, la nota sigue al dedo entre 1x1 y 2x2,
        // y al soltar encaja en 1x1, 2x1 o 1x2.
        let preview = resizing
            ? CGSize(width: min(max(base.width + resizeDelta.width, m.cw), 2 * m.cw + m.gap),
                     height: min(max(base.height + resizeDelta.height, m.cw), 2 * m.cw + m.gap))
            : base
        let dragging = draggingId == card.id
        return ZStack(alignment: .bottomLeading) {
            CardCell(card: card, dark: dark, editing: editing,
                     onDelete: { store.deleteCard(id: card.id) })
            if editing {
                // Zona de arrastre esquina inferior izquierda, como widgets iOS.
                ZStack {
                    Circle().fill(Color.white.opacity(0.9)).frame(width: 30, height: 30)
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .bold)).foregroundColor(.black)
                        .rotationEffect(.degrees(90))
                }
                .frame(width: 52, height: 52)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { v in
                            if resizingId == nil {
                                resizingId = card.id
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            guard resizingId == card.id else { return }
                            // La esquina es la inferior izquierda: arrastrar a la
                            // izquierda ensancha, hacia abajo alarga.
                            resizeDelta = CGSize(width: -v.translation.width,
                                                 height: v.translation.height)
                        }
                        .onEnded { _ in
                            let w = preview.width, h = preview.height
                            let mid = m.cw * 1.5
                            let target = (w > mid && h <= mid) ? "wide"
                                : (h > mid && w <= mid) ? "tall"
                                : (w > mid && h > mid) ? (w >= h ? "wide" : "tall") : "sq"
                            if target != card.size {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            }
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                                resizingId = nil
                                resizeDelta = .zero
                            }
                            store.updateCard(id: card.id, size: target)
                        }
                )
            }
        }
        .frame(width: preview.width, height: preview.height)
        .scaleEffect(dragging ? 1.05 : 1)
        .shadow(color: dragging || resizing ? .black.opacity(0.3) : .clear, radius: 18, y: 10)
        .position(x: dragging ? dragPoint.x : origin.x + preview.width / 2,
                  y: dragging ? dragPoint.y : origin.y + preview.height / 2)
        .zIndex(dragging || resizing ? 20 : 0)
        .modifier(Wiggle(active: editing && !dragging && !resizing))
        .gesture(reorderDrag(card), isEnabled: editing && !resizing)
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
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Palette.bg(card.color, dark: dark).opacity(0.78))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.1)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 1)
                )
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

// MARK: - Pensando tipo Siri AI
struct SiriThinking: View {
    let text: String
    @State private var spin = false
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: [.blue, .purple, .pink, .orange, .blue],
                                          center: .center))
                    .frame(width: 26, height: 26)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .blur(radius: 2)
                Circle().fill(Color.white.opacity(0.85))
                    .frame(width: pulse ? 12 : 8, height: pulse ? 12 : 8)
            }
            Text(text).font(.system(size: 14, weight: .semibold)).foregroundColor(.black)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color(hex: "f7f5ef"))
        .cornerRadius(99)
        .overlay(
            RoundedRectangle(cornerRadius: 99)
                .stroke(AngularGradient(colors: [.blue, .purple, .pink, .orange, .blue],
                                        center: .center), lineWidth: 1.6)
                .rotationEffect(.degrees(spin ? 360 : 0))
                .opacity(0.7)
        )
        .shadow(color: .purple.opacity(0.25), radius: 12, y: 4)
        .onAppear {
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { spin = true }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

// MARK: - Cajón hamburguesa: listado, ordenar con 3 líneas, deslizar borra
struct NotesDrawer: View {
    var openCard: (String) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme
    @State private var swipeId: String? = nil
    @State private var swipeX: CGFloat = 0
    @State private var dragId: String? = nil
    @State private var dragY: CGFloat = 0
    let rowH: CGFloat = 58
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Notas").font(.system(size: 22, weight: .bold))
                .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 10)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.cards) { card in row(card) }
                }
                .padding(.horizontal, 8).padding(.bottom, 16)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(scheme == .dark ? Color(hex: "241a12") : Color(hex: "f7f5ef"))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 24, x: 8)
        .padding(.vertical, 10).padding(.leading, 8)
    }
    func row(_ card: Card) -> some View {
        ZStack(alignment: .trailing) {
            Button(role: .destructive) { store.deleteCard(id: card.id) } label: {
                VStack(spacing: 2) {
                    Image(systemName: "trash").font(.system(size: 16, weight: .semibold))
                    Text("Eliminar").font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(.white).frame(width: 76, height: rowH)
                .background(Color.red).cornerRadius(14)
            }
            HStack(spacing: 12) {
                CardIcon(card: card, size: 20)
                Text(card.title).font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(uiColor: .label)).lineLimit(1)
                Spacer()
                Circle().fill(Palette.accent(card.color)).frame(width: 9, height: 9)
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(uiColor: .tertiaryLabel))
                    .frame(width: 36, height: rowH).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 4)
                        .onChanged { v in
                            if dragId == nil { dragId = card.id; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                            guard dragId == card.id else { return }
                            dragY = v.translation.height
                            if let from = store.cards.firstIndex(where: { $0.id == card.id }) {
                                let to = min(max(from + Int((v.translation.height / rowH).rounded()), 0), store.cards.count - 1)
                                if to != from { store.moveCard(from: from, to: to) }
                            }
                        }
                        .onEnded { _ in dragId = nil; dragY = 0 })
            }
            .padding(.leading, 10)
            .frame(height: rowH)
            .background(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
            .cornerRadius(14)
            .offset(x: swipeId == card.id ? swipeX : 0)
            .contentShape(Rectangle())
            .onTapGesture { if swipeId == nil { openCard(card.id) } else { withAnimation { swipeId = nil; swipeX = 0 } } }
            .gesture(DragGesture(minimumDistance: 14)
                .onChanged { v in
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    swipeId = card.id
                    swipeX = min(0, max(-84, v.translation.width))
                }
                .onEnded { v in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        if v.translation.width < -160 { store.deleteCard(id: card.id); swipeId = nil; swipeX = 0 }
                        else if v.translation.width < -40 { swipeX = -84 }
                        else { swipeId = nil; swipeX = 0 }
                    }
                })
        }
        .opacity(dragId == card.id ? 0.85 : 1)
        .zIndex(dragId == card.id ? 5 : 0)
    }
}

// MARK: - Caja IA: Anotar / Buscar, como la captura de Adrian
struct DockView: View {
    @Binding var keyboardOpen: Bool
    var onSearch: (String) -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var ai: AIController
    @State private var mode = 0
    @State private var text = ""
    @State private var photoItem: PhotosPickerItem? = nil
    @StateObject private var recorder = VoiceRecorder()
    @FocusState private var focused: Bool

    let boxWhite = Color(hex: "f7f5ef")

    var canSend: Bool {
        let t = mode == 0 ? ai.draftText : text
        return !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || (mode == 0 && (ai.attach != nil || ai.draftHasVideo))
    }

    // Lista tipo WhatsApp: "- algo" + enter -> nueva línea con "• ".
    // Enter en un punto vacío cierra la lista.
    func listify(old: String, new: String) -> String {
        guard new.count == old.count + 1 else { return new }
        let o = Array(old), n = Array(new)
        var i = 0
        while i < o.count && o[i] == n[i] { i += 1 }
        guard i < n.count, n[i] == "\n" else { return new }
        let before = String(n[..<i])
        let line = before.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed == "-" || trimmed == "•" {
            var out = Array(before.dropLast(line.count))
            out += Array(n[(i + 1)...])
            return String(out)
        }
        if line.hasPrefix("- ") || line.hasPrefix("• ") {
            return String(n[...i]) + "• " + String(n[(i + 1)...])
        }
        return new
    }

    var body: some View {
        VStack(spacing: 8) {
            if mode == 0 && ai.draftHasVideo {
                HStack(spacing: 8) {
                    Image(systemName: "video.fill")
                    Text("Vídeo adjunto").font(.system(size: 14, weight: .medium))
                    Spacer()
                    Button(action: { ai.clearDraftVideo() }) {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                }
                .foregroundColor(.black)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(boxWhite)
                .cornerRadius(16)
            }
            VStack(alignment: .leading, spacing: 4) {
                if recorder.recording {
                    HStack(spacing: 3) {
                        ForEach(recorder.levels.indices, id: \.self) { i in
                            Capsule().fill(Color.black.opacity(0.75))
                                .frame(width: 3.5, height: 6 + recorder.levels[i] * 34)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .animation(.easeOut(duration: 0.06), value: recorder.levels)
                } else {
                    ZStack(alignment: .topLeading) {
                        if (mode == 0 ? ai.draftText : text).isEmpty {
                            Text(mode == 0 ? "Qué quieres anotar..?" : "Qué quieres buscar..?")
                                .font(.system(size: 17))
                                .foregroundColor(Color(hex: "8a8378"))
                                .padding(.top, 4)
                        }
                        TextField("", text: mode == 0
                            ? Binding(get: { ai.draftText },
                                      set: { ai.draftText = listify(old: ai.draftText, new: $0) })
                            : Binding(get: { text },
                                      set: { text = listify(old: text, new: $0) }),
                                  axis: .vertical)
                            .font(.system(size: 17))
                            .foregroundColor(.black)
                            .tint(.black)
                            .lineLimit(1...6)
                            .focused($focused)
                    }
                    .frame(minHeight: 30, alignment: .topLeading)
                }
                HStack(spacing: 14) {
                    if recorder.recording {
                        Button(action: { recorder.stop(send: false) }) {
                            Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.black).frame(width: 44, height: 44)
                        }
                        Text("\(recorder.seconds / 60):\(String(format: "%02d", recorder.seconds % 60))")
                            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                            .foregroundColor(.black)
                        Spacer()
                        Button(action: { recorder.stop(send: true) }) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 56, height: 56)
                                .background(Color.black).cornerRadius(28)
                        }
                    } else {
                        if mode == 0 { photoButton }
                        Menu {
                            Button { mode = 0 } label: { Label("Anotar", systemImage: "square.and.pencil") }
                            Button { mode = 1 } label: { Label("Buscar", systemImage: "magnifyingglass") }
                        } label: {
                            HStack(spacing: 6) {
                                Text(mode == 0 ? "Anotar" : "Buscar")
                                    .font(.system(size: 17, weight: .bold))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .frame(height: 38)
                            .background(Color(hex: "e9e6de"))
                            .cornerRadius(24)
                        }
                        Spacer()
                        if canSend {
                            Button(action: send) {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 46, height: 46)
                                    .background(Color.black).cornerRadius(23)
                            }
                        } else if mode == 0 {
                            Button(action: startRecording) {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 19))
                                    .foregroundColor(.white)
                                    .frame(width: 46, height: 46)
                                    .background(Color.black).cornerRadius(23)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .glassSurface(radius: 28, tint: boxWhite, tintOpacity: 0.82)
            .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.easeOut(duration: 0.2), value: mode)
        .animation(.easeOut(duration: 0.2), value: recorder.recording)
        .onChange(of: focused) { keyboardOpen = $0 }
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
                        .frame(width: 44, height: 44).clipped().cornerRadius(22)
                }
            } else {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(Color(hex: "55504a"))
                        .frame(width: 44, height: 48)
                }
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
struct ExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// Interruptor sol/luna de Xulia, copia exacta del Mapa (.tswitch 60x36):
// cielo con nube -> noche con estrellas, sol amarillo -> luna creciente.
struct SunMoonSwitch: View {
    @Binding var dark: Bool
    var body: some View {
        Button(action: {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) { dark.toggle() }
        }) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: dark ? [Color(hex: "1a2836"), Color(hex: "0b1320")]
                                                      : [Color(hex: "7cbde6"), Color(hex: "c9e7f7")],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 60, height: 36)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                // Nube (claro) / estrellas (oscuro)
                if dark {
                    ForEach([(14.0, 8.0, 2.5), (24.0, 17.0, 2.0), (32.0, 24.0, 1.8),
                             (9.0, 21.0, 1.6), (40.0, 10.0, 1.8)], id: \.0) { x, y, d in
                        Circle().fill(Color.white.opacity(0.9)).frame(width: d, height: d)
                            .position(x: x, y: y)
                    }
                    .frame(width: 60, height: 36)
                    .transition(.opacity.combined(with: .scale(scale: 0.4)))
                } else {
                    ZStack {
                        Capsule().fill(Color.white.opacity(0.95)).frame(width: 17, height: 11)
                        Capsule().fill(Color.white.opacity(0.9)).frame(width: 12, height: 9)
                            .offset(x: 9, y: 5)
                    }
                    .position(x: 17, y: 14)
                    .frame(width: 60, height: 36)
                    .transition(.opacity.combined(with: .offset(x: 20)))
                }
                // Sol -> luna
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: dark ? [Color(hex: "f7fafc"), Color(hex: "e2e8ef"), Color(hex: "c2ccd7")]
                                                          : [Color(hex: "ffedad"), Color(hex: "ffd76e"), Color(hex: "f2b73c")],
                                             center: UnitPoint(x: 0.38, y: 0.35),
                                             startRadius: 2, endRadius: 18))
                        .frame(width: 30, height: 30)
                        .shadow(color: dark ? Color(hex: "b9cde6").opacity(0.5) : Color(hex: "ffcd50").opacity(0.65),
                                radius: 6, y: 2)
                    if dark {
                        Circle().fill(Color(hex: "16222e")).frame(width: 24, height: 24)
                            .offset(x: 9, y: -4)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
                .clipShape(Circle())
                .offset(x: dark ? 27 : 3)
            }
            .frame(width: 60, height: 36)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dark ? "Modo oscuro" : "Modo claro")
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var scheme
    @AppStorage("appearance") private var appearance = "system"
    @State private var key = ""
    @State private var msg = ""
    @State private var exporting = false
    @State private var importing = false

    var isDark: Bool {
        appearance == "dark" || (appearance == "system" && scheme == .dark)
    }

    func sectionHeader(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(Color(uiColor: .secondaryLabel))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(isDark ? "Oscuro" : "Claro")
                        Spacer()
                        SunMoonSwitch(dark: Binding(
                            get: { isDark },
                            set: { appearance = $0 ? "dark" : "light" }))
                    }
                } header: { sectionHeader("Apariencia", "circle.lefthalf.filled") }
                Section {
                    SecureField("Clave de Gemini", text: $key)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                    Button("Guardar y probar") { testKey() }
                    if !msg.isEmpty { Text(msg).font(.system(size: 14)).foregroundColor(.secondary) }
                } header: {
                    sectionHeader("IA (Gemini)", "sparkles")
                } footer: {
                    Text("Tu clave se guarda solo en el llavero de este iPhone. Sin clave, la app funciona a mano y la IA avisa.")
                }
                Section {
                    Text("\(store.cards.count) notas, guardadas solo en este iPhone.")
                        .foregroundColor(.secondary)
                    Button { exporting = true } label: {
                        Label("Exportar notas", systemImage: "square.and.arrow.up")
                    }
                    Button { importing = true } label: {
                        Label("Importar notas", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    sectionHeader("Datos", "externaldrive.fill")
                } footer: {
                    Text("Archivo JSON con notas, fotos y vídeos dentro. Al importar se sustituyen las notas actuales, con opción de deshacer.")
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
            .fileExporter(isPresented: $exporting,
                          document: ExportFile(data: store.exportData() ?? Data()),
                          contentType: .json,
                          defaultFilename: "notas-copia.json") { result in
                if case .success = result { store.showToast("Copia exportada") }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url), store.importData(data) {
                        dismiss()
                    } else {
                        msg = "Ese archivo no es una copia válida"
                    }
                }
            }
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
