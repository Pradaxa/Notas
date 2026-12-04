import Foundation
import MachO

/// Bandeja de entrada compartida entre la app, la extensión de Compartir y los Atajos.
enum Shared {
    static let fallbackSuite = "group.com.pradaxa.notas"

    /// ID real del App Group. AltStore lo renombra al firmar; se lee del Info.plist
    /// (ALTAppGroups) o de los entitlements embebidos en el binario.
    static var suiteName: String {
        if let declared = Bundle.main.infoDictionary?["ALTAppGroups"] as? [String] {
            if let m = declared.first(where: { $0.contains("notas") }) { return m }
            if let f = declared.first(where: { !$0.isEmpty }) { return f }
        }
        if let groups = embeddedAppGroups(),
           let m = groups.first(where: { $0.contains("notas") }) ?? groups.first(where: { !$0.isEmpty }) {
            return m
        }
        return fallbackSuite
    }

    private static func embeddedAppGroups() -> [String]? {
        guard let header = _dyld_get_image_header(0) else { return nil }
        let h64 = UnsafeRawPointer(header).assumingMemoryBound(to: mach_header_64.self)
        var size: UInt = 0
        guard let sec = getsectiondata(h64, "__TEXT", "__entitlements", &size), size > 0 else { return nil }
        let data = Data(bytes: sec, count: Int(size))
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else { return nil }
        return plist["com.apple.security.application-groups"] as? [String]
    }

    /// Carpeta de la bandeja. Si no hay App Group (extensión sin entitlements), nil.
    /// La app y los Atajos, que corren en el proceso de la app, usan su carpeta propia como respaldo.
    static func inboxDir(allowLocalFallback: Bool) -> URL? {
        var base: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName)
        if base == nil && allowLocalFallback {
            base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        }
        guard let b = base else { return nil }
        let d = b.appendingPathComponent("inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @discardableResult
    static func addInbox(text: String?, imageJPEG: Data?, focus: Bool, allowLocalFallback: Bool) -> Bool {
        guard let dir = inboxDir(allowLocalFallback: allowLocalFallback) else { return false }
        var obj: [String: Any] = [:]
        if let t = text, !t.isEmpty { obj["text"] = t }
        if let i = imageJPEG { obj["image"] = i.base64EncodedString() }
        if focus { obj["focus"] = true }
        guard !obj.isEmpty, let data = try? JSONSerialization.data(withJSONObject: obj) else { return false }
        let name = String(format: "%013.0f-%@.json", Date().timeIntervalSince1970 * 1000, UUID().uuidString)
        do { try data.write(to: dir.appendingPathComponent(name), options: .atomic); return true } catch { return false }
    }

    /// Lee y borra todos los elementos pendientes, del más antiguo al más nuevo.
    static func takeInbox() -> [[String: Any]] {
        var out: [[String: Any]] = []
        var dirs: [URL] = []
        if let g = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName) {
            dirs.append(g.appendingPathComponent("inbox", isDirectory: true))
        }
        if let l = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false) {
            dirs.append(l.appendingPathComponent("inbox", isDirectory: true))
        }
        for d in dirs {
            let files = ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for f in files {
                if let data = try? Data(contentsOf: f),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    out.append(obj)
                }
                try? FileManager.default.removeItem(at: f)
            }
        }
        return out
    }
}
