import SwiftUI
import PhotosUI
import AVKit
import UIKit

struct DetailView: View {
    let cardId: String
    var isNewDraft = false
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var scheme
    @State private var titleText = ""
    @State private var editOpen = false
    var card: Card? { store.card(cardId) }
    var dark: Bool { scheme == .dark }

    var body: some View {
        NavigationStack {
            if let card {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            CardIcon(card: card, size: 36)
                            TextField("Título", text: $titleText)
                                .font(.system(size: 28, weight: .bold))
                                .submitLabel(.done)
                                .accessibilityIdentifier("note-title")
                                .onSubmit { commitTitle() }
                                .onChange(of: titleText) { _, _ in
                                    if isNewDraft { commitTitle() }
                                }
                        }
                        .padding(.bottom, 6)
                        if !card.isNote || !card.items.isEmpty { ListContent(card: card) }
                        if card.isNote || !card.blocks.isEmpty { NoteContent(card: card) }
                        Spacer(minLength: 60)
                    }
                    .padding(18)
                }
                .background(Palette.bg(card.color, dark: dark).ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cerrar") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: { editOpen = true }) {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("Editar nota")
                        .accessibilityIdentifier("edit-note")
                    }
                }
                .sheet(isPresented: $editOpen) { EditSheet(cardId: card.id) }
                .onAppear { titleText = isNewDraft && card.title == "Nueva" ? "" : card.title }
                .onChange(of: card.title) { t in
                    if !isNewDraft && titleText != t { titleText = t }
                }
            }
        }
    }
    private func commitTitle() {
        let title = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        let final = isNewDraft && title.isEmpty ? "Nueva" : title
        if final != card?.title { store.updateCard(id: cardId, title: final) }
    }

}

// MARK: - Lista
struct ListContent: View {
    let card: Card
    @EnvironmentObject var store: Store
    @State private var newItem = ""
    @State private var doneOpen = false
    @FocusState private var addFocused: Bool

