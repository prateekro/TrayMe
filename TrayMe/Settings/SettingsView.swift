//
//  SettingsView.swift
//  TrayMe
//

import SwiftUI
import Carbon.HIToolbox

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    
    var body: some View {
        TabView {
            GeneralSettingsView()
                .environmentObject(settings)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }
            
            ClipboardSettingsView()
                .environmentObject(settings)
                .tabItem {
                    Label("Clipboard", systemImage: "doc.on.clipboard")
                }
            
            FilesSettingsView()
                .environmentObject(settings)
                .tabItem {
                    Label("Files", systemImage: "folder")
                }
            
            NotesSettingsView()
                .environmentObject(settings)
                .tabItem {
                    Label("Notes", systemImage: "note.text")
                }
        }
        .frame(width: 500, height: 400)
    }
}

struct GeneralSettingsView: View {
    @EnvironmentObject var settings: AppSettings
    
    var body: some View {
        Form {
            Section {
                Toggle("Enable mouse activation at top of screen", isOn: $settings.enableMouseActivation)
                    .help("Move mouse to top of screen to show TrayMe")
                
                Toggle("Enable hotkey activation", isOn: $settings.enableHotkeyActivation)
                    .help("Use keyboard shortcut to toggle TrayMe")
                
                HStack {
                    Text("Hotkey:")
                    
                    Spacer()
                    
                    HotkeyRecorderView(
                        keyCode: $settings.hotkeyKeyCode,
                        modifierFlags: $settings.hotkeyModifierFlags
                    )
                }
                .disabled(!settings.enableHotkeyActivation)
            } header: {
                Label("Activation", systemImage: "bolt.fill")
                    .font(.headline)
            }
            
            Section {
                Picker("Default tab:", selection: $settings.defaultTab) {
                    Text("Clipboard").tag("clipboard")
                    Text("Files").tag("files")
                    Text("Notes").tag("notes")
                }
                .pickerStyle(.radioGroup)
                
                HStack {
                    Text("Panel size:")
                    Slider(value: $settings.panelWidth, in: 600...1400, step: 50)
                    Text("\(Int(settings.panelWidth))px")
                        .font(.system(.body, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .trailing)
                }
            } header: {
                Label("Appearance", systemImage: "paintbrush.fill")
                    .font(.headline)
            }
            
            Section {
                HStack {
                    Text("Version:")
                    Spacer()
                    Text("1.0.0")
                        .foregroundStyle(.secondary)
                }
                
                Text("TrayMe — Your productivity tray")
                    .foregroundStyle(.secondary)
            } header: {
                Label("About", systemImage: "info.circle.fill")
                    .font(.headline)
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}

// MARK: - Hotkey Recorder

struct HotkeyRecorderView: View {
    @Binding var keyCode: UInt32
    @Binding var modifierFlags: UInt32
    @State private var isRecording = false
    
    private var displayString: String {
        var parts: [String] = []
        if modifierFlags & UInt32(controlKey) != 0 { parts.append("⌃") }
        if modifierFlags & UInt32(optionKey) != 0 { parts.append("⌥") }
        if modifierFlags & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if modifierFlags & UInt32(cmdKey) != 0 { parts.append("⌘") }
        parts.append(AppSettings.keyCodeToString(keyCode))
        return parts.joined()
    }
    
    var body: some View {
        HStack(spacing: 8) {
            Text(isRecording ? "Press shortcut…" : displayString)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(isRecording ? .secondary : .primary)
                .frame(minWidth: 120, alignment: .center)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isRecording ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: 1)
                )
            
            if isRecording {
                Button("Cancel") {
                    isRecording = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button("Record") {
                    isRecording = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .background(
            HotkeyRecorderNSView(
                isRecording: $isRecording,
                keyCode: $keyCode,
                modifierFlags: $modifierFlags
            )
            .frame(width: 0, height: 0)
        )
    }
}

// NSView-based key event interceptor for hotkey recording
struct HotkeyRecorderNSView: NSViewRepresentable {
    @Binding var isRecording: Bool
    @Binding var keyCode: UInt32
    @Binding var modifierFlags: UInt32
    
    func makeNSView(context: Context) -> HotkeyRecorderKeyView {
        let view = HotkeyRecorderKeyView()
        view.delegate = context.coordinator
        return view
    }
    
    func updateNSView(_ nsView: HotkeyRecorderKeyView, context: Context) {
        nsView.isRecordingHotkey = isRecording
        if isRecording {
            nsView.window?.makeFirstResponder(nsView)
        }
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, HotkeyRecorderKeyViewDelegate {
        let parent: HotkeyRecorderNSView
        
        init(_ parent: HotkeyRecorderNSView) {
            self.parent = parent
        }
        
        func hotkeyRecorded(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
            DispatchQueue.main.async {
                self.parent.keyCode = UInt32(keyCode)
                self.parent.modifierFlags = AppSettings.carbonModifiers(from: modifiers)
                self.parent.isRecording = false
            }
        }
        
        func hotkeyCancelled() {
            DispatchQueue.main.async {
                self.parent.isRecording = false
            }
        }
    }
}

protocol HotkeyRecorderKeyViewDelegate: AnyObject {
    func hotkeyRecorded(keyCode: UInt16, modifiers: NSEvent.ModifierFlags)
    func hotkeyCancelled()
}

class HotkeyRecorderKeyView: NSView {
    weak var delegate: HotkeyRecorderKeyViewDelegate?
    var isRecordingHotkey = false
    
    override var acceptsFirstResponder: Bool { true }
    
    override func keyDown(with event: NSEvent) {
        guard isRecordingHotkey else {
            super.keyDown(with: event)
            return
        }
        
        // Escape cancels recording
        if event.keyCode == 53 {
            delegate?.hotkeyCancelled()
            return
        }
        
        // Require at least one modifier key (Cmd, Ctrl, Opt)
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let hasRequiredModifier = mods.contains(.command) || mods.contains(.control) || mods.contains(.option)
        
        guard hasRequiredModifier else {
            // Don't accept bare keys or shift-only combos
            NSSound.beep()
            return
        }
        
        delegate?.hotkeyRecorded(keyCode: event.keyCode, modifiers: mods)
    }
}

struct ClipboardSettingsView: View {
    @EnvironmentObject var settings: AppSettings
    
    var body: some View {
        Form {
            Section {
                Toggle("Enable clipboard manager", isOn: $settings.clipboardEnabled)
                
                HStack {
                    Text("Max history items:")
                    Slider(value: Binding(
                        get: { Double(settings.clipboardMaxHistory) },
                        set: { settings.clipboardMaxHistory = Int($0) }
                    ), in: 10...500, step: 10)
                    Text("\(settings.clipboardMaxHistory)")
                        .font(.system(.body, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
                .disabled(!settings.clipboardEnabled)
                
                Toggle("Ignore password managers", isOn: $settings.ignorePasswordManagers)
                    .help("Don't track clipboard when copying from 1Password, LastPass, etc.")
                    .disabled(!settings.clipboardEnabled)
            } header: {
                Label("Clipboard Manager", systemImage: "doc.on.clipboard.fill")
                    .font(.headline)
            }
            
            Section {
                Label("Clipboard data is stored locally on your Mac", systemImage: "lock.shield.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                
                Label("No data is sent to external servers", systemImage: "network.slash")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } header: {
                Label("Privacy", systemImage: "hand.raised.fill")
                    .font(.headline)
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}

struct FilesSettingsView: View {
    @EnvironmentObject var settings: AppSettings
    
    var body: some View {
        Form {
            Section {
                Toggle("Enable files hub", isOn: $settings.filesEnabled)
                
                HStack {
                    Text("Max stored files:")
                    Slider(value: Binding(
                        get: { Double(settings.filesMaxStorage) },
                        set: { settings.filesMaxStorage = Int($0) }
                    ), in: 10...100, step: 5)
                    Text("\(settings.filesMaxStorage)")
                        .font(.system(.body, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
                .disabled(!settings.filesEnabled)
            } header: {
                Label("Files Hub", systemImage: "folder.fill")
                    .font(.headline)
            }
            
            Section {
                Label("Files are referenced, not copied", systemImage: "link")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                
                Label("Moving or deleting the original file will break the reference", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } header: {
                Label("Storage", systemImage: "internaldrive.fill")
                    .font(.headline)
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}

struct NotesSettingsView: View {
    @EnvironmentObject var settings: AppSettings
    
    var body: some View {
        Form {
            Section {
                Toggle("Enable quick notes", isOn: $settings.notesEnabled)
                
                Toggle("Sync with iCloud", isOn: $settings.notesSyncWithiCloud)
                    .help("Sync notes across your Apple devices")
                    .disabled(!settings.notesEnabled || true)
            } header: {
                Label("Quick Notes", systemImage: "note.text")
                    .font(.headline)
            }
            
            Section {
                Label("Notes are stored locally in Application Support", systemImage: "folder.badge.gearshape")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } header: {
                Label("Storage", systemImage: "internaldrive.fill")
                    .font(.headline)
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}
