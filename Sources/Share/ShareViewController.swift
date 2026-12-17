import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Compartir -> Notas: guarda enlace/texto/foto/vídeo en la bandeja compartida.
/// Al abrir Notas cae en la caja Anotar como borrador; nada se guarda hasta enviar.
final class ShareViewController: UIViewController {
    private let status = ShareStatus()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareStatusView(status: status))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        Task { await collect() }
    }
    private func finish(ok: Bool) {
        status.message = ok ? "Abriendo Notas…" : "No pude guardarlo"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if ok { self.extensionContext?.completeRequest(returningItems: nil) }
            else { self.extensionContext?.cancelRequest(withError: NSError(domain: "NotasShare", code: 1)) }
        }
    }
    // Las extensiones no tienen openURL directo: se sube por la cadena de
    // respondedores hasta UIApplication. En LiveContainer el App Group puede
    // no compartirse, así que el enlace/texto viaja en la propia URL.
    private func openApp(_ item: SharedItem) {
        var c = URLComponents()
        c.scheme = "pradaxanotas"; c.host = "share"
        var q: [URLQueryItem] = []
        if let t = item.title { q.append(URLQueryItem(name: "title", value: String(t.prefix(300)))) }
        if let t = item.text { q.append(URLQueryItem(name: "text", value: String(t.prefix(4000)))) }
        if let u = item.url { q.append(URLQueryItem(name: "url", value: u)) }
        c.queryItems = q.isEmpty ? nil : q
        guard let url = c.url else { return }
        var responder: UIResponder? = self
        while let r = responder {
            if let app = r as? UIApplication {
                app.open(url, options: [:], completionHandler: nil)
                return
            }
            responder = r.next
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
        guard has else { finish(ok: false); return }
        // Bandeja App Group: foto/vídeo y respaldo, si el contenedor se comparte.
        _ = SharedInbox.save(item, imageData: imageData, videoData: videoData)
        // Respaldo portapapeles por si abrir la app falla dentro de LiveContainer.
        let clip = [item.title, item.text, item.url].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: "\n")
        if !clip.isEmpty { UIPasteboard.general.string = clip }
        openApp(item)
        finish(ok: true)
    }
}

private final class ShareStatus: ObservableObject {
    @Published var message = "Pasando a Notas…"
}

private struct ShareStatusView: View {
    @ObservedObject var status: ShareStatus
    var body: some View {
        Text(status.message)
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground))
    }
}
