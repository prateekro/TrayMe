import AppKit
import Foundation
import Observation

/// The state of the panel, and every action its views and keys can trigger.
@Observable
final class PanelModel {
    let settings: AppSettings
    let clipboard: ClipboardManager
    let files: FilesManager
    let notes: NotesManager

    /// The pane that keys act on.
    var pane: Pane
    /// What has the keyboard now. Views keep this up to date.
    var field: PanelField?
    /// A wish to move the keyboard. The number makes repeated wishes different.
    private(set) var focusRequest = FocusRequest(field: nil, number: 0)

    var selectedClip: ClipboardItem.ID?
    var editedClip: ClipboardItem.ID?
    var selectedFile: FileItem.ID?
    /// How many cards fit in a row, so the up and down keys can jump rows.
    @ObservationIgnored var fileColumns = 1
    var isShowingMarkdown = false
    /// True while files are dragged over the panel.
    var isDropTarget = false

    private(set) var toast: Toast?
    /// Set each time the panel opens, so "2 min ago" is right without a running clock.
    private(set) var now = Date.now

    @ObservationIgnored var closePanel: () -> Void = {}
    @ObservationIgnored var showSettings: () -> Void = {}
    @ObservationIgnored var editImage: (URL) -> Void = { _ in }
    @ObservationIgnored let quickLook = QuickLook()
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var cleanupTask: Task<Void, Never>?

    nonisolated struct FocusRequest: Equatable {
        let field: PanelField?
        let number: Int
    }

    struct Toast: Identifiable {
        let id = UUID()
        let message: String
        var undo: (() -> Void)?
    }

    init(settings: AppSettings, clipboard: ClipboardManager, files: FilesManager, notes: NotesManager) {
        self.settings = settings
        self.clipboard = clipboard
        self.files = files
        self.notes = notes
        self.pane = settings.panes.contains(settings.startPane) ? settings.startPane : .clipboard
    }

    // MARK: Opening and closing

    func panelWillShow(pane requested: Pane?) {
        cleanupTask?.cancel()
        now = .now
        editedClip = nil
        clipboard.searchText = ""
        files.searchText = ""
        notes.searchText = ""
        notes.resort()
        clipboard.checkAccess()
        selectedClip = clipboard.visibleItems.first?.id
        show(requested ?? settings.startPane)
        Task { await files.refresh() }
    }

    func panelWillHide() {
        quickLook.close()
        dismissToast()
        focus(nil)
        // Hundreds of previews take memory that a closed panel doesn't need. The ones in view are kept.
        cleanupTask = Task {
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { ThumbnailCache.shared.removeAll() }
        }
    }

    func show(_ wanted: Pane) {
        pane = settings.panes.contains(wanted) ? wanted : .clipboard
        switch pane {
        case .clipboard: focus(.clipboardSearch)
        case .files:
            if selectedFile == nil { selectedFile = files.visibleFiles.first?.id }
            focus(nil)
        case .notes: focus(.noteBody)
        }
    }

    /// Moves the keyboard to a pane that was clicked.
    func activate(_ clicked: Pane) {
        pane = clicked
        switch clicked {
        case .clipboard: if field != .clipboardSearch { focus(.clipboardSearch) }
        case .files: focus(nil)
        case .notes: if field?.pane != .notes { focus(.noteBody) }
        }
    }

    func focus(_ field: PanelField?) {
        focusRequest = FocusRequest(field: field, number: focusRequest.number + 1)
    }

    // MARK: Keys

    var searchIsEmpty: Bool {
        switch pane {
        case .clipboard: clipboard.searchText.isEmpty
        case .files: files.searchText.isEmpty
        case .notes: notes.searchText.isEmpty
        }
    }

    /// Returns false when the key was not used, so it goes to the focused view.
    func handle(_ key: KeyPress) -> Bool {
        guard let command = PanelCommand.forKey(key, pane: pane, field: field, searchIsEmpty: searchIsEmpty) else {
            return false
        }
        perform(command)
        return true
    }

