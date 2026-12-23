import AppKit
import os
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var core: Core?
    private var statusItem: NSStatusItem?
    private var confirmation: Task<Void, Never>?
    private var lastService = Date.distantPast
    private static let icon = NSImage(systemSymbolName: "tray.2.fill", accessibilityDescription: "TrayMe")

    /// Everything that lives as long as the app.
    private struct Core {
        let settings: AppSettings
        let clipboard: ClipboardManager
        let files: FilesManager
        let notes: NotesManager
        let model: PanelModel
        let panel: MainPanel
        let hotkey: GlobalHotkey
        let edge: EdgeActivator
        let windows: Windows
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests run inside the app and make their own managers.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }

        NSApp.setActivationPolicy(.accessory)
        let settings = AppSettings(defaults: Self.defaults)
        let clipboard = ClipboardManager(settings: settings)
        let files = FilesManager(settings: settings)
        let notes = NotesManager(sort: settings.noteSort)
        let model = PanelModel(settings: settings, clipboard: clipboard, files: files, notes: notes)
        let panel = MainPanel(model: model)
        let core = Core(
            settings: settings, clipboard: clipboard, files: files, notes: notes, model: model, panel: panel,
            hotkey: GlobalHotkey { panel.toggle() },
            edge: EdgeActivator(
                onScroll: { panel.show() },
                onDrag: { content in
                    if let pane = model.destination(for: content) { panel.show(pane: pane, forDrag: true) }
                }
            ),
            windows: Windows(settings: settings, clipboard: clipboard)
        )
        self.core = core

        model.showSettings = { [weak self] in self?.showSettings() }
        model.editImage = { core.windows.editImage($0) }
        settings.onChange = { [weak self] in self?.applySettings() }
        applySettings()
        makeStatusItem()
        NSApp.servicesProvider = self
        Task {
            await files.restoreAccess()
            panel.prepare()
            await Transit.clean()
        }
        if !settings.hasStarted { introduce() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard core?.windows.hasUnsavedImages == true else { return .terminateNow }
        NSApp.activate()
        return Windows.discardAlert().runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        core?.notes.flush()
        core?.clipboard.flush()
        core?.files.flush()
    }

    /// Opening the app again, for example from Finder, shows the panel. macOS also does this just before it
    /// delivers something from the Services menu, and then the panel stays closed.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            if Date.now.timeIntervalSince(lastService) > 1 { core?.panel.show() }
        }
        return false
    }

    /// A display was added, removed or resized. An open panel may not fit anymore.
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        core?.panel.fitToScreen()
    }

    /// Demo data comes with its own settings.
    private static var defaults: UserDefaults {
        guard let name = AppPaths.demoName else { return .standard }
        return UserDefaults(suiteName: "com.openprai.TrayMe." + name) ?? .standard
    }

    /// Without this, nothing seems to happen when the app is opened for the first time.
    private func introduce() {
        guard let core else { return }
        core.settings.hasStarted = true
        core.panel.show()
        let shortcut = core.settings.hotkeyEnabled && !core.settings.hotkeyWasRefused
            ? "press \(core.settings.hotkey.displayString) or " : ""
        core.model.notify("Welcome to TrayMe. To open it again, \(shortcut)click the tray icon in the menu bar.", for: .seconds(60))
    }

    // MARK: Services

    /// "Add to TrayMe" in the Services menu of other apps. The name of this method is in Info.plist.
    @objc func addToTrayMe(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        lastService = .now
        if core?.model.receive(pasteboard, sent: true) == true {
            confirmInMenuBar()
        } else {
            Log.app.info("Nothing usable came from the Services menu")
            error.pointee = "TrayMe can't keep this."
        }
    }

    /// The panel stays closed, so the menu bar icon says that it worked.
    private func confirmInMenuBar() {
        guard let button = statusItem?.button else { return }
        button.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Added to TrayMe")
        NSAccessibility.post(element: button, notification: .announcementRequested, userInfo: [
            .announcement: "Added to TrayMe", .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
        confirmation?.cancel()
        confirmation = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { button.image = Self.icon }
        }
    }

    // MARK: Settings

    func showSettings() {
        core?.panel.hide()
        core?.windows.showSettings()
    }

    /// Brings everything in line with the settings. Safe to call at any time.
    private func applySettings() {
        guard let core else { return }
        let settings = core.settings
        let isAccepted = core.hotkey.set(
            settings.hotkeyEnabled && !settings.isRecordingHotkey ? settings.hotkey : nil
        )
        settings.hotkeyWasRefused = !isAccepted
        core.edge.isEnabled = settings.opensAtTopEdge
        core.clipboard.applySettings()
        core.panel.fitToScreen()
        statusItem?.button?.appearsDisabled = !settings.clipboardEnabled
    }

    // MARK: Menu bar icon

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.icon
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        applySettings()
    }

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            core?.panel.toggle()
        }
    }

    private func showMenu() {
        guard let core, let statusItem else { return }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        add("Open TrayMe", #selector(openPanel))
        add(core.settings.clipboardEnabled ? "Pause Clipboard" : "Resume Clipboard", #selector(toggleClipboard))
        menu.addItem(.separator())
        add("Settings…", #selector(openSettingsFromMenu), key: ",")
        add("Quit TrayMe", #selector(quit), key: "q")
        // The menu is attached only while it is open, so a normal click still opens the panel.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openPanel() { core?.panel.show() }
    @objc private func toggleClipboard() { core?.settings.clipboardEnabled.toggle() }
    @objc private func openSettingsFromMenu() { showSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}
