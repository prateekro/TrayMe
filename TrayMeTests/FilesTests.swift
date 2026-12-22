import Foundation
import Testing
@testable import TrayMe

struct FilesTests {
    let folder = TestFolder()
    let settings = AppSettings.forTesting()

    func manager() -> FilesManager {
        FilesManager(
            settings: settings, store: JSONStore(url: folder.url.appendingPathComponent("files.json")),
            storage: folder.folder("stored"), bookmarks: folder.folder("bookmarks")
        )
    }

    @Test func sameNameFromTwoFoldersIsAllowed() async {
        let files = manager()
        let outcome = await files.add([folder.file("a/Plan.txt", "1"), folder.file("b/Plan.txt", "2")])
        #expect(outcome == .init(added: 2))
        #expect(files.files.map(\.name) == ["Plan.txt", "Plan.txt"])
    }

    @Test func theSameFileIsAddedOnce() async {
        let files = manager()
        let file = folder.file("Plan.txt", "1")
        _ = await files.add([file])
        let outcome = await files.add([file])
        #expect(outcome == .init(duplicates: 1))
        #expect(files.files.count == 1)
    }

    @Test func copiesGetTheirOwnNames() async {
        settings.copiesFiles = true
        let files = manager()
        _ = await files.add([folder.file("a/Plan.txt", "1"), folder.file("b/Plan.txt", "2")])
        #expect(files.files.map(\.name) == ["Plan.txt", "Plan 2.txt"])
        #expect(files.files.allSatisfy { files.isCopy($0) })
        let again = await files.add([folder.file("c/Plan.txt", "1")])
        #expect(again.duplicates == 1)
    }

    @Test func aFullShelfNeverPushesFilesOut() async {
        settings.filesLimit = 10
        let files = manager()
        _ = await files.add((0..<8).map { folder.file("\($0).txt") })
        let outcome = await files.add((10..<15).map { folder.file("\($0).txt") })
        #expect(outcome == .init(added: 2, overLimit: 3))
        #expect(files.files.count == 10)
        #expect(files.files.contains { $0.name == "0.txt" })
        #expect(PanelModel.message(for: outcome, limit: 10) == "The shelf is full (10). 3 files not added.")
    }

    @Test func hundredsOfFilesKeepTheirOrder() async {
        settings.filesLimit = 1000
        let files = manager()
        _ = await files.add([folder.file("Old.txt")])
        let urls = (0..<400).map { folder.file("many/\($0).txt", "\($0)") }
        var first: FileItem.ID?
        let outcome = await files.add(urls + urls.prefix(5)) { first = $0 }
        #expect(outcome == .init(added: 400, duplicates: 5))
        #expect(files.files.map(\.name) == (0..<400).map { "\($0).txt" } + ["Old.txt"])
        #expect(files.files.first?.id == first)
        #expect(files.isWorking == false)
    }

    @Test func twoDropsAtOnceDoNotDoubleFiles() async {
        settings.filesLimit = 12
        let files = manager()
        let urls = (0..<10).map { folder.file("\($0).txt") }
        async let one = files.add(urls)
        async let two = files.add(urls + [folder.file("a.txt"), folder.file("b.txt"), folder.file("c.txt")])
        let added = await one.added + two.added
        #expect(added == files.files.count)
        #expect(Set(files.files.map(\.url.path)).count == files.files.count)
        #expect(files.files.count <= 12)
    }

    @Test func removingACopyCanBeUndoneUntilItIsFinal() async {
        settings.copiesFiles = true
        let files = manager()
        _ = await files.add([folder.file("Plan.txt", "1"), folder.file("Other.txt", "2")])
        let plan = files.files.first { $0.name == "Plan.txt" }!
        let order = files.files.map(\.id)
        let undo = files.remove(plan.id)
        #expect(files.files.count == 1)
        #expect(FileManager.default.fileExists(atPath: plan.url.path))
        undo?()
        #expect(files.files.map(\.id) == order)
        files.remove(plan.id)
        files.flush()
        #expect(!FileManager.default.fileExists(atPath: plan.url.path))
    }

    @Test func removingALinkLeavesTheOriginal() async {
        let files = manager()
        let original = folder.file("Plan.txt", "1")
        _ = await files.add([original])
        files.clear(.everything)
        files.flush()
        #expect(files.files.isEmpty)
        #expect(FileManager.default.fileExists(atPath: original.path))
    }

    @Test func aWhitePageKeepsAnEdge() {
        let page = ImageFiles.preview(TestImage.solid(400, 200), maxPixels: 100)
        #expect(page.width == 100 && page.height == 50)
        #expect(TestImage.pixel(page, 50, 25) == [255, 255, 255])
        #expect(TestImage.pixel(page, 50, 0)[0] < 220)
        #expect(TestImage.pixel(page, 0, 25)[0] < 220)
    }

    @Test func missingFilesAreNoticed() async {
        let files = manager()
        let original = folder.file("Plan.txt", "1")
        _ = await files.add([original])
        try? FileManager.default.removeItem(at: original)
        await files.refresh()
        #expect(files.files.first?.isMissing == true)
        _ = folder.file("Plan.txt", "1")
        await files.refresh()
        #expect(files.files.first?.isMissing == false)
    }

    @Test func filesAreFoundAgainAfterARestart() async {
        let first = manager()
        _ = await first.add([folder.file("Plan.txt", "1")])
        first.flush()
        let second = manager()
        await second.restoreAccess()
        #expect(second.files.map(\.name) == ["Plan.txt"])
        #expect(second.files.first?.isMissing == false)
    }

    @Test func filesFromVersion1Load() {
        let original = folder.file("Old.txt", "1")
        _ = folder.file("files.json", """
        [{"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","url":"\(original.absoluteString)","name":"Old.txt",
          "fileType":"txt","size":1,"addedDate":"2025-11-18T10:00:00Z"}]
        """)
        #expect(manager().files.map(\.name) == ["Old.txt"])
    }
}
