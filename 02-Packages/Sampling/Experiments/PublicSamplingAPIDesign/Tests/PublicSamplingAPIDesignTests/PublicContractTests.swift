import Foundation
import MathSemantics
import Testing
import PublicSamplingAPIDesign

@Suite struct PublicContractTests {
    @Test func curveAndSurfaceKeepDifferentTypedDomainsAndGoals() throws {
        var scope = SymbolScope()
        let (scopeWithU, uDeclaration) = try scope.addingDeclaration(named: "u")
        scope = scopeWithU
        let (scopeWithV, vDeclaration) = try scope.addingDeclaration(named: "v")
        scope = scopeWithV
        let u = try scope.symbol(for: uDeclaration)
        let v = try scope.symbol(for: vDeclaration)
        let interval = try ParameterInterval(-1, 1)
        let limits = try SamplingLimits(maximumEvaluations: 100, maximumRefinements: 50,
                                        maximumDepth: 8, maximumOutputElements: 200)
        let source = SourceBasis(id: UUID(), revision: 4)
        let frame = CoordinateFrameID(rawValue: UUID())
        let curve = try CurveRequest(source: source, definition: .explicit(y: .symbol(u)), parameter: u,
            domain: interval, condition: nil,
            goals: [try CurveQualityGoal(metric: .worldDistance(frame: frame), maximumError: 0.01)], limits: limits)
        let zero = Expr.number(try ExactNumber(numerator: 0))
        let surface = SurfaceRequest(source: source, x: .symbol(u), y: .symbol(v), z: zero,
            u: u, v: v, domain: ParameterRectangle(u: interval, v: interval),
            goals: try SurfaceQualityGoals(maximumPositionError: 0.01, coordinateFrame: frame), limits: limits)
        #expect(curve.domain == interval)
        #expect(surface.domain.u == interval)
        #expect(surface.goals.maximumNormalAngleRadians == nil)
    }

    @Test func metricIdentityIncludesItsFrameOrFrozenView() throws {
        #expect(throws: ContractError.self) {
            try CurveQualityGoal(metric: .screenPixels(viewRevision: 5), maximumError: .infinity)
        }
        let first = CurveQualityGoal.Metric.worldDistance(frame: CoordinateFrameID(rawValue: UUID()))
        let second = CurveQualityGoal.Metric.worldDistance(frame: CoordinateFrameID(rawValue: UUID()))
        let pixel1 = CurveQualityGoal.Metric.screenPixels(viewRevision: 10)
        let pixel2 = CurveQualityGoal.Metric.screenPixels(viewRevision: 11)
        #expect(first != second)
        #expect(pixel1 != pixel2)
    }

    @Test func curveGeometryRetainsParametersAndExplicitSpanConnectivity() {
        let source = SourceBasis(id: UUID(), revision: 1)
        let provenance = SamplingProvenance(source: source, evaluatorIdentity: UUID(), evaluatorRevision: 2,
                                            strategyIdentity: "hidden-adaptive", strategyRevision: 1)
        let result = CurveResult(vertices: [
            CurveVertex(parameter: 0, x: 0, y: 0), CurveVertex(parameter: 1, x: 1, y: 1),
            CurveVertex(parameter: 2, x: 2, y: 0),
        ], spans: [CurveSpan(start: 0, end: 1), CurveSpan(start: 2, end: 2)],
            coverage: [.covered(evidenceIndices: [0]), .unknown(.singularity)], outcome: .completed,
            assessments: [.worldDistance(frame: CoordinateFrameID(rawValue: UUID())): .unknown], provenance: provenance,
            evidence: [ScopedEvidence(regionIndex: 0, strength: .finiteDiagnostic, metric: .curveWorldDistance,
                                      upperBound: nil, assumptions: [])])
        #expect(result.spans.count == 2)
        #expect(result.vertices[1].parameter == 1)
        #expect(result.coverage[1] == RegionDisposition.unknown(.singularity))
        #expect(result.assessments.count == 1)
        #expect(result.assessments.values.first == .unknown)
    }

    @Test func surfacePreservesTriangleParameterizationAndUnexecutedCoverage() {
        let source = SourceBasis(id: UUID(), revision: 0)
        let mesh = SurfaceMesh(vertices: [
            SurfaceVertex(u: 0, v: 0, x: 0, y: 0, z: 0),
            SurfaceVertex(u: 1, v: 0, x: 1, y: 0, z: 0),
            SurfaceVertex(u: 0, v: 1, x: 0, y: 1, z: 0),
        ], triangles: [SurfaceTriangle(a: 0, b: 1, c: 2)],
            parameterRegions: [SurfaceRegion(shape: .triangle, disposition: .unexecuted(.budget))],
            outcome: .budgetLimited, positionAssessment: .unknown, normalAssessment: nil,
            provenance: SamplingProvenance(source: source, evaluatorIdentity: UUID(), evaluatorRevision: 1,
                                           strategyIdentity: "hidden", strategyRevision: 1), evidence: [])
        #expect(mesh.triangles.count == 1)
        #expect(mesh.parameterRegions[0].shape == .triangle)
        #expect(mesh.parameterRegions[0].disposition == .unexecuted(.budget))
    }

    @Test func piecewiseBranchesKeepTheirOwnDomainsAndSharedLimit() throws {
        var scope = SymbolScope()
        let (nextScope, declaration) = try scope.addingDeclaration(named: "t")
        scope = nextScope
        let t = try scope.symbol(for: declaration)
        let left = try ParameterInterval(-2, 0)
        let right = try ParameterInterval(0, 3)
        let limits = try SamplingLimits(maximumEvaluations: 80, maximumRefinements: 40,
                                        maximumDepth: 7, maximumOutputElements: 120)
        let branch0 = CurveBranchRequest(definition: .explicit(y: .symbol(t)), parameter: t,
                                         domain: left, condition: nil)
        let branch1 = CurveBranchRequest(definition: .explicit(y: .symbol(t)), parameter: t,
                                         domain: right, condition: nil)
        let request = try PiecewiseCurveRequest(source: SourceBasis(id: UUID(), revision: 1),
            branches: [branch0, branch1],
            goals: [try CurveQualityGoal(metric: .worldDistance(frame: CoordinateFrameID(rawValue: UUID())), maximumError: 0.1)], limits: limits)
        #expect(request.branches.map(\.domain) == [left, right])
        #expect(request.limits.maximumEvaluations == 80)
    }
}
