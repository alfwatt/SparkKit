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
/// The drawing of ILSparkAxes, the watch has drawings and no views
public enum ILSparkAxes {}
#else
/// A three axis indicator: X, Y and Z drawn isometrically, X to the right and down, Y to the left and down, Z up, each labeled,
/// with a vector's components as dots along them and their sum as an arrow, or an attitude's roll, pitch and yaw as the
/// device's axes turned over the world's, the world's axes in the stroke color, the vector and the device's in the fill color
@objc(ILSparkAxes)
@objcMembers
open class ILSparkAxes: ILSparkView {
    private var axesLayer: CALayer?

    /// X, Y and Z, scaled by the ceiling or their length, whichever is larger, empty for just the axes
    public var vector: [Double] = [] {
        didSet { if vector != oldValue { updateView() } }
    }

    /// the top of the vector's scale, nil to fit its length to the axes
    public var ceiling: Double? {
        didSet { if ceiling != oldValue { updateView() } }
    }

    /// roll about Y, pitch about X and yaw about Z, in degrees, drawn as the device's axes instead of a vector, empty for a vector
    public var attitude: [Double] = [] {
        didSet { if attitude != oldValue { updateView() } }
    }

    /// the labels of the world's axes, and of the device's
    public var labels = ["X", "Y", "Z"]
    public var deviceLabels = ["x", "y", "z"]

    #if !os(macOS)
    // MARK: - UIView

    open override func layoutSubviews() {
        super.layoutSubviews()
        axesLayer?.frame = bounds
    }
    #endif

    // MARK: - ILSparkView

    open override func updateView() {
        CATransaction.begin()
        CATransaction.setDisableActions(true) // a new layer each update, fading between them flickers
        super.updateView()
        let axesLayer = ILSparkAxes.sparkAxes(vector: vector, ceiling: ceiling, attitude: attitude, labels: labels, deviceLabels: deviceLabels,
                                              size: frame.size, sparkStyle: style).layer
        replaceContent(self.axesLayer, with: axesLayer)
        self.axesLayer = axesLayer
        CATransaction.commit()
    }
}
#endif

// MARK: - Drawing

extension ILSparkAxes {
    /// a point on the screen of a point in three dimensions, the origin's top left
    static func project(_ x: Double, _ y: Double, _ z: Double, center: CGPoint, scale: CGFloat) -> CGPoint {
        let across = cos(Double.pi / 6), down = sin(Double.pi / 6)
        return CGPoint(x: center.x + CGFloat((x - y) * across) * scale, y: center.y + CGFloat((x + y) * down - z) * scale)
    }

