import Foundation
import Testing
@testable import TrayMe

struct NotesTests {
    let folder = TestFolder()
    var file: URL { folder.url.appendingPathComponent("notes.json") }

    func manager() -> NotesManager { NotesManager(store: JSONStore(url: file)) }

    @Test func titleAndTextTypedTogetherAreBothSaved() {
        let notes = manager()
        let id = notes.create()
        notes.edit(id, title: "Title")
        notes.edit(id, content: "Body")
        notes.flush()
        let note = manager().notes.first
        #expect(note?.title == "Title")
        #expect(note?.content == "Body")
    }

    @Test func openingANoteDoesNotChangeItsDate() {
        let notes = manager()
        let id = notes.create()
        notes.edit(id, content: "Text")
        let date = notes.selected?.modifiedDate
        notes.select(id)
        notes.edit(id, title: "", content: "Text")
        #expect(notes.selected?.modifiedDate == date)
    }

    @Test func emptyNotesDoNotPileUp() {
        let notes = manager()
        notes.create()
        notes.create()
        notes.create()
        #expect(notes.notes.count == 1)
    }

    @Test func pinnedNotesComeFirstInEverySort() {
        let notes = manager()
        for title in ["Banana", "Apple", "Cherry"] {
            let id = notes.create()
            notes.edit(id, title: title)
        }
        let cherry = notes.notes.first { $0.title == "Cherry" }!.id
        notes.togglePin(cherry)
        notes.sort = .title
        #expect(notes.notes.map(\.title) == ["Cherry", "Apple", "Banana"])
        notes.togglePin(cherry)
        #expect(notes.notes.map(\.title) == ["Apple", "Banana", "Cherry"])
    }

    @Test func deletingCanBeUndone() {
        let notes = manager()
        let id = notes.create()
        notes.edit(id, title: "Keep me")
        let undo = notes.delete(id)
        #expect(notes.notes.allSatisfy { $0.isEmpty })
        undo?()
        #expect(notes.notes.map(\.title) == ["Keep me"])
        #expect(notes.selectedID == id)
    }

    @Test func aDamagedFileIsReportedAndKept() {
        _ = folder.file("notes.json", "damaged")
        let notes = manager()
        guard case .unreadable(let copy) = notes.problem else { return #expect(Bool(false)) }
        #expect(copy != nil)
        notes.edit(notes.create(), title: "New")
        notes.flush()
        #expect(folder.names.contains { $0.contains("unreadable") })
    }

    @Test func notesFromVersion1Load() {
        _ = folder.file("notes.json", """
        [{"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","title":"Old","content":"Text","isPinned":true,
          "createdDate":"2025-11-18T10:00:00Z","modifiedDate":"2025-11-19T10:00:00Z"}]
        """)
        let note = manager().notes.first
        #expect(note?.title == "Old")
        #expect(note?.isPinned == true)
    }

    @Test func searchIgnoresCaseAndAccents() {
        let notes = manager()
        notes.edit(notes.create(), title: "Café plans")
        notes.searchText = "CAFE"
        #expect(notes.visibleNotes.count == 1)
        notes.searchText = "tea"
        #expect(notes.visibleNotes.isEmpty)
    }

    @Test func fileNamesAreSafe() {
        #expect(Note(title: "a/b: c?").fileName == "a-b- c-")
        #expect(Note(title: "..").fileName == "Note")
        #expect(Note(content: "\n\n# First line\nmore").displayTitle == "First line")
    }

    @Test func thePreviewDoesNotRepeatTheTitle() {
        #expect(Note(content: "# Plans\n\nBuy  wood\nPaint").preview == "Buy  wood Paint")
        #expect(Note(title: "Plans", content: "Buy wood\nPaint").preview == "Buy wood Paint")
        #expect(Note(content: "Plans").preview.isEmpty)
    }

    @Test func sortingByLength() {
        let notes = manager()
        for text in ["Longest of them", "Short", "Middle one"] { notes.edit(notes.create(), content: text) }
        notes.sort = .length
        #expect(notes.notes.map(\.content) == ["Longest of them", "Middle one", "Short"])
    }

    @Test func textIsMeasured() async {
        let size = await TextSize.measure("One two\nthree")
        #expect(size == TextSize(words: 3, characters: 13, lines: 2))
        #expect(await TextSize.measure("") == TextSize())
    }
}
