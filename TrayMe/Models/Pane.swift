import Foundation

nonisolated enum Pane: String, CaseIterable, Identifiable, Sendable {
    case clipboard, files, notes

    var id: Self { self }

    var title: String {
        switch self {
        case .clipboard: "Clipboard"
        case .files: "Files"
        case .notes: "Notes"
        }
    }

    var symbol: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .files: "tray"
        case .notes: "note.text"
        }
    }
}
