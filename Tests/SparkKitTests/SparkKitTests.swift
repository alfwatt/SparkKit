import XCTest
import QuartzCore
import KitBridge
@testable import SparkKit
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// a meter's value
private final class Datum: NSObject, ILSparkMeterDataSource {
    let datum: CGFloat

    init(_ datum: CGFloat) {
        self.datum = datum
    }
}

/// a stack's values
private final class Stack: NSObject, ILSparkStackDataSource {
    let data: [NSNumber]

    init(_ data: [NSNumber]) {
        self.data = data
    }
}

/// samples over the last minute, a second apart, with a gap
private final class Samples: NSObject, ILSparkLineDataSource {
    let sampleDates: [Date]

    override init() {
        let now = Date()
        sampleDates = (0..<60).filter { !(20..<30).contains($0) }.map { now.addingTimeInterval(-Double($0)) }
    }

    func sampleValue(at index: Int) -> CGFloat {
        0.5 + 0.4 * sin(CGFloat(index) / 4)
    }
}

final class SparkKitTests: XCTestCase {
    private let size = CGSize(width: 64, height: 32)

    private func style(_ hints: [String: Any] = [:], filled: Bool = false) -> ILSparkStyle {
        let style = ILSparkStyle.defaultStyle.copy(withHints: hints)
        style.filled = filled
        return style
    }

    /// the red, green, blue and alpha of each pixel of the image, from the top left
    private func pixels(_ image: ILImage) throws -> [UInt8] {
        let cgImage = try XCTUnwrap(image.cgImage)
        return try pixels(cgImage)
    }

    private func pixels(_ cgImage: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: cgImage.width, height: cgImage.height, bitsPerComponent: 8,
                                                  bytesPerRow: cgImage.width * 4, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        }
        return bytes
    }

    /// the fraction of the pixels which differ by more than the tolerance in any channel, e.g. at antialiased edges
    private func difference(_ pixels: [UInt8], _ others: [UInt8], tolerance: Int = 48) -> Double {
        guard pixels.count == others.count, !pixels.isEmpty else { return 1 }
        var differing = 0
        for index in stride(from: 0, to: pixels.count, by: 4) where (0..<4).contains(where: { abs(Int(pixels[index + $0]) - Int(others[index + $0])) > tolerance }) {
            differing += 1
        }
        return Double(differing) / Double(pixels.count / 4)
    }

    /// the number of pixels which aren't transparent
    private func drawn(_ pixels: [UInt8]) -> Int {
        stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 0 }.count
    }

    /// is the drawing drawn by CoreGraphics the same as its layers drawn by CoreAnimation?
    private func assertDrawingMatchesLayers(_ drawing: ILSparkDrawing, _ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let drawnImage = try XCTUnwrap(ILImage.rendered(size: drawing.size, scale: 1) { drawing.draw(at: .zero, in: $0) })
        let layer = drawing.layer
        let layerImage = try XCTUnwrap(ILImage.rendered(size: drawing.size, scale: 1) { layer.render(in: $0) })
        let drawnPixels = try pixels(drawnImage), layerPixels = try pixels(layerImage)
        XCTAssertGreaterThan(drawn(drawnPixels), 0, "nothing drawn: \(message)", file: file, line: line)
        XCTAssertLessThan(difference(drawnPixels, layerPixels), 0.02, "drawing differs from its layers: \(message)", file: file, line: line)
    }

    // MARK: - Drawings and Layers

    func testMeterDrawingsMatchTheirLayers() throws {
        let meterStyles: [ILSparkMeterStyle] = [.horizontalStyle, .verticalStyle, .squareStyle, .circleStyle, .ringStyle, .pieStyle, .dialStyle]
        for meterStyle in meterStyles {
            let sparkStyle = style([ILSparkMeterStyleHint: meterStyle.rawValue])
            try assertDrawingMatchesLayers(ILSparkMeter.sparkMeter(datum: 0.4, size: size, sparkStyle: sparkStyle), "meter style \(meterStyle.rawValue)")
        }
        let inward = style([ILSparkMeterStyleHint: ILSparkMeterStyle.squareStyle.rawValue, ILSparkFillDirectionHint: ILSparkFillDirection.inward.rawValue])
        try assertDrawingMatchesLayers(ILSparkMeter.sparkMeter(datum: 0.4, size: size, sparkStyle: inward), "inward square, even odd")
    }

    func testStackDrawingsMatchTheirLayers() throws {
        let meterStyles: [ILSparkMeterStyle] = [.horizontalStyle, .verticalStyle, .squareStyle, .circleStyle, .ringStyle, .pieStyle, .dialStyle]
        for meterStyle in meterStyles {
            let sparkStyle = style([ILSparkMeterStyleHint: meterStyle.rawValue])
            try assertDrawingMatchesLayers(ILSparkStack.sparkStack(data: [1, 2, 3], size: size, sparkStyle: sparkStyle), "stack style \(meterStyle.rawValue)")
        }
    }

    func testLineDrawingsMatchTheirLayers() throws {
        let samples = Samples()
        for filled in [false, true] {
            let sparkStyle = style([ILSparkLineFalloffInterval: 2], filled: filled) // the gap is drawn dashed
            try assertDrawingMatchesLayers(ILSparkLine.timeSeries(with: samples, size: size, style: sparkStyle), "line, filled: \(filled)")
        }
    }

    // MARK: - Drawing

    func testMaskedMeterDrawsOnlyItsBand() throws {
        let sparkStyle = style([ILSparkMeterStyleHint: ILSparkMeterStyle.squareStyle.rawValue, ILSparkFillDirectionHint: ILSparkFillDirection.fromBottom.rawValue])
        let image = try XCTUnwrap(ILSparkMeter.drawing(datum: 0.25, style: sparkStyle).image(size: CGSize(width: 32, height: 32), scale: 1))
        let pixels = try pixels(image)
        func alpha(_ x: Int, _ y: Int) -> UInt8 { pixels[(y * 32 + x) * 4 + 3] }
        XCTAssertEqual(alpha(16, 4), 0, "the top of the square is masked")
        XCTAssertEqual(alpha(16, 28), 255, "the bottom quarter is filled")
    }

    func testTextMeterDrawsItsText() throws {
        let sparkStyle = style([ILSparkMeterStyleHint: ILSparkMeterStyle.textStyle.rawValue])
        let image = try XCTUnwrap(ILSparkMeter.drawing(datum: 0.5, style: sparkStyle).image(size: CGSize(width: 64, height: 32), scale: 1))
        XCTAssertGreaterThan(drawn(try pixels(image)), 20)
    }

