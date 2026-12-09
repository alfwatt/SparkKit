import Foundation
import QuartzCore
import KitBridge
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: Hints

/// style hint, an array of ILColors for the values in the stack
public let ILSparkStackColorsHint = "ILSparkStackColorsHint"

// MARK: -

/// data source protocol for ILSparkStack
@objc public protocol ILSparkStackDataSource: NSObjectProtocol {

    /// any number of numbers
    var data: [NSNumber] { get }
}

// MARK: -

#if os(watchOS)
/// The drawing of ILSparkStack, the watch has drawings and no views
public enum ILSparkStack {}
#else
/// ILSparkStack displays a meter with a stack of values, using a list of of colors provided as a style hint
@objc(ILSparkStack)
open class ILSparkStack: ILSparkView {
    private var stackLayer: CALayer?

    @objc open weak var stackDataSource: ILSparkStackDataSource?


    // MARK: - ILSparkView

    open override func updateView() {
        CATransaction.begin()
        CATransaction.setDisableActions(true) // a new layer each update, fading between them flickers
        super.updateView()
        let stackLayer = ILSparkStack.sparkStack(data: stackDataSource?.data, size: frame.size, sparkStyle: style).layer
        replaceContent(self.stackLayer, with: stackLayer)
        self.stackLayer = stackLayer
        CATransaction.commit()
    }

    open override var isCircular: Bool {
        style.meterStyle.isCircular
    }
}
#endif

// MARK: - Drawing

extension ILSparkStack {

