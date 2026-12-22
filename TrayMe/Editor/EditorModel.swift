import AppKit
import Foundation
import Observation
import SwiftUI

/// The state of one image editor window.
@Observable
final class EditorModel {
    nonisolated enum Tool: String, CaseIterable, Identifiable, Sendable {
        case select, pen, line, arrow, rectangle, ellipse, highlight, text, redact, erase

        var id: Self { self }

        var label: String {
            switch self {
            case .select: "Move"
            case .pen: "Draw"
            case .line: "Line"
            case .arrow: "Arrow"
            case .rectangle: "Rectangle"
            case .ellipse: "Ellipse"
            case .highlight: "Highlight"
            case .text: "Text"
            case .redact: "Redact"
            case .erase: "Erase Marks"
            }
        }

        var symbol: String {
            switch self {
            case .select: "cursorarrow"
            case .pen: "scribble"
            case .line: "line.diagonal"
            case .arrow: "arrow.up.right"
            case .rectangle: "rectangle"
            case .ellipse: "circle"
            case .highlight: "highlighter"
            case .text: "textformat"
            case .redact: "rectangle.fill"
            case .erase: "eraser"
            }
        }

        /// Said only where the tool doesn't explain itself.
        var hint: String {
            switch self {
            case .select: "Click a mark to select it, then drag to move it. Double-click text to edit it."
            case .text: "Click where the text should start. Press Return when you're done."
            case .redact: "Drag over what should be hidden. It can't be read back from the copy."
            case .erase: "Click a mark, or drag over several, to remove them."
            case .pen, .line, .arrow, .rectangle, .ellipse, .highlight: ""
            }
        }

        var shape: ImageMark.Shape? {
            switch self {
            case .pen: .pen
            case .line: .line
            case .arrow: .arrow
            case .rectangle: .rectangle
            case .ellipse: .ellipse
            case .highlight: .highlight
            case .redact: .redaction
            case .select, .text, .erase: nil
            }
        }
    }

    nonisolated struct TextDraft: Equatable, Sendable {
        var mark: ImageMark
        var text: String
        /// True when an existing mark is being changed.
        var isExisting: Bool
    }

    private(set) var document: EditorDocument
    private(set) var undoStack: [EditorDocument] = []
    private(set) var redoStack: [EditorDocument] = []
    /// The image as it should look now, small enough to draw quickly, without marks.
    private(set) var preview: CGImage?
    private(set) var isBusy = false
    private(set) var message: String?

    var tool = Tool.pen {
        didSet {
            commitText()
            selection = nil
        }
    }
    // The style of the next mark. Changing it also changes the selected mark, or the text being typed.
    var color = EditorModel.swatches[0].color { didSet { restyle("color") { $0.color = color } } }
    var size = 4.0 { didSet { restyle("size") { $0.size = size } } }
    var textStyle = ImageMark.TextStyle() { didSet { restyle("text") { $0.textStyle = textStyle } } }
    private(set) var draft: ImageMark?
    var textDraft: TextDraft?
    var selection: ImageMark.ID?
    /// 1 fits the image in the window.
    private(set) var zoom = 1.0
    /// The part to keep while cropping, in shares of the image. Nil when not cropping.
    var crop: CGRect?
    var cropRatio: Double? { didSet { fitCropToRatio() } }

    @ObservationIgnored let dpi: Double
    @ObservationIgnored private let original: EditorDocument
    @ObservationIgnored private var saved: EditorDocument
    @ObservationIgnored private var isRendering = false
    @ObservationIgnored private var needsRender = false
    @ObservationIgnored private var moveStart: (mark: ImageMark, point: CGPoint)?
    @ObservationIgnored private var lookStart: EditorDocument?
    @ObservationIgnored private var lastRestyle: (key: String, time: ContinuousClock.Instant)?
    @ObservationIgnored private var renderedLimit = EditorModel.previewPixels
    @ObservationIgnored private var messageTask: Task<Void, Never>?

