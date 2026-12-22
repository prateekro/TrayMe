import CoreGraphics
import Foundation
import Testing
@testable import TrayMe

struct EditorTests {
    let red = ImageMark.Color(red: 1, green: 0, blue: 0)

    /// Each corner of a 40 by 20 image has its own color.
    let corners = TestImage.make(width: 40, height: 20) { x, y in
        switch (x < 20, y < 10) {
        case (true, true): (255, 0, 0)      // top left: red
        case (false, true): (0, 255, 0)     // top right: green
        case (true, false): (0, 0, 255)     // bottom left: blue
        case (false, false): (255, 255, 0)  // bottom right: yellow
        }
    }

    @Test func aMarkIsExportedWhereItWasDrawn() {
        let mark = ImageMark(shape: .highlight, points: [CGPoint(x: 0.7, y: 0.1), CGPoint(x: 0.8, y: 0.2)],
                             color: red, size: 1)
        let image = EditorRenderer.flatten(EditorDocument(image: TestImage.solid(400, 200), marks: [mark]))!
        #expect(TestImage.pixel(image, 300, 30)[1] < 200)
        #expect(TestImage.pixel(image, 300, 170) == [255, 255, 255])
        #expect(TestImage.pixel(image, 100, 30) == [255, 255, 255])
        #expect(TestImage.pixel(image, 270, 30) == [255, 255, 255])
    }

    @Test func redactionIsCompletelyBlack() {
        let mark = ImageMark(shape: .redaction, points: [CGPoint(x: 0.25, y: 0.25), CGPoint(x: 0.75, y: 0.75)],
                             color: red, size: 5)
        let noise = TestImage.make(width: 200, height: 100) { x, y in (UInt8(x), UInt8(y), UInt8((x * y) % 255)) }
        let image = EditorRenderer.flatten(EditorDocument(image: noise, marks: [mark]))!
        for x in stride(from: 52, to: 148, by: 7) {
            for y in stride(from: 27, to: 73, by: 7) { #expect(TestImage.pixel(image, x, y) == [0, 0, 0]) }
        }
    }

    @Test func rotatingRightMovesTheTopLeftToTheTopRight() {
        let image = EditorRenderer.transform(corners, .rotateRight)!
        #expect((image.width, image.height) == (20, 40))
        #expect(TestImage.pixel(image, 17, 3) == [255, 0, 0])
        #expect(TestImage.pixel(image, 17, 36) == [0, 255, 0])
        #expect(TestImage.pixel(image, 3, 3) == [0, 0, 255])
    }

    @Test func rotatingLeftMovesTheTopLeftToTheBottomLeft() {
        let image = EditorRenderer.transform(corners, .rotateLeft)!
        #expect(TestImage.pixel(image, 3, 36) == [255, 0, 0])
        #expect(TestImage.pixel(image, 3, 3) == [0, 255, 0])
    }

    @Test func flipping() {
        let sideways = EditorRenderer.transform(corners, .flipHorizontal)!
        #expect(TestImage.pixel(sideways, 3, 3) == [0, 255, 0])
        let upsideDown = EditorRenderer.transform(corners, .flipVertical)!
        #expect(TestImage.pixel(upsideDown, 3, 3) == [0, 0, 255])
    }

    @Test func croppingKeepsThePartThatWasChosen() {
        let image = EditorRenderer.transform(corners, .crop(CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)))!
        #expect((image.width, image.height) == (20, 10))
        #expect(TestImage.pixel(image, 2, 2) == [0, 255, 0])
        #expect(TestImage.pixel(image, 18, 8) == [0, 255, 0])
    }

    @Test func resizing() {
        let image = EditorRenderer.transform(corners, .resize(width: 80, height: 40))!
        #expect((image.width, image.height) == (80, 40))
        #expect(TestImage.pixel(image, 5, 5) == [255, 0, 0])
    }

    @Test func fullSizeIsKept() async {
        let editor = EditorModel(image: TestImage.solid(3_000, 100), dpi: 144)
        #expect(await eventually { editor.preview != nil })
        #expect(editor.preview?.width == EditorModel.previewPixels)
        let png = await editor.pngData()!
        #expect(ImageFiles.encode(png)?.width == 3_000)
    }

