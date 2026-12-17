import Foundation

/// Bandeja compartida app <-> extensión Compartir, vía App Group.
struct SharedItem: Codable, Identifiable {
    var id: String = UUID().uuidString
    var created: Double = Date().timeIntervalSince1970
    var text: String? = nil
    var url: String? = nil
    var title: String? = nil
    var imageFile: String? = nil
    var videoFile: String? = nil
}

enum SharedInbox {
    static let groupId = "group.com.pradaxa.notas"
    static var dir: URL? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId) else { return nil }
        let d = base.appendingPathComponent("inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    @discardableResult
    static func save(_ item: SharedItem, imageData: Data?, videoData: Data?) -> Bool {
        guard let dir else { return false }
        var it = item
        if let imageData {
            let name = it.id + ".jpg"; it.imageFile = name
            guard (try? imageData.write(to: dir.appendingPathComponent(name), options: .atomic)) != nil else { return false }
        }
        if let videoData {
            let name = it.id + ".mp4"; it.videoFile = name
            guard (try? videoData.write(to: dir.appendingPathComponent(name), options: .atomic)) != nil else { return false }
        }
        guard let data = try? JSONEncoder().encode(it) else { return false }
        return (try? data.write(to: dir.appendingPathComponent(it.id + ".json"), options: .atomic)) != nil
    }
    /// Pendientes sin borrar: se borran solo tras procesarlos en la app.
    static func pending() -> [(item: SharedItem, imageData: Data?, videoData: Data?)] {
        guard let dir else { return [] }
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        return files.compactMap { f in
            guard let d = try? Data(contentsOf: f),
                  let it = try? JSONDecoder().decode(SharedItem.self, from: d) else { return nil }
            let img = it.imageFile.flatMap { try? Data(contentsOf: dir.appendingPathComponent($0)) }
            let vid = it.videoFile.flatMap { try? Data(contentsOf: dir.appendingPathComponent($0)) }
            return (it, img, vid)
        }
    }
    static func remove(_ item: SharedItem) {
        guard let dir else { return }
        for name in [item.id + ".json", item.imageFile, item.videoFile].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
    }
}
