import AppKit
import Foundation
import Testing
@testable import TrayMe

struct PanelCommandTests {
    func command(_ code: UInt16 = 0, _ characters: String = "", command: Bool = false, shift: Bool = false,
                 pane: Pane = .clipboard, field: PanelField? = nil, searchIsEmpty: Bool = true) -> PanelCommand? {
        PanelCommand.forKey(
            KeyPress(code: code, characters: characters, command: command, shift: shift),
            pane: pane, field: field, searchIsEmpty: searchIsEmpty
        )
    }

    @Test func spaceIsOnlyQuickLookOutsideTextFields() {
        #expect(command(KeyCode.space, " ", pane: .files) == .quickLook)
        #expect(command(KeyCode.space, " ", pane: .files, field: .filesSearch) == nil)
        #expect(command(KeyCode.space, " ", pane: .clipboard, field: .clipboardSearch) == nil)
        #expect(command(KeyCode.space, " ", pane: .notes, field: .noteBody) == nil)
    }

    @Test func writingIsNeverInterrupted() {
        for field in [PanelField.noteBody, .noteTitle] {
            for code in [KeyCode.returnKey, KeyCode.up, KeyCode.down, KeyCode.delete] {
                #expect(command(code, pane: .notes, field: field) == nil)
                #expect(command(code, command: true, pane: .notes, field: field) == nil)
            }
            #expect(command(0, "c", command: true, pane: .notes, field: field) == nil)
        }
        #expect(command(KeyCode.returnKey, pane: .clipboard, field: .clipEditor) == nil)
        #expect(command(KeyCode.delete, command: true, pane: .clipboard, field: .clipEditor) == nil)
    }

    @Test func listKeysWorkWhileSearching() {
        #expect(command(KeyCode.down, field: .clipboardSearch, searchIsEmpty: false) == .move(.down))
        #expect(command(KeyCode.returnKey, field: .clipboardSearch) == .open(plainText: false))
        #expect(command(KeyCode.returnKey, shift: true, field: .clipboardSearch) == .open(plainText: true))
        #expect(command(KeyCode.left, field: .clipboardSearch) == nil)
    }

    @Test func deleteAndCopyLeaveTypedTextAlone() {
        #expect(command(KeyCode.delete, command: true, field: .clipboardSearch, searchIsEmpty: false) == nil)
        #expect(command(KeyCode.delete, command: true, field: .clipboardSearch) == .delete)
        #expect(command(KeyCode.delete, field: .clipboardSearch) == nil)
        #expect(command(0, "c", command: true, field: .clipboardSearch, searchIsEmpty: false) == nil)
        #expect(command(0, "c", command: true, field: .clipboardSearch) == .copy)
    }

    @Test func shortcutsWorkEverywhere() {
        for field in [nil, PanelField.noteBody, .clipEditor, .filesSearch] {
            #expect(command(KeyCode.escape, field: field) == .back)
            #expect(command(0, "2", command: true, field: field) == .show(.files))
            #expect(command(0, "n", command: true, field: field) == .newNote)
            #expect(command(0, "f", command: true, field: field) == .search)
            #expect(command(0, ",", command: true, field: field) == .settings)
        }
    }

    @Test func pinningIsOnlyForNotes() {
        #expect(command(0, "p", command: true, pane: .notes, field: .noteBody) == .pin)
        #expect(command(0, "p", command: true, pane: .clipboard, field: .clipboardSearch) == nil)
    }
}

struct PanelModelTests {
    let folder = TestFolder()
    let settings = AppSettings.forTesting()

    func model() -> PanelModel {
        let clipboard = ClipboardManager(
            settings: settings, pasteboard: NSPasteboard(name: .init("TrayMeTests-" + UUID().uuidString)),
            store: JSONStore(url: folder.url.appendingPathComponent("clipboard.json")),
            folder: ClipFolder(url: folder.folder("data")), legacyImages: nil, frontmostApp: { nil }
        )
        let files = FilesManager(
            settings: settings, store: JSONStore(url: folder.url.appendingPathComponent("files.json")),
            storage: folder.folder("stored"), bookmarks: folder.folder("bookmarks")
        )
        let notes = NotesManager(store: JSONStore(url: folder.url.appendingPathComponent("notes.json")))
        return PanelModel(settings: settings, clipboard: clipboard, files: files, notes: notes)
    }

