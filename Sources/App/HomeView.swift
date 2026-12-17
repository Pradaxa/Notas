import SwiftUI
import UIKit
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


// Liquid Glass nativo iOS 26 (glassEffect interactivo, forma recortada),
// material translúcido en anteriores. Sin fondo cuadrado.
struct GlassSurface: ViewModifier {
    var radius: CGFloat = 24
    var tint: Color = .white
    var tintOpacity: Double = 0.35
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(tint.opacity(tintOpacity)).interactive(),
                             in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content
                .background(tint.opacity(tintOpacity), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color.white.opacity(0.35), lineWidth: 0.8))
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
    @State private var drawerSession = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var keyboardOpen = false
    @State private var composerFrame: CGRect = .null
    @State private var pendingDraftId: String?
    @State private var drawerReordering = false
    @State private var resizingId: String? = nil
    @State private var resizeDelta: CGSize = .zero
    @State private var resizeShape: String?

    var body: some View {
        GeometryReader { geo in
            let maxW = min(geo.size.width, 560)
            let m = GridMetrics(maxW: maxW)
            let baseline = m.place(store.cards)
            let placed = m.place(store.cards.map { original in
                var projected = original
                if projected.id == resizingId, let resizeShape { projected.size = resizeShape }
                return projected
            })
            let drawerWidth = min(300, geo.size.width * 0.78)
            let reveal = min(drawerWidth, max(0, (menuOpen ? drawerWidth : 0) + drawerDrag))
            ZStack(alignment: .topLeading) {
                homeBackground.ignoresSafeArea()
                NotesDrawer(openCard: { id in
                    setMenu(false)
                    openId = id
                }, reordering: $drawerReordering)
                .id(drawerSession)
                .frame(width: drawerWidth)
                .accessibilityAction(.escape) { setMenu(false) }
                .allowsHitTesting(menuOpen)
                .accessibilityHidden(!menuOpen)

                ZStack(alignment: .top) {
                    (editing ? Color(hex: "241a12") : homeBackground)
                        .ignoresSafeArea()
                        .animation(.easeOut(duration: 0.3), value: editing)
                    VStack(spacing: 0) {
                        ScrollView {
                            ZStack(alignment: .topLeading) {
                                Color.clear.frame(width: maxW, height: placed.height)
                                    .contentShape(Rectangle())
                                    .onTapGesture { if editing { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { editing = false } } }
                                ForEach(store.cards) { card in
                                    cell(card, m: m, origins: resizingId == card.id ? baseline.origins : placed.origins)
                                }
                            }
                            .coordinateSpace(name: "grid")
                            .frame(width: maxW, height: placed.height)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 57)
                            .padding(.bottom, 160)
                        }
                        .scrollDismissesKeyboard(.never)
                        .scrollDisabled(editing)
                        .accessibilityIdentifier("home-scroll")
                    }
                    VStack(spacing: 2) {
                        Spacer()
                        if ai.busy {
                            SiriThinking(text: ai.pillText.isEmpty ? "Pensando…" : ai.pillText)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        } else if let toast = store.toast {
                            StatusBanner(text: toast, undo: store.canUndo ? { store.runUndo() } : nil)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        DockView(keyboardOpen: $keyboardOpen) { q in searchQuery = q }
                            .background {
                                GeometryReader { proxy in
                                    Color.clear.preference(key: ComposerFrame.self, value: proxy.frame(in: .global))
                                }
                            }
                    }
                    topBar
                }
                .accessibilityHidden(menuOpen)
                .allowsHitTesting(!menuOpen)
                .offset(x: reveal)
                if menuOpen {
                    Rectangle().fill(.black.opacity(0.23 * Double(reveal / max(1, drawerWidth))))
                        .contentShape(Rectangle())
                        .frame(width: max(0, geo.size.width - reveal))
                        .frame(maxHeight: .infinity)
                        .offset(x: reveal)
                        .ignoresSafeArea(.container, edges: .vertical)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Cerrar menú")
                        .accessibilityIdentifier("close-drawer")
                        .accessibilityAction { setMenu(false) }

                }
            }
            .background(EdgePanView(
                canOpen: !editing && !keyboardOpen && !menuOpen && openId == nil && editId == nil && searchQuery == nil && !settingsOpen,
                closeBoundary: menuOpen && openId == nil ? drawerWidth : nil,
                canCloseByDrag: !drawerReordering,
                headerBottom: geo.frame(in: .global).minY + 48,
                dismissOutside: keyboardOpen && openId == nil && editId == nil && searchQuery == nil && !settingsOpen
                    && !composerFrame.isNull ? composerFrame : nil,
                close: { setMenu(false) }
            ) { progress, finished in
                if let completed = finished {
                    let threshold = min(70, drawerWidth / 3)
                    setMenu(menuOpen ? !(completed && progress < -threshold) : completed && progress > threshold)
                } else {
                    drawerDrag = reduceMotion ? 0 : min(max(progress, menuOpen ? -drawerWidth : 0), menuOpen ? 0 : drawerWidth)
                }
            })
        }
        .onPreferenceChange(ComposerFrame.self) { composerFrame = $0 }
        .sheet(item: Binding(get: { openId.map { SheetId(id: $0) } }, set: { openId = $0?.id }), onDismiss: {
            if let id = pendingDraftId { store.discardEmptyDraft(id: id) }
            pendingDraftId = nil
        }) { s in
            DetailView(cardId: s.id, isNewDraft: pendingDraftId == s.id)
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
        .confirmationDialog(ai.noteChange?.title ?? "Cambiar notas", isPresented: Binding(
            get: { ai.noteChange != nil }, set: { if !$0 { ai.cancelNoteChange() } }
        ), titleVisibility: .visible, presenting: ai.noteChange) { change in
            Button(change.actionLabel, role: change.isDeletion ? .destructive : nil) { ai.confirmNoteChange(change) }
            Button("Cancelar", role: .cancel) { ai.cancelNoteChange() }
        } message: { change in
            Text(change.summary)
        }
        .onChange(of: ai.shareRevision) { _ in
            if menuOpen { setMenu(false) }
        }

    }

    private var homeBackground: Color { Color(hex: dark ? "1c1410" : "ede0d1") }

    private func setMenu(_ open: Bool) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.88)) {
            menuOpen = open
            drawerDrag = 0
        } completion: {
            if !menuOpen && drawerDrag == 0 { drawerSession += 1 }
        }
    }

    var topBar: some View {
        HStack(spacing: 8) {
            if editing {
                Spacer()
                if #available(iOS 26.0, *) {
                    doneButton.buttonStyle(.glass)
                } else {
                    doneButton.buttonStyle(.bordered)
                }
            } else {
                Button(action: { setMenu(true) }) {
                    Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .glassSurface(radius: 22, tint: .white, tintOpacity: 0.12)
                }
                .accessibilityLabel("Abrir menú")
                .accessibilityIdentifier("menu")
                Spacer()
                Button(action: {
                    let c = store.makeCard(title: "Nueva", icon: "note.text", color: nil, size: "sq", kind: "list", isDraft: true)
                    pendingDraftId = c.id
                    openId = c.id
                }) {
                    Image(systemName: "plus").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .glassSurface(radius: 22, tint: .white, tintOpacity: 0.12)
                }
                .accessibilityLabel("Añadir nota")
                .accessibilityIdentifier("add-note")
                Button(action: { settingsOpen = true }) {
                    Image(systemName: "gearshape").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .glassSurface(radius: 22, tint: .white, tintOpacity: 0.12)
                }
                .accessibilityLabel("Ajustes")
                .accessibilityIdentifier("settings")
            }
        }
        .foregroundColor(editing ? .white : Color(uiColor: .label))
        .padding(.horizontal, 12)
        .frame(height: 54)
    }

    private var doneButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85)) { editing = false }
        } label: {
            Text("Listo")
                .font(.system(size: 16, weight: .semibold))
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("done-editing")
    }

    func cell(_ card: Card, m: GridMetrics, origins: [String: CGPoint]) -> some View {
        let origin = origins[card.id] ?? .zero
        let base = m.size(for: card.size)
        let resizing = resizingId == card.id
        let rightColumn = origin.x > 16 + m.cw / 2
        let preview = resizing ? resizeSize(base: base, delta: resizeDelta, m: m, rightColumn: rightColumn) : base
        let leading = rightColumn ? origin.x + base.width - preview.width : origin.x
        let dragging = draggingId == card.id
        return ZStack(alignment: .bottomTrailing) {
            CardCell(card: card, dark: dark, editing: editing,
                     onDelete: { store.deleteCard(id: card.id) })
                .frame(width: preview.width, height: preview.height)
                .contentShape(RoundedRectangle(cornerRadius: 24))
                .gesture(reorderDrag(card), isEnabled: editing && resizingId == nil)
                .gesture(LongPressGesture(minimumDuration: 0.45).exclusively(before: TapGesture())
                    .onEnded { result in
                        switch result {
                        case .first:
                            guard !editing else { return }
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8)) {
                                editing = true
                            }
                        case .second:
                            if editing { editId = card.id } else { openId = card.id }
                        }
                    })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("home-card-\(card.title)")
            if editing {
                resizeHandle(card, m: m, base: base, rightColumn: rightColumn)
                    .offset(x: resizing && rightColumn ? base.width - preview.width : 0)
            }
        }
        .frame(width: preview.width, height: preview.height)
        .scaleEffect(dragging ? 1.05 : 1)
        .shadow(color: dragging || resizing ? .black.opacity(0.3) : .clear, radius: 18, y: 10)
        .position(x: dragging ? dragPoint.x : leading + preview.width / 2,
                  y: dragging ? dragPoint.y : origin.y + preview.height / 2)
        .zIndex(dragging || resizing ? 20 : 0)
        .modifier(Wiggle(active: editing && !reduceMotion && !dragging && !resizing))
    }

    private func resizeSize(base: CGSize, delta: CGSize, m: GridMetrics, rightColumn: Bool) -> CGSize {
        let maxSide = 2 * m.cw + m.gap
        return CGSize(width: min(max(base.width + (rightColumn ? -delta.width : delta.width), m.cw), maxSide),
                      height: min(max(base.height + delta.height, m.cw), maxSide))
    }

    private func resizeHandle(_ card: Card, m: GridMetrics, base: CGSize, rightColumn: Bool) -> some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color(uiColor: .label))
            .frame(width: 30, height: 30)
            .glassSurface(radius: 15, tint: .white, tintOpacity: 0.3)
            .frame(width: 48, height: 48)
            .contentShape(Rectangle())
            .accessibilityLabel("Cambiar tamaño de \(card.title)")
            .accessibilityIdentifier("resize-\(card.title)")
            .accessibilityAdjustableAction { direction in
                let choices = ["sq", "wide", "tall"]
                guard let current = choices.firstIndex(of: card.size) else { return }
                let next = direction == .increment ? current + 1 : current - 1
                if choices.indices.contains(next) { store.updateCard(id: card.id, size: choices[next]) }
            }
            .onTapGesture {
                let sizes = ["sq", "wide", "tall"]
                if let i = sizes.firstIndex(of: card.size) { store.updateCard(id: card.id, size: sizes[(i + 1) % sizes.count]) }
            }
            .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .named("grid"))
                .onChanged { value in
                    if resizingId == nil {
                        resizingId = card.id
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    guard resizingId == card.id else { return }
                    resizeDelta = value.translation
                    let preview = resizeSize(base: base, delta: value.translation, m: m, rightColumn: rightColumn)
                    let shape = snapShape(preview, m: m)
                    if shape != (resizeShape ?? card.size) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { resizeShape = shape }
                    }
                }
                .onEnded { value in
                    guard resizingId == card.id else { return }
                    let size = resizeSize(base: base, delta: value.translation, m: m, rightColumn: rightColumn)
                    let target = snapShape(size, m: m)
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.30)) {
                        resizingId = nil
                        resizeShape = nil
                        resizeDelta = .zero
                        if target != card.size { store.updateCard(id: card.id, size: target, animateSize: false) }
                    }
                })
    }

    private func snapShape(_ size: CGSize, m: GridMetrics) -> String {
        let span = m.cw + m.gap
        let widthFraction = (size.width - m.cw) / span
        let heightFraction = (size.height - m.cw) / span
        if widthFraction <= 0.5 && heightFraction <= 0.5 { return "sq" }
        return widthFraction >= heightFraction ? "wide" : "tall"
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
            .rotationEffect(.degrees(active ? (phase ? 0.35 : -0.35) : 0))
            .onChange(of: active) { a in
                if a {
                    withAnimation(.easeInOut(duration: 0.22).repeatForever(autoreverses: true)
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
            Color.clear
                .glassSurface(radius: 24, tint: Palette.bg(card.color, dark: dark), tintOpacity: 0.55)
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
struct StatusBanner: View {
    let text: String
    var undo: (() -> Void)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle").accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.semibold)).lineLimit(3)
            if let undo {
                Button(action: undo) {
                    Label("Deshacer", systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                        .background(scheme == .dark ? Color(hex: "e9d2b8") : Color(hex: "583923"), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("banner-undo")
            }
        }
        .padding(.leading, 16).padding(.trailing, undo == nil ? 16 : 6)
        .padding(.vertical, undo == nil ? 10 : 4)
        .foregroundStyle(.primary)
        .glassSurface(radius: 27, tint: scheme == .dark ? .black : .white, tintOpacity: 0.28)
        .padding(.horizontal, 12)
        .accessibilityIdentifier("status-banner")
    }
}

struct SiriThinking: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var shifted = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(.primary).accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
        }
        .padding(.horizontal, 18).padding(.vertical, 11)
        .background {
            Capsule().fill(LinearGradient(colors: [Color.blue.opacity(0.38), Color.purple.opacity(0.30),
                                                   Color.pink.opacity(0.24), Color.blue.opacity(0.30)],
                                          startPoint: shifted ? .topTrailing : .bottomLeading,
                                          endPoint: shifted ? .bottomLeading : .topTrailing))
        }
        .glassSurface(radius: 99, tint: scheme == .dark ? .black : .white, tintOpacity: 0.26)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.55).repeatForever(autoreverses: true)) { shifted = true }
        }
        .accessibilityIdentifier("thinking-banner")
    }
}