    @Test func undoAndRedo() async {
        let editor = EditorModel(image: corners)
        let area = CGSize(width: 400, height: 200)
        editor.tool = .rectangle
        editor.pointerDown(CGPoint(x: 0.1, y: 0.1), area: area)
        editor.pointerMoved(CGPoint(x: 0.5, y: 0.5), area: area)
        editor.pointerUp(CGPoint(x: 0.5, y: 0.5), area: area)
        #expect(editor.document.marks.count == 1)
        await editor.apply(.rotateRight)?.value
        #expect(editor.document.image.width == 20)
        #expect(editor.document.marks.isEmpty)
        editor.undo()
        #expect(editor.document.image.width == 40)
        #expect(editor.document.marks.count == 1)
        editor.undo()
        #expect(editor.document.marks.isEmpty)
        #expect(!editor.canUndo)
        #expect(!editor.hasUnsavedChanges)
        editor.redo()
        editor.redo()
        #expect(editor.document.image.width == 20)
        #expect(!editor.canRedo)
    }

    @Test func aSliderDragIsOneUndoStep() {
        let editor = EditorModel(image: corners)
        editor.lookIsChanging(true)
        for value in stride(from: 0.0, to: 0.5, by: 0.05) { editor.look.brightness = value }
        editor.lookIsChanging(false)
        #expect(editor.undoStack.count == 1)
        editor.undo()
        #expect(editor.look == Look())
    }

    @Test func movingAndErasingMarks() {
        let editor = EditorModel(image: corners)
        let area = CGSize(width: 400, height: 200)
        editor.tool = .redact
        editor.pointerDown(CGPoint(x: 0.1, y: 0.1), area: area)
        editor.pointerMoved(CGPoint(x: 0.3, y: 0.3), area: area)
        editor.pointerUp(CGPoint(x: 0.3, y: 0.3), area: area)
        editor.tool = .select
        editor.pointerDown(CGPoint(x: 0.2, y: 0.2), area: area)
        editor.pointerMoved(CGPoint(x: 0.7, y: 0.7), area: area)
        editor.pointerUp(CGPoint(x: 0.7, y: 0.7), area: area)
        let moved = editor.document.marks[0].points[0]
        #expect(abs(moved.x - 0.6) < 0.001 && abs(moved.y - 0.6) < 0.001)
        editor.tool = .erase
        editor.pointerDown(CGPoint(x: 0.7, y: 0.7), area: area)
        editor.pointerUp(CGPoint(x: 0.7, y: 0.7), area: area)
        #expect(editor.document.marks.isEmpty)
        editor.undo()
        editor.undo()
        #expect(abs(editor.document.marks[0].points[0].x - 0.1) < 0.001)
    }

    @Test func textStaysInsideTheImage() {
        let editor = EditorModel(image: corners)
        let area = CGSize(width: 400, height: 200)
        editor.tool = .text
        editor.pointerDown(CGPoint(x: 0.2, y: 0.99), area: area)
        editor.textDraft?.text = "Label"
        editor.commitText()
        let mark = editor.document.marks[0]
        #expect(mark.bounds(in: area).maxY <= 200.01)
        #expect(mark.contains(CGPoint(x: 0.21, y: 0.97), in: area, tolerance: 0))
        editor.pointerDown(CGPoint(x: 0.5, y: 0.5), area: area)
        editor.commitText()
        #expect(editor.document.marks.count == 1)
    }

    @Test func aClickWithoutADragLeavesNothing() {
        let editor = EditorModel(image: corners)
        editor.tool = .arrow
        editor.pointerDown(CGPoint(x: 0.5, y: 0.5), area: CGSize(width: 400, height: 200))
        editor.pointerUp(CGPoint(x: 0.5, y: 0.5), area: CGSize(width: 400, height: 200))
        #expect(editor.document.marks.isEmpty)
    }

    @Test func cropBoxesKeepTheirShapeInsideTheImage() {
        let size = CGSize(width: 400, height: 200)
        let square = CropGeometry.largest(ratio: 1, in: size)
        #expect(square == CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
        let box = CropGeometry.box(from: CGPoint(x: 0.9, y: 0.1), to: CGPoint(x: 1, y: 1), ratio: 1, in: size)
        #expect(box.maxX <= 1.0001)
        #expect(abs(box.width * 400 - box.height * 200) < 0.01)
        let moved = CropGeometry.moved(square, dx: 5, dy: 5)
        #expect(moved == CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
    }

