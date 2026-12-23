import Foundation
import Observation

/// Owns the notes. Every keystroke goes straight into the model and is saved
/// in the background, so switching notes or quitting can't lose text.
@Observable
final class NotesManager {
    private(set) var notes: [Note] = []
    private(set) var selectedID: Note.ID?
    /// Set when the saved notes could not be read or written.
    private(set) var problem: StorageProblem?

    var searchText = ""
    var sort: NoteSort { didSet { if sort != oldValue { resort() } } }

    @ObservationIgnored private let store: JSONStore<[Note]>

    init(store: JSONStore<[Note]> = JSONStore(url: AppPaths.notesFile), sort: NoteSort = .modified) {
        self.store = store
        self.sort = sort
        switch store.load() {
        case .missing:
            break
        case .value(let saved):
            notes = saved
        case .recovered(let saved, let copy):
            notes = saved
            if let copy { problem = .recovered(copy) }
        case .unreadable(let copy):
            problem = .unreadable(copy)
        }
        resort()
        if notes.isEmpty { notes = [Note()] }
        selectedID = notes.first?.id
        store.onFailure { [weak self] message in
            Task { @MainActor [weak self] in self?.problem = .saving(message) }
        }
    }

    // MARK: Reading

    var selected: Note? { notes.first { $0.id == selectedID } }

    var visibleNotes: [Note] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return notes }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return notes.filter {
            $0.title.range(of: query, options: options) != nil
                || $0.content.range(of: query, options: options) != nil
        }
    }

    // MARK: Changing

    func select(_ id: Note.ID) {
        guard notes.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    /// Uses the open note when it is still empty, so blank notes don't pile up.
    @discardableResult
    func create() -> Note.ID {
        searchText = ""
        if let selected, selected.isEmpty { return selected.id }
        let note = Note()
        let position = notes.firstIndex { !$0.isPinned } ?? notes.count
        notes.insert(note, at: position)
        selectedID = note.id
        save()
        return note.id
    }

    /// Makes a note from text that was dropped or sent here.
    @discardableResult
    func add(_ text: String, title: String = "") -> Note.ID {
        let id = create()
        edit(id, title: title, content: text)
        return id
    }

    /// Does nothing when the text is the same, so opening a note never changes its date.
    func edit(_ id: Note.ID, title: String? = nil, content: String? = nil) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        var changed = false
        if let title, notes[index].title != title {
            notes[index].title = title
            changed = true
        }
        if let content, notes[index].content != content {
            notes[index].content = content
            changed = true
        }
        guard changed else { return }
        notes[index].modifiedDate = .now
        save()
    }

    func togglePin(_ id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPinned.toggle()
        resort()
        save()
    }

    func duplicate(_ id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let original = notes[index]
        let title = original.title.isEmpty ? "" : original.title + " copy"
        let copy = Note(title: title, content: original.content)
        notes.insert(copy, at: index + 1)
        selectedID = copy.id
        resort()
        save()
    }

    /// Returns a closure that brings the note back.
    @discardableResult
    func delete(_ id: Note.ID) -> (() -> Void)? {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = notes.remove(at: index)
        if notes.isEmpty { notes = [Note()] }
        if selectedID == id { selectedID = notes[min(index, notes.count - 1)].id }
        save()
        return { [weak self] in self?.restore(removed) }
    }

    private func restore(_ note: Note) {
        guard !notes.contains(where: { $0.id == note.id }) else { return }
        notes.removeAll { $0.isEmpty && !$0.isPinned }
        notes.append(note)
        selectedID = note.id
        resort()
        save()
    }

    /// Called when the order may change: never while typing, so rows don't jump.
    func resort() {
        notes.sort(by: sort.areInOrder)
    }

    func dismissProblem() { problem = nil }

    func flush() { store.flush() }

    private func save() {
        store.save(notes.filter { !$0.isEmpty || $0.isPinned })
    }
}
