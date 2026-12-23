import AppKit
import SwiftUI

/// Drags clips and files out of the panel. SwiftUI's own drag support isn't used, because it can't say
/// when a drag leaves the panel or how it ended.
final class DragOut: NSObject, NSDraggingSource {
    /// Called once, when the drag leaves the panel.
    var onLeave: () -> Void = {}
    /// Called at the end, with whether something took what was dragged.
    var onEnd: (Bool) -> Void = { _ in }

    private var isDragging = false
    private var hasLeft = false
    private weak var panel: NSPanel?

    /// Starts with the mouse event that is being handled right now.
    func start(_ objects: [NSPasteboardWriting], image: NSImage?, in panel: NSPanel) {
        guard !isDragging, !objects.isEmpty, let view = panel.contentView,
              let event = NSApp.currentEvent, event.window === panel, event.type == .leftMouseDragged else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        let size = image?.size ?? NSSize(width: 32, height: 32)
        let frame = NSRect(x: point.x - 16, y: point.y - size.height + 12, width: size.width, height: size.height)
        let items = objects.enumerated().map { index, object in
            let item = NSDraggingItem(pasteboardWriter: object)
            // One picture stands for all of them.
            item.setDraggingFrame(frame, contents: index == 0 ? image : nil)
            return item
        }
        self.panel = panel
        isDragging = true
        hasLeft = false
        let session = view.beginDraggingSession(with: items, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .none
    }

    /// Only copies: the original stays where it is.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        guard !hasLeft, let panel, !panel.frame.insetBy(dx: -8, dy: -8).contains(screenPoint) else { return }
        hasLeft = true
        onLeave()
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        isDragging = false
        onEnd(operation != [])
        releaseMouse(at: screenPoint)
    }

    /// The drag took the mouse event that SwiftUI is still waiting for.
    private func releaseMouse(at screenPoint: NSPoint) {
        guard let panel, let event = NSEvent.mouseEvent(
            with: .leftMouseUp, location: panel.convertPoint(fromScreen: screenPoint), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 0
        ) else { return }
        NSApp.postEvent(event, atStart: false)
    }
}

extension View {
    /// Calls `start` as soon as the pointer moves with the button down.
    func onDragOut(_ start: @escaping () -> Void) -> some View {
        simultaneousGesture(DragGesture(minimumDistance: 5).onChanged { _ in start() })
    }
}

/// The small card that follows the pointer. macOS adds the number of files itself.
struct DragPreview: View {
    var picture: CGImage?
    var symbol: String?
    var text = ""

    static func image(_ preview: DragPreview) -> NSImage? {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let renderer = ImageRenderer(content: preview.environment(\.colorScheme, isDark ? .dark : .light))
        renderer.scale = 2
        return renderer.nsImage
    }

    var body: some View {
        HStack(spacing: 8) {
            if let picture {
                Image(decorative: picture, scale: 2)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 48, maxHeight: 36)
            } else if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
            }
            Text(text)
                .font(.system(size: 12))
                .lineLimit(1)
                .frame(maxWidth: 200, alignment: .leading)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.15), lineWidth: 0.5) }
        .padding(2)
    }
}
