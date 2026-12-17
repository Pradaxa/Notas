import SwiftUI
import PhotosUI
import AVKit

let REPLabels: [String: String] = ["daily": "↻ cada día", "weekly": "↻ cada semana", "monthly": "↻ cada mes"]

// MARK: - Botón de completar

struct CheckButton: View {
    let done: Bool
    let accent: Color
    let dark: Bool
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .stroke(dark ? Color.white.opacity(0.4) : Color(red: 60/255, green: 45/255, blue: 30/255).opacity(0.4), lineWidth: 2)
                    .frame(width: size, height: size)
                if done {
                    Circle()
                        .fill(accent)
                        .frame(width: size, height: size)
                    Image(systemName: "checkmark")
                        .font(.system(size: size * 0.5, weight: .bold))
                        .foregroundColor(.white)
                }
            }
        }
        .buttonStyle(.plain)
        .animation(Anim.spring, value: done)
    }
}

// MARK: - Fila con deslizamiento para borrar

struct SwipeRow<Content: View>: View {
    let bg: Color
    let onDelete: () -> Void
    @ViewBuilder var content: () -> Content

    @State private var dx: CGFloat = 0
    @State private var isOpen = false
    private let W: CGFloat = 92

    var body: some View {
        ZStack(alignment: .trailing) {
            if dx < -1 {
                Button(action: onDelete) {
                    Text("Eliminar")
                        .font(AppFont.body(14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: max(W, -dx))
                        .frame(maxHeight: .infinity)
                        .background(Color(hex: "d9453a"))
                        .cornerRadius(16)
                }
                .buttonStyle(.plain)
            }
            content()
                .background(bg)
                .offset(x: dx)
                .onTapGesture {
                    if isOpen {
                        withAnimation(Anim.spring) { dx = 0; isOpen = false }
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 10, coordinateSpace: .local)
                        .onChanged { v in
                            guard abs(v.translation.width) > abs(v.translation.height) * 1.3 else { return }
                            var x = v.translation.width + (isOpen ? -W : 0)
                            if x > 0 { x = x / 4 }
                            dx = max(x, -340)
                        }
                        .onEnded { _ in
                            if -dx > 200 {
                                withAnimation(.easeOut(duration: 0.16)) { dx = -400 }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { onDelete() }
                            } else if dx < -W / 2 {
                                withAnimation(Anim.spring) { dx = -W; isOpen = true }
                            } else {
                                withAnimation(Anim.spring) { dx = 0; isOpen = false }
                            }
                        }
                )
        }
    }
}

// MARK: - Vista detalle

struct DetailView: View {
    let cardId: String
    let ns: Namespace.ID
    let dark: Bool
    let onClose: () -> Void
    let onEdit: (String) -> Void
    let onViewImage: (String) -> Void

    @EnvironmentObject var store: Store

    @State private var titleText: String = ""
    @State private var dragX: CGFloat = 0
    @State private var doneOpen = false
    @State private var doneN = 5
    @State private var newItem = ""
    @State private var cornerR: CGFloat = 28
    @FocusState private var addFocused: Bool

    var card: Card? { store.card(cardId) }
    var colors: (bg: Color, accent: Color) { Theme.cardColors(card?.color ?? "peach", dark: dark) }

    func close() {
        withAnimation(Anim.ease) { cornerR = 28 }
        onClose()
    }

