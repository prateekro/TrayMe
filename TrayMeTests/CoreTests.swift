import Foundation
import Testing
@testable import TrayMe

struct JSONStoreTests {
    let folder = TestFolder()
    var file: URL { folder.url.appendingPathComponent("notes.json") }

    @Test func savesAndLoads() {
        let store = JSONStore<[String]>(url: file)
        store.save(["a", "b"])
        store.flush()
        guard case .value(let value) = JSONStore<[String]>(url: file).load() else { return #expect(Bool(false)) }
        #expect(value == ["a", "b"])
    }

    @Test func aMissingFileIsNotAProblem() {
        guard case .missing = JSONStore<[String]>(url: file).load() else { return #expect(Bool(false)) }
    }

    @Test func onlyTheNewestValueIsWritten() async {
        let store = JSONStore<[Int]>(url: file, interval: 0.05)
        for number in 0..<500 { store.save([number]) }
        store.flush()
        guard case .value(let value) = JSONStore<[Int]>(url: file).load() else { return #expect(Bool(false)) }
        #expect(value == [499])
    }

    @Test func anUnreadableFileIsKeptAndNeverOverwritten() throws {
        _ = folder.file("notes.json", "not json at all")
        let store = JSONStore<[String]>(url: file)
        guard case .unreadable(let copy) = store.load() else { return #expect(Bool(false)) }
        store.save(["new"])
        store.flush()
        let kept = try #require(copy)
        #expect(try String(contentsOf: kept, encoding: .utf8) == "not json at all")
    }

    @Test func aDamagedFileFallsBackToTheBackup() {
        let first = JSONStore<[String]>(url: file)
        first.save(["good"])
        first.flush()
        let second = JSONStore<[String]>(url: file)
        _ = second.load()
        second.flush()
        _ = folder.file("notes.json", "{ half a fi")
        guard case .recovered(let value, let copy) = JSONStore<[String]>(url: file).load() else {
            return #expect(Bool(false))
        }
        #expect(value == ["good"])
        #expect(copy != nil)
    }

    @Test func savingDoesNotBlockTheCaller() {
        let store = JSONStore<[String]>(url: file)
        let big = Array(repeating: String(repeating: "x", count: 1_000_000), count: 50)
        let time = ContinuousClock().measure { store.save(big) }
        #expect(time < .milliseconds(50))
        store.flush()
    }
}

struct TextClassifierTests {
    @Test(arguments: [
        "Please let me know if Tuesday works", "We booked a first class ticket", "Important import duties apply",
        "Meet at the pub at 6", "I'll let you decide", "import duties apply to all of these goods",
        "Update the plan and set the date", "Total = $45.20 (incl. tax)", "# Shopping\n- milk\n- eggs",
        "Meeting at 5:30 -> room 4", "for example, see section (4): it is fine",
        "Dear team,\n\nWe will (finally) ship v2.0 on Monday; more soon.\n\nThanks"
    ])
    func proseIsText(_ text: String) {
        #expect(TextClassifier.kind(of: text) == .text)
    }

    @Test(arguments: [
        "SELECT * FROM users WHERE id=1;", "for i in range(10): print(i)", "<div>hello</div>",
        "git commit -m 'fix'", "npm install react", "let x = 5", "const a = b => a + b;",
        "func foo(_ a: Int) -> Bool {\n return true\n}", "def f(x):\n    return x", "import SwiftUI",
        "from os import path", "{\"a\": 1}", "#!/bin/bash\necho hi", "class Foo: Bar {"
    ])
    func codeIsCode(_ text: String) {
        #expect(TextClassifier.kind(of: text) == .code)
    }

    @Test func links() {
        #expect(TextClassifier.kind(of: "https://example.com/a?b=c") == .url)
        #expect(TextClassifier.kind(of: "  www.apple.com\n") == .url)
        #expect(TextClassifier.kind(of: "See https://example.com") == .text)
        #expect(TextClassifier.kind(of: "me@example.com") == .text)
    }

    @Test func longTextIsFast() {
        let text = String(repeating: "word another word, ", count: 50_000)
        #expect(ContinuousClock().measure { _ = TextClassifier.kind(of: text) } < .milliseconds(500))
    }
}

struct SecretDetectorTests {
    @Test(arguments: [
        "-----BEGIN RSA PRIVATE KEY-----\nMIIE", "AKIAIOSFODNN7EXAMPLE",
        "ghp_" + String(repeating: "a1B2", count: 9), "password: hunter2222",
        "postgres://admin:s3cret@db.example.com/app", "4111 1111 1111 1111", "378282246310005"
    ])
    func findsSecrets(_ text: String) {
        #expect(SecretDetector.containsSecret(text))
    }

    @Test(arguments: [
        "4111 1111 1111 1112", "1234567890123", "2024-01-15 12:30", "192.168.1.1", "123-45-6789",
        "d41d8cd98f00b204e9800998ecf8427e", "The password policy changed last week",
        "https://example.com/reset", "+1 425 555 0100", "0000 0000 0000 0000"
    ])
    func leavesOrdinaryTextAlone(_ text: String) {
        #expect(!SecretDetector.containsSecret(text))
    }
}

struct MarkdownTests {
    @Test func blocks() {
        let source = """
        # Title
        Some text
        over two lines

        - one
          - nested
        1. first
        - [ ] open
        - [x] done
        > quote
        ---
        ```
        # not a heading
        ```
        """
        #expect(Markdown.blocks(in: source) == [
            .heading(level: 1, text: "Title"),
            .paragraph("Some text\nover two lines"),
            .bullet(indent: 0, text: "one"),
            .bullet(indent: 1, text: "nested"),
            .numbered(indent: 0, number: "1", text: "first"),
            .task(indent: 0, isDone: false, text: "open"),
            .task(indent: 0, isDone: true, text: "done"),
            .quote("quote"),
            .divider,
            .code("# not a heading")
        ])
    }

    @Test func thingsThatOnlyLookLikeMarkdown() {
        #expect(Markdown.blocks(in: "#hashtag") == [.paragraph("#hashtag")])
        #expect(Markdown.blocks(in: "2024 was good") == [.paragraph("2024 was good")])
        #expect(Markdown.blocks(in: "-5 degrees") == [.paragraph("-5 degrees")])
        #expect(Markdown.blocks(in: "```\nopen") == [.code("open")])
        #expect(Markdown.blocks(in: "").isEmpty)
    }
}
