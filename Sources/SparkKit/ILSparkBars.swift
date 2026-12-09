import Foundation
import CoreGraphics
import KitBridge
#if !os(watchOS)
import QuartzCore
#endif

#if os(watchOS)
/// The drawing of ILSparkBars, the watch has drawings and no views
public enum ILSparkBars {}
#else
/// ILSparkBars is a view for showing ILBucketData
@objc(ILSparkBars)
open class ILSparkBars: ILSparkView, ILBucketDataDelegate {
    private let barsLayer = CALayer()

    @objc open var dataSource: ILBucketData?

    /// the space between the bars, in points, each bar is narrower by the gap, defaults to 0
    @objc open var barGap: CGFloat = 0

    /// the buckets, when the bars stand across the view
    open override var spanColumns: Int {
        style.edgeDirection(default: .fromBottom).isHorizontal ? 0 : (dataSource?.buckets.count ?? 0)
    }

    // MARK: - ILSparkView

    open override func initView() {
        super.initView()
        addContent(barsLayer)
        barsLayer.frame = sparkLayer.bounds
        barsLayer.contentsGravity = .resize
    }

    open override func updateView() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0) // TODO use the time between updates
        barsLayer.frame = sparkLayer.bounds
        barsLayer.backgroundColor = style.background?.cgColor
        barsLayer.sublayers = nil

        if let dataSource {
            let values = (0..<dataSource.buckets.count).map { dataSource.bucketValue($0) }
            let bars = ILSparkBars.sparkBars(values, in: borderInset, size: frame.size, style: style, barGap: barGap)
            for shape in bars.shapes { // one shape layer for all the bars, a layer for each is slow to update many times a second
                barsLayer.addSublayer(shape.layer(bounds: barsLayer.bounds))
            }
        }
        else {
            NSLog("no bucket data")
        }

        super.updateView()
        CATransaction.commit()
    }

    // MARK: - ILBucketDataDelegate

    open func bucketDataDidUpdate(_ data: ILBucketData) {
        OperationQueue.main.addOperation { [weak self] in
            self?.updateView()
        }
    }
}
#endif

// MARK: - Drawing

extension ILSparkBars {

    /// a bar for each value between 0 and 1, growing from the edge the style names, the bottom by default,
    /// from the left or right the bars run down the view, filled with the style's fill and outlined with its stroke
    static func sparkBars(_ values: [CGFloat], in insetRect: CGRect, size viewSize: CGSize, style: ILSparkStyle, barGap: CGFloat) -> ILSparkDrawing {
        let direction = style.edgeDirection(default: .fromBottom)
        let bucketCount = values.count
        guard bucketCount > 0 else { return ILSparkDrawing(size: viewSize) }
        let bucketWidth = (direction.isHorizontal ? insetRect.height : insetRect.width) / CGFloat(bucketCount) // can be under a point

        let barsPath = CGMutablePath()
        for (bucketIndex, bucketValue) in values.enumerated() {
            guard bucketValue > 0.0 else { continue } // skip empty buckets
            let gap = min(max(barGap, 0), bucketWidth / 2) // half on each side, so the outer bars line up with the edges
            let leading = bucketIndex > 0 ? gap / 2 : 0
            let trailing = bucketIndex < bucketCount - 1 ? gap / 2 : 0
            let bucketStart = (bucketWidth * CGFloat(bucketIndex)) + leading
            let slot = direction.isHorizontal
                ? CGRect(x: insetRect.minX, y: insetRect.minY + bucketStart, width: insetRect.width, height: bucketWidth - leading - trailing)
                : CGRect(x: insetRect.minX + bucketStart, y: insetRect.minY, width: bucketWidth - leading - trailing, height: insetRect.height)
            barsPath.addRect(slot.band(from: direction, 0, style.scaled(bucketValue)))
        }
        let shape = ILSparkShape(path: barsPath, fill: style.fill, stroke: style.stroke, lineWidth: style.stroke == nil ? 0 : max(style.width, 1))
        return ILSparkDrawing(size: viewSize, shapes: [shape])
    }

    /// a drawing of the
    /// @param values provided, from 0 to 1, with the
    /// @param barGap provided between them, in the
    /// @param style provided, e.g. for an ILDrawingView, an ILDrawingCanvas in SwiftUI, or an image
    public static func drawing(values: [CGFloat], barGap: CGFloat = 0, style: ILSparkStyle) -> ILDrawing {
        ILDrawingBlock { rect, context in
            sparkBars(values, in: CGRect(origin: .zero, size: rect.size), size: rect.size, style: style, barGap: barGap)
                .draw(at: rect.origin, in: context)
        }
    }
}

/* Copyright © 2016-2026, Alf Watt (alf@istumbler.net) Avaliale under MIT Style license in README.md */