    var body: some View {
        if let card = card {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: max(cornerR, dragX > 0 ? min(dragX / 3, 36) : 0), style: .continuous)
                    .fill(colors.bg)
                    .matchedGeometryEffect(id: card.id, in: ns, isSource: false)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    HStack {
                        Button(action: close) {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(Theme.cardText(dark))
                                .frame(width: 40, height: 40)
                                .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                                .cornerRadius(20)
                        }
                        Spacer()
                        Button(action: { onEdit(card.id) }) {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(Theme.cardText(dark))
                                .frame(width: 40, height: 40)
                                .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                                .cornerRadius(20)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 48)

                    HStack(spacing: 10) {
                        CardIcon(card: card, accent: colors.accent, size: 34)
                        TextField("Título", text: $titleText, onCommit: {
                            store.updateCard(id: card.id, title: titleText.trimmingCharacters(in: .whitespacesAndNewlines))
                        })
                        .font(AppFont.body(30, weight: .heavy))
                        .foregroundColor(Theme.cardText(dark))
                        .submitLabel(.done)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 10)

                    ScrollView {
                        if card.isNote {
                            NoteContent(card: card, dark: dark, onViewImage: onViewImage)
                        } else {
                            listContent(card)
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
                .offset(x: dragX * 0.2)
            }
            .cornerRadius(max(cornerR, dragX > 0 ? min(dragX / 3, 36) : 0))
            .offset(x: max(0, dragX))
            .scaleEffect(dragX > 0 ? 1 - min(dragX / UIScreen.main.bounds.width, 1) * 0.08 : 1)
            .simultaneousGesture(edgeSwipe)
            .onAppear {
                titleText = card.title
                withAnimation(Anim.ease) { cornerR = 0 }
            }
            .onChange(of: card.title) { t in if titleText != t { titleText = t } }
        }
    }

    var edgeSwipe: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { v in
                guard v.startLocation.x < 26, v.translation.width > 0,
                      abs(v.translation.width) > abs(v.translation.height) else { return }
                dragX = v.translation.width
            }
            .onEnded { _ in
                if dragX > 90 {
                    dragX = 0
                    close()
                } else {
                    withAnimation(Anim.spring) { dragX = 0 }
                }
            }
    }

    // MARK: - Lista

