import Foundation
import QuartzCore
import CoreText
import KitBridge
#if os(macOS)
import AppKit
#else
import UIKit
#endif

#if os(watchOS)
/// The drawing of ILSparkCompass, the watch has drawings and no views
public enum ILSparkCompass {}
#else
/// A compass: a dial turned so north is where it is from the heading, ticks every 30°, longer at N, E, S and W, the needle solid
/// to north and outlined to south, and a mark at the top for the heading, the dial and ticks in the stroke color, the needle,
/// the mark and N in the fill color
@objc(ILSparkCompass)
@objcMembers
open class ILSparkCompass: ILSparkView {
    private var compassLayer: CALayer?

    /// degrees clockwise from north, nil draws the dial without the needle
    public var heading: Double? {
        didSet { if heading != oldValue { updateView() } }
    }

    /// the letters of the cardinal points, north first, clockwise
    public var cardinals = ["N", "E", "S", "W"]

    open override var isCircular: Bool { true }

    #if !os(macOS)
    // MARK: - UIView

    open override func layoutSubviews() {
        super.layoutSubviews()
        compassLayer?.frame = bounds
    }
    #endif

    // MARK: - ILSparkView

    open override func updateView() {
        CATransaction.begin()
        CATransaction.setDisableActions(true) // a new layer each update, fading between them flickers
        super.updateView()
        let compassLayer = ILSparkCompass.sparkCompass(heading: heading, cardinals: cardinals, size: frame.size, sparkStyle: style).layer
        replaceContent(self.compassLayer, with: compassLayer)
        self.compassLayer = compassLayer
        CATransaction.commit()
    }
}
#endif

// MARK: - Drawing

extension ILSparkCompass {
    /// a drawing of the compass at the size
    static func sparkCompass(heading: Double?, cardinals: [String], size: CGSize, sparkStyle: ILSparkStyle) -> ILSparkDrawing {
        let lineWidth = max(sparkStyle.width, ILPathlineWidth)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) * 0.42
        let turn = -CGFloat(heading ?? 0) * .pi / 180 // north, clockwise from the top
        func point(_ angle: CGFloat, _ distance: CGFloat) -> CGPoint { // from the top, clockwise, the origin's top left
            CGPoint(x: center.x + sin(angle + turn) * distance, y: center.y - cos(angle + turn) * distance)
        }
        let stroke = sparkStyle.stroke ?? .white, fill = sparkStyle.fill ?? stroke

        let dial = CGMutablePath()
        dial.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        for degree in stride(from: 0, to: 360, by: 30) {
            let angle = CGFloat(degree) * .pi / 180, length = degree % 90 == 0 ? radius * 0.16 : radius * 0.08
            dial.move(to: point(angle, radius))
            dial.addLine(to: point(angle, radius - length))
        }
        var shapes = [ILSparkShape(path: dial, fill: nil, stroke: stroke, lineWidth: lineWidth)]

        let fontSize = max(radius * 0.18, 8)
        let font = sparkStyle.font.map { CTFontCreateCopyWithAttributes($0 as CTFont, fontSize, nil, nil) }
            ?? CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
        let texts = cardinals.prefix(4).enumerated().map { index, letter in
            let at = point(CGFloat(index) * .pi / 2, radius * 0.68)
            return ILSparkText(text: letter, frame: CGRect(x: at.x - fontSize, y: at.y - fontSize * 0.6, width: fontSize * 2, height: fontSize * 1.2),
                               font: font, color: index == 0 ? fill : stroke)
        }

        if heading != nil { // the needle, solid to north, outlined to south, and the lubber mark fixed at the top
            let side = radius * 0.08
            let north = CGMutablePath(), south = CGMutablePath(), lubber = CGMutablePath()
            north.addLines(between: [point(0, radius * 0.5), point(.pi / 2, side), point(-.pi / 2, side)])
            north.closeSubpath()
            south.addLines(between: [point(.pi, radius * 0.5), point(.pi / 2, side), point(-.pi / 2, side)])
            south.closeSubpath()
            lubber.addLines(between: [CGPoint(x: center.x, y: center.y - radius + side * 2), CGPoint(x: center.x - side, y: center.y - radius - side),
                                      CGPoint(x: center.x + side, y: center.y - radius - side)])
            lubber.closeSubpath()
            shapes += [ILSparkShape(path: north, fill: fill, stroke: nil), ILSparkShape(path: south, fill: nil, stroke: fill, lineWidth: lineWidth),
                       ILSparkShape(path: lubber, fill: fill, stroke: nil)]
        }
        return ILSparkDrawing(size: size, shapes: shapes, texts: texts)
    }

    /// a drawing of the compass at the
    /// @param heading provided, in the
    /// @param style provided, e.g. for an ILDrawingView, an ILDrawingCanvas in SwiftUI, or an image
    public static func drawing(heading: Double?, style: ILSparkStyle) -> ILDrawing {
        ILDrawingBlock { rect, context in
            sparkCompass(heading: heading, cardinals: ["N", "E", "S", "W"], size: rect.size, sparkStyle: style).draw(at: rect.origin, in: context)
        }
    }

}

/* Copyright © 2026, Alf Watt (alf@istumbler.net) All rights reserved. */
