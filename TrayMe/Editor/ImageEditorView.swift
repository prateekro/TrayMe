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
            Divider()
            HStack(spacing: 0) {
                EditorCanvas(editor: editor)
                    .padding(16)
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
                separator
                ColorPicker("Color", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .help("Color")
                Slider(value: $editor.size, in: 1...20)
                    .frame(width: 80)
                    .controlSize(.small)
                    .help("Size")
                    .accessibilityLabel("Size")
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
        .padding(8)
        .disabled(editor.isBusy)
    }

    private var separator: some View {
        Divider().frame(height: 16).padding(.horizontal, 6)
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

// MARK: - Canvas

private struct EditorCanvas: View {
    @Bindable var editor: EditorModel
    @State private var isPressed = false
    @State private var cropDrag: (start: CGPoint, box: CGRect?)?
    @FocusState private var isTyping: Bool

    var body: some View {
        GeometryReader { proxy in
            let frame = Self.fit(editor.document.size, in: proxy.size)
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
                if let draft = editor.textDraft { textField(draft, area: frame.size) }
                if let crop = editor.crop { CropOverlay(box: crop) }
            }
            .frame(width: frame.width, height: frame.height)
            .contentShape(.rect)
            .gesture(pointer(area: frame.size))
            .offset(x: frame.minX, y: frame.minY)
        }
    }

    private func draw(in context: CGContext, size: CGSize) {
        for mark in editor.document.marks where mark.id != editor.textDraft?.mark.id {
            mark.draw(in: context, area: size)
        }
        editor.draft?.draw(in: context, area: size)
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
        ), prompt: Text("Text").foregroundStyle(color.opacity(0.45)))
        .textFieldStyle(.plain)
        .font(.system(size: fontSize, weight: .bold))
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

    /// The largest centered frame that keeps the proportions. Small images are not enlarged.
    private static func fit(_ image: CGSize, in area: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0, area.width > 0, area.height > 0 else { return .zero }
        let scale = min(area.width / image.width, area.height / image.height, 1)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: (area.width - size.width) / 2, y: (area.height - size.height) / 2,
                      width: size.width, height: size.height)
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
            Picker("Filter", selection: $editor.look.filter) {
                ForEach(Look.Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Button("Reset") { editor.look = Look() }
                .disabled(editor.look == Look())
            Spacer()
        }
        .font(.system(size: 12))
        .padding(14)
        .disabled(editor.isBusy)
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Slider(value: value, in: -1...1) { editor.lookIsChanging($0) }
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
            TextField("Width", value: Binding(get: { width }, set: setWidth), format: .number.grouping(.never))
            TextField("Height", value: Binding(get: { height }, set: setHeight), format: .number.grouping(.never))
            Toggle("Keep proportions", isOn: $keepsShape)
            Button("Resize") { resize(width, height) }
                .keyboardShortcut(.defaultAction)
                .disabled(!Self.range.contains(width) || !Self.range.contains(height))
        }
        .frame(width: 180)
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
