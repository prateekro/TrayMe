import AppKit

/// Turns bundle identifiers into names people know.
enum AppNames {
    /// Also remembers which apps are not installed, because asking macOS takes time.
    private static var known: [String: String?] = [:]

    /// Nil when the app isn't installed.
    static func name(of id: String) -> String? {
        if let name = known[id] { return name }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        var name = url.map { FileManager.default.displayName(atPath: $0.path) }
        if let full = name, full.hasSuffix(".app") { name = String(full.dropLast(4)) }
        known.updateValue(name, forKey: id)
        return name
    }
}