    static let defaultStackColors: [ILColor] = [.red, .orange, .yellow, .green, .blue, .gray, .white, .clear, .black]
    /// the stack of the data, at the size, in the style
    static func sparkStack(data: [NSNumber]?, size: CGSize, sparkStyle: ILSparkStyle) -> ILSparkDrawing {
        var stack = ILSparkDrawing(size: size)
        let insetRect = CGRect(origin: .zero, size: size)

        guard let data else { return stack }

        // sum the data, so we can compute percentages
        let dataTotal = data.reduce(CGFloat(0)) { $0 + CGFloat($1.doubleValue) }
        guard dataTotal > 0 else { return stack }

        let stackColors = sparkStyle.stackColors
        var dataOffset: CGFloat = 0
        for (datumIndex, datum) in data.enumerated() {
            var filledPath: ILBezierPath?
            var maskRect: CGRect?
            var behind = false // drawn behind the earlier data
            let datumPercentage = CGFloat(datum.doubleValue) / dataTotal
            let fillColor = stackColors.isEmpty ? nil : stackColors[datumIndex % stackColors.count]

            switch sparkStyle.meterStyle {
            case .textStyle: // all the lines at once, with the first datum
                if datumIndex == 0 {
                    let lines = data.enumerated().map { index, value in
                        (text: ILSparkMeter.percentString(CGFloat(value.doubleValue) / dataTotal),
                         color: stackColors.isEmpty ? sparkStyle.fill : stackColors[index % stackColors.count])
                    }
                    stack.texts = ILSparkMeter.textLines(lines, size: insetRect.size, sparkStyle: sparkStyle)
                }
            case .verticalStyle, .horizontalStyle:
                let direction = sparkStyle.edgeDirection(default: sparkStyle.meterStyle == .verticalStyle ? .fromBottom : .fromLeft)
                filledPath = ILBezierPath(rect: insetRect.band(from: direction, dataOffset, dataOffset + datumPercentage))
            case .squareStyle, .circleStyle:
                let squareRect = insetRect.largestCenteredSquare
                let shape = { (rect: CGRect) in sparkStyle.meterStyle == .squareStyle ? ILBezierPath(rect: rect) : ILBezierPath(ovalIn: rect) }
                /// the shape with the fraction of the whole area, centered
                func centered(_ fraction: CGFloat) -> CGRect {
                    let side = squareRect.size.width * sqrt(min(max(fraction, 0), 1))
                    return squareRect.insetBy(dx: (squareRect.size.width - side) / 2, dy: (squareRect.size.height - side) / 2)
                }
                // concentric bands, each band's area is the datum's share of the whole
                switch sparkStyle.fillDirection ?? .inward {
                case .inward: // the first datum outermost, each band covers the rest of the stack and the next is drawn over it
                    filledPath = shape(centered(1 - dataOffset))
                case .outward: // the first datum in the middle, each band is drawn behind the ones inside it
                    filledPath = shape(centered(dataOffset + datumPercentage))
                    behind = true
                case let edge: // stacked from the edge, like levels
                    filledPath = shape(squareRect)
                    maskRect = squareRect.band(from: edge, dataOffset, dataOffset + datumPercentage)
                }
            case .ringStyle:
                let squareRect = insetRect.largestCenteredSquare
                let radius = (squareRect.size.height / 2) - ILPathlineWidth
                let squareCenter = squareRect.center
                let firstAngle = CGFloat.twelveOClock + CGFloat.radians(fromPercent: dataOffset)
                let secondAngle = firstAngle + CGFloat.radians(fromPercent: datumPercentage)
                let path = ILBezierPath()
                path.addArc(withCenter: squareCenter, radius: radius, startAngle: firstAngle, endAngle: secondAngle, clockwise: true)
                let insetPoint = path.currentPoint.moved(toward: squareCenter, distance: sparkStyle.ringWidth)
                path.addLine(to: insetPoint)
                path.addArc(withCenter: squareCenter, radius: radius - sparkStyle.ringWidth, startAngle: secondAngle, endAngle: firstAngle, clockwise: false)
                path.close()
                filledPath = path
            case .pieStyle:
                let squareRect = insetRect.largestCenteredSquare
                let radius = (squareRect.size.height / 2) - ILPathlineWidth
                let squareCenter = squareRect.center
                let firstAngle = CGFloat.twelveOClock + CGFloat.radians(fromPercent: dataOffset)
                let secondAngle = firstAngle + CGFloat.radians(fromPercent: datumPercentage)
                let path = ILBezierPath()
                path.addArc(withCenter: squareCenter, radius: radius, startAngle: firstAngle, endAngle: secondAngle, clockwise: true)
                path.addLine(to: squareCenter)
                path.close()
                filledPath = path
            case .dialStyle:
                let squareRect = insetRect.largestCenteredSquare
                let radius = (squareRect.size.height / 2) - sparkStyle.dialWidth
                let squareCenter = squareRect.center
                let indicatorAngle = CGFloat.twelveOClock + CGFloat.radians(fromPercent: datumPercentage)
                let path = ILBezierPath()
                path.addArc(withCenter: squareCenter, radius: radius, startAngle: indicatorAngle, endAngle: indicatorAngle, clockwise: true)
                path.addLine(to: squareCenter)
                filledPath = path
            }

            dataOffset += datumPercentage

            if let filledPath {
                var indicator = ILSparkShape(path: filledPath.sparkPath, fill: fillColor, mask: maskRect)
                if sparkStyle.meterStyle == .dialStyle {
                    indicator.stroke = fillColor
                    indicator.lineWidth = sparkStyle.dialWidth
                    indicator.lineCap = .round
                }
                // the order draws the overlapping bands, snapshots ignore the zPosition
                if behind {
                    stack.shapes.insert(indicator, at: 0)
                }
                else {
                    stack.shapes.append(indicator)
                }
            }
        }

        return stack
    }

    /// a drawing of the
    /// @param data provided, stacked, in the
    /// @param style provided, e.g. for an ILDrawingView, an ILDrawingCanvas in SwiftUI, or an image
    public static func drawing(data: [NSNumber], style: ILSparkStyle) -> ILDrawing {
        ILDrawingBlock { rect, context in
            sparkStack(data: data, size: rect.size, sparkStyle: style).draw(at: rect.origin, in: context)
        }
    }

}

// MARK: -

/// ILSparkStyle hints for spark stacks
extension ILSparkStyle {
    @objc public var stackColors: [ILColor] {
        hints[ILSparkStackColorsHint] as? [ILColor] ?? ILSparkStack.defaultStackColors
    }
}

#if os(macOS)

// MARK: -

/// draws its represented object, an ILSparkStackDataSource, as a spark stack, into the table's context
@objc(ILSparkStackCell)
open class ILSparkStackCell: ILDrawingCell {

    /// style information
    @objc open var style = ILSparkStyle.defaultStyle

    // MARK: - ILDrawingCell

    open override var drawing: ILDrawing? {
        guard let data = representedObject as? ILSparkStackDataSource else { return nil }
        return ILSparkStack.drawing(data: data.data, style: style)
    }
}

#endif

/* Copyright © 2016-2026, Alf Watt (alf@istumbler.net) Avaliale under MIT Style license in README.md */
