import AppKit
import Foundation
import Observation

/// Owns the file shelf: references to files, or copies that TrayMe keeps.
@Observable
final class FilesManager {
    /// Newest first.
    private(set) var files: [FileItem] = []
    var isWorking: Bool { waitingAdds > 0 }
    private var waitingAdds = 0
    private(set) var problem: StorageProblem?
    var searchText = ""

    nonisolated struct Outcome: Equatable, Sendable {
        var added = 0
        var duplicates = 0
        var failed: [String] = []
        /// How many files didn't fit under the limit.
        var overLimit = 0
    }

    /// A file that another app has written for the shelf, or couldn't write.
    nonisolated struct Arrival: Sendable {
        let url: URL
        let isComplete: Bool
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
    @ObservationIgnored private var lastAdd: Task<Outcome, Never>?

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
        var found = Dictionary(resolved.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var updated = files
        var didMove = false
        for index in updated.indices {
            guard let entry = found.removeValue(forKey: updated[index].id) else { continue }
            if entry.isScoped { openAccess[entry.id] = entry.url }
            updated[index].isMissing = entry.isMissing
            if !entry.isMissing, updated[index].url.path != entry.url.path {
                updated[index].url = entry.url
                updated[index].name = entry.url.lastPathComponent
                didMove = true
            }
        }
        // What is left was removed from the shelf in the meantime.
        for entry in found.values where entry.isScoped { entry.url.stopAccessingSecurityScopedResource() }
        if updated != files { files = updated }
        if didMove { save() }
    }

    /// Checks which files still exist. Called each time the panel opens.
    func refresh() async {
        let missing = await FileAccess.findMissing(files)
        var updated = files
        for index in updated.indices { updated[index].isMissing = missing.contains(updated[index].id) }
        if updated != files { files = updated }
    }

    // MARK: Adding

    /// Adds as many files as fit. Nothing already on the shelf is ever pushed out.
    /// `onFirst` gets the first new file as soon as it is there.
    func add(_ urls: [URL], onFirst: @escaping (FileItem.ID) -> Void = { _ in }) async -> Outcome {
        let urls = urls.filter(\.isFileURL)
        guard !urls.isEmpty else { return Outcome() }
        waitingAdds += 1
        defer { waitingAdds -= 1 }
        // One drop at a time. Two at once couldn't see each other's files.
        let previous = lastAdd
        let task = Task {
            _ = await previous?.value
            return await addInSteps(urls, onFirst: onFirst)
        }
        lastAdd = task
        return await task.value
    }

    private func addInSteps(_ urls: [URL], onFirst: (FileItem.ID) -> Void) async -> Outcome {
        var outcome = Outcome()
        let room = max(0, settings.filesLimit - files.count)
        outcome.overLimit = max(0, urls.count - room)
        let copies = settings.copiesFiles
        var rest = urls.prefix(room)
        var shelf = await FileAccess.shelf(of: files, storage: storage)
        while !rest.isEmpty {
            let step = await FileAccess.add(
                rest, to: shelf, storage: storage, copies: copies, bookmarks: bookmarks,
                for: outcome.added == 0 ? .milliseconds(50) : .milliseconds(250)
            )
            shelf = step.shelf
            rest = rest.dropFirst(step.added.handled)
            openAccess.merge(step.added.openAccess) { _, new in new }
            if let first = step.added.items.first {
                files.insert(contentsOf: step.added.items, at: min(outcome.added, files.count))
                save()
                if outcome.added == 0 { onFirst(first.id) }
            }
            outcome.added += step.added.items.count
            outcome.duplicates += step.added.duplicates
            outcome.failed += step.added.failed
        }
        return outcome
    }

    /// Adds files as they arrive. They have no other home, so TrayMe keeps them as copies.
    func receive(_ arrivals: AsyncStream<Arrival>, onFirst: @escaping (FileItem.ID) -> Void = { _ in }) async -> Outcome {
        waitingAdds += 1
        defer { waitingAdds -= 1 }
        var total = Outcome()
        for await arrival in arrivals {
            guard arrival.isComplete else {
                total.failed.append(arrival.url.lastPathComponent)
                continue
            }
            let outcome = await add([arrival.url]) { [isFirst = total.added == 0] in if isFirst { onFirst($0) } }
            total.added += outcome.added
            total.duplicates += outcome.duplicates
            total.failed += outcome.failed
            total.overLimit += outcome.overLimit
            await FileAccess.delete([arrival.url])
        }
        return total
    }

    // MARK: Removing

    /// Returns a closure that brings the files back. Copies are deleted once that is no longer possible.
    @discardableResult
    func remove(_ ids: Set<FileItem.ID>) -> (() -> Void)? {
        remove { ids.contains($0.id) }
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

    func reveal(_ files: [FileItem]) {
        NSWorkspace.shared.activateFileViewerSelecting(files.map(\.url))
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
