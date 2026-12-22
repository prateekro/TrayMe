import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ImageEditorView: View {
    @Bindable var editor: EditorModel
    let clipboard: ClipboardManager
    @State private var showsAdjustments = false
    @State private var showsResize = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            styleBar
            Divider()
            HStack(spacing: 0) {
                EditorCanvas(editor: editor)
                    .background(.quinary)
                if showsAdjustments {
                    Divider()
                    AdjustmentsView(editor: editor)
                        .frame(width: 220)
                }
            }
            Divider()
            footer
        }
        .frame(minWidth: 760, minHeight: 460)
        .onDeleteCommand { editor.deleteSelection() }
        .onExitCommand {
            if editor.crop != nil {
                editor.crop = nil
            } else {
                editor.textDraft = nil
                editor.selection = nil
            }
        }
    }

    // MARK: Tools

    private var toolbar: some View {
        HStack(spacing: 2) {
            if editor.crop == nil {
                ForEach(EditorModel.Tool.allCases) { tool in
                    IconButton(tool.label, symbol: tool.symbol, isOn: editor.tool == tool) { editor.tool = tool }
                }
            } else {
                cropControls
            }
            Spacer()
            IconButton("Crop", symbol: "crop", isOn: editor.crop != nil) {
                editor.crop == nil ? editor.startCrop() : (editor.crop = nil)
            }
            IconButton("Rotate Left", symbol: "rotate.left") { editor.apply(.rotateLeft) }
            IconButton("Rotate Right", symbol: "rotate.right") { editor.apply(.rotateRight) }
            IconButton("Flip Horizontally", symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right") {
                editor.apply(.flipHorizontal)
            }
            IconButton("Flip Vertically", symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down") {
                editor.apply(.flipVertical)
            }
            IconButton("Resize", symbol: "arrow.up.left.and.arrow.down.right") { showsResize = true }
                .popover(isPresented: $showsResize, arrowEdge: .bottom) {
                    ResizeView(size: editor.document.size) { width, height in
                        showsResize = false
                        editor.apply(.resize(width: width, height: height))
                    }
                }
            IconButton("Colors", symbol: "slider.horizontal.3", isOn: showsAdjustments) { showsAdjustments.toggle() }
        }
        .padding([.horizontal, .top], 8)
        .disabled(editor.isBusy)
    }

    /// Shows only what the current tool can use, or one line about what it does.
    private var styleBar: some View {
        HStack(spacing: 6) {
            if editor.crop != nil {
                hint("Drag to choose the part to keep.")
            } else {
                if let shape = editor.styledShape { styleControls(for: shape) }
                hint(editor.styledShape == nil || editor.tool == .text ? editor.tool.hint : "")
                Spacer(minLength: 0)
                if editor.tool == .erase {
                    Button("Remove All Marks") { editor.clearMarks() }
                        .controlSize(.small)
                        .disabled(editor.document.marks.isEmpty)
                }
                if editor.selection != nil {
                    IconButton("Delete Mark", symbol: "trash") { editor.deleteSelection() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 24)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .disabled(editor.isBusy)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    @ViewBuilder
    private func styleControls(for shape: ImageMark.Shape) -> some View {
        ForEach(EditorModel.swatches) { swatch in
            SwatchButton(swatch: swatch, isOn: editor.color == swatch.color) { editor.color = swatch.color }
        }
        ColorPicker("More Colors", selection: colorBinding, supportsOpacity: false)
            .labelsHidden()
            .help("More Colors")
        if shape != .highlight {
            Slider(value: $editor.size, in: 1...20)
                .frame(width: 90)
                .controlSize(.small)
                .help("Size")
                .accessibilityLabel("Size")
                .padding(.horizontal, 6)
        }
        if case .text = shape {
            IconButton("Bold", symbol: "bold", isOn: editor.textStyle.isBold) { editor.textStyle.isBold.toggle() }
            IconButton("Italic", symbol: "italic", isOn: editor.textStyle.isItalic) {
                editor.textStyle.isItalic.toggle()
            }
            IconButton("Background", symbol: "a.square.fill", isOn: editor.textStyle.hasBackground) {
                editor.textStyle.hasBackground.toggle()
            }
        }
    }

    private var cropControls: some View {
        HStack(spacing: 8) {
            Picker("Shape", selection: $editor.cropRatio) {
                Text("Free").tag(Double?.none)
                Text("Square").tag(Double?.some(1))
                Text("4:3").tag(Double?.some(4.0 / 3))
                Text("16:9").tag(Double?.some(16.0 / 9))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Button("Cancel") { editor.crop = nil }
            Button("Crop") { editor.finishCrop() }
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.small)
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(.sRGB, red: editor.color.red, green: editor.color.green, blue: editor.color.blue) },
            set: { color in
                guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                editor.color = .init(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
            }
        )
    }

    // MARK: Saving

    private var footer: some View {
        HStack(spacing: 8) {
            Button("Undo", systemImage: "arrow.uturn.backward") { editor.undo() }
                .keyboardShortcut("z")
                .disabled(!editor.canUndo || editor.textDraft != nil)
            Button("Redo", systemImage: "arrow.uturn.forward") { editor.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!editor.canRedo || editor.textDraft != nil)
            Button("Revert to Original", systemImage: "arrow.counterclockwise.circle") { editor.revert() }
                .disabled(!editor.canRevert || editor.textDraft != nil)
                .help("Revert to Original")
            zoomControls
                .padding(.horizontal, 6)
            Text("\(editor.document.image.width) × \(editor.document.image.height)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()
            if editor.isBusy { ProgressView().controlSize(.small) }
            if let message = editor.message {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Button("Export…") { export() }
                .keyboardShortcut("s")
            Button("Save to Clipboard History") {
                Task {
                    guard let png = await editor.pngData() else { return editor.say("The image couldn't be saved") }
                    await clipboard.addImage(png).value
                    editor.markSaved("Saved")
                }
            }
            Button("Copy") {
                Task {
                    guard let png = await editor.pngData() else { return editor.say("The image couldn't be copied") }
                    clipboard.copyImage(png)
                    editor.markSaved("Copied")
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .labelStyle(.iconOnly)
        .controlSize(.regular)
        .padding(10)
        .disabled(editor.isBusy || editor.crop != nil)
    }

    private var zoomControls: some View {
        HStack(spacing: 0) {
            IconButton("Zoom Out", symbol: "minus.magnifyingglass") { editor.zoomOut() }
                .keyboardShortcut("-")
            Button { editor.zoom(to: 1) } label: {
                Text(editor.zoom == 1 ? "Fit" : editor.zoom.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("0")
            .help("Fit in the Window")
            IconButton("Zoom In", symbol: "plus.magnifyingglass") { editor.zoomIn() }
                .keyboardShortcut("=")
        }
    }

    private func export() {
        Task {
            guard let png = await editor.pngData() else { return editor.say("The image couldn't be exported") }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "Image"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                try png.write(to: url, options: .atomic)
                editor.markSaved("Exported")
            } catch {
                editor.say(error.localizedDescription)
            }
        }
    }
}

private struct SwatchButton: View {
    let swatch: EditorModel.Swatch
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(.sRGB, red: swatch.color.red, green: swatch.color.green, blue: swatch.color.blue))
                .strokeBorder(.primary.opacity(0.25), lineWidth: 0.5)
                .frame(width: 14, height: 14)
                .padding(3)
                .overlay { if isOn { Circle().strokeBorder(.tint, lineWidth: 1.5) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(swatch.name)
        .accessibilityLabel(swatch.name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Canvas

private struct EditorCanvas: View {
    @Bindable var editor: EditorModel
    @State private var isPressed = false
    @State private var pinchStart: Double?
    @State private var cropDrag: (start: CGPoint, box: CGRect?)?
    @FocusState private var isTyping: Bool

    var body: some View {
        GeometryReader { proxy in
            ScrollView([.horizontal, .vertical]) {
                image(Self.fit(editor.document.size, in: proxy.size, zoom: editor.zoom))
                    .padding(Self.margin)
                    .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
            }
            .scrollIndicators(editor.zoom > 1 ? .automatic : .never)
            .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
            .defaultScrollAnchor(.center)
        }
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { pinch in
                    let start = pinchStart ?? editor.zoom
                    pinchStart = start
                    editor.zoom(to: start * pinch.magnification)
                }
                .onEnded { _ in pinchStart = nil }
        )
    }

    private func image(_ size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            if let preview = editor.preview {
                Image(decorative: preview, scale: 1)
                    .resizable()
                    .interpolation(.high)
            }
            Canvas { context, size in
                context.withCGContext { cg in draw(in: cg, size: size) }
            }
            .accessibilityElement()
            .accessibilityLabel("Image with \(editor.document.marks.count) marks")
            if let draft = editor.textDraft { textField(draft, area: size) }
            if let crop = editor.crop { CropOverlay(box: crop) }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(.rect)
        .pointerStyle(pointerStyle)
        .gesture(pointer(area: size))
    }

    private var pointerStyle: PointerStyle {
        if editor.crop != nil { return .rectSelection }
        return switch editor.tool {
        case .select: .default
        case .text: .horizontalText
        case .pen, .line, .arrow, .rectangle, .ellipse, .highlight, .redact, .erase: .rectSelection
        }
    }

    private func draw(in context: CGContext, size: CGSize) {
        for mark in editor.document.marks where mark.id != editor.textDraft?.mark.id {
            mark.draw(in: context, area: size)
        }
        editor.draft?.draw(in: context, area: size)
        if let typed = editor.textDraft {
            // The letters come from the text field, which lies on top.
            var mark = typed.mark
            mark.shape = .text(typed.text)
            mark.drawTextBackground(in: context, area: size)
        }
        if let mark = editor.document.marks.first(where: { $0.id == editor.selection }), editor.textDraft == nil {
            context.setStrokeColor(NSColor.controlAccentColor.cgColor)
            context.setLineWidth(1.5)
            context.setLineDash(phase: 0, lengths: [5, 3])
            context.stroke(mark.bounds(in: size).insetBy(dx: -5, dy: -5))
        }
    }

    private func textField(_ draft: EditorModel.TextDraft, area: CGSize) -> some View {
        let fontSize = ImageMark.fontSize(draft.mark.size, in: area)
        let origin = draft.mark.points.first ?? .zero
        let color = Color(.sRGB, red: draft.mark.color.red, green: draft.mark.color.green, blue: draft.mark.color.blue)
        return TextField("Label", text: Binding(
            get: { editor.textDraft?.text ?? "" },
            set: { editor.textDraft?.text = $0 }
        ), prompt: Text(verbatim: ""))
        .textFieldStyle(.plain)
        .background(alignment: .leading) {
            if draft.text.isEmpty { Text("Text").opacity(0.45).accessibilityHidden(true) }
        }
        .font(.system(size: fontSize, weight: draft.mark.textStyle.isBold ? .bold : .regular))
        .italic(draft.mark.textStyle.isItalic)
        .foregroundStyle(color)
        .focused($isTyping)
        .onSubmit { editor.commitText() }
        // The click that made this field is still going on, so take the keyboard after it.
        .onAppear { Task { isTyping = true } }
        .frame(width: max(80, (1 - origin.x) * area.width), alignment: .leading)
        .overlay(alignment: .bottom) { color.opacity(0.45).frame(height: 1) }
        .offset(x: origin.x * area.width, y: origin.y * area.height)
        .id(draft.mark.id)
    }

    private func pointer(area: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let point = Self.share(drag.location, of: area)
                if editor.crop != nil {
                    dragCrop(from: Self.share(drag.startLocation, of: area), to: point)
                } else if isPressed {
                    editor.pointerMoved(point, area: area)
                } else {
                    isPressed = true
                    editor.pointerDown(point, area: area, isDoubleClick: NSApp.currentEvent?.type == .leftMouseDown
                        && NSApp.currentEvent?.clickCount == 2)
                }
            }
            .onEnded { drag in
                if editor.crop != nil {
                    cropDrag = nil
                } else if isPressed {
                    editor.pointerUp(Self.share(drag.location, of: area), area: area)
                }
                isPressed = false
            }
    }

    /// Dragging inside a box moves it. Dragging anywhere else draws a new one.
    private func dragCrop(from start: CGPoint, to point: CGPoint) {
        if cropDrag == nil {
            let isWhole = editor.crop == CGRect(x: 0, y: 0, width: 1, height: 1)
            let box = editor.crop.flatMap { !isWhole && $0.contains(start) ? $0 : nil }
            cropDrag = (start, box)
        }
        guard let cropDrag else { return }
        if let box = cropDrag.box {
            editor.crop = CropGeometry.moved(box, dx: point.x - start.x, dy: point.y - start.y)
        } else {
            let box = CropGeometry.box(from: start, to: point, ratio: editor.cropRatio, in: editor.document.size)
            if box.width > 0.01, box.height > 0.01 { editor.crop = box }
        }
    }

    private static func share(_ point: CGPoint, of area: CGSize) -> CGPoint {
        CGPoint(x: min(max(point.x / max(area.width, 1), 0), 1), y: min(max(point.y / max(area.height, 1), 0), 1))
    }

    private static let margin = 16.0

    /// The largest size that keeps the proportions, times the zoom. Small images are only enlarged by zooming.
    private static func fit(_ image: CGSize, in area: CGSize, zoom: Double) -> CGSize {
        let width = area.width - margin * 2, height = area.height - margin * 2
        guard image.width > 0, image.height > 0, width > 0, height > 0 else { return .zero }
        let scale = min(width / image.width, height / image.height, 1) * zoom
        return CGSize(width: image.width * scale, height: image.height * scale)
    }
}

private struct CropOverlay: View {
    let box: CGRect

    var body: some View {
        Canvas { context, size in
            let frame = CGRect(x: box.minX * size.width, y: box.minY * size.height,
                               width: box.width * size.width, height: box.height * size.height)
            var outside = Path(CGRect(origin: .zero, size: size))
            outside.addRect(frame)
            context.fill(outside, with: .color(.black.opacity(0.5)), style: FillStyle(eoFill: true))
            context.stroke(Path(frame.insetBy(dx: 0.5, dy: 0.5)), with: .color(.white), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Side panels

private struct AdjustmentsView: View {
    @Bindable var editor: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            slider("Brightness", $editor.look.brightness)
            slider("Contrast", $editor.look.contrast)
            slider("Saturation", $editor.look.saturation)
            slider("Sharpness", $editor.look.sharpness, in: 0...1)
            Picker("Filter", selection: $editor.look.filter) {
                ForEach(Look.Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Button("Reset All") { editor.look = Look() }
                .disabled(editor.look == Look())
            Spacer()
        }
        .font(.system(size: 12))
        .padding(14)
        .disabled(editor.isBusy)
    }

    private func slider(_ title: String, _ value: Binding<Double>, in range: ClosedRange<Double> = -1...1) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                let shown = Int((value.wrappedValue * 100).rounded())
                Button(shown > 0 ? "+\(shown)" : "\(shown)") { value.wrappedValue = 0 }
                    .buttonStyle(.plain)
                    .monospacedDigit()
                    .foregroundStyle(shown == 0 ? .tertiary : .secondary)
                    .disabled(value.wrappedValue == 0)
                    .help("Reset \(title)")
                    .accessibilityLabel("Reset \(title)")
            }
            Slider(value: value, in: range) { editor.lookIsChanging($0) }
                .controlSize(.small)
                .accessibilityLabel(title)
        }
    }
}

private struct ResizeView: View {
    let size: CGSize
    let resize: (Int, Int) -> Void
    @State private var width: Int
    @State private var height: Int
    @State private var keepsShape = true

    private static let range = 1...16_000

    init(size: CGSize, resize: @escaping (Int, Int) -> Void) {
        self.size = size
        self.resize = resize
        _width = State(initialValue: Int(size.width))
        _height = State(initialValue: Int(size.height))
    }

    var body: some View {
        Form {
            TextField("Width (px)", value: Binding(get: { width }, set: setWidth), format: .number.grouping(.never))
            TextField("Height (px)", value: Binding(get: { height }, set: setHeight), format: .number.grouping(.never))
            Toggle("Keep proportions", isOn: $keepsShape)
            Button("Resize") { resize(width, height) }
                .keyboardShortcut(.defaultAction)
                .disabled(!Self.range.contains(width) || !Self.range.contains(height))
        }
        .frame(width: 200)
        .padding(14)
    }

    private func setWidth(_ value: Int) {
        width = value
        if keepsShape { height = max(1, Int((Double(value) * size.height / size.width).rounded())) }
    }

    private func setHeight(_ value: Int) {
        height = value
        if keepsShape { width = max(1, Int((Double(value) * size.width / size.height).rounded())) }
    }
}