    func perform(_ command: PanelCommand) {
        switch command {
        case .back: goBack()
        case .close: closePanel()
        case .settings: showSettings()
        case .show(let pane): show(pane)
        case .newNote:
            guard settings.notesEnabled else { return }
            pane = .notes
            createNote()
        case .search:
            switch pane {
            case .clipboard:
                editedClip = nil
                focus(.clipboardSearch)
            case .files: focus(.filesSearch)
            case .notes:
                settings.showsNoteList = true
                focus(.notesSearch)
            }
        case .move(let direction): move(direction)
        case .open(let plainText):
            if pane == .files {
                if let file = files.file(selectedFile) { open(file) }
            } else if let selectedClip {
                useClip(selectedClip, plainText: plainText)
            }
        case .copy:
            if pane == .files {
                if let file = files.file(selectedFile) { copy(file) }
            } else if let selectedClip {
                copyClip(selectedClip)
            }
        case .paste: addFiles(from: .general)
        case .delete:
            if pane == .files {
                if let selectedFile { removeFile(selectedFile) }
            } else if let selectedClip {
                deleteClip(selectedClip)
            }
        case .favorite: if let selectedClip { clipboard.toggleFavorite(selectedClip) }
        case .edit: if let selectedClip { editClip(selectedClip) }
        case .quickLook: toggleQuickLook()
        case .pin: if let note = notes.selectedID { notes.togglePin(note) }
        }
    }

    /// Escape undoes one step at a time: preview, editor, search, then the panel.
    private func goBack() {
        if quickLook.isVisible {
            quickLook.close()
        } else if editedClip != nil, pane == .clipboard {
            closeClipEditor()
        } else if !searchIsEmpty {
            switch pane {
            case .clipboard: clipboard.searchText = ""
            case .files: files.searchText = ""
            case .notes: notes.searchText = ""
            }
        } else {
            closePanel()
        }
    }

    private func move(_ direction: PanelCommand.Direction) {
        if pane == .clipboard {
            let step = direction == .up ? -1 : 1
            selectedClip = Self.step(from: selectedClip, by: step, in: clipboard.visibleItems.map(\.id))
        } else {
            let step = switch direction {
            case .up: -fileColumns
            case .down: fileColumns
            case .left: -1
            case .right: 1
            }
            selectedFile = Self.step(from: selectedFile, by: step, in: files.visibleFiles.map(\.id))
            if quickLook.isVisible, let file = files.file(selectedFile) { quickLook.show(file.url) }
        }
    }

    /// The next selection. Stays put at the ends, and starts at the first item.
    nonisolated static func step(from current: UUID?, by step: Int, in ids: [UUID]) -> UUID? {
        guard let current, let index = ids.firstIndex(of: current) else { return ids.first }
        let next = index + step
        return ids.indices.contains(next) ? ids[next] : current
    }

    // MARK: Clips

    /// Copies a clip and closes the panel, ready to paste.
    func useClip(_ id: ClipboardItem.ID, plainText: Bool = false) {
        if clipboard.copy(id, plainText: plainText) {
            closePanel()
        } else {
            notify("This image is no longer available")
        }
    }

    func copyClip(_ id: ClipboardItem.ID, plainText: Bool = false) {
        selectedClip = id
        notify(clipboard.copy(id, plainText: plainText) ? "Copied" : "This image is no longer available")
    }

    /// Copies the clip in another form, and keeps both.
    func copyClip(_ id: ClipboardItem.ID, as form: TextTransform) {
        guard let item = clipboard.item(id), item.type.isText, !item.isSecret else { return }
        Task {
            guard let text = await form.applied(to: item.content), let new = clipboard.addText(text) else {
                return notify("This text can't be copied as “\(form.label)”")
            }
            copyClip(new)
        }
    }

    /// Stops recording one app from now on.
    func skipApp(_ id: String, name: String) {
        guard !settings.excludedApps.contains(id) else { return }
        settings.excludedApps.append(id)
        notify("Clips from \(name) won't be recorded anymore") { [settings] in
            settings.excludedApps.removeAll { $0 == id }
        }
    }

    func copyImageText(_ item: ClipboardItem) {
        guard let text = item.recognizedText, !text.isEmpty else { return }
        clipboard.copyText(text)
        notify("Text copied")
    }

    func editClip(_ id: ClipboardItem.ID) {
        guard let item = clipboard.item(id) else { return }
        selectedClip = id
        switch item.type {
        case .image:
            closePanel()
            editImage(clipboard.imageURL(id))
        case .file:
            NSWorkspace.shared.activateFileViewerSelecting(item.fileURLs)
        case .text, .url, .code:
            pane = .clipboard
            editedClip = id
            focus(.clipEditor)
        }
    }

    func closeClipEditor() {
        editedClip = nil
        focus(.clipboardSearch)
    }

    func deleteClip(_ id: ClipboardItem.ID) {
        let ids = clipboard.visibleItems.map(\.id)
        let undo = clipboard.delete(id)
        if editedClip == id { closeClipEditor() }
        if selectedClip == id { selectedClip = Self.neighbor(of: id, in: ids) }
        notify("Clip deleted") { [weak self] in
            undo?()
            self?.selectedClip = id
        }
    }

    func clearClips() {
        guard let undo = clipboard.clear() else { return }
        editedClip = nil
        notify("History cleared. Favorites were kept.", undo: undo)
    }

    // MARK: Files

