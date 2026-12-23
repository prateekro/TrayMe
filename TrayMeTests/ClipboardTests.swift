import AppKit
import Foundation
import Testing
@testable import TrayMe

struct ClipboardTests {
    let folder = TestFolder()
    let settings = AppSettings.forTesting()
    let pasteboard = NSPasteboard(name: .init("TrayMeTests-" + UUID().uuidString))

    func manager(frontmost: String? = "com.example.editor",
                 access: (() -> NSPasteboard.AccessBehavior)? = nil) -> ClipboardManager {
        ClipboardManager(
            settings: settings, pasteboard: pasteboard,
            store: JSONStore(url: folder.url.appendingPathComponent("clipboard.json")),
            folder: ClipFolder(url: folder.folder("data")), legacyImages: folder.folder("legacy"),
            frontmostApp: { frontmost }, access: access
        )
    }

    func copy(_ text: String, markers: [String] = []) {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        for marker in markers { item.setString("", forType: .init(marker)) }
        pasteboard.writeObjects([item])
    }

    func copy(_ image: CGImage, text: String? = nil) {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(TestImage.png(image), forType: .png)
        if let text { item.setString(text, forType: .string) }
        pasteboard.writeObjects([item])
    }

    // MARK: Permission

    @Test(arguments: [NSPasteboard.AccessBehavior.ask, .alwaysDeny])
    func readsNothingWhenMacOSWouldAskOrRefuse(_ behavior: NSPasteboard.AccessBehavior) {
        var access = NSPasteboard.AccessBehavior.alwaysAllow
        let clipboard = manager(access: { access })
        copy("Before")
        clipboard.checkForChanges()
        access = behavior
        copy("After")
        clipboard.checkForChanges()
        #expect(clipboard.items.map(\.content) == ["Before"])
        #expect(clipboard.needsPermission)

        // Allowed in System Settings. What was copied in between stays unread.
        access = .alwaysAllow
        clipboard.checkAccess()
        #expect(!clipboard.needsPermission)
        clipboard.checkForChanges()
        #expect(clipboard.items.map(\.content) == ["Before"])
        copy("Allowed")
        clipboard.checkForChanges()
        #expect(clipboard.items.map(\.content) == ["Allowed", "Before"])
    }

    @Test func theFirstQuestionIsAskedOnlyOnce() {
        // macOS moves an app from "default" to "ask" as soon as it has asked once.
        var answers: [NSPasteboard.AccessBehavior] = [.default]
        let clipboard = manager(access: { answers.isEmpty ? .ask : answers.removeFirst() })
        copy("One")
        clipboard.checkForChanges()
        #expect(clipboard.items.map(\.content) == ["One"])
        #expect(clipboard.needsPermission)
        copy("Two")
        clipboard.checkForChanges()
        #expect(clipboard.items.map(\.content) == ["One"])
    }

    // MARK: Dragging and sharing

    @Test func aDraggedTextKeepsItsFormatting() async {
        let clipboard = manager()
        let id = clipboard.addText("Hello", rtf: Data("rtf".utf8))!
        #expect(await eventually { FileManager.default.fileExists(atPath: folder.url.appendingPathComponent("data/\(id.uuidString).rtf").path) })
        let item = clipboard.dragObjects(clipboard.item(id)!).first as? NSPasteboardItem
        #expect(item?.string(forType: .string) == "Hello")
        #expect(item?.data(forType: .rtf) == Data("rtf".utf8))
        #expect(item?.string(forType: .URL) == nil)
    }

    @Test func aDraggedLinkIsAlsoAnAddress() {
        let clipboard = manager()
        let id = clipboard.addText("https://example.com/a")!
        let item = clipboard.dragObjects(clipboard.item(id)!).first as? NSPasteboardItem
        #expect(item?.string(forType: .URL) == "https://example.com/a")
        #expect(clipboard.shareItems(clipboard.item(id)!).first as? URL == URL(string: "https://example.com/a"))
    }

