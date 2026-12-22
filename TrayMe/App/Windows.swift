import AppKit
import SwiftUI

/// The ordinary windows: Settings, and one image editor per image.
final class Windows: NSObject, NSWindowDelegate {
    private let settings: AppSettings
    private let clipboard: ClipboardManager
    private var settingsWindow: NSWindow?
    private var editors: [URL: (window: NSWindow, model: EditorModel)] = [:]

    init(settings: AppSettings, clipboard: ClipboardManager) {
        self.settings = settings
        self.clipboard = clipboard
    }

    func showSettings() {
        let window = settingsWindow ?? makeWindow(
            title: "TrayMe Settings", size: NSSize(width: 480, height: 660),
            SettingsView(settings: settings, clipboard: clipboard)
        )
        settingsWindow = window
        bringForward(window)
    }

    func editImage(_ url: URL) {
        if let editor = editors[url] { return bringForward(editor.window) }
        guard let (image, dpi) = ImageFiles.load(url) else { return NSSound.beep() }
        let model = EditorModel(image: image, dpi: dpi)
        let window = makeWindow(
            title: "Edit Image", size: NSSize(width: 900, height: 640),
            ImageEditorView(editor: model, clipboard: clipboard)
        )
        editors[url] = (window, model)
        bringForward(window)
    }

    private func makeWindow(title: String, size: NSSize, _ content: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(size)
        window.center()
        return window
    }

    private func bringForward(_ window: NSWindow) {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Closing

    var hasUnsavedImages: Bool { editors.values.contains { $0.model.hasUnsavedChanges } }

    func windowShouldClose(_ window: NSWindow) -> Bool {
        guard let editor = editors.values.first(where: { $0.window === window }),
              editor.model.hasUnsavedChanges else { return true }
        let alert = Self.discardAlert()
        alert.beginSheetModal(for: window) { response in
            // close() doesn't ask again.
            if response == .alertFirstButtonReturn { window.close() }
        }
        return false
    }

    static func discardAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Discard your changes to this image?"
        alert.informativeText = "Copy, save or export the image first to keep them."
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        return alert
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === settingsWindow { settingsWindow = nil }
        editors = editors.filter { $0.value.window !== window }
        // The window still counts as visible until this event is over.
        Task { NSApp.stepBack() }
    }
}

extension NSApplication {
    /// Gives the keyboard back to the app that was used before, once TrayMe has no window left.
    /// Without this, typing would go nowhere until another app is clicked.
    func stepBack() {
        if isActive, !windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { hide(nil) }
    }
}
