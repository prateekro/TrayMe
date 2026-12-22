//
//  AppSettings.swift
//  TrayMe
//

import SwiftUI
import Combine
import Carbon.HIToolbox

class AppSettings: ObservableObject {
    @Published var enableMouseActivation = true {
        didSet { save() }
    }
    @Published var enableHotkeyActivation = true {
        didSet { save() }
    }
    @Published var hotkeyKeyCode: UInt32 = 32 { // Default: U
        didSet { save() }
    }
    @Published var hotkeyModifierFlags: UInt32 = UInt32(cmdKey | shiftKey | controlKey) { // Default: Cmd+Ctrl+Shift
        didSet { save() }
    }
    
    @Published var clipboardMaxHistory = 100 {
        didSet { save() }
    }
    @Published var ignorePasswordManagers = true {
        didSet { save() }
    }
    @Published var clipboardEnabled = true {
        didSet { save() }
    }
    
    @Published var filesMaxStorage = 50 {
        didSet { save() }
    }
    @Published var filesEnabled = true {
        didSet { save() }
    }
    
    @Published var notesEnabled = true {
        didSet { save() }
    }
    @Published var notesSyncWithiCloud = false {
        didSet { save() }
    }
    
    @Published var panelWidth: Double = 900 {
        didSet { save() }
    }
    @Published var panelHeight: Double = 400 {
        didSet { save() }
    }
    @Published var defaultTab = "clipboard" {
        didSet { save() }
    }
    
    private var isLoading = false
    
    // Human-readable description of the current hotkey
    var hotkeyDisplayString: String {
        var parts: [String] = []
        let mods = hotkeyModifierFlags
        if mods & UInt32(controlKey) != 0 { parts.append("⌃") }
        if mods & UInt32(optionKey) != 0 { parts.append("⌥") }
        if mods & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if mods & UInt32(cmdKey) != 0 { parts.append("⌘") }
        
        let keyName = Self.keyCodeToString(hotkeyKeyCode)
        parts.append(keyName)
        return parts.joined()
    }
    
    static func keyCodeToString(_ keyCode: UInt32) -> String {
        let keyMap: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
            8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
            16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
            23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
            30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\",
            43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
            49: "Space", 50: "`",
            96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12",
            105: "F13", 107: "F14", 113: "F15",
            122: "F1", 120: "F2", 118: "F4",
            123: "←", 124: "→", 125: "↓", 126: "↑",
            36: "Return", 48: "Tab", 51: "Delete", 53: "Escape",
            76: "Enter",
        ]
        return keyMap[keyCode] ?? "Key\(keyCode)"
    }
    
    /// Convert NSEvent modifier flags to Carbon modifier flags
    static func carbonModifiers(from nsFlags: NSEvent.ModifierFlags) -> UInt32 {
        var carbon: UInt32 = 0
        if nsFlags.contains(.command) { carbon |= UInt32(cmdKey) }
        if nsFlags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if nsFlags.contains(.option) { carbon |= UInt32(optionKey) }
        if nsFlags.contains(.control) { carbon |= UInt32(controlKey) }
        return carbon
    }
    
    init() {
        isLoading = true
        if let saved = UserDefaults.standard.object(forKey: "enableMouseActivation") as? Bool {
            enableMouseActivation = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "enableHotkeyActivation") as? Bool {
            enableHotkeyActivation = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "hotkeyKeyCode") as? UInt32 {
            hotkeyKeyCode = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "hotkeyModifierFlags") as? UInt32 {
            hotkeyModifierFlags = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "clipboardMaxHistory") as? Int {
            clipboardMaxHistory = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "ignorePasswordManagers") as? Bool {
            ignorePasswordManagers = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "clipboardEnabled") as? Bool {
            clipboardEnabled = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "filesMaxStorage") as? Int {
            filesMaxStorage = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "filesEnabled") as? Bool {
            filesEnabled = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "notesEnabled") as? Bool {
            notesEnabled = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "notesSyncWithiCloud") as? Bool {
            notesSyncWithiCloud = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "panelWidth") as? Double {
            panelWidth = saved
        }
        if let saved = UserDefaults.standard.object(forKey: "panelHeight") as? Double {
            panelHeight = saved
        }
        if let saved = UserDefaults.standard.string(forKey: "defaultTab") {
            defaultTab = saved
        }
        isLoading = false
    }
    
    func save() {
        guard !isLoading else { return }
        
        UserDefaults.standard.set(enableMouseActivation, forKey: "enableMouseActivation")
        UserDefaults.standard.set(enableHotkeyActivation, forKey: "enableHotkeyActivation")
        UserDefaults.standard.set(hotkeyKeyCode, forKey: "hotkeyKeyCode")
        UserDefaults.standard.set(hotkeyModifierFlags, forKey: "hotkeyModifierFlags")
        UserDefaults.standard.set(clipboardMaxHistory, forKey: "clipboardMaxHistory")
        UserDefaults.standard.set(ignorePasswordManagers, forKey: "ignorePasswordManagers")
        UserDefaults.standard.set(clipboardEnabled, forKey: "clipboardEnabled")
        UserDefaults.standard.set(filesMaxStorage, forKey: "filesMaxStorage")
        UserDefaults.standard.set(filesEnabled, forKey: "filesEnabled")
        UserDefaults.standard.set(notesEnabled, forKey: "notesEnabled")
        UserDefaults.standard.set(notesSyncWithiCloud, forKey: "notesSyncWithiCloud")
        UserDefaults.standard.set(panelWidth, forKey: "panelWidth")
        UserDefaults.standard.set(panelHeight, forKey: "panelHeight")
        UserDefaults.standard.set(defaultTab, forKey: "defaultTab")
    }
}