    func listContent(_ card: Card) -> some View {
        let open = card.items.filter { !$0.done }
        let done = card.items.filter { $0.done }.sorted { ($0.doneAt ?? 0) > ($1.doneAt ?? 0) }
        return LazyVStack(alignment: .leading, spacing: 0) {
            if card.items.isEmpty {
                Text("Aún no hay nada. Añade algo abajo o díselo a la IA desde el inicio.")
                    .font(AppFont.body(16))
                    .foregroundColor(Theme.cardText(dark).opacity(0.5))
                    .padding(.vertical, 20)
            }
            ForEach(open) { item in
                ItemRow(cardId: card.id, item: item, accent: colors.accent, bg: colors.bg, dark: dark)
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
            addRow(card)
            if !done.isEmpty {
                Button(action: { withAnimation(Anim.easeShort) { doneOpen.toggle() } }) {
                    HStack(spacing: 6) {
                        Text("Hecho · \(done.count)")
                            .font(AppFont.body(12, weight: .bold))
                            .tracking(1)
                            .textCase(.uppercase)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .rotationEffect(.degrees(doneOpen ? 180 : 0))
                    }
                    .foregroundColor(Theme.cardText(dark).opacity(0.55))
                    .padding(.vertical, 6)
                }
                .padding(.top, 14)
                if doneOpen {
                    ForEach(done.prefix(doneN)) { item in
                        ItemRow(cardId: card.id, item: item, accent: colors.accent, bg: colors.bg, dark: dark)
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                    if done.count > doneN {
                        Button("Ver \(min(5, done.count - doneN)) más") {
                            withAnimation(Anim.easeShort) { doneN += 5 }
                        }
                        .font(AppFont.body(14, weight: .semibold))
                        .foregroundColor(Theme.cardText(dark).opacity(0.6))
                        .padding(.vertical, 8)
                    }
                }
            }
            Spacer(minLength: 100)
        }
        .padding(.horizontal, 18)
    }

    func addRow(_ card: Card) -> some View {
        HStack(spacing: 10) {
            Text("＋")
                .font(.system(size: 18))
                .foregroundColor(Theme.cardText(dark).opacity(0.6))
            TextField("Añadir elemento", text: $newItem)
                .font(AppFont.body(16))
                .foregroundColor(Theme.cardText(dark))
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit {
                    let v = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !v.isEmpty {
                        _ = store.addItem(cardId: card.id, text: v)
                        newItem = ""
                        addFocused = true
                    }
                }
            Button("Añadir") {
                let v = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
                if !v.isEmpty {
                    _ = store.addItem(cardId: card.id, text: v)
                    newItem = ""
                    addFocused = true
                }
            }
            .font(AppFont.body(14, weight: .semibold))
            .foregroundColor(Theme.cardText(dark).opacity(0.7))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(dark ? Color.white.opacity(0.08) : Color.white.opacity(0.5))
        .cornerRadius(22)
        .padding(.vertical, 8)
    }
}

// MARK: - Fila de elemento

struct ItemRow: View {
    let cardId: String
    let item: Item
    let accent: Color
    let bg: Color
    let dark: Bool

    @EnvironmentObject var store: Store
    @State private var selected = false
    @State private var editText = ""
    @State private var subMode = false
    @State private var subText = ""
    @FocusState private var textFocused: Bool
    @FocusState private var subFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SwipeRow(bg: bg, onDelete: { store.deleteItem(cardId: cardId, itemId: item.id) }) {
                HStack(alignment: .top, spacing: 12) {
                    CheckButton(done: item.done, accent: accent, dark: dark, size: 26) {
                        store.toggleItem(cardId: cardId, itemId: item.id)
                    }
                    .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 4) {
                        if selected {
                            TextField("", text: $editText, onCommit: commitEdit)
                                .font(AppFont.body(17))
                                .foregroundColor(Theme.cardText(dark))
                                .focused($textFocused)
                                .submitLabel(.done)
                        } else {
                            Text(item.text)
                                .font(AppFont.body(17))
                                .foregroundColor(Theme.cardText(dark).opacity(item.done ? 0.45 : 1))
                                .strikethrough(item.done, color: Theme.cardText(dark).opacity(0.45))
                                .fixedSize(horizontal: false, vertical: true)
                                .onTapGesture {
                                    if !item.done { selectRow() }
                                }
                        }
                        if let rep = item.repeatKind, let label = REPLabels[rep] {
                            Text(label)
                                .font(AppFont.body(11, weight: .bold))
                                .foregroundColor(Theme.cardText(dark).opacity(0.55))
                                .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8)
            }

            if selected && !subMode {
                HStack(spacing: 8) {
                    actionButton("＋ Subtarea") {
                        withAnimation(Anim.easeShort) { subMode = true }
                        subFocused = true
                    }
                    actionButton(item.repeatKind.flatMap { REPLabels[$0] } ?? "↻ Repetir") {
                        store.cycleRepeat(cardId: cardId, itemId: item.id)
                    }
                    actionButton("🗑") {
                        store.deleteItem(cardId: cardId, itemId: item.id)
                    }
                    Spacer()
                }
                .padding(.leading, 38)
                .padding(.bottom, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if selected && subMode {
                HStack(spacing: 8) {
                    TextField("Subtarea", text: $subText)
                        .font(AppFont.body(16))
                        .foregroundColor(Theme.cardText(dark))
                        .focused($subFocused)
                        .submitLabel(.done)
                        .onSubmit(commitSub)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                        .cornerRadius(99)
                }
                .padding(.leading, 38)
                .padding(.bottom, 6)
                .transition(.opacity)
            }

            ForEach(item.sub) { s in
                SwipeRow(bg: bg, onDelete: { store.deleteSub(cardId: cardId, itemId: item.id, subId: s.id) }) {
                    HStack(alignment: .top, spacing: 12) {
                        CheckButton(done: s.done, accent: accent, dark: dark, size: 22) {
                            store.toggleSub(cardId: cardId, itemId: item.id, subId: s.id)
                        }
                        .padding(.top, 1)
                        Text(s.text)
                            .font(AppFont.body(15))
                            .foregroundColor(Theme.cardText(dark).opacity(s.done ? 0.45 : 1))
                            .strikethrough(s.done, color: Theme.cardText(dark).opacity(0.45))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button(action: { store.deleteSub(cardId: cardId, itemId: item.id, subId: s.id) }) {
                            Text("✕")
                                .font(.system(size: 12))
                                .foregroundColor(Theme.cardText(dark).opacity(0.4))
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 38)
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(.vertical, 2)
    }

    func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(AppFont.body(13, weight: .semibold))
                .foregroundColor(Theme.cardText(dark))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                .cornerRadius(99)
        }
        .buttonStyle(.plain)
    }

    func selectRow() {
        selected = true
        editText = item.text
        textFocused = true
    }

    func commitEdit() {
        let v = editText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !v.isEmpty && v != item.text {
            store.renameItem(cardId: cardId, itemId: item.id, text: v)
        } else {
            editText = item.text
        }
    }

    func commitSub() {
        let v = subText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !v.isEmpty {
            store.subAdd(cardId: cardId, itemId: item.id, text: v)
            subText = ""
        }
        withAnimation(Anim.easeShort) { subMode = false }
    }
}

struct VideoBlockPlayer: View {
    let url: URL
    @State private var player: AVPlayer? = nil
    var body: some View {
        VideoPlayer(player: player)
            .frame(height: 220)
            .cornerRadius(16)
            .onAppear { if player == nil { player = AVPlayer(url: url) } }
            .onDisappear { player?.pause() }
    }
}

// MARK: - Contenido de nota

struct NoteContent: View {
    let card: Card
    let dark: Bool
    let onViewImage: (String) -> Void

    @EnvironmentObject var store: Store
    @State private var photoItem: PhotosPickerItem? = nil
    @State private var videoItem: PhotosPickerItem? = nil
    @State private var linkMode = false
    @State private var linkText = ""
    @FocusState private var linkFocused: Bool

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(card.blocks) { block in
                BlockView(cardId: card.id, block: block, dark: dark, onViewImage: onViewImage)
                    .transition(.opacity)
            }
            if linkMode {
                HStack(spacing: 10) {
                    Text("🔗")
                    TextField("Pega el enlace", text: $linkText)
                        .font(AppFont.body(16))
                        .foregroundColor(Theme.cardText(dark))
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .focused($linkFocused)
                        .submitLabel(.done)
                        .onSubmit(addLink)
                    Button("Añadir", action: addLink)
                        .font(AppFont.body(14, weight: .semibold))
                        .foregroundColor(Theme.cardText(dark).opacity(0.7))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(dark ? Color.white.opacity(0.08) : Color.white.opacity(0.5))
                .cornerRadius(22)
            }
            HStack(spacing: 10) {
                toolButton("＋ Texto") {
                    store.addBlock(cardId: card.id, block: Block(type: "text", text: ""))
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Text("🖼 Foto")
                        .font(AppFont.body(14, weight: .semibold))
                        .foregroundColor(Theme.cardText(dark))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                        .cornerRadius(99)
                }
                .onChange(of: photoItem) { item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) {
                            _ = store.addPhoto(cardId: card.id, image: img)
                        }
                        photoItem = nil
                    }
                }
                PhotosPicker(selection: $videoItem, matching: .videos) {
                    Text("🎬 Vídeo")
                        .font(AppFont.body(14, weight: .semibold))
                        .foregroundColor(Theme.cardText(dark))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                        .cornerRadius(99)
                }
                .onChange(of: videoItem) { item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            _ = store.addVideoFile(cardId: card.id, data: data)
                        } else {
                            store.showToast("No pude cargar el vídeo")
                        }
                        videoItem = nil
                    }
                }
                toolButton("🔗 Enlace") {
                    withAnimation(Anim.easeShort) { linkMode = true }
                    linkFocused = true
                }
                Spacer()
            }
            .padding(.top, 6)
            Spacer(minLength: 100)
        }
        .padding(.horizontal, 18)
    }

    func toolButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(AppFont.body(14, weight: .semibold))
                .foregroundColor(Theme.cardText(dark))
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                .cornerRadius(99)
        }
        .buttonStyle(.plain)
    }