    /// a drawing of the axes, and the vector or the attitude, at the size
    static func sparkAxes(vector: [Double], ceiling: Double?, attitude: [Double], labels: [String], deviceLabels: [String], size: CGSize,
                          sparkStyle: ILSparkStyle) -> ILSparkDrawing {
        let lineWidth = max(sparkStyle.width, ILPathlineWidth)
        let side = min(size.width, size.height)
        let center = CGPoint(x: size.width / 2, y: size.height / 2), radius = side * 0.36
        let stroke = sparkStyle.stroke ?? .white, fill = sparkStyle.fill ?? stroke
        let fontSize = max(lineWidth * 6, side * 0.07, 8)
        let font = sparkStyle.font.map { CTFontCreateCopyWithAttributes($0 as CTFont, fontSize, nil, nil) }
            ?? CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        var shapes: [ILSparkShape] = [], texts: [ILSparkText] = []

        /// a line from the center to the end, its label just past the end
        func axis(_ end: CGPoint, _ label: String, color: ILColor, width: CGFloat) {
            let path = CGMutablePath()
            path.move(to: center)
            path.addLine(to: end)
            shapes.append(ILSparkShape(path: path, fill: nil, stroke: color, lineWidth: width, lineCap: .round))
            let dx = end.x - center.x, dy = end.y - center.y, length = max((dx * dx + dy * dy).squareRoot(), 1)
            let at = CGPoint(x: end.x + dx / length * fontSize, y: end.y + dy / length * fontSize)
            texts.append(ILSparkText(text: label, frame: CGRect(x: at.x - fontSize, y: at.y - fontSize * 0.6, width: fontSize * 2, height: fontSize * 1.2),
                                     font: font, color: color))
        }

        let world = [(1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)]
        let faint = attitude.count == 3 ? stroke.withAlphaComponent(0.5) : stroke
        for (index, unit) in world.enumerated() {
            axis(project(unit.0, unit.1, unit.2, center: center, scale: radius), labels[index % labels.count], color: faint, width: lineWidth)
        }

        if attitude.count == 3 { // the device's axes, the rotation Z(yaw) X(pitch) Y(roll), as Core Motion turns the device
            let (roll, pitch, yaw) = (attitude[0] * .pi / 180, attitude[1] * .pi / 180, attitude[2] * .pi / 180)
            let (cr, sr, cp, sp, cy, sy) = (cos(roll), sin(roll), cos(pitch), sin(pitch), cos(yaw), sin(yaw))
            let device = [(cy * cr - sy * sp * sr, sy * cr + cy * sp * sr, -cp * sr), (-sy * cp, cy * cp, sp),
                          (cy * sr + sy * sp * cr, sy * sr - cy * sp * cr, cp * cr)]
            for (index, unit) in device.enumerated() {
                axis(project(unit.0, unit.1, unit.2, center: center, scale: radius), deviceLabels[index % deviceLabels.count], color: fill,
                     width: lineWidth * 1.5)
            }
        }
        else if vector.count == 3 { // the components as dots, their sum as an arrow
            let (x, y, z) = (vector[0], vector[1], vector[2])
            let length = (x * x + y * y + z * z).squareRoot()
            let scale = radius / CGFloat(max(ceiling ?? 0, length, .leastNonzeroMagnitude))
            let dots = CGMutablePath()
            for point in [project(x, 0, 0, center: center, scale: scale), project(0, y, 0, center: center, scale: scale),
                          project(0, 0, z, center: center, scale: scale)] {
                dots.addEllipse(in: CGRect(x: point.x - lineWidth * 1.5, y: point.y - lineWidth * 1.5, width: lineWidth * 3, height: lineWidth * 3))
            }
            shapes.append(ILSparkShape(path: dots, fill: fill, stroke: nil))
            let end = project(x, y, z, center: center, scale: scale)
            let dx = end.x - center.x, dy = end.y - center.y, arrowLength = (dx * dx + dy * dy).squareRoot()
            if arrowLength > 1 {
                let head = min(arrowLength * 0.3, lineWidth * 6), (ux, uy) = (dx / arrowLength, dy / arrowLength)
                let arrow = CGMutablePath()
                arrow.move(to: center)
                arrow.addLine(to: end)
                arrow.move(to: CGPoint(x: end.x - head * (ux * 0.87 - uy * 0.5), y: end.y - head * (uy * 0.87 + ux * 0.5)))
                arrow.addLine(to: end)
                arrow.addLine(to: CGPoint(x: end.x - head * (ux * 0.87 + uy * 0.5), y: end.y - head * (uy * 0.87 - ux * 0.5)))
                shapes.append(ILSparkShape(path: arrow, fill: nil, stroke: fill, lineWidth: lineWidth * 1.5, lineCap: .round))
            }
        }
        return ILSparkDrawing(size: size, shapes: shapes, texts: texts)
    }

    /// a drawing of the
    /// @param vector provided, or the
    /// @param attitude provided, in the
    /// @param style provided, e.g. for an ILDrawingView, an ILDrawingCanvas in SwiftUI, or an image
    public static func drawing(vector: [Double], ceiling: Double? = nil, attitude: [Double] = [], style: ILSparkStyle) -> ILDrawing {
        ILDrawingBlock { rect, context in
            sparkAxes(vector: vector, ceiling: ceiling, attitude: attitude, labels: ["X", "Y", "Z"], deviceLabels: ["x", "y", "z"], size: rect.size,
                      sparkStyle: style).draw(at: rect.origin, in: context)
        }
    }

}

/* Copyright © 2026, Alf Watt (alf@istumbler.net) All rights reserved. */
