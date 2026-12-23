import AppKit

/// Opens the panel when you scroll up at the top edge of any screen, or drag something there.
/// It only listens to scrolling and dragging, so moving the pointer costs nothing.
final class EdgeActivator {
    private let onScroll: () -> Void
    private let onDrag: (DropContent) -> Void
    private var monitors: [Any] = []
    private var scroll = ScrollGesture()
    private var lastDrag = NSPasteboard(name: .drag).changeCount

    init(onScroll: @escaping () -> Void, onDrag: @escaping (DropContent) -> Void) {
        self.onScroll = onScroll
        self.onDrag = onDrag
    }

    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            if isEnabled {
                start()
            } else {
                monitors.forEach(NSEvent.removeMonitor)
                monitors = []
            }
        }
    }

    private func start() {
        lastDrag = NSPasteboard(name: .drag).changeCount
        let scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, event.momentumPhase.isEmpty else { return }
            // A wheel reports lines, a trackpad reports points.
            let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 8)
            let isAtEdge = Self.isAtTopEdge(NSEvent.mouseLocation, screens: NSScreen.screens.map(\.frame))
            if self.scroll.update(delta: delta, isAtEdge: isAtEdge, time: event.timestamp) {
                self.onScroll()
            }
        }
        let dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            self?.checkDrag()
        }
        monitors = [scrollMonitor, dragMonitor].compactMap { $0 }
    }

    private func checkDrag() {
        guard Self.isAtTopEdge(NSEvent.mouseLocation, screens: NSScreen.screens.map(\.frame)) else { return }
        // The drag clipboard changes only when a real drag starts, not when text is selected
        // or a window is moved.
        let drag = NSPasteboard(name: .drag)
        guard drag.changeCount != lastDrag else { return }
        lastDrag = drag.changeCount
        if let content = DropContent.atTopEdge(drag) { onDrag(content) }
    }

    nonisolated static func isAtTopEdge(_ point: NSPoint, screens: [NSRect]) -> Bool {
        screens.contains { screen in
            screen.minX...screen.maxX ~= point.x && screen.maxY - 5...screen.maxY ~= point.y
        }
    }
}

/// Adds up scrolling at the edge until it is clearly meant.
nonisolated struct ScrollGesture {
    private var total = 0.0
    private var lastTime = -Double.infinity
    static let distance = 20.0
    static let pause = 0.5

    /// Returns true once each time the gesture is complete.
    mutating func update(delta: Double, isAtEdge: Bool, time: TimeInterval) -> Bool {
        guard isAtEdge else {
            total = 0
            return false
        }
        if time - lastTime > Self.pause { total = 0 }
        lastTime = time
        total = max(0, total + delta)
        guard total >= Self.distance else { return false }
        total = 0
        return true
    }
}
