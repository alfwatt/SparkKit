#if !os(watchOS)
import QuartzCore
#endif
import Foundation
import CoreText
import KitBridge
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// a filled or stroked path of a spark view, a shape layer in the view, or drawn into a context by a cell
struct ILSparkShape {
    var path: CGPath
    var fill: ILColor?
    var stroke: ILColor?
    var lineWidth: CGFloat = 0
    var evenOdd = false
    var lineCap: CGLineCap = .butt
    var lineDash: [CGFloat] = []
    /// only the part of the shape in the rect is drawn
    var mask: CGRect?

    #if !os(watchOS)
    /// a shape layer of the shape, in the
    /// @param bounds provided
    func layer(bounds: CGRect) -> CAShapeLayer {
        let shapeLayer = CAShapeLayer()
        shapeLayer.frame = bounds
        shapeLayer.path = path
        shapeLayer.fillColor = fill?.cgColor
        shapeLayer.fillRule = evenOdd ? .evenOdd : .nonZero
        shapeLayer.strokeColor = stroke?.cgColor
        shapeLayer.lineWidth = lineWidth
        shapeLayer.lineCap = lineCap == .round ? .round : lineCap == .square ? .square : .butt
        if !lineDash.isEmpty {
            shapeLayer.lineDashPattern = lineDash.map { NSNumber(value: Double($0)) }
        }
        shapeLayer.mask = mask.map(ILSparkMeter.maskLayer)
        return shapeLayer
    }
    #endif

    /// draw the shape into the
    /// @param context provided, as its shape layer draws it
    func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        if let mask {
            context.clip(to: mask)
        }
        if let fill {
            context.addPath(path)
            context.setFillColor(fill.cgColor)
            context.fillPath(using: evenOdd ? .evenOdd : .winding)
        }
        if let stroke, lineWidth > 0 { // a shape layer doesn't stroke a zero width line, CoreGraphics strokes a hairline
            context.addPath(path)
            context.setStrokeColor(stroke.cgColor)
            context.setLineWidth(lineWidth)
            context.setLineCap(lineCap)
            context.setLineDash(phase: 0, lengths: lineDash)
            context.strokePath()
        }
    }
}

/// a centered line of text of a spark view, a text layer in the view, or drawn into a context by a cell
struct ILSparkText {
    var text: String
    var frame: CGRect
    var font: CTFont
    var color: ILColor?

    #if !os(watchOS)
    /// a text layer of the line
    var layer: CATextLayer {
        ILSparkMeter.textLayer(text, frame: frame, font: font, color: color)
    }
    #endif

    /// draw the line into the
    /// @param context provided, which has its origin top left, centered and truncated as its text layer draws it
    func draw(in context: CGContext) {
        guard let color else { return }
        func line(_ string: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
            ]) as CFAttributedString)
        }
        var textLine = line(text)
        if CGFloat(CTLineGetTypographicBounds(textLine, nil, nil, nil)) > frame.width,
           let truncated = CTLineCreateTruncatedLine(textLine, Double(frame.width), .end, line("\u{2026}")) {
            textLine = truncated
        }
        let width = CGFloat(CTLineGetTypographicBounds(textLine, nil, nil, nil))
        context.saveGState()
        defer { context.restoreGState() }
        context.textMatrix = .identity
        context.translateBy(x: frame.minX + (frame.width - width) / 2, y: frame.minY + CTFontGetAscent(font))
        context.scaleBy(x: 1, y: -1) // CoreText draws from the baseline up, the context's origin is top left
        context.textPosition = .zero
        CTLineDraw(textLine, context)
    }
}

/// the shapes and lines of text of a spark view at a size, which are its content layer, or drawn into a context by a cell
struct ILSparkDrawing {
    var size: CGSize
    /// the shapes, from back to front
    var shapes: [ILSparkShape] = []
    /// the lines of text, in front of the shapes
    var texts: [ILSparkText] = []

    #if !os(watchOS)
    /// a layer with a shape layer for each shape and a text layer for each line of text
    var layer: CALayer {
        let drawingLayer = CALayer()
        drawingLayer.frame = CGRect(origin: .zero, size: size)
        for shape in shapes {
            drawingLayer.addSublayer(shape.layer(bounds: drawingLayer.bounds))
        }
        for text in texts {
            drawingLayer.addSublayer(text.layer)
        }
        return drawingLayer
    }
    #endif

    /// draw the shapes and text at the
    /// @param origin provided, in the
    /// @param context provided, which has its origin top left
    func draw(at origin: CGPoint, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y)
        for shape in shapes {
            shape.draw(in: context)
        }
        for text in texts {
            text.draw(in: context)
        }
    }
}
