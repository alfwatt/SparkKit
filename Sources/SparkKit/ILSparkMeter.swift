import Foundation
import QuartzCore
import CoreText
import KitBridge
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: Hints

/// Pie and Ring Drawing Hints
public let ILSparkMeterMinAngleHint = "ILSparkMeterMinAngleHint"
public let ILSparkMeterMaxAngleHint = "ILSparkMeterMaxAngleHint"
public let ILSparkMeterFillClockwiseHint = "ILSparkMeterFillClockwiseHint"
public let ILSparkMeterDialWidthHint = "ILSparkMeterDialWidthHint" // defaults to ILSparkMeterDefaultDialWidth
public let ILSparkMeterRingWidthHint = "ILSparkMeterRingWidthHint" // defaults to ILSparkMeterDefaultRingWidth

/// Defaults
public let ILSparkMeterDefaultDialWidth: CGFloat = 4
public let ILSparkMeterDefaultRingWidth: CGFloat = 8

/// Drawing Style Hint, an ILSparkMeterStyle
public let ILSparkMeterStyleHint = "ILSparkMeterStyleHint"

/// drawing style of the level indicator
@objc public enum ILSparkMeterStyle: Int {
    case textStyle // a textual description of the value
    case verticalStyle // a vertical indicator, like a thermometer
    case horizontalStyle // a horizontal indicator, like a thermometer, the default style
    case squareStyle // a scaled square centered inside of the border
    case circleStyle // a scaled circle centered inside of the border
    case ringStyle // a circular ring, with zero at the 12 o'clock position
    case pieStyle // a pie chart, with zero at the 12 o'clock position
    case dialStyle // a dial, with zero at the 12 o'clock position
    // TODO logStyle

    /// the circular styles have a circular border
    var isCircular: Bool {
        self == .circleStyle || self == .ringStyle || self == .pieStyle || self == .dialStyle
    }
}

// MARK: -

/// data source protocol for ILSparkMeter
@objc public protocol ILSparkMeterDataSource: NSObjectProtocol {

    /// instantaneous value between 0-1
    var datum: CGFloat { get }
}

// MARK: -

extension ILBezierPath {
    /// the path as a CGPath for a shape layer
    var sparkPath: CGPath {
        cgPath
    }
}

// MARK: -

#if os(watchOS)
/// The meter's drawing, the watch has drawings and no views
public enum ILSparkMeter {}
#else
/// An indicator view which displays a single numeric value
@objc(ILSparkMeter)
open class ILSparkMeter: ILSparkView {
    private var indicatorLayer: CALayer?

    /// the data source for the indicator
    @objc open weak var dataSource: ILSparkMeterDataSource?

    #if !os(macOS)
    // MARK: - UIView

    open override func layoutSubviews() {
        super.layoutSubviews()
        indicatorLayer?.frame = bounds
    }
    #endif

    // MARK: - ILSparkView

    open override func updateView() {
        CATransaction.begin()
        CATransaction.setDisableActions(true) // a new layer each update, fading between them flickers
        super.updateView()
        let indicatorLayer = ILSparkMeter.sparkMeter(datum: dataSource?.datum ?? 0, size: frame.size, sparkStyle: style).layer
        replaceContent(self.indicatorLayer, with: indicatorLayer)
        self.indicatorLayer = indicatorLayer
        CATransaction.commit()
    }

    open override var isCircular: Bool {
        style.meterStyle.isCircular
    }
}
#endif

// MARK: - Drawing

extension ILSparkMeter {

    /// a text layer for the meter's text style, with the value in the fill color
    /// the percentage, padded with figure spaces to the width of 100.0%, so with tabular digits the decimal point stays put
    static func percentString(_ fraction: CGFloat) -> String {
        let text = String(format: "%5.1f%%", fraction * 100)
        let padding = text.prefix { $0 == " " }.count
        return String(repeating: "\u{2007}", count: padding) + text.dropFirst(padding)
    }

    /// the height of a line of text in the font
    static func lineHeight(_ font: CTFont) -> CGFloat {
        ceil(CTFontGetAscent(font) + CTFontGetDescent(font))
    }

