import CanvasCore
import Foundation
import Testing

@Suite("Canvas sampled curve projection")
struct CanvasCurveProjectorTests {
    private var viewport: CanvasCartesianViewport {
        CanvasCartesianViewport(
            xRange: try! CanvasRange(lowerBound: -1, upperBound: 1),
            yRange: try! CanvasRange(lowerBound: -1, upperBound: 1),
            size: try! CanvasSize(width: 100, height: 100)
        )
    }

    @Test func transformsFiniteMathCoordinatesAndFlipsYAxis() throws {
        #expect(try viewport.project(CanvasPoint(x: -1, y: -1)) == CanvasPoint(x: 0, y: 100))
        #expect(try viewport.project(CanvasPoint(x: 1, y: 1)) == CanvasPoint(x: 100, y: 0))
        #expect(try viewport.project(CanvasPoint(x: 0, y: 0)) == CanvasPoint(x: 50, y: 50))
        let mathPoint = CanvasPoint(x: 0.37, y: -0.42)
        let roundTrip = try viewport.unproject(viewport.project(mathPoint))
        #expect(abs(roundTrip.x - mathPoint.x) < 1e-12)
        #expect(abs(roundTrip.y - mathPoint.y) < 1e-12)
    }

    @Test func projectsOnePathPerSegmentWithoutJoiningDiscontinuities() throws {
        let input = presentation(segments: [
            .init(points: [.init(x: -1, y: -1), .init(x: -0.2, y: -0.5)]),
            .init(points: [.init(x: 0.2, y: 0.5), .init(x: 1, y: 1)]),
        ])

        let projected = try CanvasCurveProjector.project(input)

        #expect(projected.paths.count == 2)
        guard case .polyline(let first) = projected.paths[0],
              case .polyline(let second) = projected.paths[1] else {
            Issue.record("Each multi-point segment should remain an independent polyline")
            return
        }
        #expect(first.last?.x == 40)
        #expect(second.first?.x == 60)
        #expect(projected.sourceBasis == input.sourceBasis)
        #expect(projected.status == input.status)
    }

    @Test func preservesEmptyAndSinglePointSegmentPolicies() throws {
        let input = presentation(segments: [
            .init(points: []),
            .init(points: [.init(x: 0, y: 0)]),
        ])

        let projected = try CanvasCurveProjector.project(input)

        #expect(projected.paths.count == 2)
        #expect(projected.paths[0] == .empty)
        #expect(projected.paths[1] == .isolatedPoint(.init(x: 50, y: 50)))
    }

    @Test func partialStatusDiagnosticsAndBasisSurviveProjection() throws {
        let basis = testBasis()
        let diagnostic = CanvasCurveDiagnostic(code: "undefined", message: "x is undefined", parameter: 0, basis: basis)
        let input = CanvasCurvePresentation(
            sourceBasis: basis,
            status: .currentPartial(.partial("maximumSubdivisionDepth")),
            segments: [.init(points: [.init(x: -1, y: 1), .init(x: -0.5, y: 0.25)])],
            diagnostics: [diagnostic],
            viewport: viewport
        )

        let projected = try CanvasCurveProjector.project(input)

        #expect(projected.status == input.status)
        #expect(projected.sourceBasis == basis)
        #expect(projected.diagnostics == [diagnostic])
    }

    @Test func nonFiniteInputIsRejectedRatherThanZeroed() {
        let input = presentation(segments: [.init(points: [.init(x: .nan, y: 1)])])
        #expect(throws: CanvasPresentationError.nonFiniteCoordinate) {
            try CanvasCurveProjector.project(input)
        }
    }

    @Test func projectionCharacterizationForNineTwoHundredAndFiveHundredPointsAcrossViewportChanges() throws {
        for count in [9, 200, 500] {
            let points = (0..<count).map { index -> CanvasPoint in
                let x = Double(index) / Double(max(count - 1, 1)) * 2 - 1
                return CanvasPoint(x: x, y: x * x)
            }
            let segmentCount = count == 500 ? 2 : 1
            let segments = segmentCount == 1
                ? [CanvasCurveSegment(points: points)]
                : [CanvasCurveSegment(points: Array(points.prefix(250))), CanvasCurveSegment(points: Array(points.suffix(250)))]
            let input = presentation(
                segments: segments,
                status: count == 500 ? .currentPartial(.partial("bounded partial fixture")) : .current
            )
            let projected = try CanvasCurveProjector.project(input)
            var timings: [Double] = []
            for index in 0..<5 {
                let shift = Double(index) * 0.05
                let changedViewport = CanvasCartesianViewport(
                    xRange: try CanvasRange(lowerBound: -1 + shift, upperBound: 1 + shift),
                    yRange: try CanvasRange(lowerBound: -1, upperBound: 1),
                    size: try CanvasSize(width: 100, height: 100)
                )
                let changedInput = CanvasCurvePresentation(
                    sourceBasis: input.sourceBasis,
                    status: input.status,
                    segments: input.segments,
                    diagnostics: input.diagnostics,
                    viewport: changedViewport
                )
                let start = ProcessInfo.processInfo.systemUptime
                _ = try CanvasCurveProjector.project(changedInput)
                timings.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
            }
            let medianMilliseconds = timings.sorted()[timings.count / 2]
            let fixture = count == 500 ? "partial" : "x2"
            print("CANVAS_VIEWPORT_REPROJECT fixture=\(fixture) points=\(count) segments=\(projected.paths.count) repeated_pan_frames=5 median_ms=\(medianMilliseconds)")
            #expect(projected.paths.count == segmentCount)
            #expect(projected.paths.reduce(0) { partial, path in
                switch path {
                case .empty: partial
                case .isolatedPoint: partial + 1
                case .polyline(let points): partial + points.count
                }
            } == count)
        }
    }

    private func presentation(
        segments: [CanvasCurveSegment],
        status: CanvasCurvePresentationStatus = .current
    ) -> CanvasCurvePresentation {
        CanvasCurvePresentation(
            sourceBasis: testBasis(),
            status: status,
            segments: segments,
            diagnostics: [],
            viewport: viewport
        )
    }

    private func testBasis() -> CanvasCurveBasis {
        CanvasCurveBasis(
            sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            sourceRevision: 4,
            requestIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            evaluatorRevision: 7,
            samplingDomain: try! CanvasRange(lowerBound: -1, upperBound: 1),
            quality: "preview",
            maximumEvaluations: 128,
            maximumSubdivisions: 64,
            maximumSubdivisionDepth: 8
        )
    }
}
