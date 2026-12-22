import AppKit
import Foundation
import Observation

/// Owns the file shelf: references to files, or copies that TrayMe keeps.
@Observable
final class FilesManager {
    /// Newest first.
    private(set) var files: [FileItem] = []
    private(set) var isWorking = false
    private(set) var problem: StorageProblem?
    var searchText = ""

    nonisolated struct Outcome: Equatable, Sendable {
        var added = 0
        var duplicates = 0
        var failed: [String] = []
        /// How many files didn't fit under the limit.
        var overLimit = 0
    }

    nonisolated enum Group { case references, copies, everything }

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let store: JSONStore<[FileItem]>
    @ObservationIgnored private let storage: URL
    @ObservationIgnored private let bookmarks: URL
    /// Files whose access is open. Each one must be closed exactly once.
    @ObservationIgnored private var openAccess: [FileItem.ID: URL] = [:]
    @ObservationIgnored private var pendingRemoval: [FileItem] = []
    @ObservationIgnored private var removalTask: Task<Void, Never>?

    static let undoWindow: Duration = .seconds(30)

    init(settings: AppSettings,
         store: JSONStore<[FileItem]> = JSONStore(url: AppPaths.filesFile),
         storage: URL = AppPaths.storedFiles,
         bookmarks: URL = AppPaths.bookmarks) {
        self.settings = settings
        self.store = store
        self.storage = storage
        self.bookmarks = bookmarks
        switch store.load() {
        case .missing:
            break
        case .value(let saved):
            files = saved
        case .recovered(let saved, let copy):
            files = saved
            if let copy { problem = .recovered(copy) }
        case .unreadable(let copy):
            problem = .unreadable(copy)
        }
        store.onFailure { [weak self] message in
            Task { @MainActor [weak self] in self?.problem = .saving(message) }
        }
    }

    // MARK: Reading

    func file(_ id: FileItem.ID?) -> FileItem? {
        guard let id else { return nil }
        return files.first { $0.id == id }
    }

    var visibleFiles: [FileItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return files }
        return files.filter {
            $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    func isCopy(_ file: FileItem) -> Bool { file.isStored(in: storage) }

    /// Opens access to the saved files again. Call once after launch.
    func restoreAccess() async {
        let resolved = await FileAccess.resolve(files, bookmarks: bookmarks)
        var didMove = false
        for entry in resolved {
            guard let index = files.firstIndex(where: { $0.id == entry.id }) else {
                if entry.isScoped { entry.url.stopAccessingSecurityScopedResource() }
                continue
            }
            if entry.isScoped { openAccess[entry.id] = entry.url }
            files[index].isMissing = entry.isMissing
            if !entry.isMissing, files[index].url.path != entry.url.path {
                files[index].url = entry.url
                files[index].name = entry.url.lastPathComponent
                didMove = true
            }
        }
        if didMove { save() }
    }

    /// Checks which files still exist. Called each time the panel opens.
    func refresh() async {
        let missing = await FileAccess.findMissing(files)
        for index in files.indices where files[index].isMissing != missing.contains(files[index].id) {
            files[index].isMissing.toggle()
        }
    }

    // MARK: Adding

    /// Adds as many files as fit. Nothing already on the shelf is ever pushed out.
    func add(_ urls: [URL]) async -> Outcome {
        var outcome = Outcome()
        let urls = urls.filter(\.isFileURL)
        guard !urls.isEmpty else { return outcome }
        isWorking = true
        defer { isWorking = false }

        let room = max(0, settings.filesLimit - files.count)
        outcome.overLimit = max(0, urls.count - room)
        let result = await FileAccess.add(
            Array(urls.prefix(room)), existing: files,
            storage: settings.copiesFiles ? storage : nil, bookmarks: bookmarks
        )
        for item in result.items {
            if let url = result.scoped.first(where: { $0 == item.url }) { openAccess[item.id] = url }
        }
        files.insert(contentsOf: result.items, at: 0)
        if !result.items.isEmpty { save() }
        outcome.added = result.items.count
        outcome.duplicates = result.duplicates
        outcome.failed = result.failed
        return outcome
    }

    // MARK: Removing

    /// Returns a closure that brings the file back. Copies are deleted once that is no longer possible.
    @discardableResult
    func remove(_ id: FileItem.ID) -> (() -> Void)? {
        remove { $0.id == id }
    }

    @discardableResult
    func clear(_ group: Group) -> (() -> Void)? {
        remove { file in
            switch group {
            case .references: !isCopy(file)
            case .copies: isCopy(file)
            case .everything: true
            }
        }
    }

    private func remove(where shouldRemove: (FileItem) -> Bool) -> (() -> Void)? {
        let before = files
        let removed = files.filter(shouldRemove)
        guard !removed.isEmpty else { return nil }
        files.removeAll(where: shouldRemove)
        save()

        finishRemoval()
        pendingRemoval = removed
        removalTask = Task {
            try? await Task.sleep(for: Self.undoWindow)
            if !Task.isCancelled { finishRemoval() }
        }
        return { [weak self] in self?.restore(removed, order: before.map(\.id)) }
    }

    private func restore(_ removed: [FileItem], order: [FileItem.ID]) {
        // After the undo window the copies are gone, so there is nothing to bring back.
        guard pendingRemoval.map(\.id) == removed.map(\.id) else { return }
        pendingRemoval = []
        removalTask?.cancel()
        let added = files.filter { !order.contains($0.id) }
        let known = Dictionary(uniqueKeysWithValues: (files + removed).map { ($0.id, $0) })
        files = added + order.compactMap { known[$0] }
        save()
    }

    /// Deletes what an earlier removal left behind.
    private func finishRemoval() {
        removalTask?.cancel()
        let removed = pendingRemoval
        pendingRemoval = []
        guard !removed.isEmpty else { return }
        for file in removed {
            openAccess.removeValue(forKey: file.id)?.stopAccessingSecurityScopedResource()
        }
        let leftovers = removed.filter(isCopy).map(\.url)
            + removed.map { FileAccess.bookmarkURL($0.id, in: bookmarks) }
        Task { await FileAccess.delete(leftovers) }
    }

    // MARK: Actions

    func open(_ file: FileItem) -> Bool {
        NSWorkspace.shared.open(file.url)
    }

    func reveal(_ file: FileItem) {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    func openStorageFolder() {
        NSWorkspace.shared.open(storage)
    }

    // MARK: Storage

    func dismissProblem() { problem = nil }

    /// Called on quit: writes the list, then deletes copies that were removed.
    func flush() {
        store.flush()
        for file in pendingRemoval {
            if isCopy(file) { try? FileManager.default.removeItem(at: file.url) }
            try? FileManager.default.removeItem(at: FileAccess.bookmarkURL(file.id, in: bookmarks))
        }
        pendingRemoval = []
    }

    private func save() { store.save(files) }
}
