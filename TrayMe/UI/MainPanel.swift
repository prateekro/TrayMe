import AppKit
import Quartz
import SwiftUI

/// The panel under the menu bar. It takes the keyboard without making TrayMe
/// the active app, so the app you were using stays in front.
final class MainPanel: NSPanel {
    private let model: PanelModel
    private var monitors: [Any] = []
    private var activationObserver: NSObjectProtocol?
    /// Goes up with each show or hide, so an old animation can't end a newer one.
    private var generation = 0
    private var hiddenAt = Date.distantPast
    private var pressedAt: NSPoint?
    private var isDragging = false
    private var wasOpenedByDrag = false
    private(set) var isShown = false

    init(model: PanelModel) {
        self.model = model
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 400),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        setAccessibilityTitle("TrayMe")

        let content = NSHostingView(rootView: PanelView(model: model))
        content.sizingOptions = []
        contentView = content
        model.closePanel = { [weak self] in self?.hide() }
        model.quickLook.onKey = { [weak model] in model?.handle($0) ?? false }
        model.quickLook.onClose = { [weak self] in
            if self?.isShown == true { self?.makeKey() }
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // MARK: Showing

    func toggle() {
        // The click that closed the panel may have been on the menu bar icon itself.
        if isShown {
            hide()
        } else if Date.now.timeIntervalSince(hiddenAt) > 0.25 {
            show()
        }
    }

    func show(pane: Pane? = nil, forDrag: Bool = false) {
        isDragging = forDrag
        if forDrag { wasOpenedByDrag = !isShown }
        if isShown {
            if let pane { model.show(pane) }
            return
        }
        isShown = true
        generation += 1
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        let target = targetFrame()
        model.panelWillShow(pane: pane)

        let slides = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !isVisible {
            alphaValue = 0
            setFrame(slides ? target.offsetBy(dx: 0, dy: 14) : target, display: true)
        }
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(target, display: true)
        }
        startWatching()
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        isDragging = false
        wasOpenedByDrag = false
        hiddenAt = .now
        generation += 1
        let current = generation
        stopWatching()
        model.panelWillHide()
        // Later, because the panel often closes to make room for a window that is about to open.
        Task { NSApp.stepBack() }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == current else { return }
                self.orderOut(nil)
            }
        })
    }

    /// Under the menu bar of the screen that has the pointer.
    private func targetFrame() -> NSRect {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        return Self.frame(
            in: screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800),
            width: model.settings.panelWidth, height: model.settings.panelHeight
        )
    }

    nonisolated static func frame(in area: NSRect, width: Double, height: Double) -> NSRect {
        let size = NSSize(
            width: min(area.width, max(420, (area.width * width).rounded())),
            height: min(area.height, max(260, (area.height * height).rounded()))
        )
        return NSRect(x: (area.midX - size.width / 2).rounded(), y: area.maxY - size.height,
                      width: size.width, height: size.height)
    }

    /// Follows size changes made in Settings.
    func applySettings() {
        guard isShown else { return }
        setFrame(targetFrame(), display: true)
    }

    // MARK: Keys

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !isComposingText, model.handle(KeyPress(event)) { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, isKeyWindow, !isComposingText, model.handle(KeyPress(event)) { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// True while an input method (Japanese, Chinese…) is still building a character.
    private var isComposingText: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    // MARK: Quick Look

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        model.quickLook.takeControl(of: panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    // MARK: Closing by itself

    private func startWatching() {
        stopWatching()
        func watch(_ events: NSEvent.EventTypeMask, _ action: @escaping (MainPanel, NSEvent) -> Void) {
            let monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
                guard let self else { return }
                action(self, event)
            }
            if let monitor { monitors.append(monitor) }
        }
        watch([.leftMouseDown, .rightMouseDown]) { panel, _ in
            panel.pressedAt = NSEvent.mouseLocation
            panel.isDragging = false
        }
        watch(.leftMouseDragged) { panel, _ in
            guard let start = panel.pressedAt else { return }
            let now = NSEvent.mouseLocation
            if hypot(now.x - start.x, now.y - start.y) > 6 { panel.isDragging = true }
        }
        // Closing when the button comes up, not down, leaves time to drag a file in.
        watch([.leftMouseUp, .rightMouseUp]) { panel, _ in
            let isInside = panel.frame.contains(NSEvent.mouseLocation)
            let staysOpen = isInside || (panel.isDragging && !panel.wasOpenedByDrag)
            panel.pressedAt = nil
            panel.isDragging = false
            panel.wasOpenedByDrag = false
            if !staysOpen { panel.hide() }
        }
        watch(.scrollWheel) { panel, event in
            if event.scrollingDeltaY < -5, event.momentumPhase.isEmpty, !panel.frame.contains(NSEvent.mouseLocation) { panel.hide() }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let isOther = app?.processIdentifier != ProcessInfo.processInfo.processIdentifier
            MainActor.assumeIsolated {
                // With the button down, this may be the start of a drag from that app.
                if isOther, NSEvent.pressedMouseButtons == 0 { self?.hide() }
            }
        }
    }

    private func stopWatching() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        activationObserver = nil
    }
}
