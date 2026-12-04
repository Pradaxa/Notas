import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let label = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        let card = UIView()
        card.backgroundColor = UIColor(red: 0.965, green: 0.937, blue: 0.902, alpha: 1)
        card.layer.cornerRadius = 22
        card.translatesAutoresizingMaskIntoConstraints = false
        label.text = "Guardando en Notas…"
        label.font = .systemFont(ofSize: 17, weight: .semibold)
        label.textColor = .black
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(label)
        view.addSubview(card)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: 260),
            label.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16)
        ])
        Task { await handle() }
    }

    private func handle() async {
        var texts: [String] = []
        var image: Data?
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        for item in items {
            if let a = item.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
                texts.append(a)
            }
            for p in item.attachments ?? [] {
                if image == nil, p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    image = await loadImage(p)
                } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    if let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, !u.isFileURL {
                        texts.append(u.absoluteString)
                    }
                } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let s = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                        texts.append(s.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
            }
        }
        var seen = Set<String>()
        let joined = texts.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: "\n")
        let ok = (joined.isEmpty && image == nil) ? false
            : Shared.addInbox(text: joined, imageJPEG: image, focus: false, allowLocalFallback: false)
        await MainActor.run {
            label.text = ok ? "Guardado en Notas ✓\nSe coloca al abrir la app" : "No se pudo guardar"
        }
        try? await Task.sleep(nanoseconds: 900_000_000)
        extensionContext?.completeRequest(returningItems: nil)
    }

    private func loadImage(_ p: NSItemProvider) async -> Data? {
        guard let obj = try? await p.loadItem(forTypeIdentifier: UTType.image.identifier) else { return nil }
        var ui: UIImage?
        if let u = obj as? URL { ui = UIImage(contentsOfFile: u.path) }
        else if let i = obj as? UIImage { ui = i }
        else if let d = obj as? Data { ui = UIImage(data: d) }
        guard let img = ui else { return nil }
        let maxSide: CGFloat = 1280
        let s = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * s, height: img.size.height * s)
        let r = UIGraphicsImageRenderer(size: size)
        let small = r.image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.8)
    }
}