    /// the style's font with tabular digits, smaller if it needs to be for the lines of percentages to fit in the size
    static func textFont(_ sparkStyle: ILSparkStyle, lines: Int, in size: CGSize) -> CTFont {
        let base: CTFont = sparkStyle.font.map { $0 as CTFont } ?? CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        let tabular = CTFontDescriptorCreateWithAttributes([
            kCTFontFeatureSettingsAttribute as String: [[kCTFontOpenTypeFeatureTag as String: "tnum", kCTFontOpenTypeFeatureValue as String: 1]]
        ] as CFDictionary)
        let font = CTFontCreateCopyWithAttributes(base, CTFontGetSize(base), nil, tabular)
        let widest = CTLineCreateWithAttributedString(NSAttributedString(string: percentString(1),
                                                                         attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        let width = CGFloat(CTLineGetTypographicBounds(widest, nil, nil, nil))
        let scale = min(1, size.width / max(width, 1), size.height / max(lineHeight(font) * CGFloat(max(lines, 1)), 1))
        return scale < 1 ? CTFontCreateCopyWithAttributes(font, floor(CTFontGetSize(font) * scale), nil, nil) : font
    }

    #if !os(watchOS)
    /// a centered line of text in the frame, in the color
    static func textLayer(_ text: String, frame textRect: CGRect, font: CTFont, color: ILColor?) -> CATextLayer {
        let indicatorText = CATextLayer()
        indicatorText.string = text
        indicatorText.alignmentMode = .center
        indicatorText.font = font
        indicatorText.fontSize = CTFontGetSize(font)
        indicatorText.frame = textRect
        indicatorText.zPosition = 1.0 // frontmost
        indicatorText.foregroundColor = color?.cgColor
        indicatorText.truncationMode = .end
        indicatorText.contentsScale = ILMainScreenScale
        return indicatorText
    }
    #endif

    /// lines of text centered in the size, in their colors
    static func textLines(_ lines: [(text: String, color: ILColor?)], size: CGSize, sparkStyle: ILSparkStyle) -> [ILSparkText] {
        let font = textFont(sparkStyle, lines: lines.count, in: size)
        let lineHeight = lineHeight(font)
        let top = (size.height - (lineHeight * CGFloat(lines.count))) / 2
        return lines.enumerated().map { index, line in
            let lineRect = CGRect(x: 0, y: top + (lineHeight * CGFloat(index)), width: size.width, height: lineHeight)
            return ILSparkText(text: line.text, frame: lineRect, font: font, color: line.color)
        }
    }

    #if !os(watchOS)
    /// a mask which shows the rect
    static func maskLayer(_ rect: CGRect) -> CALayer {
        let mask = CALayer()
        mask.frame = rect
        mask.backgroundColor = ILColor.black.cgColor
        return mask
    }
    #endif

    /// the meter of the datum, at the size, in the style
    static func sparkMeter(datum: CGFloat, size: CGSize, sparkStyle: ILSparkStyle) -> ILSparkDrawing {
        let insetRect = CGRect(origin: .zero, size: size)
        let filledPath: ILBezierPath
        var evenOdd = false
        var maskRect: CGRect?

        switch sparkStyle.meterStyle {
        case .textStyle:
            return ILSparkDrawing(size: size, texts: textLines([(percentString(datum), sparkStyle.fill)], size: insetRect.size, sparkStyle: sparkStyle))
        case .verticalStyle, .horizontalStyle:
            let direction = sparkStyle.edgeDirection(default: sparkStyle.meterStyle == .verticalStyle ? .fromBottom : .fromLeft)
            filledPath = ILBezierPath(rect: insetRect.band(from: direction, 0, datum))
        case .squareStyle, .circleStyle:
            let squareRect = insetRect.largestCenteredSquare
            let shape = { (rect: CGRect) in sparkStyle.meterStyle == .squareStyle ? ILBezierPath(rect: rect) : ILBezierPath(ovalIn: rect) }
            switch sparkStyle.fillDirection ?? .outward {
            case .outward: // grows from the center
                let inset = (squareRect.size.width - (squareRect.size.width * datum)) / 2
                filledPath = shape(squareRect.insetBy(dx: inset, dy: inset))
            case .inward: // the hole in the middle closes
                let inset = (squareRect.size.width * datum) / 2
                filledPath = shape(squareRect)
                filledPath.append(shape(squareRect.insetBy(dx: inset, dy: inset)))
                evenOdd = true
            case let edge: // fills from the edge, like a level
                filledPath = shape(squareRect)
                maskRect = squareRect.band(from: edge, 0, datum)
            }
        case .ringStyle:
            let squareRect = insetRect.largestCenteredSquare
            let radius = (squareRect.size.height / 2) - ILPathlineWidth
            let squareCenter = squareRect.center
            let topDeadCenter = CGPoint(x: squareCenter.x, y: squareCenter.y - radius)
            let secondAngle = CGFloat.twelveOClock + CGFloat.radians(fromPercent: datum)
            filledPath = ILBezierPath()
            filledPath.addArc(withCenter: squareCenter, radius: radius, startAngle: CGFloat.twelveOClock, endAngle: secondAngle, clockwise: true)
            let insetPoint = filledPath.currentPoint.moved(toward: squareCenter, distance: sparkStyle.ringWidth)
            filledPath.addLine(to: insetPoint)
            filledPath.addArc(withCenter: squareCenter, radius: radius - sparkStyle.ringWidth, startAngle: secondAngle, endAngle: CGFloat.twelveOClock, clockwise: false)
            filledPath.addLine(to: topDeadCenter)
        case .pieStyle:
            let squareRect = insetRect.largestCenteredSquare
            let radius = (squareRect.size.height / 2) - ILPathlineWidth
            let squareCenter = squareRect.center
            let topDeadCenter = CGPoint(x: squareCenter.x, y: squareCenter.y - radius)
            let firstAngle = -(CGFloat.pi / 2)
            let secondAngle = ((2 * CGFloat.pi) * datum) - (CGFloat.pi / 2)
            filledPath = ILBezierPath()
            filledPath.addArc(withCenter: squareCenter, radius: radius, startAngle: firstAngle, endAngle: secondAngle, clockwise: true)
            filledPath.addLine(to: squareCenter)
            filledPath.addLine(to: topDeadCenter)
        case .dialStyle:
            let squareRect = insetRect.largestCenteredSquare
            let radius = (squareRect.size.height / 2) - sparkStyle.dialWidth
            let squareCenter = squareRect.center
            let indicatorAngle = ((2 * CGFloat.pi) * datum) - (CGFloat.pi / 2)
            filledPath = ILBezierPath()
            filledPath.addArc(withCenter: squareCenter, radius: radius, startAngle: indicatorAngle, endAngle: indicatorAngle, clockwise: true)
            filledPath.addLine(to: squareCenter)
        }

        var indicator = ILSparkShape(path: filledPath.sparkPath, fill: sparkStyle.fill, evenOdd: evenOdd, mask: maskRect)
        if sparkStyle.meterStyle == .dialStyle {
            indicator.stroke = sparkStyle.fill
            indicator.lineWidth = sparkStyle.dialWidth
            indicator.lineCap = .round
        }
        else {
            indicator.stroke = sparkStyle.stroke
            indicator.lineWidth = sparkStyle.width
        }
        return ILSparkDrawing(size: size, shapes: [indicator])
    }

    /// a drawing of the
    /// @param datum provided, from 0 to 1, in the
    /// @param style provided, e.g. for an ILDrawingView, an ILDrawingCanvas in SwiftUI, or an image
    public static func drawing(datum: CGFloat, style: ILSparkStyle) -> ILDrawing {
        ILDrawingBlock { rect, context in
            sparkMeter(datum: datum, size: rect.size, sparkStyle: style).draw(at: rect.origin, in: context)
        }
    }
}


// MARK: -

/// ILSparkStyle hints for spark meters
extension ILSparkStyle {
    @objc public var meterStyle: ILSparkMeterStyle {
        numberHint(ILSparkMeterStyleHint).flatMap { ILSparkMeterStyle(rawValue: $0.intValue) } ?? .horizontalStyle
    }

    @objc public var minAngle: CGFloat {
        numberHint(ILSparkMeterMinAngleHint).map { CGFloat($0.doubleValue) } ?? 0.0
    }

    @objc public var maxAngle: CGFloat {
        numberHint(ILSparkMeterMaxAngleHint).map { CGFloat($0.doubleValue) } ?? 1.0
    }

    @objc public var fillClockwise: Bool {
        numberHint(ILSparkMeterFillClockwiseHint)?.boolValue ?? true
    }

    @objc public var dialWidth: CGFloat {
        numberHint(ILSparkMeterDialWidthHint).map { CGFloat($0.doubleValue) } ?? ILSparkMeterDefaultDialWidth
    }

    @objc public var ringWidth: CGFloat {
        numberHint(ILSparkMeterRingWidthHint).map { CGFloat($0.doubleValue) } ?? ILSparkMeterDefaultRingWidth
    }
}

#if os(macOS)

// MARK: -

/// draws its represented object, an ILSparkMeterDataSource, as a spark meter, into the table's context
@objc(ILSparkMeterCell)
open class ILSparkMeterCell: ILDrawingCell {

    /// style information
    @objc open var style = ILSparkStyle.defaultStyle

    // MARK: - ILDrawingCell

    open override var drawing: ILDrawing? {
        guard let data = representedObject as? ILSparkMeterDataSource else { return nil }
        return ILSparkMeter.drawing(datum: data.datum, style: style)
    }
}

#endif

/* Copyright © 2016-2026, Alf Watt (alf@istumbler.net) Avaliale under MIT Style license in README.md */
