import AppKit

/// Everything in the panel that can hold the keyboard.
nonisolated enum PanelField: Hashable, Sendable {
    case clipboardSearch, filesSearch, notesSearch
    case clipEditor, noteTitle, noteBody

    var pane: Pane {
        switch self {
        case .clipboardSearch, .clipEditor: .clipboard
        case .filesSearch: .files
        case .notesSearch, .noteTitle, .noteBody: .notes
        }
    }

    var isSearch: Bool {
        switch self {
        case .clipboardSearch, .filesSearch, .notesSearch: true
        case .clipEditor, .noteTitle, .noteBody: false
        }
    }
}

nonisolated struct KeyPress: Equatable, Sendable {
    var code: UInt16
    var characters = ""
    var command = false
    var shift = false
    var option = false
    var control = false
}

extension KeyPress {
    init(_ event: NSEvent) {
        let flags = event.modifierFlags
        self.init(
            code: event.keyCode, characters: event.charactersIgnoringModifiers?.lowercased() ?? "",
            command: flags.contains(.command), shift: flags.contains(.shift),
            option: flags.contains(.option), control: flags.contains(.control)
        )
    }
}

/// What a key does in the panel. A pure function, so every rule can be tested.
nonisolated enum PanelCommand: Equatable, Sendable {
    nonisolated enum Direction: Sendable { case up, down, left, right }

    case back, close, settings, newNote, search
    case show(Pane)
    case move(Direction)
    /// Selects one more file in that direction.
    case extend(Direction)
    case selectAll
    case open(plainText: Bool)
    case copy, paste, delete, favorite, edit, quickLook, pin

    /// Returns nil when the key belongs to the text field or editor that has the keyboard.
    static func forKey(_ key: KeyPress, pane: Pane, field: PanelField?, searchIsEmpty: Bool) -> PanelCommand? {
        guard !key.control, !key.option else { return nil }

        if key.code == KeyCode.escape { return key.command || key.shift ? nil : .back }
        if key.command, !key.shift {
            switch key.characters {
            case "1": return .show(.clipboard)
            case "2": return .show(.files)
            case "3": return .show(.notes)
            case "f": return .search
            case "n": return .newNote
            case "w": return .close
            case ",": return .settings
            case "p" where pane == .notes: return .pin
            default: break
            }
        }

        // The rest acts on the selected clip or file, so not while something is being written.
        guard pane != .notes, field?.isSearch ?? true else { return nil }
        let isTyping = field != nil && !searchIsEmpty
        if key.command {
            guard !key.shift else { return nil }
            if key.code == KeyCode.delete { return isTyping ? nil : .delete }
            switch key.characters {
            case "c": return isTyping ? nil : .copy
            case "d": return pane == .clipboard ? .favorite : nil
            case "e": return pane == .clipboard ? .edit : nil
            case "v": return pane == .files && field == nil ? .paste : nil
            case "a": return pane == .files && field == nil ? .selectAll : nil
            default: return nil
            }
        }
        if key.shift, pane == .files, field == nil {
            switch key.code {
            case KeyCode.up: return .extend(.up)
            case KeyCode.down: return .extend(.down)
            case KeyCode.left: return .extend(.left)
            case KeyCode.right: return .extend(.right)
            default: break
            }
        }
        switch key.code {
        case KeyCode.returnKey, KeyCode.enter: return .open(plainText: key.shift)
        case _ where key.shift: return nil
        case KeyCode.up: return .move(.up)
        case KeyCode.down: return .move(.down)
        case KeyCode.left: return pane == .files && field == nil ? .move(.left) : nil
        case KeyCode.right: return pane == .files && field == nil ? .move(.right) : nil
        case KeyCode.space: return pane == .files && field == nil ? .quickLook : nil
        default: return nil
        }
    }
}

nonisolated enum KeyCode {
    static let returnKey: UInt16 = 36
    static let space: UInt16 = 49
    static let delete: UInt16 = 51
    static let escape: UInt16 = 53
    static let enter: UInt16 = 76
    static let left: UInt16 = 123
    static let right: UInt16 = 124
    static let down: UInt16 = 125
    static let up: UInt16 = 126
}
