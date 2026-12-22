import Foundation
import os

/// Saves one value as JSON without ever blocking the caller or losing data.
///
/// - Writes happen on a private queue and are atomic.
/// - Rapid changes are merged: the newest value is written at most once per interval.
/// - A file that can't be read is kept under a new name, never overwritten.
/// - The last file that loaded correctly is kept as a backup.
nonisolated final class JSONStore<Value: Codable & Sendable>: @unchecked Sendable {
    nonisolated enum Loaded {
        case missing
        case value(Value)
        /// The main file was unreadable or gone, and the backup was used.
        case recovered(Value, unreadableCopy: URL?)
        /// Nothing could be read. The original is kept at `unreadableCopy`.
        case unreadable(unreadableCopy: URL?)
    }

    let url: URL
    let backupURL: URL
    private let interval: TimeInterval
    private let queue: DispatchQueue

    private let lock = NSLock()
    private var newest: Value?
    private var isScheduled = false
    private var savingIsBlocked = false
    private var failureHandler: (@Sendable (String) -> Void)?

    init(url: URL, interval: TimeInterval = 0.25) {
        self.url = url
        self.backupURL = url.deletingPathExtension().appendingPathExtension("backup.json")
        self.interval = interval
        self.queue = DispatchQueue(label: "TrayMe.store." + url.lastPathComponent, qos: .utility)
    }

    func onFailure(_ handler: @escaping @Sendable (String) -> Void) {
        lock.withLock { failureHandler = handler }
    }

    // MARK: Loading

    func load() -> Loaded {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else {
            if let value = decode(backupURL) { return .recovered(value, unreadableCopy: nil) }
            return .missing
        }
        if let value = decode(url) {
            keepBackup()
            return .value(value)
        }

        let copy = setAside()
        if copy == nil {
            // The original could not be moved, so writing would destroy it.
            lock.withLock { savingIsBlocked = true }
        }
        if let value = decode(backupURL) { return .recovered(value, unreadableCopy: copy) }
        return .unreadable(unreadableCopy: copy)
    }

    private func decode(_ file: URL) -> Value? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Value.self, from: Data(contentsOf: file))
        } catch {
            Log.storage.error("Could not read \(file.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    private func keepBackup() {
        let source = url, target = backupURL
        queue.async {
            guard let data = try? Data(contentsOf: source) else { return }
            try? data.write(to: target, options: .atomic)
        }
    }

    private func setAside() -> URL? {
        let stamp = Int(Date().timeIntervalSince1970)
        let name = url.deletingPathExtension().lastPathComponent + ".unreadable-\(stamp).json"
        let target = url.deletingLastPathComponent().appendingPathComponent(name)
        do {
            try FileManager.default.moveItem(at: url, to: target)
            return target
        } catch {
            Log.storage.error("Could not set a file aside: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: Saving

    /// Returns at once. The write happens in the background within `interval`.
    func save(_ value: Value) {
        let mustSchedule = lock.withLock { () -> Bool in
            guard !savingIsBlocked else { return false }
            newest = value
            if isScheduled { return false }
            isScheduled = true
            return true
        }
        guard mustSchedule else { return }
        queue.asyncAfter(deadline: .now() + interval) { [self] in writeNewest() }
    }

    /// Finishes any pending write before returning. Call when the app quits.
    func flush() {
        queue.sync { writeNewest() }
    }

    private func writeNewest() {
        let value = lock.withLock { () -> Value? in
            defer { newest = nil; isScheduled = false }
            return newest
        }
        guard let value else { return }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(value).write(to: url, options: .atomic)
        } catch {
            Log.storage.error("Could not save \(self.url.lastPathComponent): \(error.localizedDescription)")
            let handler = lock.withLock { () -> (@Sendable (String) -> Void)? in
                if newest == nil { newest = value }  // keep it for the next attempt
                return failureHandler
            }
            handler?(error.localizedDescription)
        }
    }
}
