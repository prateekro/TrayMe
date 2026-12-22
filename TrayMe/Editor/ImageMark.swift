import CoreGraphics
import CoreText
import Foundation

/// One thing drawn on an image.
///
/// Positions and sizes are shares of the image, never pixels or screen points,
/// so a mark lands on the same spot at any zoom and in the exported file.
nonisolated struct ImageMark: Identifiable, Equatable, Sendable {
    nonisolated enum Shape: Equatable, Sendable {
        case pen, line, arrow, rectangle, ellipse, highlight, redaction
        case text(String)
    }

    nonisolated struct Color: Hashable, Sendable {
        var red, green, blue: Double

        static let black = Color(red: 0, green: 0, blue: 0)
        static let white = Color(red: 1, green: 1, blue: 1)

        func cgColor(alpha: Double = 1) -> CGColor {
            CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        }

        var isLight: Bool { 0.2126 * red + 0.7152 * green + 0.0722 * blue > 0.5 }
    }

    nonisolated struct TextStyle: Equatable, Sendable {
        var isBold = true
        var isItalic = false
        /// A box behind the letters, so they can be read on any image.
        var hasBackground = false
    }

    let id: UUID
    var shape: Shape
    /// From (0, 0) at the top left to (1, 1) at the bottom right.
    var points: [CGPoint]
    var color: Color
    /// From 1 to 20. Drives the line width, or the letter size of text.
    var size: Double
    var textStyle: TextStyle

    init(id: UUID = UUID(), shape: Shape, points: [CGPoint], color: Color, size: Double,
         textStyle: TextStyle = TextStyle()) {
        self.id = id
        self.shape = shape
        self.points = points
        self.color = color
        self.size = size
        self.textStyle = textStyle
    }

    // MARK: Geometry

    static func lineWidth(_ size: Double, in area: CGSize) -> Double {
        max(1, size / 1_000 * max(area.width, area.height))
    }

    static func fontSize(_ size: Double, in area: CGSize) -> Double {
        max(6, size / 125 * max(area.width, area.height))
    }

    private func scaled(_ area: CGSize) -> [CGPoint] {
        points.map { CGPoint(x: $0.x * area.width, y: $0.y * area.height) }
    }

    /// The box between the first and last point.
    private func box(_ area: CGSize) -> CGRect {
        let points = scaled(area)
        guard let first = points.first, let last = points.last else { return .zero }
        return CGRect(x: min(first.x, last.x), y: min(first.y, last.y),
                      width: abs(last.x - first.x), height: abs(last.y - first.y))
    }

    private func outline(_ area: CGSize) -> CGPath {
        let points = scaled(area)
        let path = CGMutablePath()
        guard let first = points.first, let last = points.last else { return path }
        switch shape {
        case .pen:
            path.move(to: first)
            if points.count < 3 {
                path.addLine(to: last)
            } else {
                // Curves through the midpoints make a smooth stroke.
                for (a, b) in zip(points.dropFirst(), points.dropFirst(2)) {
                    path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
                }
                path.addLine(to: last)
            }
        case .line, .arrow:
            path.move(to: first)
            path.addLine(to: last)
        case .rectangle, .highlight, .redaction:
            path.addRect(box(area))
        case .ellipse:
            path.addEllipse(in: box(area))
        case .text:
            path.addRect(bounds(in: area))
        }
        return path
    }

    /// The space a mark takes up, used to show the selection.
    func bounds(in area: CGSize) -> CGRect {
        let padding = Self.lineWidth(size, in: area) / 2
        switch shape {
        case .text(let text):
            guard let origin = scaled(area).first else { return .zero }
            let lines = lines(text, fontSize: Self.fontSize(size, in: area))
            let width = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }.max() ?? 0
            let height = Double(lines.count) * Self.lineHeight(Self.fontSize(size, in: area))
            return CGRect(x: origin.x, y: origin.y, width: width, height: height)
        case .highlight, .redaction:
            return box(area)
        case .pen, .line, .arrow, .rectangle, .ellipse:
            return outline(area).boundingBoxOfPath.insetBy(dx: -padding, dy: -padding)
        }
    }

    /// `point` is a share of the image. `tolerance` is in the units of `area`.
    func contains(_ point: CGPoint, in area: CGSize, tolerance: Double) -> Bool {
        let target = CGPoint(x: point.x * area.width, y: point.y * area.height)
        let path = outline(area)
        switch shape {
        case .pen, .line, .arrow:
            let width = Self.lineWidth(size, in: area) + tolerance * 2
            return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
                .contains(target)
        case .rectangle, .ellipse, .highlight, .redaction, .text:
            return path.boundingBoxOfPath.insetBy(dx: -tolerance, dy: -tolerance).contains(target)
        }
    }

    // MARK: Drawing

    /// Draws in a context whose origin is at the top left. Both the preview and
    /// the export use this, so they can't differ.
    func draw(in context: CGContext, area: CGSize) {
        context.saveGState()
        defer { context.restoreGState() }
        let width = Self.lineWidth(size, in: area)
        context.setStrokeColor(color.cgColor())
        context.setFillColor(color.cgColor())
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch shape {
        case .pen, .line, .rectangle, .ellipse:
            context.addPath(outline(area))
            context.strokePath()
        case .arrow:
            drawArrow(in: context, area: area, width: width)
        case .highlight:
            context.setFillColor(color.cgColor(alpha: 0.4))
            context.fill(box(area))
        case .redaction:
            // Solid on purpose: anything see-through or blurred can be read back.
            context.setBlendMode(.copy)
            context.setShouldAntialias(false)
            context.setFillColor(Color.black.cgColor())
            context.fill(box(area).integral)
        case .text(let text):
            drawText(text, in: context, area: area)
        }
    }

    private func drawArrow(in context: CGContext, area: CGSize, width: Double) {
        let points = scaled(area)
        guard let start = points.first, let tip = points.last, start != tip else { return }
        // The direction as a vector of length 1.
        let distance = hypot(tip.x - start.x, tip.y - start.y)
        let dx = (tip.x - start.x) / distance, dy = (tip.y - start.y) / distance
        let length = min(max(CGFloat(width) * 5, 12), distance)
        let half = length / 2
        let base = CGPoint(x: tip.x - dx * length, y: tip.y - dy * length)
        context.move(to: start)
        context.addLine(to: base)
        context.strokePath()
        context.move(to: tip)
        context.addLine(to: CGPoint(x: base.x - dy * half, y: base.y + dx * half))
        context.addLine(to: CGPoint(x: base.x + dy * half, y: base.y - dx * half))
        context.closePath()
        context.fillPath()
    }

    private func drawText(_ text: String, in context: CGContext, area: CGSize) {
        guard let origin = scaled(area).first else { return }
        let fontSize = Self.fontSize(size, in: area)
        drawTextBackground(in: context, area: area)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (index, line) in lines(text, fontSize: fontSize).enumerated() {
            let top = origin.y + Double(index) * Self.lineHeight(fontSize)
            context.textPosition = CGPoint(x: origin.x, y: top + fontSize * 0.95)
            CTLineDraw(line, context)
        }
    }

    func drawTextBackground(in context: CGContext, area: CGSize) {
        guard textStyle.hasBackground, case .text(let text) = shape, !text.isEmpty else { return }
        let fontSize = Self.fontSize(size, in: area)
        let box = bounds(in: area).insetBy(dx: -fontSize * 0.3, dy: -fontSize * 0.1)
        let radius = min(fontSize * 0.25, box.width / 2, box.height / 2)
        context.setFillColor(color.isLight ? Color.black.cgColor(alpha: 0.7) : Color.white.cgColor(alpha: 0.9))
        context.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    static func lineHeight(_ fontSize: Double) -> Double { fontSize * 1.2 }

    private func font(_ fontSize: Double) -> CTFont {
        let font = CTFontCreateUIFontForLanguage(textStyle.isBold ? .emphasizedSystem : .system, fontSize, nil)
            ?? CTFontCreateWithName((textStyle.isBold ? "Helvetica-Bold" : "Helvetica") as CFString, fontSize, nil)
        guard textStyle.isItalic else { return font }
        return CTFontCreateCopyWithSymbolicTraits(font, fontSize, nil, .traitItalic, .traitItalic) ?? font
    }

    private func lines(_ text: String, fontSize: Double) -> [CTLine] {
        let attributes = [
            kCTFontAttributeName: font(fontSize), kCTForegroundColorAttributeName: color.cgColor()
        ] as CFDictionary
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { part in
            CTLineCreateWithAttributedString(
                CFAttributedStringCreate(nil, String(part) as CFString, attributes)
            )
        }
    }
}
