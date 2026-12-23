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
    private let dragOut = DragOut()
    private let sharing = Sharing()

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
        contentView = DropArea(model: model, content: content)
        model.closePanel = { [weak self] in self?.hide() }
        model.openPanel = { [weak self] in self?.show(pane: $0) }
        model.startDrag = { [weak self] objects, image in
            guard let self else { return }
            dragOut.start(objects, image: image, in: self)
        }
        dragOut.onLeave = { [weak self] in self?.stepAside(true) }
        dragOut.onEnd = { [weak self] in self?.dragEnded(wasTaken: $0) }
        model.share = { [weak self] content in
            guard let self, let view = contentView else { return }
            sharing.show(content, in: view)
        }
        sharing.onChoice = { [weak self] in if $0 { self?.hide() } }
        model.quickLook.onKey = { [weak model] in model?.handle($0) ?? false }
        model.quickLook.onClose = { [weak self] in
            if self?.isShown == true { self?.makeKey() }
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // MARK: Showing

    /// Builds the views ahead of time, so the first opening is as quick as the next ones.
    func prepare() {
        guard !isShown else { return }
        setFrame(targetFrame(), display: false)
        contentView?.layoutSubtreeIfNeeded()
    }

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
        ignoresMouseEvents = false
        Sharing.reset()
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

    /// While something is dragged out, the panel makes room, so it never covers the place to drop it.
    private func stepAside(_ isAside: Bool) {
        guard isShown else { return }
        ignoresMouseEvents = isAside
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            animator().alphaValue = isAside ? 0 : 1
        }
    }

    /// A finished drag closes the panel, like pasting does. One that nothing took brings the panel back.
    private func dragEnded(wasTaken: Bool) {
        guard isShown, ignoresMouseEvents else { return }
        if wasTaken { hide() } else { stepAside(false) }
    }

    /// Under the menu bar of the screen that has the pointer.
    private func targetFrame() -> NSRect {
        Self.frame(
            in: NSScreen.withPointer?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800),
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

    /// Follows size changes made in Settings, and displays that come and go.
    func fitToScreen() {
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
                // The share menu belongs to the panel, although macOS draws it.
                guard let self, !Sharing.isActive else { return }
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
                guard let self, isOther, !Sharing.isActive else { return }
                // With the button down, this may be the start of a drag from that app. Dropped here, the drag
                // brings its app forward, and the panel should stay to show what arrived.
                if NSEvent.pressedMouseButtons == 0, !self.wasJustDroppedOn { self.hide() }
            }
        }
    }

    /// True for a moment after the mouse button came up over the panel.
    private var wasJustDroppedOn: Bool {
        frame.contains(NSEvent.mouseLocation)
            && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseUp) < 1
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

/// Takes what is dropped anywhere on the panel. SwiftUI's drop support isn't used here,
/// because it loads every file before it goes on, and a big drop would freeze the panel.
private final class DropArea: NSView {
    private let model: PanelModel
    /// Lies on top of the panel for files and pictures. It lets clicks through.
    private let isCover: Bool

    init(model: PanelModel, content: NSView) {
        self.model = model
        isCover = false
        super.init(frame: content.frame)
        // A note would take a dropped file as well, and write down its path. So the cover gets files first.
        // Text isn't covered: dropped on an open note, it goes where the pointer is.
        let cover = DropArea(coverFor: model)
        for view in [content, cover] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        registerForDraggedTypes(DropContent.types)
    }

    private init(coverFor model: PanelModel) {
        self.model = model
        isCover = true
        super.init(frame: .zero)
        registerForDraggedTypes(DropContent.fileTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { isCover ? nil : super.hitTest(point) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let target = target(of: sender)
        model.dropTarget = target
        // When only one pane fits, this shows where the files are going.
        if target == .files { model.pane = .files }
        return target == nil ? [] : .copy
    }

    private func target(of sender: NSDraggingInfo) -> Pane? {
        // A source inside the app means that something is on its way out.
        guard sender.draggingSource == nil else { return nil }
        return DropContent.of(sender.draggingPasteboard).flatMap(model.destination)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { model.dropTarget = nil }
    override func draggingEnded(_ sender: NSDraggingInfo) { model.dropTarget = nil }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        model.receive(sender.draggingPasteboard)
    }
}
