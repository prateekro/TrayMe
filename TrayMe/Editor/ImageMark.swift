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

        func cgColor(alpha: Double = 1) -> CGColor {
            CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        }
    }

    let id: UUID
    var shape: Shape
    /// From (0, 0) at the top left to (1, 1) at the bottom right.
    var points: [CGPoint]
    var color: Color
    /// From 1 to 20. Drives the line width, or the letter size of text.
    var size: Double

    init(id: UUID = UUID(), shape: Shape, points: [CGPoint], color: Color, size: Double) {
        self.id = id
        self.shape = shape
        self.points = points
        self.color = color
        self.size = size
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
            let lines = Self.lines(text, fontSize: Self.fontSize(size, in: area), color: color.cgColor())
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
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (index, line) in Self.lines(text, fontSize: fontSize, color: color.cgColor()).enumerated() {
            let top = origin.y + Double(index) * Self.lineHeight(fontSize)
            context.textPosition = CGPoint(x: origin.x, y: top + fontSize * 0.95)
            CTLineDraw(line, context)
        }
    }

    static func lineHeight(_ fontSize: Double) -> Double { fontSize * 1.2 }

    private static func lines(_ text: String, fontSize: Double, color: CGColor) -> [CTLine] {
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color] as CFDictionary
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { part in
            CTLineCreateWithAttributedString(
                CFAttributedStringCreate(nil, String(part) as CFString, attributes)
            )
        }
    }
}