// MARK: - Pantalla lateral de notas
struct NotesDrawer: View {
    var openCard: (String) -> Void
    @Binding var reordering: Bool
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme
    @State private var dragId: String?
    @State private var fingerY: CGFloat = 0
    @State private var gripOffset: CGFloat = 0
    @State private var rowBounds: [String: CGRect] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Notas")
                .font(.custom("Lora-Regular", size: 27, relativeTo: .title))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("drawer-title")
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
            List {
                ForEach(store.cards) { card in
                    HStack(spacing: 6) {
                        Button { openCard(card.id) } label: { rowTitle(card) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("drawer-card-\(card.title)")
                        grip
                            .accessibilityLabel("Reordenar \(card.title)")
                            .accessibilityIdentifier("drawer-reorder-\(card.title)")
                            .accessibilityAdjustableAction { direction in
                                guard let from = store.cards.firstIndex(where: { $0.id == card.id }) else { return }
                                switch direction {
                                case .increment: store.moveCard(from: from, to: from - 1)
                                case .decrement: store.moveCard(from: from, to: from + 1)
                                @unknown default: break
                                }
                            }
                            .overlay {
                                DrawerHandlePress { state, y in
                                    switch state {
                                    case .began:
                                        gripOffset = y - (rowBounds[card.id]?.midY ?? y)
                                        fingerY = y - gripOffset
                                        dragId = card.id
                                        reordering = true
                                    case .changed:
                                        guard dragId == card.id else { return }
                                        fingerY = y - gripOffset
                                        reorder(card.id, at: fingerY)
                                    case .ended:
                                        if dragId == card.id { reorder(card.id, at: y - gripOffset) }
                                        endReorder()
                                    default: endReorder()
                                    }
                                }
                                .accessibilityHidden(true)
                            }
                    }
                    .opacity(dragId == card.id ? 0.07 : 1)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 7))
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { store.deleteCard(id: card.id) } label: {
                            Image(systemName: "trash").accessibilityLabel("Eliminar")
                        }
                        .accessibilityLabel("Eliminar")
                    }
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: DrawerRowBounds.self,
                                                   value: [card.id: proxy.frame(in: .global)])
                        }
                    }
                }
            }
            .listStyle(.plain)
            .onPreferenceChange(DrawerRowBounds.self) { rowBounds = $0 }
            .scrollContentBackground(.hidden)
        }
        .overlay {
            GeometryReader { proxy in
                if let dragId, let card = store.card(dragId) {
                    HStack(spacing: 6) { rowTitle(card); grip }
                        .padding(.leading, 13).padding(.trailing, 4)
                        .background(scheme == .dark ? Color(hex: "3d2d23") : Color(hex: "fff5eb"),
                                    in: RoundedRectangle(cornerRadius: 13))
                        .shadow(color: .black.opacity(0.22), radius: 9, y: 4)
                        .frame(width: max(1, proxy.size.width - 12))
                        .position(x: proxy.size.width / 2,
                                  y: fingerY - proxy.frame(in: .global).minY)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .background((scheme == .dark ? Color(hex: "241a12") : Color(hex: "ede0d1")).ignoresSafeArea())
        .onDisappear { endReorder() }
    }

    private var grip: some View {
        Image(systemName: "line.3.horizontal")
            .font(.body.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 49)
            .contentShape(Rectangle())
    }
    private func rowTitle(_ card: Card) -> some View {
        HStack(spacing: 12) {
            Capsule().fill(Palette.accent(card.color)).frame(width: 4, height: 26).accessibilityHidden(true)
            Text(card.title).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 49)
        .contentShape(Rectangle())
    }
    private func endReorder() {
        dragId = nil
        reordering = false
    }
    private func reorder(_ dragged: String, at y: CGFloat) {
        guard let from = store.cards.firstIndex(where: { $0.id == dragged }),
              let source = rowBounds[dragged] else { return }
        let eligible = rowBounds.filter { id, box in
            id != dragged && (y < source.midY ? box.midY < source.midY && y <= box.midY
                                              : box.midY > source.midY && y >= box.midY)
        }
        guard let target = eligible.min(by: { abs(y - $0.value.midY) < abs(y - $1.value.midY) }),
              let to = store.cards.firstIndex(where: { $0.id == target.key }) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            store.moveCard(from: from, to: to, animate: false)
        }
    }
}