    func addLink() {
        let v = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        withAnimation(Anim.easeShort) { linkMode = false }
        guard !v.isEmpty else { return }
        store.addBlock(cardId: card.id, block: Block(type: Txt.isVideoURL(v) ? "video" : "link", url: Txt.fixURL(v)))
        linkText = ""
    }
}

struct BlockView: View {
    let cardId: String
    let block: Block
    let dark: Bool
    let onViewImage: (String) -> Void

    @EnvironmentObject var store: Store
    @State private var text: String = ""

    var body: some View {
        switch block.type {
        case "image":
            ZStack(alignment: .topTrailing) {
                if let imgId = block.img, let ui = store.image(imgId) {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFit()
                        .cornerRadius(16)
                        .onTapGesture { onViewImage(imgId) }
                }
                Button(action: { store.deleteBlock(cardId: cardId, blockId: block.id, isImage: true) }) {
                    Text("✕")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 26, height: 26)
                        .background(Color.black.opacity(0.55))
                        .cornerRadius(13)
                }
                .padding(8)
            }
        case "video":
            ZStack(alignment: .topTrailing) {
                if let vid = block.img {
                    VideoBlockPlayer(url: store.videoURL(vid))
                } else if let u = block.url, let url = URL(string: Txt.fixURL(u)) {
                    if Txt.fixURL(u).lowercased().hasSuffix(".mp4") || Txt.fixURL(u).lowercased().hasSuffix(".mov") {
                        VideoBlockPlayer(url: url)
                    } else {
                        Button(action: { UIApplication.shared.open(url) }) {
                            HStack(spacing: 10) {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 30))
                                    .foregroundColor(Theme.accent(store.card(cardId)?.color ?? "sky"))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(block.title ?? "Vídeo")
                                        .font(AppFont.body(15, weight: .semibold))
                                        .foregroundColor(Theme.cardText(dark))
                                    Text(Txt.domain(u))
                                        .font(AppFont.body(12))
                                        .foregroundColor(Theme.cardText(dark).opacity(0.55))
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.5))
                            .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button(action: { store.deleteBlock(cardId: cardId, blockId: block.id, isImage: false) }) {
                    Text("✕")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 26, height: 26)
                        .background(Color.black.opacity(0.55))
                        .cornerRadius(13)
                }
                .padding(8)
            }
        case "link":
            HStack(spacing: 10) {
                Button(action: {
                    if let u = block.url, let url = URL(string: Txt.fixURL(u)) {
                        UIApplication.shared.open(url)
                    }
                }) {
                    HStack(spacing: 10) {
                        Text("🔗")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(block.title ?? Txt.domain(block.url ?? ""))
                                .font(AppFont.body(15, weight: .semibold))
                                .foregroundColor(Theme.cardText(dark))
                                .lineLimit(1)
                            Text((block.url ?? "").replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "").prefix(60))
                                .font(AppFont.body(12))
                                .foregroundColor(Theme.cardText(dark).opacity(0.55))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(dark ? Color.white.opacity(0.1) : Color.white.opacity(0.5))
                    .cornerRadius(16)
                }
                .buttonStyle(.plain)
                Button(action: { store.deleteBlock(cardId: cardId, blockId: block.id, isImage: false) }) {
                    Text("✕")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.cardText(dark).opacity(0.4))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
            }
        default:
            TextEditor(text: $text)
                .font(AppFont.body(17))
                .foregroundColor(Theme.cardText(dark))
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
                .onAppear { text = block.text ?? "" }
                .onChange(of: text) { t in
                    store.updateTextBlock(cardId: cardId, blockId: block.id, text: t)
                }
                .onChange(of: block.text) { t in
                    if (t ?? "") != text { text = t ?? "" }
                }
        }
    }
}