#if canImport(AppKit)
    // MARK: - Cells

    /// draw the cell into a bitmap as a table does, in a layer backed control view, and the pixels it drew
    @MainActor
    private func draw(_ cell: NSCell, in controlView: NSView) throws -> [UInt8] {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                              bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        cell.draw(withFrame: CGRect(origin: .zero, size: size), in: controlView)
        NSGraphicsContext.restoreGraphicsState()
        return try pixels(try XCTUnwrap(context.makeImage()))
    }

    @MainActor
    func testCellsDrawTheirDrawingsWithoutAddingLayers() throws {
        let controlView = NSView(frame: CGRect(origin: .zero, size: size))
        controlView.wantsLayer = true
        let sublayers = controlView.layer?.sublayers?.count ?? 0
        let samples = Samples()

        let meterCell = ILSparkMeterCell()
        meterCell.representedObject = Datum(0.4)
        let stackCell = ILSparkStackCell()
        stackCell.representedObject = Stack([1, 2, 3])
        let lineCell = ILSparkLineCell()
        lineCell.representedObject = samples

        let cells: [(cell: ILDrawingCell, drawing: ILDrawing)] = [
            (meterCell, ILSparkMeter.drawing(datum: 0.4, style: meterCell.style)),
            (stackCell, ILSparkStack.drawing(data: [1, 2, 3], style: stackCell.style)),
            (lineCell, ILSparkLine.drawing(dataSource: samples, style: lineCell.style))
        ]
        for (cell, drawing) in cells {
            for _ in 0..<3 { // the table draws the row again and again
                let cellPixels = try draw(cell, in: controlView)
                let drawingPixels = try pixels(try XCTUnwrap(drawing.image(size: size, scale: 1)))
                XCTAssertGreaterThan(drawn(cellPixels), 0, "\(type(of: cell)) drew nothing")
                XCTAssertLessThan(difference(cellPixels, drawingPixels), 0.02, "\(type(of: cell)) differs from its drawing")
            }
        }
        XCTAssertEqual(controlView.layer?.sublayers?.count ?? 0, sublayers, "the cells added layers to the table")
    }
#endif
}
