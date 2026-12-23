import Foundation
import Observation

/// Every preference. Each change is saved at once and reported through `onChange`.
@Observable
final class AppSettings {
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults

    // General
    /// False until TrayMe has shown itself once.
    var hasStarted: Bool { didSet { save(hasStarted, "hasStarted") } }
    /// True once the person has said whether TrayMe should open at login.
    var hasAnsweredLogin: Bool { didSet { save(hasAnsweredLogin, "hasAnsweredLogin") } }
    var opensAtTopEdge: Bool { didSet { save(opensAtTopEdge, "enableMouseActivation") } }
    var hotkeyEnabled: Bool { didSet { save(hotkeyEnabled, "enableHotkeyActivation") } }
    var hotkey: Hotkey {
        didSet {
            write(Int(hotkey.modifiers), "hotkeyModifierFlags")
            save(Int(hotkey.keyCode), "hotkeyKeyCode")
        }
    }
    /// True while a new hotkey is being typed, so the old one doesn't fire. Not saved.
    var isRecordingHotkey = false { didSet { onChange() } }
    /// True when macOS refused the hotkey, usually because it is already taken. Not saved.
    var hotkeyWasRefused = false
    var startPane: Pane { didSet { save(startPane.rawValue, "defaultTab") } }
    /// Share of the screen, from 0 to 1.
    var panelWidth: Double { didSet { save(panelWidth, "panelWidthShare") } }
    var panelHeight: Double { didSet { save(panelHeight, "panelHeightShare") } }
    /// Relative widths of the clipboard, files and notes columns.
    var columnShares: [Double] { didSet { save(columnShares, "columnShares") } }

    // Clipboard
    var clipboardEnabled: Bool { didSet { save(clipboardEnabled, "clipboardEnabled") } }
    var clipboardLimit: Int { didSet { save(clipboardLimit, "clipboardMaxHistory") } }
    var skipsPasswordApps: Bool { didSet { save(skipsPasswordApps, "ignorePasswordManagers") } }
    var excludedApps: [String] { didSet { save(excludedApps, "excludedApps") } }
    var protectsSecrets: Bool { didSet { save(protectsSecrets, "protectsSecrets") } }
    var readsTextInImages: Bool { didSet { save(readsTextInImages, "readsTextInImages") } }

    // Files
    var filesEnabled: Bool { didSet { save(filesEnabled, "filesEnabled") } }
    var filesLimit: Int { didSet { save(filesLimit, "filesLimit") } }
    var copiesFiles: Bool { didSet { save(copiesFiles, "shouldCopyFiles") } }

    // Notes
    var notesEnabled: Bool { didSet { save(notesEnabled, "notesEnabled") } }
    var noteSort: NoteSort { didSet { save(noteSort.rawValue, "noteSort") } }
    var showsNoteList: Bool { didSet { save(showsNoteList, "showsNoteList") } }

    static let panelWidthRange = 0.5...1.0
    static let panelHeightRange = 0.3...0.8
    static let clipboardLimitRange = 10...500
    static let filesLimitRange = 50...1000

    static let passwordApps = [
        "com.apple.Passwords", "com.apple.keychainaccess",
        "com.1password.1password", "com.agilebits.onepassword", "com.agilebits.onepassword7",
        "com.agilebits.onepassword-osx", "com.bitwarden.desktop", "com.dashlane.Dashlane",
        "com.dashlane.dashlanephonefinal", "com.keepersecurity.keeper", "com.callpod.keepermac.lite",
        "com.lastpass.LastPass", "com.lastpass.lastpassmacdesktop", "com.nordpass.macos.NordPass",
        "com.siber.roboform", "in.sinew.Enpass-Desktop", "org.keepassxc.keepassxc",
        "com.markmcguill.strongbox.mac", "me.proton.pass.electron"
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        func value<T>(_ key: String, _ fallback: T) -> T { defaults.object(forKey: key) as? T ?? fallback }
        func clamp<T: Comparable>(_ value: T, _ range: ClosedRange<T>) -> T {
            min(max(value, range.lowerBound), range.upperBound)
        }

        hasStarted = value("hasStarted", false)
        hasAnsweredLogin = value("hasAnsweredLogin", false)
        opensAtTopEdge = value("enableMouseActivation", true)
        hotkeyEnabled = value("enableHotkeyActivation", true)
        hotkey = Hotkey(
            keyCode: UInt32(clamping: value("hotkeyKeyCode", Int(Hotkey.standard.keyCode))),
            modifiers: UInt32(clamping: value("hotkeyModifierFlags", Int(Hotkey.standard.modifiers)))
        )
        startPane = Pane(rawValue: value("defaultTab", "")) ?? .clipboard
        panelWidth = clamp(value("panelWidthShare", 1.0), Self.panelWidthRange)
        panelHeight = clamp(value("panelHeightShare", 0.4), Self.panelHeightRange)
        let shares: [Double] = value("columnShares", [])
        columnShares = shares.count == Pane.allCases.count && shares.allSatisfy { $0 > 0 } ? shares : [1, 1, 1]

        clipboardEnabled = value("clipboardEnabled", true)
        clipboardLimit = clamp(value("clipboardMaxHistory", 100), Self.clipboardLimitRange)
        skipsPasswordApps = value("ignorePasswordManagers", true)
        excludedApps = value("excludedApps", Self.passwordApps)
        protectsSecrets = value("protectsSecrets", true)
        readsTextInImages = value("readsTextInImages", true)

        filesEnabled = value("filesEnabled", true)
        // Version 1 saved its own limit of 50 for everyone under another name, so that number is left alone.
        filesLimit = clamp(value("filesLimit", 500), Self.filesLimitRange)
        copiesFiles = value("shouldCopyFiles", false)

        notesEnabled = value("notesEnabled", true)
        noteSort = NoteSort(rawValue: value("noteSort", "")) ?? .modified
        showsNoteList = value("showsNoteList", true)
    }

    /// The panes that are switched on, in order. The clipboard is always there.
    var panes: [Pane] {
        Pane.allCases.filter { pane in
            switch pane {
            case .clipboard: true
            case .files: filesEnabled
            case .notes: notesEnabled
            }
        }
    }

    private func save(_ value: Any, _ key: String) {
        write(value, key)
        onChange()
    }

    private func write(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}