    @Test func theStyleControlsChangeTheSelectedMark() {
        let editor = EditorModel(image: corners)
        let area = CGSize(width: 400, height: 200)
        editor.tool = .rectangle
        editor.pointerDown(CGPoint(x: 0.1, y: 0.1), area: area)
        editor.pointerMoved(CGPoint(x: 0.5, y: 0.5), area: area)
        editor.pointerUp(CGPoint(x: 0.5, y: 0.5), area: area)
        let before = editor.document
        editor.tool = .select
        editor.color = .black
        #expect(editor.document == before)
        editor.pointerDown(CGPoint(x: 0.3, y: 0.3), area: area)
        editor.pointerUp(CGPoint(x: 0.3, y: 0.3), area: area)
        // Selecting shows the style of the mark and changes nothing.
        #expect(editor.color == EditorModel.swatches[0].color)
        #expect(editor.document == before)
        for size in stride(from: 5.0, to: 15, by: 1) { editor.size = size }
        #expect(editor.document.marks[0].size == 14)
        #expect(editor.undoStack.count == 2)
        editor.undo()
        #expect(editor.document == before)
    }

    @Test func editedTextTakesTheNewStyle() {
        let editor = EditorModel(image: corners)
        let area = CGSize(width: 400, height: 200)
        editor.tool = .text
        editor.pointerDown(CGPoint(x: 0.2, y: 0.5), area: area)
        editor.textDraft?.text = "Label"
        editor.commitText()
        editor.tool = .select
        editor.pointerDown(CGPoint(x: 0.21, y: 0.5), area: area, isDoubleClick: true)
        #expect(editor.textDraft?.isExisting == true)
        editor.textStyle.isItalic = true
        editor.color = .black
        editor.commitText()
        #expect(editor.document.marks.count == 1)
        #expect(editor.document.marks[0].textStyle.isItalic)
        #expect(editor.document.marks[0].color == .black)
    }

    @Test func aBackgroundIsDrawnBehindText() {
        var mark = ImageMark(shape: .text("W"), points: [CGPoint(x: 0.3, y: 0.3)], color: .black, size: 10)
        let blue = TestImage.solid(400, 200, (0, 0, 255))
        let box = mark.bounds(in: CGSize(width: 400, height: 200))
        let plain = EditorRenderer.flatten(EditorDocument(image: blue, marks: [mark]))!
        #expect(TestImage.pixel(plain, Int(box.minX) - 4, Int(box.midY)) == [0, 0, 255])
        mark.textStyle.hasBackground = true
        let filled = EditorRenderer.flatten(EditorDocument(image: blue, marks: [mark]))!
        #expect(TestImage.pixel(filled, Int(box.minX) - 4, Int(box.midY))[0] > 200)
        #expect(TestImage.pixel(filled, 10, 10) == [0, 0, 255])
    }

    @Test func revertingCanBeUndone() async {
        let editor = EditorModel(image: corners)
        #expect(!editor.canRevert)
        await editor.apply(.rotateRight)?.value
        editor.look.filter = .mono
        editor.revert()
        #expect(editor.document.image === corners)
        #expect(!editor.hasUnsavedChanges)
        editor.undo()
        #expect(editor.document.image.width == 20)
        #expect(editor.look.filter == .mono)
    }

    @Test func zoomStopsAtItsLimits() {
        let editor = EditorModel(image: corners)
        editor.zoomOut()
        #expect(editor.zoom == 1)
        editor.zoomIn()
        #expect(editor.zoom == 1.5)
        editor.zoom(to: 2.4)
        editor.zoomOut()
        #expect(editor.zoom == 2)
        for _ in 0..<9 { editor.zoomIn() }
        #expect(editor.zoom == 4)
    }

    @Test func sharpeningKeepsFlatAreasAndEdges() {
        let edge = TestImage.make(width: 200, height: 100) { x, _ in x < 100 ? (80, 80, 80) : (170, 170, 170) }
        let image = EditorRenderer.flatten(EditorDocument(image: edge, look: Look(sharpness: 1)))!
        #expect((image.width, image.height) == (200, 100))
        for x in [0, 40, 199] { #expect(abs(TestImage.pixel(image, x, 0)[0] - (x < 100 ? 80 : 170)) <= 2) }
        #expect(TestImage.pixel(image, 100, 50)[0] > 175)
        #expect(TestImage.pixel(image, 99, 50)[0] < 75)
    }

    @Test func everyFilterWorks() {
        let brown = TestImage.solid(20, 20, (180, 120, 60))
        for filter in Look.Filter.allCases where filter != .none {
            let image = EditorRenderer.flatten(EditorDocument(image: brown, look: Look(filter: filter)))
            #expect(image != nil)
            #expect(image.map { TestImage.pixel($0, 5, 5) } != [180, 120, 60])
        }
    }
}
