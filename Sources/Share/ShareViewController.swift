import UIKit
import UniformTypeIdentifiers

/// Compartir -> Notas: guarda enlace/texto/foto/vídeo en la bandeja compartida.
/// Al abrir Notas cae en la caja Anotar como borrador; nada se guarda hasta enviar.
final class ShareViewController: UIViewController {
    private let label = UILabel()
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.text = "Pasando a Notas…"
        label.font = .preferredFont(forTextStyle: .headline)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
        ])
        Task { await collect() }
    }
    private func finish(ok: Bool) {
        label.text = ok ? "En la caja de Notas ✓" : "No pude guardarlo"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            if ok { self.extensionContext?.completeRequest(returningItems: nil) }
            else { self.extensionContext?.cancelRequest(withError: NSError(domain: "NotasShare", code: 1)) }
        }
    }
    private func collect() async {
        var item = SharedItem()
        var imageData: Data? = nil
        var videoData: Data? = nil
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
        for p in providers {
            if item.url == nil, p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let v = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier),
               let u = v as? URL, u.scheme?.hasPrefix("http") == true {
                item.url = u.absoluteString
            } else if imageData == nil, p.hasItemConformingToTypeIdentifier(UTType.image.identifier),
                      let v = try? await p.loadItem(forTypeIdentifier: UTType.image.identifier) {
                if let img = v as? UIImage { imageData = img.jpegData(compressionQuality: 0.85) }
                else if let d = v as? Data, let img = UIImage(data: d) { imageData = img.jpegData(compressionQuality: 0.85) }
                else if let u = v as? URL, let d = try? Data(contentsOf: u), let img = UIImage(data: d) {
                    imageData = img.jpegData(compressionQuality: 0.85)
                }
            } else if videoData == nil, p.hasItemConformingToTypeIdentifier(UTType.movie.identifier),
                      let v = try? await p.loadItem(forTypeIdentifier: UTType.movie.identifier) {
                if let u = v as? URL { videoData = try? Data(contentsOf: u) }
                else if let d = v as? Data { videoData = d }
            } else if item.text == nil, p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                      let v = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier),
                      let s = v as? String {
                item.text = s
            }
        }
        if let t = (extensionContext?.inputItems.first as? NSExtensionItem)?
            .attributedContentText?.string, !t.isEmpty, item.title == nil {
            item.title = t
        }
        let has = item.url != nil || item.text != nil || imageData != nil || videoData != nil
        finish(ok: has && SharedInbox.save(item, imageData: imageData, videoData: videoData))
    }
}
