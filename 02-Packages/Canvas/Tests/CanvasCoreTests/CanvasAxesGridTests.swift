import CanvasCore
import Foundation
import Testing

@Suite("Canvas axes and major grid")
struct CanvasAxesGridTests {
    private func viewport(x: ClosedRange<Double>, y: ClosedRange<Double>, width: Double = 900, height: Double = 600) throws -> CanvasCartesianViewport {
        CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: x.lowerBound, upperBound: x.upperBound),
            yRange: try CanvasRange(lowerBound: y.lowerBound, upperBound: y.upperBound),
            size: try CanvasSize(width: width, height: height)
        )
    }

    private func derive(_ viewport: CanvasCartesianViewport, revision: UInt64 = 0) throws -> CanvasAxesGridPresentation {
        try CanvasAxesGridDeriver.derive(
            viewport: viewport,
            sourceBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, revision: revision)
        )
    }

    @Test func axisVisibilityUsesOnlyWhetherZeroIsInVisibleRanges() throws {
        #expect(try derive(viewport(x: -5...5, y: -5...5)).xAxisScreenY != nil)
        let onlyYAxis = try derive(viewport(x: -5...5, y: 10...20))
        #expect(onlyYAxis.xAxisScreenY == nil)
        #expect(onlyYAxis.yAxisScreenX != nil)
        let onlyXAxis = try derive(viewport(x: 10...20, y: -5...5))
        #expect(onlyXAxis.yAxisScreenX == nil)
        #expect(onlyXAxis.xAxisScreenY != nil)
        let neither = try derive(viewport(x: 10...20, y: 5...10))
        #expect(neither.xAxisScreenY == nil)
        #expect(neither.yAxisScreenX == nil)
    }

    @Test(arguments: [
        (-1.0...1.0, 900.0, 600.0),
        (-1000.0...1000.0, 900.0, 600.0),
        (-0.001...0.001, 900.0, 600.0),
        (1234.0...1240.0, 900.0, 600.0),
    ])
    func extremeFiniteRangesProduceOrderedBoundedTicks(_ x: ClosedRange<Double>, _ width: Double, _ height: Double) throws {
        let result = try derive(viewport(x: x, y: x, width: width, height: height))
        #expect(result.xTicks.count <= 256)
        #expect(result.yTicks.count <= 256)
        #expect(result.xTicks.map(\.value) == result.xTicks.map(\.value).sorted())
        #expect(result.yTicks.map(\.value) == result.yTicks.map(\.value).sorted())
        #expect(result.verticalGridLines.map(\.value) == result.xTicks.map(\.value))
        #expect(result.horizontalGridLines.map(\.value) == result.yTicks.map(\.value))
        #expect(Set(result.xTicks.compactMap(\.label)).count == result.xTicks.compactMap(\.label).count)
        #expect(Set(result.yTicks.compactMap(\.label)).count == result.yTicks.compactMap(\.label).count)
    }

    @Test func zeroIsNormalizedAndOriginLabelAppearsOnlyOnce() throws {
        let formatter = try CanvasAxisNumberFormatter()
        #expect(formatter.string(from: -0.0) == "0")
        #expect(formatter.string(from: 0) == "0")
        #expect(formatter.string(from: -12.5) == "-12.5")
        #expect(formatter.string(from: 1_000_000) == "1e6")
        #expect(formatter.string(from: 0.00001) == "1e-5")
        let result = try derive(viewport(x: -5...5, y: -5...5))
        #expect(result.xTicks.first(where: { $0.value == 0 })?.label == "0")
        #expect(result.yTicks.first(where: { $0.value == 0 })?.label == nil)
    }

    @Test func panPreservesStepAndZoomOrResizeRecomputesDensity() throws {
        let base = try derive(viewport(x: -5...5, y: -5...5, width: 900, height: 600))
        let sameSpanPanned = try derive(viewport(x: -4.99...5.01, y: -4.99...5.01, width: 900, height: 600), revision: 1)
        let baseStep = base.xTicks[1].value - base.xTicks[0].value
        let pannedStep = sameSpanPanned.xTicks[1].value - sameSpanPanned.xTicks[0].value
        #expect(abs(baseStep - pannedStep) < 1e-12)

        let zoomed = try derive(viewport(x: -0.5...0.5, y: -0.5...0.5, width: 900, height: 600), revision: 2)
        #expect(zoomed.xTicks[1].value - zoomed.xTicks[0].value < baseStep)
        #expect(zoomed.xTicks.count >= base.xTicks.count)
        let resized = try derive(viewport(x: -5...5, y: -5...5, width: 180, height: 120), revision: 3)
        #expect(resized.xTicks.count <= base.xTicks.count)
    }

    @Test func axesGenerationAndFormattingCharacterization() throws {
        let viewport = try viewport(x: -5...5, y: -5...5, width: 900, height: 600)
        let basis = CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 1)
        let start = ProcessInfo.processInfo.systemUptime
        var last: CanvasAxesGridPresentation?
        for revision in 0..<100 {
            last = try CanvasAxesGridDeriver.derive(
                viewport: viewport,
                sourceBasis: CanvasViewConfigurationBasis(viewIdentity: basis.viewIdentity, revision: UInt64(revision))
            )
        }
        let elapsedMilliseconds = (ProcessInfo.processInfo.systemUptime - start) * 1_000
        let count = (last?.verticalGridLines.count ?? 0) + (last?.horizontalGridLines.count ?? 0)
        print("CANVAS_AXES_GRID lines=\(count) iterations=100 total_ms=\(elapsedMilliseconds) average_ms=\(elapsedMilliseconds / 100)")
        #expect(count >= 10 && count <= 30)
    }

    @Test func noGraphStillGetsIndependentBasisAndGrid() throws {
        let first = try derive(viewport(x: -5...5, y: -5...5), revision: 4)
        let next = try derive(viewport(x: -10...10, y: -10...10), revision: 5)
        #expect(first.sourceBasis.revision == 4)
        #expect(next.sourceBasis.revision == 5)
        #expect(!next.verticalGridLines.isEmpty)
        #expect(!next.horizontalGridLines.isEmpty)
    }
}
