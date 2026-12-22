import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let clipboard: ClipboardManager

    var body: some View {
        Form {
            Section("General") {
                LaunchAtLoginToggle()
                Toggle(isOn: $settings.opensAtTopEdge) {
                    Text("Open from the top edge")
                    Text("Scroll up at the top of the screen, or drag a file there.")
                }
                Toggle("Open with a keyboard shortcut", isOn: $settings.hotkeyEnabled)
                if settings.hotkeyEnabled {
                    LabeledContent {
                        HotkeyRecorder(settings: settings)
                    } label: {
                        Text("Shortcut")
                        if settings.hotkeyWasRefused { Text("This shortcut is taken. Try another one.") }
                    }
                }
                if settings.panes.count > 1 {
                    Picker("Start in", selection: $settings.startPane) {
                        ForEach(settings.panes) { Text($0.title).tag($0) }
                    }
                }
                PercentSlider(title: "Width", value: $settings.panelWidth, range: AppSettings.panelWidthRange)
                PercentSlider(title: "Height", value: $settings.panelHeight, range: AppSettings.panelHeightRange)
            }

            Section("Clipboard") {
                Toggle("Record what I copy", isOn: $settings.clipboardEnabled)
                Stepper(value: $settings.clipboardLimit, in: AppSettings.clipboardLimitRange, step: 10) {
                    LabeledContent("Keep the last", value: "\(settings.clipboardLimit) clips")
                }
                Toggle("Make text in copied images searchable", isOn: $settings.readsTextInImages)
                ExportHistoryButton(clipboard: clipboard)
            }

            Section {
                Toggle("Skip password apps", isOn: $settings.skipsPasswordApps)
                if settings.skipsPasswordApps { ExcludedApps(settings: settings) }
                Toggle("Hide clips that look like passwords or card numbers", isOn: $settings.protectsSecrets)
            } header: {
                Text("Privacy")
            } footer: {
                Text("Hidden clips are never saved to disk and are deleted after 10 minutes. "
                     + "Everything stays on this Mac.")
            }

            Section("Files") {
                Toggle("Show files", isOn: $settings.filesEnabled)
                if settings.filesEnabled {
                    Toggle("Keep copies of added files", isOn: $settings.copiesFiles)
                    Stepper(value: $settings.filesLimit, in: AppSettings.filesLimitRange, step: 50) {
                        LabeledContent("Hold up to", value: "\(settings.filesLimit) files")
                    }
                }
            }

            Section("Notes") {
                Toggle("Show notes", isOn: $settings.notesEnabled)
            }

            Section {
                LabeledContent("Version", value: Self.version)
                Link("Privacy Policy", destination: Self.privacyPolicy)
                Link("Help and Feedback", destination: Self.help)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, idealWidth: 480, minHeight: 420, idealHeight: 640)
    }

    private static let privacyPolicy = URL(string: "https://github.com/prateekro/TrayMe/blob/main/PRIVACY.md")!
    private static let help = URL(string: "https://github.com/prateekro/TrayMe/issues")!
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
}

private struct ExportHistoryButton: View {
    let clipboard: ClipboardManager
    @State private var error: String?

    var body: some View {
        LabeledContent {
            Button("Export…", action: export)
                .disabled(clipboard.items.isEmpty)
        } label: {
            Text("Export history")
            if let error { Text(error) }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Clipboard History"
        panel.allowedContentTypes = [.commaSeparatedText, .json, .plainText]
        panel.showsContentTypes = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let format = ClipExport.Format(rawValue: url.pathExtension.lowercased()) ?? .text
        let entries = clipboard.exportEntries
        Task {
            do {
                try await ClipExport.write(entries, as: format, to: url)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct PercentSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range, step: 0.05)
                    .frame(width: 160)
                    .accessibilityLabel(title)
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }
}

private struct LaunchAtLoginToggle: View {
    @State private var isOn = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: change)) {
            Text("Open at login")
            if let error { Text(error) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isOn = SMAppService.mainApp.status == .enabled
        }
    }

    private func change(_ wanted: Bool) {
        do {
            if wanted {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            error = SMAppService.mainApp.status == .requiresApproval
                ? "Allow TrayMe in System Settings, under Login Items." : nil
        } catch {
            self.error = error.localizedDescription
        }
        isOn = SMAppService.mainApp.status == .enabled
    }
}

private struct ExcludedApps: View {
    @Bindable var settings: AppSettings

    /// Built-in entries stay out of the way. Only apps the person added are listed.
    private var added: [String] {
        settings.excludedApps.filter { !AppSettings.passwordApps.contains($0) }
    }

    var body: some View {
        ForEach(added, id: \.self) { id in
            LabeledContent {
                Button("Remove") { settings.excludedApps.removeAll { $0 == id } }
                    .controlSize(.small)
            } label: {
                Text(AppNames.name(of: id) ?? id)
            }
        }
        Button("Skip Another App…", action: add)
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = "Skip"
        guard panel.runModal() == .OK else { return }
        for id in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier })
        where !settings.excludedApps.contains(id) {
            settings.excludedApps.append(id)
        }
    }
}

private struct HotkeyRecorder: View {
    let settings: AppSettings
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? settings.hotkey.displayString : "Type a shortcut…") {
            monitor == nil ? start() : stop()
        }
        .help("Click, then press the new shortcut. Escape cancels.")
        .onDisappear(perform: stop)
    }

    private func start() {
        settings.isRecordingHotkey = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == KeyCode.escape {
                stop()
            } else if let hotkey = Hotkey(event: event) {
                settings.hotkey = hotkey
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if settings.isRecordingHotkey { settings.isRecordingHotkey = false }
    }
}