    nonisolated struct Swatch: Identifiable, Sendable {
        let name: String
        let color: ImageMark.Color
        var id: String { name }
    }

    static let swatches = [
        Swatch(name: "Red", color: .init(red: 0.93, green: 0.2, blue: 0.18)),
        Swatch(name: "Yellow", color: .init(red: 1, green: 0.8, blue: 0)),
        Swatch(name: "Green", color: .init(red: 0.2, green: 0.72, blue: 0.35)),
        Swatch(name: "Blue", color: .init(red: 0, green: 0.48, blue: 1)),
        Swatch(name: "Black", color: .black),
        Swatch(name: "White", color: .white)
    ]
    static let zoomSteps = [1.0, 1.5, 2, 3, 4]
    static let previewPixels = 1_800
    private static let maxUndo = 50

    init(image: CGImage, dpi: Double = 72) {
        let document = EditorDocument(image: image)
        self.document = document
        self.original = document
        self.saved = document
        self.dpi = dpi
        updatePreview()
    }

    var hasUnsavedChanges: Bool { document != saved || textDraft != nil }

    // MARK: Undo

    var canUndo: Bool { !undoStack.isEmpty && !isBusy }
    var canRedo: Bool { !redoStack.isEmpty && !isBusy }

    func undo() {
        guard canUndo, let last = undoStack.popLast() else { return }
        redoStack.append(document)
        restore(last)
    }

    func redo() {
        guard canRedo, let next = redoStack.popLast() else { return }
        undoStack.append(document)
        restore(next)
    }

    var canRevert: Bool { document != original && !isBusy }

    /// Goes back to the image as it was opened. This can be undone too.
    func revert() {
        guard canRevert else { return }
        remember(document)
        restore(original)
    }

    private func restore(_ other: EditorDocument) {
        let mustRender = other.image !== document.image || other.look != document.look
        document = other
        selection = nil
        textDraft = nil
        crop = nil
        lastRestyle = nil
        if mustRender { updatePreview() }
    }

    private func remember(_ old: EditorDocument) {
        undoStack.append(old)
        if undoStack.count > Self.maxUndo { undoStack.removeFirst() }
        redoStack = []
        lastRestyle = nil
    }

    private func change(_ edit: (inout EditorDocument) -> Void) {
        let old = document
        edit(&document)
        if document != old { remember(old) }
    }

    // MARK: Style

    var selectedMark: ImageMark? { document.marks.first { $0.id == selection } }

    /// The kind of mark that the style controls act on now. Nil when there is nothing to style.
    var styledShape: ImageMark.Shape? {
        if textDraft != nil || tool == .text { return .text("") }
        let shape = tool == .select ? selectedMark?.shape : tool.shape
        return shape == .redaction ? nil : shape
    }

    /// Dragging a slider or picking a color sends many small changes. They become one undo step.
    private func restyle(_ key: String, _ edit: (inout ImageMark) -> Void) {
        if textDraft != nil {
            edit(&textDraft!.mark)
            return
        }
        guard let index = document.marks.firstIndex(where: { $0.id == selection }) else { return }
        let old = document
        edit(&document.marks[index])
        guard document != old else { return }
        let time = ContinuousClock.now
        if let last = lastRestyle, last.key == key, time - last.time < .seconds(1) {
            lastRestyle = (key, time)
        } else {
            remember(old)
            lastRestyle = (key, time)
        }
    }

    /// Shows the style of a mark in the controls.
    private func select(_ mark: ImageMark?) {
        selection = mark?.id
        guard let mark else { return }
        color = mark.color
        size = mark.size
        textStyle = mark.textStyle
    }

    // MARK: Zoom

    func zoom(to value: Double) {
        zoom = min(max(value, Self.zoomSteps[0]), Self.zoomSteps[Self.zoomSteps.count - 1])
        if previewLimit != renderedLimit { updatePreview() }
    }

