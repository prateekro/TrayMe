import AppKit
import os
import UniformTypeIdentifiers

/// What is dragged into TrayMe, or sent to it from the Services menu.
enum DropContent {
    /// Files that exist already.
    case files
    /// Files that the other app writes when it is asked to: photos, mail attachments, pictures from web pages.
    case promises
    case image
    case text

    static let imageTypes: [NSPasteboard.PasteboardType] =
        [UTType.png, .jpeg, .heic, .gif, .webP, .tiff].map { .init($0.identifier) }
    static let promiseTypes = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    static let fileTypes: [NSPasteboard.PasteboardType] = [.fileURL] + promiseTypes + imageTypes
    static let types: [NSPasteboard.PasteboardType] = fileTypes + [.URL, .string]
    private static let linkTitle = NSPasteboard.PasteboardType("public.url-name")

    static func of(_ pasteboard: NSPasteboard) -> DropContent? {
        if pasteboard.availableType(from: [.fileURL]) != nil { return .files }
        if pasteboard.availableType(from: promiseTypes) != nil { return .promises }
        let text = text(on: pasteboard)
        // Spreadsheets add a picture of the text: the text is what people want.
        // Browsers add the address of a picture: there the picture is.
        if pasteboard.availableType(from: imageTypes) != nil, text.isEmpty || TextClassifier.isLink(text) {
            return .image
        }
        return text.isEmpty ? nil : .text
    }

    /// What should open the panel when it is dragged to the top edge. Links don't, because
    /// rearranging the tabs of a browser window looks the same as dragging a link.
    static func atTopEdge(_ pasteboard: NSPasteboard) -> DropContent? {
        let content = of(pasteboard)
        return content == .text && pasteboard.availableType(from: [.URL]) != nil ? nil : content
    }

    static func text(on pasteboard: NSPasteboard) -> String {
        let text = pasteboard.string(forType: .string) ?? pasteboard.string(forType: .URL) ?? ""
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The name of a dragged link, such as the title of a web page.
    static func title(on pasteboard: NSPasteboard) -> String {
        let title = (pasteboard.string(forType: linkTitle) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return title == text(on: pasteboard) ? "" : title
    }

    static func image(on pasteboard: NSPasteboard) -> Data? {
        pasteboard.availableType(from: imageTypes).flatMap { pasteboard.data(forType: $0) }
    }
}

/// Collects files that another app writes for us.
enum FilePromises {
    private static let queue = OperationQueue()

    private nonisolated struct Tally: Sendable {
        var arrived = 0
        var expected: Int?
        var isDone: Bool { expected.map { arrived >= $0 } ?? false }
    }

    /// Must be called while the drop is handled. The files can arrive much later.
    static func receive(_ receivers: [NSFilePromiseReceiver]) -> AsyncStream<FilesManager.Arrival> {
        let (stream, continuation) = AsyncStream.makeStream(of: FilesManager.Arrival.self)
        let tally = OSAllocatedUnfairLock(initialState: Tally())
        var expected = 0
        for receiver in receivers {
            guard let folder = Transit.makeFolder() else { continue }
            receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { @Sendable url, error in
                if let error { Log.files.error("A promised file didn't arrive: \(error.localizedDescription)") }
                continuation.yield(FilesManager.Arrival(url: url, isComplete: error == nil))
                let isDone = tally.withLock {
                    $0.arrived += 1
                    return $0.isDone
                }
                if isDone { continuation.finish() }
            }
            expected += max(1, receiver.fileNames.count, receiver.fileTypes.count)
        }
        let total = expected
        let isDone = tally.withLock {
            $0.expected = total
            return $0.isDone
        }
        if isDone { continuation.finish() }
        // An app that quits halfway never answers.
        Task {
            try? await Task.sleep(for: .seconds(1_800))
            continuation.finish()
        }
        return stream
    }
}