    @Test func aDraggedPictureIsAFileWithAReadableName() async {
        let clipboard = manager()
        let png = TestImage.png(TestImage.solid(6, 6))
        await clipboard.addImage(png).value
        let url = clipboard.dragObjects(clipboard.items[0]).first as? NSURL as URL?
        #expect(url?.lastPathComponent.hasPrefix("Image 20") == true)
        #expect(url?.pathExtension == "png")
        #expect(url.flatMap { try? Data(contentsOf: $0) } == png)
        #expect(clipboard.shareItems(clipboard.items[0]).first as? URL == url)
    }

    @Test func protectedClipsAreNotShared() {
        let clipboard = manager()
        let id = clipboard.addText("4111 1111 1111 1111")!
        #expect(clipboard.item(id)?.isSecret == true)
        #expect(clipboard.shareItems(clipboard.item(id)!).isEmpty)
        let dragged = clipboard.dragObjects(clipboard.item(id)!).first as? NSPasteboardItem
        #expect(dragged?.types.contains(.init(ClipboardManager.Marker.concealed)) == true)
    }

    // MARK: Recording

    @Test func recordsTextOnce() {
        let clipboard = manager()
        copy("Hello")
        clipboard.checkForChanges()
        clipboard.checkForChanges()
        #expect(clipboard.items.map(\.content) == ["Hello"])
    }

    @Test func copyingAnOldClipAgainMovesItToTheTop() {
        let clipboard = manager()
        for text in ["One", "Two", "One"] {
            copy(text)
            clipboard.checkForChanges()
        }
        #expect(clipboard.items.map(\.content) == ["One", "Two"])
    }

    @Test(arguments: [
        ClipboardManager.Marker.concealed, ClipboardManager.Marker.transient, ClipboardManager.Marker.autoGenerated
    ])
    func skipsMarkedContent(_ marker: String) {
        let clipboard = manager()
        copy("Private", markers: [marker])
        clipboard.checkForChanges()
        #expect(clipboard.items.isEmpty)
    }

    @Test func skipsPasswordApps() {
        let clipboard = manager(frontmost: "com.1password.1password")
        copy("hunter2")
        clipboard.checkForChanges()
        #expect(clipboard.items.isEmpty)
        settings.skipsPasswordApps = false
        copy("allowed")
        clipboard.checkForChanges()
        #expect(clipboard.items.count == 1)
    }

    @Test func whatWasCopiedWhilePausedStaysPrivate() {
        let clipboard = manager()
        settings.clipboardEnabled = false
        clipboard.applySettings()
        copy("Copied while paused")
        settings.clipboardEnabled = true
        clipboard.applySettings()
        clipboard.checkForChanges()
        #expect(clipboard.items.isEmpty)
        settings.clipboardEnabled = false
        clipboard.applySettings()
    }

    @Test func ourOwnCopiesAreNotRecorded() {
        let clipboard = manager()
        copy("Text")
        clipboard.checkForChanges()
        clipboard.copyText("From the app")
        clipboard.checkForChanges()
        #expect(clipboard.items.count == 1)
    }

    @Test func spreadsheetsAreRecordedAsText() {
        let clipboard = manager()
        copy(TestImage.solid(20, 10), text: "A1\tB1\n1\t2")
        clipboard.checkForChanges()
        #expect(clipboard.items.map(\.type) == [.text])
    }

