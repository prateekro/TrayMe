import Foundation
import Testing
@testable import TrayMe

struct TextToolsTests {
    // MARK: Copy As

    @Test func names() {
        for name in ["user account id", "userAccountId", "user_account-id"] {
            #expect(TextTransform.camelCase.apply(to: name) == "userAccountId")
            #expect(TextTransform.snakeCase.apply(to: name) == "user_account_id")
            #expect(TextTransform.kebabCase.apply(to: name) == "user-account-id")
        }
    }

    @Test func lines() {
        let list = "pear\n apple \n\npear\nItem 10\nItem 9"
        #expect(TextTransform.sortedLines.apply(to: list) == "apple\nItem 9\nItem 10\npear\npear")
        #expect(TextTransform.uniqueLines.apply(to: "a\nb\na\n\nb") == "a\nb\n")
        #expect(TextTransform.oneLine.apply(to: "One\r\ntwo\n\n three ") == "One two three")
        #expect(TextTransform.bullets.apply(to: "One\n- two") == "- One\n- two")
        #expect(TextTransform.tidy.apply(to: "  a   b \n\n\n\nc\t\td  ") == "a b\n\nc d")
    }

    /// Keys stay in order and numbers stay exact.
    @Test func json() {
        let compact = #"{"b":1.10,"a":[1,{"x":"a: {b}, \"c\""}],"e":{},"n":12345678901234567890}"#
        let pretty = TextTransform.prettyJSON.apply(to: compact)
        #expect(pretty?.hasPrefix("{\n  \"b\": 1.10,\n  \"a\": [\n    1,\n    {\n      \"x\": ") == true)
        #expect(pretty?.contains("\"e\": {},\n  \"n\": 12345678901234567890\n}") == true)
        #expect(TextTransform.compactJSON.apply(to: pretty ?? "") == compact)
        #expect(TextTransform.prettyJSON.apply(to: "{not json}") == nil)
    }

    @Test func encoding() {
        let text = "a b&c=é/1"
        let url = TextTransform.urlEncoded.apply(to: text)
        #expect(url == "a%20b%26c%3D%C3%A9%2F1")
        #expect(TextTransform.urlDecoded.apply(to: url ?? "") == text)
        let base64 = TextTransform.base64Encoded.apply(to: text)
        #expect(TextTransform.base64Decoded.apply(to: base64 ?? "") == text)
        #expect(TextTransform.base64Decoded.apply(to: "Passport") == nil)
    }

    @Test func markdownBecomesPlainText() {
        let source = "# Title\nSome **bold** text with a [link](https://example.com).\n\n- One\n  - Two\n- [x] Three\n\n`code`"
        #expect(TextTransform.withoutMarkdown.apply(to: source)
            == "Title\n\nSome bold text with a link (https://example.com).\n\n- One\n  - Two\n- Three\n\ncode")
    }

    @Test func onlyFormsThatFitAreOffered() {
        let word = Set(TextTransform.groups(for: "Hello").joined())
        #expect(word == [.uppercase, .lowercase, .titleCase, .urlEncoded, .base64Encoded])
        let json = Set(TextTransform.groups(for: "{\"a\": 1}").joined())
        #expect(json.isSuperset(of: [.prettyJSON, .compactJSON]))
        #expect(Set(TextTransform.groups(for: "first name").joined()).contains(.snakeCase))
        #expect(Set(TextTransform.groups(for: "b\na").joined()).contains(.sortedLines))
        #expect(TextTransform.groups(for: " \n ").isEmpty)
    }

    // MARK: Contacts

    @Test func contacts() {
        #expect(TextClassifier.contact(in: " anna@example.com ") == .email)
        #expect(TextClassifier.contact(in: "+1 (425) 555-0123") == .phone)
        #expect(TextClassifier.contact(in: "1 Infinite Loop, Cupertino, CA 95014") == .address)
        for text in ["Hello", "4255550123", "192.168.1.1", "2026-12-22", "https://example.com/1",
                     "Write to anna@example.com", "3.14159265", "12:30"] {
            #expect(TextClassifier.contact(in: text) == nil)
        }
    }

    // MARK: Searching

    let now = Date(timeIntervalSince1970: 1_790_000_000)

    func finds(_ query: String, _ item: ClipboardItem) -> Bool {
        ClipQuery(query, appNames: ["com.apple.Safari": "Safari", "com.google.Chrome": "Google Chrome"], now: now)
            .matches(item)
    }

    @Test func wordsCanBeInAnyOrder() {
        let item = ClipboardItem(content: "Invoice for the kitchen, March", date: now)
        #expect(finds("march invoice", item))
        #expect(finds("KITCHEN", item))
        #expect(!finds("invoice april", item))
    }

    @Test func wordsThatDescribeAClip() {
        let yesterday = Calendar.current.startOfDay(for: now).addingTimeInterval(-3_600)
        let link = ClipboardItem(content: "https://example.com/menu", type: .url, date: yesterday, source: "com.apple.Safari")
        let image = ClipboardItem(content: "Image (10×10)", type: .image, date: now, source: "com.google.Chrome")
        #expect(finds("links", link) && !finds("links", image))
        #expect(finds("yesterday", link) && !finds("today", link) && finds("today", image))
        #expect(finds("links yesterday menu", link) && !finds("links yesterday recipe", link))
        #expect(finds("last week", link) && !finds("last hour", link) && finds("images last hour", image))
        #expect(finds("from safari", link) && finds("from Saf", link) && !finds("from safari", image))
        #expect(finds("images from chrome", image))
        #expect(finds("emails", ClipboardItem(content: "anna@example.com", date: now)))
    }

    /// A word with a special meaning still finds clips that contain it.
    @Test func describingWordsAlsoMatchText() {
        let note = ClipboardItem(content: "Letter from Anna: photos today", date: now.addingTimeInterval(-900_000))
        for query in ["today", "photos", "from anna", "letter from"] { #expect(finds(query, note)) }
    }

    @Test func protectedClipsAreNeverFound() {
        let secret = ClipboardItem(content: "4111 1111 1111 1111", date: now, isSecret: true, source: "com.apple.Safari")
        for query in ["4111", "today", "from safari"] { #expect(!finds(query, secret)) }
    }

    // MARK: Exporting

    @Test func exporting() throws {
        let item = ClipboardItem(content: "He said \"hi\",\nthen left", date: Date(timeIntervalSince1970: 0), isFavorite: true)
        let entry = ClipExport.entry(item, app: "Safari")
        let csv = String(decoding: try ClipExport.data([entry], as: .csv), as: UTF8.self)
        #expect(csv.hasSuffix("""
        "1970-01-01T00:00:00Z","text","Safari","yes","He said ""hi"",\nthen left"\r\n
        """))
        let json = try JSONSerialization.jsonObject(with: ClipExport.data([entry], as: .json)) as? [[String: Any]]
        #expect(json?.first?["text"] as? String == item.content)
        #expect(json?.first?["app"] as? String == "Safari")
        let image = ClipboardItem(content: "Image (1×1)", type: .image, recognizedText: "Menu")
        #expect(ClipExport.entry(image, app: nil).text == "Menu")
    }
}
