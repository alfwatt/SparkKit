import Foundation
import QuartzCore
import KitBridge
#if os(macOS)
import AppKit
#endif

/// style hint, the seconds for each point of the line
public let ILSparkLineScaleFactor = "ILSparkLineScaleFactor"
/// style hint, the seconds between samples which leave a gap in the line
public let ILSparkLineFalloffInterval = "ILSparkLineFalloffTInterval"

// MARK: -

/// Data Source Protocol for ILSparkLine
@objc public protocol ILSparkLineDataSource: NSObjectProtocol {

    /// dates for which sample values are avaliable
    var sampleDates: [Date] { get }

    /// scaled sample value between 0.0 and 1.0 at the index in sampleDates
    @objc(sampleValueAtIndex:)
    func sampleValue(at index: Int) -> CGFloat

    /// the sample dates in the period, if the data source can find them faster than filtering sampleDates
    @objc optional func sampleDates(in period: DateInterval) -> [Date]
}

// MARK: -

extension ILSparkStyle {
    /// seconds for each point
    var scale: CGFloat {
        numberHint(ILSparkLineScaleFactor).map { CGFloat($0.doubleValue) } ?? 1.0
    }

    /// seconds between samples which leave a gap
    var falloff: TimeInterval {
        numberHint(ILSparkLineFalloffInterval)?.doubleValue ?? 0.0
    }
}

// MARK: -

#if os(watchOS)
/// The drawing of ILSparkLine, the watch has drawings and no views
public enum ILSparkLine {}
#else
/// ILSparkLine provides a time-series view for iOS and macOS
@objc(ILSparkLine)
open class ILSparkLine: ILSparkView {

    @objc open var dataSource: ILSparkLineDataSource?
    private var seriesLayer: CALayer?

    // MARK: - ILSparkView

    open override func updateView() {
        CATransaction.begin()
        CATransaction.setDisableActions(true) // a new series each update

        super.updateView()

        let insetRect = borderInset
        let sparkLine = ILSparkLine.timeSeries(with: dataSource, size: insetRect.size, style: style).layer
        replaceContent(seriesLayer, with: sparkLine)
        sparkLine.frame = insetRect
        seriesLayer = sparkLine
        CATransaction.commit()
    }
}
#endif

// MARK: - Drawing

extension ILSparkLine {
    /// the series drawn with the newest sample on the right, then turned so the newest sample is at the edge the style names
    static func timeSeries(with data: ILSparkLineDataSource?, size viewSize: CGSize, style: ILSparkStyle) -> ILSparkDrawing {
        let direction = style.edgeDirection(default: .fromRight)
        let size = direction.isHorizontal ? viewSize : CGSize(width: viewSize.height, height: viewSize.width)
        let startDate = Date()
        let path = CGMutablePath()
        let gaps = CGMutablePath()
        let visibleInterval = TimeInterval(size.width * style.scale)
        let falloff = style.falloff
        var lastDate: Date?
        var firstPoint = CGPoint.zero
        var lastPoint = CGPoint.zero
        var wasGap = false // true if the last segment was a gap

        let visiblePeriod = DateInterval(start: startDate.addingTimeInterval(-visibleInterval), duration: visibleInterval)
        let sampleDates = data?.sampleDates?(in: visiblePeriod) ?? data?.sampleDates ?? []

        for (sampleIndex, sampleDate) in sampleDates.enumerated() {
            let sampleInterval = abs(sampleDate.timeIntervalSince(startDate))
            let samplePercent = data?.sampleValue(at: sampleIndex) ?? 0
            let sampleX = size.width - CGFloat(sampleInterval) / style.scale
            let sampleY = size.height * samplePercent
            let thisPoint = CGPoint(x: min(sampleX, size.width), y: min(sampleY, size.height))

            if lastDate == nil {
                firstPoint = thisPoint
                if style.filled {
                    path.move(to: CGPoint(x: firstPoint.x, y: size.height)) // start at the baseline
                    path.addLine(to: thisPoint)
                }
                else {
                    path.move(to: thisPoint)
                }
            }

            if let lastDate, falloff > 0, abs(sampleDate.timeIntervalSince(lastDate)) > falloff { // samples further apart than the falloff leave a gap
                if style.filled {
                    path.addLine(to: CGPoint(x: lastPoint.x, y: size.height)) // drop it to the baseline
                    path.move(to: CGPoint(x: thisPoint.x, y: size.height)) // move along to the current point
                }
                else {
                    path.move(to: thisPoint)
                }
                // draw the gap segment
                gaps.move(to: lastPoint)
                gaps.addLine(to: thisPoint)
                wasGap = true
            }
            else {
                if wasGap && style.filled {
                    path.addLine(to: lastPoint)
                }
                path.addLine(to: thisPoint)
                wasGap = false
            }

            lastPoint = thisPoint
            lastDate = sampleDate

            // have we reached the edge of the view?
            if abs(sampleDate.timeIntervalSince(startDate)) > visibleInterval {
                if style.filled {
                    path.addLine(to: CGPoint(x: thisPoint.x, y: size.height)) // drop it to the baseline
                }
                break
            }
        }

        if style.filled { // bring the line back to the baseline
            path.addLine(to: CGPoint(x: lastPoint.x, y: size.height))
            path.addLine(to: CGPoint(x: firstPoint.x, y: size.height))
        }

        var turn: CGAffineTransform
        switch direction {
        case .fromLeft: turn = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: viewSize.width, ty: 0) // mirrored
        case .fromBottom: turn = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0) // time down the view
        case .fromTop: turn = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: viewSize.height) // time up the view
        default: turn = .identity
        }

        var series = ILSparkDrawing(size: viewSize)
        series.shapes.append(ILSparkShape(path: path.copy(using: &turn) ?? path, fill: style.filled ? style.fill : style.background,
                                          stroke: style.stroke, lineWidth: style.width))
        if falloff > 0 {
            series.shapes.append(ILSparkShape(path: gaps.copy(using: &turn) ?? gaps, stroke: .gray, lineWidth: style.width, lineDash: [3, 2]))
        }
        return series
    }

    /// a drawing of the samples of the
    /// @param dataSource provided, as they are when it's drawn, in the
    /// @param style provided, e.g. for an ILDrawingView, an ILDrawingCanvas in SwiftUI, or an image
    public static func drawing(dataSource: ILSparkLineDataSource, style: ILSparkStyle) -> ILDrawing {
        ILDrawingBlock { rect, context in
            timeSeries(with: dataSource, size: rect.size, style: style).draw(at: rect.origin, in: context)
        }
    }

}

#if os(macOS)

// MARK: -

/// draws its represented object, an ILSparkLineDataSource, as a spark line, into the table's context
@objc(ILSparkLineCell)
open class ILSparkLineCell: ILDrawingCell {

    /// style information
    @objc open var style = ILSparkStyle.defaultStyle

    // MARK: - ILDrawingCell

    open override var drawing: ILDrawing? {
        guard let data = representedObject as? ILSparkLineDataSource else { return nil }
        return ILSparkLine.drawing(dataSource: data, style: style)
    }
}

#endif

/* Copyright © 2016-2026, Alf Watt (alf@istumbler.net) Avaliale under MIT Style license in README.md */
