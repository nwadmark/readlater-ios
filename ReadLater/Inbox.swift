#if os(iOS)
import Foundation

func validated(_ input: String) -> URL? {
    let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let full = raw.contains("://") ? raw : "https://" + raw
    guard full.utf8.count <= 8192, !full.contains(where: \.isWhitespace),
          let url = URL(string: full), ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
          let host = url.host, host.contains("."), url.user == nil, url.password == nil,
          url.absoluteString.utf8.count <= 8192 else { return nil }
    return url
}

struct Capture: Codable {
    let url: String
    let scope: String
    let date: Date
}

enum Inbox {
    static var folder: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "ReadLaterGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }
    static func select(_ scope: String) throws {
        guard let folder else { return }
        try Data(scope.utf8).write(to: folder.appendingPathComponent("destination"), options: [.atomic, .completeFileProtection])
    }
    static func capture(_ url: URL) throws {
        guard let folder else { throw CocoaError(.fileWriteNoPermission) }
        let destination = folder.appendingPathComponent("destination")
        let scope = FileManager.default.fileExists(atPath: destination.path)
            ? try String(contentsOf: destination, encoding: .utf8) : "guest"
        let record = Capture(url: url.absoluteString, scope: scope, date: Date())
        let file = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("capture")
        try JSONEncoder().encode(record).write(to: file, options: [.atomic, .completeFileProtection])
    }
}
#endif