private struct ComposerFrame: PreferenceKey {
    static let defaultValue: CGRect = .null
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private struct DrawerRowBounds: PreferenceKey {
    static var defaultValue: [String: CGRect] { [:] }
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

// Solo captura la pulsación sobre el tirador; el resto sigue siendo List.
private struct DrawerHandlePress: UIViewRepresentable {
    var onPress: (UIGestureRecognizer.State, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        press.minimumPressDuration = 0.14
        press.allowableMovement = 8
        view.addGestureRecognizer(press)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.onPress = onPress }

    final class Coordinator: NSObject {
        var onPress: ((UIGestureRecognizer.State, CGFloat) -> Void)?
        @objc func pressed(_ gesture: UILongPressGestureRecognizer) {
            onPress?(gesture.state, gesture.location(in: gesture.view?.window).y)
        }
    }
}

// Gesto nativo de borde de pantalla (UIKit): solo borde izquierdo,
// no bloquea toques en el resto de la app.
struct EdgePanView: UIViewRepresentable {
    let canOpen: Bool
    let closeBoundary: CGFloat?
    let canCloseByDrag: Bool
    let headerBottom: CGFloat
    let dismissOutside: CGRect?
    let close: () -> Void
    var onPan: (CGFloat, Bool?) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ view: Probe, context: Context) {
        view.pan.isEnabled = canOpen
        view.closeTap.isEnabled = closeBoundary != nil
        view.closePan.isEnabled = closeBoundary != nil && canCloseByDrag
        view.keyboardTap.isEnabled = dismissOutside != nil
        view.closeBoundary = closeBoundary
        view.headerBottom = headerBottom
        view.dismissOutside = dismissOutside
        view.onClose = close
        view.onPan = onPan
    }

    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.disconnect() }

