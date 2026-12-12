#if canImport(CoreGraphics)
import CanvasApple
import CanvasCore
import CoreGraphics
import CoreText
import Foundation
import Testing

@Suite("Canvas CoreGraphics polyline renderer")
struct CoreGraphicsCurveRendererTests {
    @Test func geometryRendererDrawsPointsCircleAndExplicitMarkerOnly() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let black = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 1])!
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: 0, upperBound: 100),
            yRange: try CanvasRange(lowerBound: 0, upperBound: 100),
            size: try CanvasSize(width: 100, height: 100)
        )
        let geometry = CanvasProjectedGeometry(
            sourceRevision: 4,
            viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 3),
            viewport: viewport,
            items: [
                CanvasProjectedGeometryItem(sourceIdentifier: UUID(), displayInstanceIdentifier: UUID(),
                                            shape: .point(CanvasPoint(x: 20, y: 20), accuracy: .exactSourceProjectedToBinary64)),
                CanvasProjectedGeometryItem(sourceIdentifier: UUID(), displayInstanceIdentifier: UUID(),
                                            shape: .circle(center: CanvasPoint(x: 50, y: 50), radiusX: 20, radiusY: 10,
                                                           centerAccuracy: .exactSourceProjectedToBinary64,
                                                           radiusAccuracy: .numericalEstimate(absoluteErrorBound: nil))),
                CanvasProjectedGeometryItem(sourceIdentifier: UUID(), displayInstanceIdentifier: UUID(),
                                            shape: .pointMarker(CanvasPoint(x: 80, y: 80), accuracy: .exactSourceProjectedToBinary64)),
                CanvasProjectedGeometryItem(sourceIdentifier: UUID(), displayInstanceIdentifier: UUID(),
                                            shape: .unavailable(diagnosticCode: "missingReference")),
            ]
        )
        let style = try CanvasGeometryStyle(color: black)
        var pixels = [UInt8](repeating: 0, count: 100 * 100 * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: 100, height: 100, bitsPerComponent: 8,
                bytesPerRow: 400, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            CoreGraphicsGeometryRenderer.draw(geometry, in: context, style: style)
        }
        #expect(pixels[20 * 400 + 20 * 4 + 3] > 0)
        #expect(pixels[50 * 400 + 70 * 4 + 3] > 0)
        #expect(pixels[80 * 400 + 80 * 4 + 3] > 0)
        #expect(pixels[90 * 400 + 10 * 4 + 3] == 0)
    }

    @Test func axesRendererDrawsViewportGridAndVisibleAxesFromPresentation() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let size = try CanvasSize(width: 120, height: 100)
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -1, upperBound: 1),
            yRange: try CanvasRange(lowerBound: -1, upperBound: 1),
            size: size
        )
        let axes = try CanvasAxesGridDeriver.derive(
            viewport: viewport,
            sourceBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 7)
        )
        var pixels = [UInt8](repeating: 0, count: 120 * 100 * 4)
        let axis = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 1])!
        let grid = CGColor(colorSpace: colorSpace, components: [0.4, 0.4, 0.4, 1])!
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: 120, height: 100, bitsPerComponent: 8,
                bytesPerRow: 120 * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            let style = CanvasAxesGridStyle(
                axisColor: axis, gridColor: grid, labelColor: axis,
                labelFont: CTFontCreateWithName("Helvetica" as CFString, 10, nil)
            )
            CoreGraphicsAxesGridRenderer.draw(axes, in: context, style: style)
        }
        #expect(axes.xAxisScreenY == 50)
        #expect(axes.yAxisScreenX == 60)
        #expect(axes.sourceBasis.revision == 7)
        #expect(pixels[50 * 120 * 4 + 20 * 4 + 3] > 0)
        #expect(pixels[20 * 120 * 4 + 60 * 4 + 3] > 0)
    }

    @Test func axesRendererCharacterizationForRepeatedViewportFrames() throws {
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            size: try CanvasSize(width: 900, height: 600)
        )
        let presentation = try CanvasAxesGridDeriver.derive(
            viewport: viewport,
            sourceBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 1)
        )
        let context = CGContext(
            data: nil, width: 900, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let black = CGColor(gray: 0, alpha: 1)
        let style = CanvasAxesGridStyle(
            axisColor: black, gridColor: black, labelColor: black,
            labelFont: CTFontCreateWithName("Helvetica" as CFString, 10, nil)
        )
        let start = ProcessInfo.processInfo.systemUptime
        for _ in 0..<100 { CoreGraphicsAxesGridRenderer.draw(presentation, in: context, style: style) }
        let elapsedMilliseconds = (ProcessInfo.processInfo.systemUptime - start) * 1_000
        print("CANVAS_AXES_GRID_RENDER lines=\(presentation.verticalGridLines.count + presentation.horizontalGridLines.count) iterations=100 total_ms=\(elapsedMilliseconds) average_ms=\(elapsedMilliseconds / 100)")
        #expect(!presentation.xTicks.isEmpty && !presentation.yTicks.isEmpty)
    }

    @Test func drawsSeparateSegmentsAndDoesNotBridgeTheGap() throws {
        let size = try CanvasSize(width: 100, height: 100)
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: 0, upperBound: 100),
            yRange: try CanvasRange(lowerBound: 0, upperBound: 100),
            size: size
        )
        let presentation = CanvasCurvePresentation(
            sourceBasis: nil,
            status: .currentPartial(.partial("observed undefined gap")),
            segments: [
                .init(points: [.init(x: 10, y: 50), .init(x: 40, y: 50)]),
                .init(points: [.init(x: 60, y: 50), .init(x: 90, y: 50)]),
            ],
            diagnostics: [],
            viewport: viewport
        )
        let projected = try CanvasCurveProjector.project(presentation)
        var pixels = [UInt8](repeating: 0, count: 100 * 100 * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let black = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 1])!
        let style = try CanvasCurveStyle(color: black, lineWidth: 2)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress,
                width: 100,
                height: 100,
                bitsPerComponent: 8,
                bytesPerRow: 400,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            CoreGraphicsCurveRenderer.draw(projected, in: context, style: style)
        }

        #expect(projected.paths.count == 2)
        #expect(projected.status == .currentPartial(.partial("observed undefined gap")))
        #expect(pixels[50 * 400 + 20 * 4 + 3] > 0)
        #expect(pixels[50 * 400 + 50 * 4 + 3] == 0)
        #expect(pixels[50 * 400 + 80 * 4 + 3] > 0)
        #expect(presentation.segments[0].points[0] == CanvasPoint(x: 10, y: 50))
    }

    @Test func rendererConsumesEmptyAndIsolatedPathsWithoutCreatingConnections() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let black = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 1])!
        let context = CGContext(
            data: nil,
            width: 32,
            height: 32,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: 0, upperBound: 1),
            yRange: try CanvasRange(lowerBound: 0, upperBound: 1),
            size: try CanvasSize(width: 32, height: 32)
        )
        let presentation = CanvasCurvePresentation(
            sourceBasis: nil,
            status: .noGraph,
            segments: [.init(points: []), .init(points: [.init(x: 0.5, y: 0.5)])],
            diagnostics: [],
            viewport: viewport
        )
        let projected = try CanvasCurveProjector.project(presentation)
        CoreGraphicsCurveRenderer.draw(projected, in: context, style: try CanvasCurveStyle(color: black))
        #expect(projected.paths.count == 2)
        #expect(projected.paths[0] == .empty)
        #expect(projected.paths[1] == .isolatedPoint(.init(x: 16, y: 16)))
    }

    @Test func rendererUsesTopLeftScreenCoordinatesAndClipsToViewport() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: 0, upperBound: 100),
            yRange: try CanvasRange(lowerBound: 0, upperBound: 1),
            size: try CanvasSize(width: 100, height: 100)
        )
        let presentation = CanvasCurvePresentation(
            sourceBasis: nil,
            status: .current,
            segments: [.init(points: [.init(x: -20, y: 0.75), .init(x: 120, y: 0.75)])],
            diagnostics: [],
            viewport: viewport
        )
        let projected = try CanvasCurveProjector.project(presentation)
        var pixels = [UInt8](repeating: 0, count: 100 * 100 * 4)
        let black = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 1])!
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress,
                width: 100,
                height: 100,
                bitsPerComponent: 8,
                bytesPerRow: 400,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            CoreGraphicsCurveRenderer.draw(projected, in: context, style: try! CanvasCurveStyle(color: black, lineWidth: 2))
        }

        #expect(pixels[25 * 400 + 50 * 4 + 3] > 0)
        #expect(pixels[75 * 400 + 50 * 4 + 3] == 0)
        guard case .polyline(let points) = projected.paths[0] else {
            Issue.record("The source path should remain an unclipped polyline value")
            return
        }
        #expect(points.first?.x == -20)
        #expect(points.last?.x == 120)
        #expect(presentation.segments[0].points == [.init(x: -20, y: 0.75), .init(x: 120, y: 0.75)])
    }

    @Test func rendererKeepsVisibleCurveWhenPolylineHasHugeFiniteOffscreenPoints() throws {
        let size = try CanvasSize(width: 100, height: 100)
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -8, upperBound: 8),
            yRange: try CanvasRange(lowerBound: -6, upperBound: 6),
            size: size
        )
        let presentation = CanvasCurvePresentation(
            sourceBasis: nil,
            status: .current,
            segments: [.init(points: [
                .init(x: -2, y: 1e20), .init(x: -1, y: 1), .init(x: 0, y: 0),
                .init(x: 1, y: 1), .init(x: 2, y: 1e20),
            ])],
            diagnostics: [],
            viewport: viewport
        )
        let projected = try CanvasCurveProjector.project(presentation)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: 100 * 100 * 4)
        let black = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 1])!
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress,
                width: 100,
                height: 100,
                bitsPerComponent: 8,
                bytesPerRow: 400,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            CoreGraphicsCurveRenderer.draw(projected, in: context, style: try! CanvasCurveStyle(color: black, lineWidth: 2))
        }

        let visiblePixels = (38...62).reduce(into: 0) { count, y in
            for x in 38...62 where pixels[(y * 100 + x) * 4 + 3] > 0 { count += 1 }
        }
        #expect(visiblePixels > 0)
    }
}
#endif