    func zoomIn() { zoom(to: Self.zoomSteps.first { $0 > zoom + 0.01 } ?? zoom) }
    func zoomOut() { zoom(to: Self.zoomSteps.last { $0 < zoom - 0.01 } ?? zoom) }

    /// Zoomed in, more of the image's own pixels are needed to stay sharp.
    private var previewLimit: Int { Self.previewPixels * (zoom > 1.2 ? 2 : 1) }

    // MARK: Pointer

    /// Points are shares of the image. `area` is the size it is shown at.
    func pointerDown(_ point: CGPoint, area: CGSize, isDoubleClick: Bool = false) {
        if textDraft != nil {
            commitText()
            return
        }
        switch tool {
        case .select:
            let hit = mark(at: point, area: area)
            select(hit)
            moveStart = hit.map { ($0, point) }
            if isDoubleClick, let hit, case .text(let text) = hit.shape {
                moveStart = nil
                textDraft = TextDraft(mark: hit, text: text, isExisting: true)
            }
        case .erase:
            lookStart = document
            erase(point, area: area)
        case .text:
            // The click is the middle of the line, moved up if the line would leave the image.
            let line = ImageMark.lineHeight(ImageMark.fontSize(size, in: area)) / area.height
            let origin = CGPoint(x: point.x, y: max(0, min(point.y - line / 2, 1 - line)))
            let mark = ImageMark(shape: .text(""), points: [origin], color: color, size: size, textStyle: textStyle)
            textDraft = TextDraft(mark: mark, text: "", isExisting: false)
        case .pen, .line, .arrow, .rectangle, .ellipse, .highlight, .redact:
            guard let shape = tool.shape else { return }
            draft = ImageMark(shape: shape, points: [point], color: color, size: size)
        }
    }

    func pointerMoved(_ point: CGPoint, area: CGSize) {
        if draft != nil {
            if draft?.shape == .pen {
                draft?.points.append(point)
            } else if let first = draft?.points.first {
                draft?.points = [first, point]
            }
        } else if tool == .erase {
            erase(point, area: area)
        } else if let moveStart, let index = document.marks.firstIndex(where: { $0.id == moveStart.mark.id }) {
            let dx = point.x - moveStart.point.x, dy = point.y - moveStart.point.y
            document.marks[index].points = moveStart.mark.points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        }
    }

    func pointerUp(_ point: CGPoint, area: CGSize) {
        if let mark = draft {
            draft = nil
            guard let first = mark.points.first else { return }
            let distance = hypot((point.x - first.x) * area.width, (point.y - first.y) * area.height)
            // A click without a drag would leave an invisible mark. A dot with the pen is fine.
            if mark.shape == .pen || distance > 3 {
                change { $0.marks.append(mark) }
            }
        } else if tool == .erase, let start = lookStart {
            lookStart = nil
            if document != start { remember(start) }
        } else if let start = moveStart {
            moveStart = nil
            if let index = document.marks.firstIndex(where: { $0.id == start.mark.id }),
               document.marks[index] != start.mark {
                var old = document
                old.marks[index] = start.mark
                remember(old)
            }
        }
    }

    private func mark(at point: CGPoint, area: CGSize) -> ImageMark? {
        document.marks.last { $0.contains(point, in: area, tolerance: 6) }
    }

    private func erase(_ point: CGPoint, area: CGSize) {
        if let hit = mark(at: point, area: area) {
            document.marks.removeAll { $0.id == hit.id }
        }
    }

    func deleteSelection() {
        guard let selection else { return }
        change { $0.marks.removeAll { $0.id == selection } }
        self.selection = nil
    }

    func clearMarks() {
        change { $0.marks = [] }
    }

    // MARK: Text

    func commitText() {
        guard let draft = textDraft else { return }
        textDraft = nil
        let text = draft.text.trimmingCharacters(in: .newlines)
        let isEmpty = text.trimmingCharacters(in: .whitespaces).isEmpty
        change { document in
            if let index = document.marks.firstIndex(where: { $0.id == draft.mark.id }) {
                if isEmpty {
                    document.marks.remove(at: index)
                } else {
                    document.marks[index] = draft.mark
                    document.marks[index].shape = .text(text)
                }
            } else if !isEmpty {
                var mark = draft.mark
                mark.shape = .text(text)
                document.marks.append(mark)
            }
        }
    }