    var body: some View {
        let open = card.items.filter { !$0.done }
        let done = card.items.filter { $0.done }
        VStack(alignment: .leading, spacing: 0) {
            if card.items.isEmpty {
                Text("Aún no hay nada. Añade algo abajo o díselo a la IA desde el inicio.")
                    .foregroundColor(.secondary).padding(.vertical, 16)
            }
            itemRows(open)
            HStack(spacing: 10) {
                Image(systemName: "plus").foregroundColor(.secondary)
                TextField("Añadir elemento", text: $newItem)
                    .font(.system(size: 16))
                    .focused($addFocused)
                    .accessibilityIdentifier("list-new-item")
                    .onChange(of: newItem) { _, text in store.stageDraftItem(cardId: card.id, text: text) }
                    .submitLabel(.done)
                    .onSubmit(add)
                if !newItem.isEmpty {
                    Button("Añadir", action: add).fontWeight(.semibold)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Color(uiColor: .systemBackground).opacity(0.55))
            .cornerRadius(16)
            .padding(.vertical, 8)
            if !done.isEmpty {
                Button(action: { withAnimation(.easeOut(duration: 0.25)) { doneOpen.toggle() } }) {
                    HStack(spacing: 6) {
                        Text("Hecho · \(done.count)")
                            .font(.system(size: 13, weight: .bold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .rotationEffect(.degrees(doneOpen ? 180 : 0))
                    }
                    .foregroundColor(.secondary)
                    .frame(minHeight: 44)
                }
                if doneOpen {
                    itemRows(done)
                }
            }
        }
    }
    @ViewBuilder private func itemRows(_ items: [Item]) -> some View {
        if card.isNote || items.count < 2 {
            ForEach(items) { item in
                ItemRow(cardId: card.id, item: item, accent: Palette.accent(card.color))
            }
        } else {
            ReorderableItems(card: card, items: items)
        }
    }

    func add() {
        let v = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        _ = store.addItem(cardId: card.id, text: v)
        newItem = ""
        store.stageDraftItem(cardId: card.id, text: "")
        addFocused = true
    }
}

struct ItemRow: View {
    let cardId: String
    let item: Item
    let accent: Color
    var reorder: ItemReorderHandle? = nil
    @EnvironmentObject var store: Store
    @State private var selected = false
    @State private var editText = ""
    @State private var subText = ""
    @State private var subMode = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Button(action: { store.toggleItem(cardId: cardId, itemId: item.id) }) {
                    ZStack {
                        Circle().stroke(Color(uiColor: .tertiaryLabel), lineWidth: 2)
                            .frame(width: 26, height: 26)
                        if item.done {
                            Circle().fill(accent).frame(width: 26, height: 26)
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                        }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                if selected {
                    TextField("", text: $editText)
                        .font(.system(size: 17))
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit {
                            let v = editText.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !v.isEmpty { store.renameItem(cardId: cardId, itemId: item.id, text: v) }
                            selected = false
                        }
                        .padding(.top, 10)
                } else {
                    Text(item.text)
                        .font(.system(size: 17))
                        .foregroundColor(item.done ? .secondary : Color(uiColor: .label))
                        .strikethrough(item.done)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .onTapGesture {
                            if !item.done {
                                selected = true
                                editText = item.text
                                focused = true
                            }
                        }
                }
                Spacer(minLength: 0)
                reorder
            }
            if selected {
                HStack(spacing: 8) {
                    chip("＋ Subtarea") { subMode = true }
                    chip("Eliminar") { store.deleteItem(cardId: cardId, itemId: item.id) }
                    Spacer()
                }
                .padding(.leading, 56).padding(.bottom, 6)
            }
            if selected && subMode {
                HStack(spacing: 8) {
                    TextField("Subtarea", text: $subText)
                        .font(.system(size: 16))
                        .submitLabel(.done)
                        .onSubmit {
                            let v = subText.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !v.isEmpty { store.addSub(cardId: cardId, itemId: item.id, text: v) }
                            subText = ""
                            subMode = false
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color(uiColor: .systemBackground).opacity(0.55))
                        .cornerRadius(99)
                }
                .padding(.leading, 56).padding(.bottom, 6)
            }
            ForEach(item.sub) { s in
                HStack(alignment: .top, spacing: 10) {
                    Button(action: { store.toggleSub(cardId: cardId, itemId: item.id, subId: s.id) }) {
                        ZStack {
                            Circle().stroke(Color(uiColor: .tertiaryLabel), lineWidth: 2)
                                .frame(width: 22, height: 22)
                            if s.done {
                                Circle().fill(accent).frame(width: 22, height: 22)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                            }
                        }
                        .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    Text(s.text)
                        .font(.system(size: 15))
                        .foregroundColor(s.done ? .secondary : Color(uiColor: .label))
                        .strikethrough(s.done)
                        .padding(.top, 7)
                    Spacer(minLength: 0)
                    Button(action: { store.deleteSub(cardId: cardId, itemId: item.id, subId: s.id) }) {
                        Image(systemName: "xmark").font(.system(size: 11))
                            .foregroundColor(.secondary).frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, 44)
            }
        }
        .swipeActions(edge: .trailing) {
            Button("Eliminar", role: .destructive) { store.deleteItem(cardId: cardId, itemId: item.id) }
        }
    }
    func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(uiColor: .label))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color(uiColor: .systemBackground).opacity(0.55))
                .cornerRadius(99)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Nota
struct NoteContent: View {
    let card: Card
    @EnvironmentObject var store: Store
    @State private var photoItem: PhotosPickerItem? = nil
    @State private var videoItem: PhotosPickerItem? = nil
    @State private var linkMode = false
    @State private var linkText = ""
    @State private var starter = Block(type: "text", text: "")
    private var editableBlocks: [Block] {
        if card.isNote && !card.blocks.contains(where: { $0.type == "text" }) { return card.blocks + [starter] }
        return card.blocks
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(editableBlocks) { block in
                BlockView(cardId: card.id, block: block, accent: Palette.accent(card.color))
            }
            if linkMode {
                HStack(spacing: 10) {
                    Image(systemName: "link").foregroundColor(.secondary)
                    TextField("Pega el enlace", text: $linkText)
                        .font(.system(size: 16))
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(addLink)
                    Button("Añadir", action: addLink).fontWeight(.semibold)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Color(uiColor: .systemBackground).opacity(0.55))
                .cornerRadius(16)
            }
            HStack(spacing: 8) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    toolLabel("Foto", icon: "photo")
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
                    toolLabel("Vídeo", icon: "video")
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
                tool("Enlace", icon: "link") {
                    withAnimation(.easeOut(duration: 0.25)) { linkMode = true }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        }
    }
    func toolLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(Color(uiColor: .label))
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Color(uiColor: .systemBackground).opacity(0.55))
            .cornerRadius(99)
    }
    func tool(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolLabel(title, icon: icon) }.buttonStyle(.plain)
    }
    func addLink() {
        let v = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        withAnimation(.easeOut(duration: 0.25)) { linkMode = false }
        guard !v.isEmpty else { return }
        store.addBlock(cardId: card.id,
                       block: Block(type: Txt.isVideoURL(v) ? "video" : "link", url: Txt.fixURL(v)))
        linkText = ""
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

struct BlockView: View {
    let cardId: String
    let block: Block
    let accent: Color
    @EnvironmentObject var store: Store
    @State private var text = ""

    var body: some View {
        switch block.type {
        case "image":
            ZStack(alignment: .topTrailing) {
                if let f = block.file, let img = store.image(f) {
                    Image(uiImage: img).resizable().scaledToFit().cornerRadius(16)
                }
                deleteButton
            }
        case "video":
            ZStack(alignment: .topTrailing) {
                if let f = block.file {
                    VideoBlockPlayer(url: store.videoURL(f))
                } else if let u = block.url, let url = URL(string: Txt.fixURL(u)) {
                    let l = Txt.fixURL(u).lowercased()
                    if l.hasSuffix(".mp4") || l.hasSuffix(".mov") {
                        VideoBlockPlayer(url: url)
                    } else {
                        Button(action: { UIApplication.shared.open(url) }) {
                            HStack(spacing: 12) {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 32)).foregroundColor(accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(block.title ?? "Vídeo")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(Color(uiColor: .label))
                                    Text(Txt.domain(u))
                                        .font(.system(size: 12)).foregroundColor(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(Color(uiColor: .systemBackground).opacity(0.55))
                            .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }
                }
                deleteButton
            }
        case "link":
            HStack(spacing: 8) {
                Button(action: {
                    if let u = block.url, let url = URL(string: Txt.fixURL(u)) {
                        UIApplication.shared.open(url)
                    }
                }) {
                    HStack(spacing: 10) {
                        Image(systemName: "link").foregroundColor(accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(block.title ?? Txt.domain(block.url ?? ""))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(Color(uiColor: .label)).lineLimit(1)
                            Text(String((block.url ?? "").prefix(60)))
                                .font(.system(size: 12)).foregroundColor(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(Color(uiColor: .systemBackground).opacity(0.55))
                    .cornerRadius(16)
                }
                .buttonStyle(.plain)
                deleteButtonPlain
            }
        default:
            TextEditor(text: $text)
                .accessibilityIdentifier("note-block-editor")
                .font(.system(size: 17))
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
                .onAppear { text = block.text ?? "" }
                .onChange(of: text) { oldValue, newValue in
                    let continued = ListContinuation.applying(to: newValue, previous: oldValue)
                    if continued != newValue { text = continued }
                    store.updateOrStartTextBlock(cardId: cardId, block: block, text: continued)
                }
                .onChange(of: block.text) { t in if (t ?? "") != text { text = t ?? "" } }
        }
    }
    var deleteButton: some View {
        Button(action: { store.deleteBlock(cardId: cardId, blockId: block.id) }) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                .frame(width: 26, height: 26)
                .background(Color.black.opacity(0.55)).cornerRadius(13)
        }
        .padding(8)
    }
    var deleteButtonPlain: some View {
        Button(action: { store.deleteBlock(cardId: cardId, blockId: block.id) }) {
            Image(systemName: "xmark").font(.system(size: 12))
                .foregroundColor(.secondary).frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
    }
}