    @Test func filesAreRecordedAsFiles() {
        let clipboard = manager()
        let file = folder.file("Plan.txt", "x")
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])
        clipboard.checkForChanges()
        #expect(clipboard.items.first?.type == .file)
        #expect(clipboard.items.first?.summary == "Plan.txt")
        #expect(clipboard.items.first?.fileURLs.first?.lastPathComponent == "Plan.txt")
    }

    // MARK: Images

    @Test func differentImagesOfTheSameSizeAreBothKept() async {
        let clipboard = manager()
        await clipboard.addImage(TestImage.png(TestImage.solid(20, 10, (255, 0, 0)))).value
        await clipboard.addImage(TestImage.png(TestImage.solid(20, 10, (0, 0, 255)))).value
        #expect(clipboard.items.count == 2)
    }

    @Test func theSameImageIsKeptOnce() async {
        let clipboard = manager()
        let png = TestImage.png(TestImage.solid(20, 10, (255, 0, 0)))
        await clipboard.addImage(png).value
        await clipboard.addImage(png).value
        #expect(clipboard.items.count == 1)
        #expect(clipboard.items.first?.content == "Image (20×10)")
    }

    @Test func anImageSurvivesDeleteAndUndo() async {
        let clipboard = manager()
        await clipboard.addImage(TestImage.png(TestImage.solid(20, 10))).value
        let id = clipboard.items[0].id
        let undo = clipboard.delete(id)
        #expect(clipboard.items.isEmpty)
        undo?()
        #expect(clipboard.copy(id))
        #expect(pasteboard.data(forType: .png) != nil)
        #expect(pasteboard.data(forType: .tiff) != nil)
    }

    @Test func imagesFromVersion1AreMovedOutOfTheCache() async {
        let id = "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"
        let legacy = folder.folder("legacy").appendingPathComponent(id + ".png")
        try? TestImage.png(TestImage.solid(8, 8)).write(to: legacy)
        _ = folder.file("clipboard.json", """
        [{"id":"A621E1F8-C36C-495A-93FC-0C247A3E6E5F","content":"Text","timestamp":"2025-11-19T10:00:00Z",
          "isFavorite":false,"type":"text"},
         {"id":"\(id)","content":"Image (8×8)","timestamp":"2025-11-18T10:00:00Z","isFavorite":true,"type":"image"}]
        """)
        let clipboard = manager()
        #expect(clipboard.items.map(\.content) == ["Text", "Image (8×8)"])
        #expect(clipboard.items.last?.isFavorite == true)
        #expect(FileManager.default.fileExists(atPath: clipboard.imageURL(UUID(uuidString: id)!).path))
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
    }

    // MARK: Keeping

    @Test func favoritesAreNeverTrimmed() {
        let clipboard = manager()
        settings.clipboardLimit = 10
        clipboard.addText("Favorite")
        clipboard.toggleFavorite(clipboard.items[0].id)
        for number in 0..<30 { clipboard.addText("Clip number \(number)") }
        #expect(clipboard.items.count == 11)
        #expect(clipboard.items.contains { $0.content == "Favorite" })
        clipboard.clear()
        #expect(clipboard.items.map(\.content) == ["Favorite"])
    }

    @Test func editingKeepsTheFavorite() {
        let clipboard = manager()
        clipboard.addText("Before")
        let id = clipboard.items[0].id
        clipboard.toggleFavorite(id)
        clipboard.edit(id, content: "After")
        #expect(clipboard.items[0].isFavorite)
        #expect(clipboard.items[0].content == "After")
        clipboard.copy(id)
        #expect(pasteboard.string(forType: .string) == "After")
    }

    @Test func clipsAreSaved() {
        let clipboard = manager()
        clipboard.addText("Saved")
        clipboard.flush()
        #expect(manager().items.map(\.content) == ["Saved"])
    }

    /// Saved dates have whole seconds, so after a restart many clips share one.
    @Test func undoKeepsTheOrderAfterARestart() {
        let first = manager()
        for number in 0..<20 { first.addText("Clip \(number)") }
        first.flush()
        let clipboard = manager()
        let order = clipboard.items.map(\.content)
        #expect(order == first.items.map(\.content))
        let undo = clipboard.delete(clipboard.items[7].id)
        clipboard.addText("Newer")
        undo?()
        #expect(clipboard.items.map(\.content) == ["Newer"] + order)
    }

    @Test func protectedClipsNeverReachTheDisk() throws {
        let clipboard = manager()
        clipboard.addText("4111 1111 1111 1111")
        clipboard.addText("Ordinary")
        clipboard.flush()
        #expect(clipboard.items.last?.isSecret == true)
        #expect(clipboard.items.last?.summary.contains("4111") == false)
        let saved = try String(contentsOf: folder.url.appendingPathComponent("clipboard.json"), encoding: .utf8)
        #expect(!saved.contains("4111"))
        #expect(saved.contains("Ordinary"))
        clipboard.copy(clipboard.items[1].id)
        #expect(pasteboard.types?.contains(.init(ClipboardManager.Marker.concealed)) == true)
    }

    // MARK: Pasting back

    @Test func formattingIsKeptUnlessPlainTextIsAskedFor() async throws {
        let clipboard = manager()
        let rtf = try NSAttributedString(string: "Bold", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
            .data(from: NSRange(location: 0, length: 4), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        clipboard.addText("Bold", rtf: rtf)
        let id = clipboard.items[0].id
        #expect(await eventually {
            clipboard.copy(id)
            return pasteboard.data(forType: .rtf) == rtf
        })
        clipboard.copy(id, plainText: true)
        #expect(pasteboard.data(forType: .rtf) == nil)
        #expect(pasteboard.string(forType: .string) == "Bold")
    }

    @Test func aMissingImageLeavesTheClipboardAlone() async {
        let clipboard = manager()
        await clipboard.addImage(TestImage.png(TestImage.solid(20, 10))).value
        let id = clipboard.items[0].id
        try? FileManager.default.removeItem(at: clipboard.imageURL(id))
        copy("Still here")
        #expect(!clipboard.copy(id))
        #expect(pasteboard.string(forType: .string) == "Still here")
    }

    // MARK: Search

    @Test func searchFindsTextAndFavorites() async {
        let clipboard = manager()
        for text in ["Café menu", "Train ticket", "cafe address"] { clipboard.addText(text) }
        clipboard.searchText = "cafe"
        #expect(await eventually { clipboard.visibleItems.count == 2 })
        clipboard.toggleFavorite(clipboard.visibleItems[0].id)
        clipboard.showsFavoritesOnly = true
        #expect(clipboard.visibleItems.count == 1)
        clipboard.searchText = ""
        clipboard.showsFavoritesOnly = false
        #expect(clipboard.visibleItems.count == 3)
    }

    @Test func textInImagesIsFound() async {
        let clipboard = manager()
        let image = EditorRenderer.flatten(EditorDocument(image: TestImage.solid(800, 200), marks: [
            ImageMark(shape: .text("Invoice 2047"), points: [CGPoint(x: 0.05, y: 0.2)], color: .black, size: 12)
        ]))!
        await clipboard.addImage(TestImage.png(image)).value
        #expect(await eventually(20) { clipboard.items.first?.recognizedText != nil })
        #expect(clipboard.items.first?.recognizedText?.contains("2047") == true)
        clipboard.searchText = "invoice"
        #expect(await eventually { clipboard.visibleItems.count == 1 })
    }

    @Test func aFullHistoryStaysFast() {
        let clipboard = manager()
        settings.clipboardLimit = 500
        let page = String(repeating: "Some ordinary words on a page. ", count: 300)
        for number in 0..<500 { clipboard.addText("\(number) " + page) }
        let time = ContinuousClock().measure {
            clipboard.searchText = "nothing like this"
            _ = clipboard.visibleItems
            clipboard.addText("One more")
        }
        #expect(time < .milliseconds(100))
        clipboard.flush()
    }

    // MARK: Where clips come from

    @Test func theSourceAppIsRemembered() {
        let clipboard = manager(frontmost: "com.apple.finder")
        copy("Hello")
        clipboard.checkForChanges()
        clipboard.flush()
        #expect(manager().items.first?.source == "com.apple.finder")
        let other = manager(frontmost: "com.apple.Safari")
        copy("Hello")
        other.checkForChanges()
        #expect(other.items.map(\.source) == ["com.apple.Safari"])
    }

    @Test func exportsLeaveOutProtectedClips() {
        let clipboard = manager()
        clipboard.addText("4111 1111 1111 1111")
        clipboard.addText("Ordinary", source: "com.apple.finder")
        #expect(clipboard.exportEntries.map(\.text) == ["Ordinary"])
        #expect(clipboard.exportEntries.first?.app == "Finder")
    }
}