    @Test func escapeGoesBackOneStepAtATime() {
        let model = model()
        var closed = 0
        model.closePanel = { closed += 1 }
        model.clipboard.addText("Hello")
        model.panelWillShow(pane: .clipboard)
        model.clipboard.searchText = "h"
        model.editClip(model.clipboard.items[0].id)
        let escape = KeyPress(code: KeyCode.escape)
        #expect(model.handle(escape))
        #expect(model.editedClip == nil)
        #expect(model.handle(escape))
        #expect(model.clipboard.searchText.isEmpty)
        #expect(closed == 0)
        #expect(model.handle(escape))
        #expect(closed == 1)
    }

    @Test func enterCopiesAndCloses() {
        let model = model()
        var closed = false
        model.closePanel = { closed = true }
        model.clipboard.addText("First")
        model.clipboard.addText("Second")
        model.panelWillShow(pane: .clipboard)
        #expect(model.handle(KeyPress(code: KeyCode.down)))
        #expect(model.clipboard.item(model.selectedClip)?.content == "First")
        #expect(model.handle(KeyPress(code: KeyCode.returnKey)))
        #expect(closed)
    }

    @Test func deletingSelectsTheNextClipAndCanBeUndone() {
        let model = model()
        for text in ["A", "B", "C"] { model.clipboard.addText(text) }
        model.panelWillShow(pane: .clipboard)
        model.perform(.move(.down))
        model.perform(.delete)
        #expect(model.clipboard.items.map(\.content) == ["C", "A"])
        #expect(model.clipboard.item(model.selectedClip)?.content == "A")
        model.undoLast()
        #expect(model.clipboard.items.map(\.content) == ["C", "B", "A"])
    }

    @Test func copyingInAnotherFormKeepsBoth() async {
        let model = model()
        model.clipboard.addText("b\na")
        model.copyClip(model.clipboard.items[0].id, as: .sortedLines)
        #expect(await eventually { model.clipboard.items.count == 2 })
        #expect(model.clipboard.items.map(\.content) == ["a\nb", "b\na"])
        #expect(model.clipboard.item(model.selectedClip)?.content == "a\nb")
        model.copyClip(model.clipboard.items[0].id, as: .prettyJSON)
        #expect(await eventually { model.toast?.message.contains("can't") == true })
        #expect(model.clipboard.items.count == 2)
    }

    /// After a drop, Space must open Quick Look and not type into the clipboard search.
    @Test func addedFilesTakeTheKeyboard() async {
        let model = model()
        model.show(.clipboard)
        #expect(model.focusRequest.field == .clipboardSearch)
        model.addFiles([folder.file("Plan.txt", "x")])
        #expect(model.pane == .files)
        #expect(model.focusRequest.field == nil)
        #expect(await eventually { model.files.file(model.selectedFile)?.name == "Plan.txt" })
    }

    @Test func skippingAnAppCanBeUndone() {
        let model = model()
        model.skipApp("com.example.chat", name: "Chat")
        #expect(settings.excludedApps.last == "com.example.chat")
        model.undoLast()
        #expect(!settings.excludedApps.contains("com.example.chat"))
    }

    @Test func switchedOffPanesCannotOpen() {
        settings.notesEnabled = false
        let model = model()
        model.show(.notes)
        #expect(model.pane == .clipboard)
        #expect(settings.panes == [.clipboard, .files])
    }
}

struct LayoutTests {
    @Test func thePanelSitsUnderTheMenuBarOfItsScreen() {
        // A second screen to the left, whose menu bar takes 25 points.
        let area = NSRect(x: -1_920, y: 0, width: 1_920, height: 1_055)
        let frame = MainPanel.frame(in: area, width: 0.5, height: 0.4)
        #expect(frame.maxY == 1_055)
        #expect(frame.midX == area.midX)
        #expect(frame.width == 960)
    }