    // MARK: Color changes

    var look: Look {
        get { document.look }
        set {
            guard newValue != document.look else { return }
            if lookStart == nil { remember(document) }
            document.look = newValue
            updatePreview()
        }
    }

    /// Makes one slider drag a single undo step.
    func lookIsChanging(_ isChanging: Bool) {
        if isChanging {
            lookStart = document
        } else if let start = lookStart {
            lookStart = nil
            if document != start { remember(start) }
        }
    }

    /// Renders the newest state, one at a time. States in between are skipped.
    private func updatePreview() {
        needsRender = true
        guard !isRendering else { return }
        isRendering = true
        Task {
            while needsRender {
                needsRender = false
                renderedLimit = previewLimit
                preview = await EditorRenderer.preview(document, maxPixels: renderedLimit)
            }
            isRendering = false
        }
    }

    // MARK: Changing pixels

    @discardableResult
    func apply(_ transform: EditorRenderer.Change) -> Task<Void, Never>? {
        guard !isBusy else { return nil }
        commitText()
        isBusy = true
        let old = document
        return Task {
            let image = await EditorRenderer.apply(transform, to: old)
            isBusy = false
            guard let image else { return say("This change didn't work") }
            remember(old)
            document = EditorDocument(image: image)
            selection = nil
            crop = nil
            updatePreview()
        }
    }

    func startCrop() {
        commitText()
        selection = nil
        crop = CGRect(x: 0, y: 0, width: 1, height: 1)
        cropRatio = nil
    }

    func finishCrop() {
        guard let part = crop else { return }
        if part == CGRect(x: 0, y: 0, width: 1, height: 1) {
            crop = nil
        } else {
            apply(.crop(part))
        }
    }

    private func fitCropToRatio() {
        guard crop != nil, let cropRatio else { return }
        crop = CropGeometry.largest(ratio: cropRatio, in: document.size)
    }

    // MARK: Saving

    func pngData() async -> Data? {
        commitText()
        isBusy = true
        defer { isBusy = false }
        return await EditorRenderer.png(document, dpi: dpi)
    }

    func markSaved(_ text: String) {
        saved = document
        say(text)
    }

    func say(_ text: String) {
        messageTask?.cancel()
        message = text
        messageTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { message = nil }
        }
    }
}

/// Crop math in shares of the image.
nonisolated enum CropGeometry {
    static func largest(ratio: Double, in image: CGSize) -> CGRect {
        let imageRatio = image.width / image.height
        let width = min(1, ratio / imageRatio), height = min(1, imageRatio / ratio)
        return CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }

    /// The box between two points, held inside the image and to the ratio.
    static func box(from start: CGPoint, to end: CGPoint, ratio: Double?, in image: CGSize) -> CGRect {
        let goesRight = end.x >= start.x, goesDown = end.y >= start.y
        var width = abs(end.x - start.x), height = abs(end.y - start.y)
        if let ratio {
            // Work in shares: one share of width is image.width pixels.
            let share = ratio * image.height / image.width
            let roomX = goesRight ? 1 - start.x : start.x, roomY = goesDown ? 1 - start.y : start.y
            height = min(max(height, width / share), roomY, roomX / share)
            width = height * share
        }
        return CGRect(x: goesRight ? start.x : start.x - width, y: goesDown ? start.y : start.y - height,
                      width: width, height: height)
    }

    static func moved(_ box: CGRect, dx: Double, dy: Double) -> CGRect {
        CGRect(x: min(max(box.minX + dx, 0), 1 - box.width), y: min(max(box.minY + dy, 0), 1 - box.height),
               width: box.width, height: box.height)
    }
}