    func addFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        activate(.files)
        Task {
            let outcome = await files.add(urls) { [weak self] in self?.selectedFile = $0 }
            if let message = Self.message(for: outcome, limit: settings.filesLimit) { notify(message) }
        }
    }

    /// Adds copied or dropped files. Reads them a few at a time, because hundreds at once would freeze the panel.
    func addFiles(from pasteboard: NSPasteboard) {
        let items = (pasteboard.pasteboardItems ?? []).filter { $0.types.contains(.fileURL) }
        guard !items.isEmpty else { return notify("There are no files on the clipboard") }
        Task {
            var urls: [URL] = []
            for (index, item) in items.enumerated() {
                if index % 25 == 24 { try? await Task.sleep(for: .milliseconds(1)) }
                if let text = item.string(forType: .fileURL),
                   let url = NSURL(pasteboardPropertyList: text, ofType: .fileURL)?.filePathURL { urls.append(url) }
            }
            addFiles(urls)
        }
    }

    /// Says only what the person can't see for themselves.
    nonisolated static func message(for outcome: FilesManager.Outcome, limit: Int) -> String? {
        var parts: [String] = []
        if outcome.overLimit > 0 {
            parts.append("The shelf is full (\(limit.formatted())). \(count(outcome.overLimit)) not added.")
        }
        if let name = outcome.failed.first {
            parts.append(outcome.failed.count == 1
                ? "“\(name)” couldn't be added."
                : "\(count(outcome.failed.count)) couldn't be added.")
        }
        if parts.isEmpty, outcome.duplicates > 0 {
            parts.append(outcome.duplicates == 1 ? "Already on the shelf" : "\(count(outcome.duplicates)) already on the shelf")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    nonisolated private static func count(_ number: Int) -> String {
        number == 1 ? "1 file" : "\(number.formatted()) files"
    }

    func open(_ file: FileItem) {
        if file.isMissing || !files.open(file) {
            notify("“\(file.name)” can't be opened. It may have been moved or deleted.")
        } else {
            closePanel()
        }
    }

    func reveal(_ file: FileItem) {
        files.reveal(file)
        closePanel()
    }

    func copy(_ file: FileItem) {
        selectedFile = file.id
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([file.url as NSURL])
        notify("Copied")
    }

    func copyImage(in file: FileItem) {
        Task {
            guard let png = await Self.png(from: file.url) else {
                notify("This image couldn't be read")
                return
            }
            clipboard.copyImage(png)
            notify("Image copied")
        }
    }

    @concurrent
    private static func png(from url: URL) async -> Data? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return ImageFiles.encode(data)?.png
    }

    func removeFile(_ id: FileItem.ID) {
        let ids = files.visibleFiles.map(\.id)
        guard let file = files.file(id), let undo = files.remove(id) else { return }
        if selectedFile == id { selectedFile = Self.neighbor(of: id, in: ids) }
        quickLook.close()
        notify("Removed “\(file.name)”") { [weak self] in
            undo()
            self?.selectedFile = id
        }
    }

    func clearFiles(_ group: FilesManager.Group) {
        guard let undo = files.clear(group) else { return }
        selectedFile = files.visibleFiles.first?.id
        quickLook.close()
        notify("Files removed", undo: undo)
    }

    func toggleQuickLook() {
        if quickLook.isVisible {
            quickLook.close()
        } else if let file = files.file(selectedFile), !file.isMissing {
            quickLook.show(file.url)
        }
    }

    // MARK: Notes

    func createNote() {
        isShowingMarkdown = false
        notes.create()
        focus(.noteTitle)
    }

    func deleteNote(_ id: Note.ID) {
        guard let note = notes.notes.first(where: { $0.id == id }) else { return }
        let undo = notes.delete(id)
        if !note.isEmpty { notify("Deleted “\(note.displayTitle)”", undo: undo) }
    }

    // MARK: Messages

    func notify(_ message: String, for time: Duration? = nil, undo: (() -> Void)? = nil) {
        toastTask?.cancel()
        toast = Toast(message: message, undo: undo)
        let time = time ?? (undo == nil ? .seconds(2.5) : .seconds(8))
        toastTask = Task {
            try? await Task.sleep(for: time)
            if !Task.isCancelled { toast = nil }
        }
    }

    func undoLast() {
        toast?.undo?()
        dismissToast()
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }

    /// What to select after deleting `id`: the item below it, or else the one above.
    nonisolated static func neighbor(of id: UUID, in ids: [UUID]) -> UUID? {
        guard let index = ids.firstIndex(of: id) else { return ids.first }
        if index + 1 < ids.count { return ids[index + 1] }
        return index > 0 ? ids[index - 1] : nil
    }
}