    @Test func windowsOpenOnTheDisplayInUse() {
        let window = NSRect(x: 624, y: 308, width: 480, height: 692)
        let first = NSRect(x: 0, y: 0, width: 1_728, height: 1_083)
        let second = NSRect(x: 1_728, y: 37, width: 1_920, height: 1_049)
        #expect(Windows.origin(for: window, in: first) == window.origin)
        let moved = Windows.origin(for: window, in: second)
        #expect(second.contains(NSRect(origin: moved, size: window.size)))
        #expect(moved.x == second.midX - 240)
    }

    @Test func smallScreensStillFit() {
        let frame = MainPanel.frame(in: NSRect(x: 0, y: 0, width: 400, height: 250), width: 0.5, height: 0.3)
        #expect(frame.width == 400)
        #expect(frame.height == 250)
    }

    @Test func columnsKeepTheirMinimumAndFillTheWidth() {
        let widths = ColumnLayout.widths(total: 1_200, shares: [1, 1, 10], minimum: 240)
        #expect(widths.allSatisfy { $0 >= 239.99 })
        #expect(abs(widths.reduce(0, +) - 1_200) < 0.01)
        let moved = ColumnLayout.moving(divider: 0, by: 900, in: [400, 400, 400], minimum: 240)
        #expect(moved == [560, 240, 400])
    }

    @Test func theTopEdgeWorksOnEveryScreen() {
        let screens = [NSRect(x: 0, y: 0, width: 1_512, height: 982), NSRect(x: 1_512, y: -100, width: 1_920, height: 1_080)]
        #expect(EdgeActivator.isAtTopEdge(NSPoint(x: 700, y: 981), screens: screens))
        #expect(EdgeActivator.isAtTopEdge(NSPoint(x: 2_000, y: 979), screens: screens))
        #expect(!EdgeActivator.isAtTopEdge(NSPoint(x: 700, y: 900), screens: screens))
    }

    @Test func scrollingMustBeClearlyMeant() {
        var gesture = ScrollGesture()
        // #expect can't call a function that changes a value, so it goes through this one.
        func update(_ delta: Double, isAtEdge: Bool = true, at time: Double) -> Bool {
            gesture.update(delta: delta, isAtEdge: isAtEdge, time: time)
        }
        #expect(!update(12, at: 0))
        #expect(update(12, at: 0.1))
        #expect(!update(12, at: 0.2))
        #expect(!update(12, at: 5))
        #expect(!update(100, isAtEdge: false, at: 5.1))
        #expect(!update(-30, at: 5.2))
    }

    @Test func theFileLimitOfVersion1IsLeftBehind() {
        let defaults = MemoryDefaults()
        defaults.set(50, forKey: "filesMaxStorage")
        let settings = AppSettings(defaults: defaults)
        #expect(settings.filesLimit == 500)
        settings.filesLimit = 50
        #expect(AppSettings(defaults: defaults).filesLimit == 50)
    }

    @Test func settingsAreRemembered() {
        let defaults = MemoryDefaults()
        let settings = AppSettings(defaults: defaults)
        var changes = 0
        settings.onChange = { changes += 1 }
        settings.clipboardLimit = 250
        settings.hotkey = Hotkey(keyCode: 49, modifiers: 2_048)
        settings.startPane = .notes
        settings.columnShares = [1, 2, 3]
        #expect(!settings.hasStarted)
        settings.hasStarted = true
        let again = AppSettings(defaults: defaults)
        #expect(again.clipboardLimit == 250)
        #expect(again.hotkey == Hotkey(keyCode: 49, modifiers: 2_048))
        #expect(again.hotkey.displayString == "⌥Space")
        #expect(again.startPane == .notes)
        #expect(again.columnShares == [1, 2, 3])
        #expect(again.hasStarted)
        #expect(changes == 5)
    }
}
