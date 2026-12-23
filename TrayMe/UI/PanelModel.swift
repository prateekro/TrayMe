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
    var fileSelection = FileSelection()
    /// The file that keys and Quick Look act on. Setting it selects only this one.
    var selectedFile: FileItem.ID? {
        get { fileSelection.lead }
        set { fileSelection = FileSelection(newValue) }
    }
    /// How many cards fit in a row, so the up and down keys can jump rows.
    @ObservationIgnored var fileColumns = 1
    var isShowingMarkdown = false
    /// Where a drop would go while something is dragged over the panel.
    var dropTarget: Pane?
    /// True until the person has answered whether TrayMe should open at login.
    private(set) var asksAboutLogin = false

    private(set) var toast: Toast?
    /// Set each time the panel opens, so "2 min ago" is right without a running clock.
    private(set) var now = Date.now

    @ObservationIgnored var closePanel: () -> Void = {}
    @ObservationIgnored var openPanel: (Pane) -> Void = { _ in }
    @ObservationIgnored var startDrag: ([NSPasteboardWriting], NSImage?) -> Void = { _, _ in }
    @ObservationIgnored var share: (Sharing.Content) -> Void = { _ in }
    @ObservationIgnored var opensAtLogin: () -> Bool = { LoginItem.isOn }
    @ObservationIgnored var setLoginItem: (Bool) -> String? = { LoginItem.set($0) }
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
        // Only one file stays selected, so ⌘⌫ can't remove a forgotten group.
        selectedFile = fileSelection.lead
        asksAboutLogin = !settings.hasAnsweredLogin && !opensAtLogin()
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
        case .extend(let direction): move(direction, extends: true)
        case .selectAll: fileSelection.selectAll(in: files.visibleFiles.map(\.id))
        case .open(let plainText):
            if pane == .files {
                open(selectedFiles)
            } else if let selectedClip {
                useClip(selectedClip, plainText: plainText)
            }
        case .copy:
            if pane == .files {
                copy(selectedFiles)
            } else if let selectedClip {
                copyClip(selectedClip)
            }
        case .paste: addFiles(from: .general)
        case .delete:
            if pane == .files {
                removeFiles(selectedFiles)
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

    private func move(_ direction: PanelCommand.Direction, extends: Bool = false) {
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
            let order = files.visibleFiles.map(\.id)
            let next = Self.step(from: selectedFile, by: step, in: order)
            if extends, let next {
                fileSelection.extend(to: next, in: order)
            } else {
                selectedFile = next
            }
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

    /// Hands a clip to the pointer, to drop it in any app.
    func dragClip(_ item: ClipboardItem) {
        let preview = DragPreview(
            picture: item.type == .image ? ThumbnailCache.shared.cached(clipboard.imageURL(item.id), 80) : nil,
            symbol: item.symbol, text: item.summary.components(separatedBy: .newlines).first ?? ""
        )
        startDrag(clipboard.dragObjects(item), DragPreview.image(preview))
    }

    func shareClip(_ item: ClipboardItem) {
        let items = clipboard.shareItems(item)
        guard !items.isEmpty else { return notify("This clip can't be shared") }
        let text = item.type.isText ? Note(content: item.content) : nil
        share(Sharing.Content(items: items, fileName: text?.fileName))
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

    func addFiles(_ urls: [URL], sent: Bool = false) {
        guard !urls.isEmpty else { return }
        activate(.files)
        Task {
            let outcome = await files.add(urls) { [weak self] in self?.selectedFile = $0 }
            report(outcome, sent: sent)
        }
    }

    /// Files that were sent from the Services menu arrive while the panel is closed.
    /// It opens only when something went wrong, because otherwise nobody would know.
    private func report(_ outcome: FilesManager.Outcome, sent: Bool) {
        guard let message = Self.message(for: outcome, limit: settings.filesLimit) else { return }
        if sent, outcome.overLimit > 0 || !outcome.failed.isEmpty { openPanel(.files) }
        notify(message)
    }

    // MARK: Taking things in

    /// Where something that is dropped goes. Nil when there is no place for it.
    func destination(for content: DropContent) -> Pane? {
        switch content {
        case .files, .promises: settings.filesEnabled ? .files : nil
        case .image: settings.filesEnabled ? .files : .clipboard
        case .text: settings.notesEnabled ? .notes : .clipboard
        }
    }

    /// Takes what was dropped, or sent from the Services menu. Files and pictures go on the shelf.
    /// Text becomes a note, because a clip would be gone after a while.
    @discardableResult
    func receive(_ pasteboard: NSPasteboard, sent: Bool = false) -> Bool {
        guard let content = DropContent.of(pasteboard), let pane = destination(for: content) else { return false }
        switch content {
        case .files:
            addFiles(from: pasteboard, sent: sent)
        case .promises:
            let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]
            guard let receivers, !receivers.isEmpty else { return false }
            receive(FilePromises.receive(receivers), sent: sent)
        case .image:
            guard let data = DropContent.image(on: pasteboard) else { return false }
            if pane == .clipboard {
                clipboard.addImage(data)
            } else {
                activate(.files)
                Task {
                    guard let url = await Transit.store(image: data) else { return notify("This picture couldn't be read") }
                    addFiles([url], sent: sent)
                }
            }
        case .text:
            let text = DropContent.text(on: pasteboard)
            guard text.utf8.count <= ClipboardManager.maxTextBytes else {
                notify("This text is too long")
                return false
            }
            if pane == .clipboard {
                clipboard.addText(text)
            } else {
                notes.add(text, title: DropContent.title(on: pasteboard))
                isShowingMarkdown = false
                self.pane = .notes
            }
        }
        return true
    }

    func receive(_ arrivals: AsyncStream<FilesManager.Arrival>, sent: Bool = false) {
        activate(.files)
        Task {
            let outcome = await files.receive(arrivals) { [weak self] in self?.selectedFile = $0 }
            report(outcome, sent: sent)
        }
    }

    /// Adds copied or dropped files. Reads them a few at a time, because hundreds at once would freeze the panel.
    func addFiles(from pasteboard: NSPasteboard, sent: Bool = false) {
        let items = (pasteboard.pasteboardItems ?? []).filter { $0.types.contains(.fileURL) }
        guard !items.isEmpty else { return notify("There are no files on the clipboard") }
        Task {
            var urls: [URL] = []
            for (index, item) in items.enumerated() {
                if index % 25 == 24 { try? await Task.sleep(for: .milliseconds(1)) }
                if let text = item.string(forType: .fileURL),
                   let url = NSURL(pasteboardPropertyList: text, ofType: .fileURL)?.filePathURL { urls.append(url) }
            }
            addFiles(urls, sent: sent)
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

    /// The selected files, in the order of the shelf.
    var selectedFiles: [FileItem] {
        files.visibleFiles.filter { fileSelection.ids.contains($0.id) }
    }

    /// What an action on one card is about: the whole selection when the card is part of it.
    func targets(of file: FileItem) -> [FileItem] {
        fileSelection.ids.contains(file.id) ? selectedFiles : [file]
    }

    func clickFile(_ id: FileItem.ID, command: Bool = false, shift: Bool = false) {
        activate(.files)
        let order = files.visibleFiles.map(\.id)
        if command {
            fileSelection.toggle(id, in: order)
        } else if shift {
            fileSelection.extend(to: id, in: order)
        } else {
            selectedFile = id
        }
        if quickLook.isVisible, let file = files.file(selectedFile) { quickLook.show(file.url) }
    }

    /// Hands the selection to the pointer, or only this file when it isn't selected.
    func dragFile(_ file: FileItem) {
        if !fileSelection.ids.contains(file.id) { selectedFile = file.id }
        let dragged = selectedFiles.filter { !$0.isMissing }
        guard !dragged.isEmpty else { return }
        let shown = file.isMissing ? dragged[0] : file
        let preview = DragPreview(
            picture: ThumbnailCache.shared.cachedFilePreview(shown.url), symbol: "doc",
            text: dragged.count == 1 ? shown.name : "\(dragged.count) files"
        )
        startDrag(dragged.map { $0.url as NSURL }, DragPreview.image(preview))
    }

    func shareFiles(_ files: [FileItem]) {
        let urls = files.filter { !$0.isMissing }.map(\.url)
        if !urls.isEmpty { share(Sharing.Content(items: urls)) }
    }

    private static let mostToOpen = 20

    func open(_ wanted: [FileItem]) {
        guard !wanted.isEmpty else { return }
        guard wanted.count <= Self.mostToOpen else {
            return notify("Select up to \(Self.mostToOpen) files to open them together")
        }
        let failed = wanted.filter { $0.isMissing || !files.open($0) }
        if let file = failed.first {
            notify(failed.count == 1
                ? "“\(file.name)” can't be opened. It may have been moved or deleted."
                : "\(Self.count(failed.count)) can't be opened. They may have been moved or deleted.")
        } else {
            closePanel()
        }
    }

    func reveal(_ files: [FileItem]) {
        self.files.reveal(files)
        closePanel()
    }

    func copy(_ files: [FileItem]) {
        guard !files.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(files.map { $0.url as NSURL })
        notify(files.count == 1 ? "Copied" : "\(Self.count(files.count)) copied")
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

    func removeFiles(_ removed: [FileItem]) {
        let order = files.visibleFiles.map(\.id)
        let ids = Set(removed.map(\.id))
        let before = fileSelection
        guard let first = removed.first, let last = removed.last, let undo = files.remove(ids) else { return }
        if !ids.isDisjoint(with: before.ids) {
            selectedFile = Self.neighbor(of: last.id, in: order.filter { $0 == last.id || !ids.contains($0) })
        }
        quickLook.close()
        notify(removed.count == 1 ? "Removed “\(first.name)”" : "Removed \(Self.count(removed.count))") { [weak self] in
            undo()
            self?.fileSelection = before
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

    func shareNote(_ note: Note) {
        if !note.isEmpty { share(Sharing.Content(items: [note.markdown], fileName: note.fileName)) }
    }

    // MARK: Opening at login

    func answerLogin(_ wantsIt: Bool) {
        settings.hasAnsweredLogin = true
        asksAboutLogin = false
        guard wantsIt else { return notify("You can turn it on later in Settings") }
        notify(setLoginItem(true) ?? "TrayMe will open when you log in")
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