    final class Probe: UIView, UIGestureRecognizerDelegate {
        var onPan: ((CGFloat, Bool?) -> Void)?
        var closeBoundary: CGFloat?
        var headerBottom: CGFloat = 0
        var dismissOutside: CGRect?
        var onClose: (() -> Void)?
        lazy var closeTap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.delegate = self
            return tap
        }()
        lazy var keyboardTap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.delegate = self
            tap.cancelsTouchesInView = false
            return tap
        }()
        private weak var currentWindow: UIWindow?
        lazy var pan: UIScreenEdgePanGestureRecognizer = {
            let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handle(_:)))
            pan.edges = .left
            pan.delegate = self
            return pan
        }()
        lazy var closePan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            return pan
        }()
        var gestures: [UIGestureRecognizer] { [pan, closeTap, closePan, keyboardTap] }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            disconnect()
            if let window {
                currentWindow = window
                gestures.forEach(window.addGestureRecognizer)
            }
        }

        func disconnect() {
            if let currentWindow { gestures.forEach(currentWindow.removeGestureRecognizer) }
            currentWindow = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            let point = touch.location(in: currentWindow)
            if gestureRecognizer === keyboardTap {
                guard let dismissOutside else { return false }
                return !dismissOutside.contains(point)
            }
            if gestureRecognizer === closeTap {
                guard let closeBoundary else { return false }
                return point.x >= closeBoundary
            }
            if gestureRecognizer === closePan {
                guard let closeBoundary else { return false }
                // La franja a la derecha y la cabecera cierran; las filas conservan su papelera.
                return point.x >= closeBoundary || point.y <= headerBottom
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            gestureRecognizer === keyboardTap || otherGestureRecognizer === keyboardTap
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === closeTap || gestureRecognizer === keyboardTap { return true }
            guard let drag = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = drag.velocity(in: drag.view)
            return (drag === closePan ? -velocity.x : velocity.x) > abs(velocity.y) * 1.25
        }

        @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
            if recognizer === keyboardTap { currentWindow?.endEditing(true) }
            else { onClose?() }
        }

        @objc private func handle(_ recognizer: UIPanGestureRecognizer) {
            let x = recognizer.translation(in: recognizer.view).x
            switch recognizer.state {
            case .changed: onPan?(x, nil)
            case .ended: onPan?(x, true)
            case .cancelled, .failed: onPan?(0, false)
            default: break
            }
        }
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
                    TextField("", text: mode == 0 ? $ai.draftText : $text,
                              prompt: Text(mode == 0 ? "¿Qué quieres anotar?" : "¿Qué quieres buscar?")
                                .foregroundColor(Color(hex: "6c645a")), axis: .vertical)
                        .font(.system(size: 17))
                        .foregroundColor(.black)
                        .tint(.black)
                        .lineLimit(1...6)
                        .focused($focused)
                        .accessibilityIdentifier("notas-composer")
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
                                .glassSurface(radius: 28, tint: .black, tintOpacity: 0.62)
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
                            .glassSurface(radius: 19, tint: Color(hex: "e9e6de"), tintOpacity: 0.55)
                        }
                        Spacer()
                        if canSend {
                            Button(action: send) {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 46, height: 46)
                                    .glassSurface(radius: 23, tint: .black, tintOpacity: 0.62)
                            }
                            .accessibilityLabel("Enviar")
                            .accessibilityIdentifier("notas-send")
                            .disabled(ai.busy)
                        } else if mode == 0 {
                            Button(action: startRecording) {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 19))
                                    .foregroundColor(.white)
                                    .frame(width: 46, height: 46)
                                    .glassSurface(radius: 23, tint: .black, tintOpacity: 0.62)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .glassSurface(radius: 28, tint: boxWhite, tintOpacity: 0.62)
            .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.easeOut(duration: 0.2), value: mode)
        .animation(.easeOut(duration: 0.2), value: recorder.recording)
        .onChange(of: focused) { keyboardOpen = $0 }
        .onChange(of: keyboardOpen) { _, open in if !open { focused = false } }
        .onChange(of: ai.shareRevision) { _ in mode = 0 }
        .onChange(of: ai.draftText) { oldValue, newValue in
            let continued = ListContinuation.applying(to: newValue, previous: oldValue)
            if continued != newValue { ai.draftText = continued }
        }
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
                        .font(.system(size: 19, weight: .medium))
                        .foregroundColor(Color(hex: "55504a"))
                        .frame(width: 40, height: 40)
                        .glassSurface(radius: 20, tint: .white, tintOpacity: 0.35)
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
        focused = false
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
    @State private var showIcons = false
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
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { showIcons.toggle() }
                        } label: {
                            HStack(spacing: 12) {
                                CardIcon(card: card, size: 18)
                                Text("Cambiar icono").foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: showIcons ? "chevron.up" : "chevron.down")
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("note-icon-toggle")
                        if showIcons {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 6)], spacing: 8) {
                                ForEach(Palette.icons, id: \.self) { ic in
                                    Button {
                                        store.updateCard(id: card.id, icon: ic)
                                        withAnimation(.easeInOut(duration: 0.2)) { showIcons = false }
                                    } label: {
                                        Image(systemName: ic)
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundStyle(Palette.accent(card.color))
                                            .frame(width: 42, height: 44)
                                            .background(Palette.accent(card.color).opacity(card.icon == ic ? 0.3 : 0.12),
                                                        in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("note-icon-\(ic)")
                                    .accessibilityAddTraits(card.icon == ic ? .isSelected : [])
                                }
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
        .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        .environment(\.colorScheme, isDark ? .dark : .light)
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
