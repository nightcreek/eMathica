import Foundation
import Darwin
import Testing
import MathSemantics
@testable import SpaceSurfacePrototype

private extension CellSelection {
    var matchesInclude: Bool {
        if case .include = self { return true }
        return false
    }

    var matchesExclude: Bool {
        if case .exclude = self { return true }
        return false
    }

    var matchesUnknown: Bool {
        if case .unknown = self { return true }
        return false
    }
}

@Test func outwardParameterDistancesEncloseKnownValuesAndHandleRangeLimits() {
    #expect(outwardAbsoluteDifference(5, 2) >= 3)
    #expect(outwardAbsoluteDifference(2, 2) == 0)
    #expect(outwardAbsoluteDifference(Double.greatestFiniteMagnitude,
                                      -Double.greatestFiniteMagnitude).isInfinite)

    let pythagorean = outwardEuclideanDistance(3, 4)
    #expect(pythagorean >= 5)
    #expect(pythagorean - 5 < 1e-14)
    #expect(outwardEuclideanDistance(1e200, 1e200).isFinite)
    #expect(outwardEuclideanDistance(Double.greatestFiniteMagnitude,
                                    Double.greatestFiniteMagnitude).isInfinite)

    let cell = ParameterCell(column: 0, row: 0, u: 0...3, v: 0...4)
    #expect(cell.parameterDiameter >= 5)
}

@Test func circularDiskCellClassifierMatchesExactDyadicDistanceOracle() {
    let scale: Int64 = 1 << 14
    let cases: [(centerU: Int64, centerV: Int64, radius: Int64)] = [
        (scale / 8, -scale / 4, 5 * scale / 8),
        (0, 0, scale / 2),
        (-scale / 4, scale / 8, 3 * scale / 4),
    ]

    for fixture in cases {
        let radiusSquared = fixture.radius * fixture.radius
        for depth in 1...7 {
            let count = 1 << depth
            for row in 0..<count {
                for column in 0..<count {
                    let u0 = -scale + 2 * scale * Int64(column) / Int64(count)
                    let u1 = -scale + 2 * scale * Int64(column + 1) / Int64(count)
                    let v0 = -scale + 2 * scale * Int64(row) / Int64(count)
                    let v1 = -scale + 2 * scale * Int64(row + 1) / Int64(count)

                    let maximumU = max(abs(u0 - fixture.centerU), abs(u1 - fixture.centerU))
                    let maximumV = max(abs(v0 - fixture.centerV), abs(v1 - fixture.centerV))
                    let minimumU = u0 <= fixture.centerU && fixture.centerU <= u1
                        ? 0 : min(abs(u0 - fixture.centerU), abs(u1 - fixture.centerU))
                    let minimumV = v0 <= fixture.centerV && fixture.centerV <= v1
                        ? 0 : min(abs(v0 - fixture.centerV), abs(v1 - fixture.centerV))
                    let maximumDistanceSquared = maximumU * maximumU + maximumV * maximumV
                    let minimumDistanceSquared = minimumU * minimumU + minimumV * minimumV
                    let exact: CellSelection
                    if maximumDistanceSquared <= radiusSquared {
                        exact = .include
                    } else if minimumDistanceSquared > radiusSquared {
                        exact = .exclude
                    } else {
                        exact = .unknown
                    }

                    let cell = ParameterCell(column: column, row: row,
                        u: Double(u0) / Double(scale)...Double(u1) / Double(scale),
                        v: Double(v0) / Double(scale)...Double(v1) / Double(scale))
                    let actual = circularDiskSelection(cell: cell,
                        centerU: Double(fixture.centerU) / Double(scale),
                        centerV: Double(fixture.centerV) / Double(scale),
                        radius: Double(fixture.radius) / Double(scale))

                    switch actual {
                    case .include:
                        if case .include = exact { } else {
                            Issue.record("false include at depth \(depth), row \(row), column \(column)")
                        }
                    case .exclude:
                        if case .exclude = exact { } else {
                            Issue.record("false exclude at depth \(depth), row \(row), column \(column)")
                        }
                    case .unknown:
                        break
                    }
                }
            }
        }
    }
}

@Test func circularDiskCellClassifierFailsClosedAtTangenciesAndInvalidInputs() {
    let tangentCell = ParameterCell(column: 0, row: 0, u: 0.5...0.75, v: 0...0.25)
    #expect(circularDiskSelection(cell: tangentCell, centerU: 0, centerV: 0, radius: 0.5).matchesUnknown)

    let wholeDiskCell = ParameterCell(column: 0, row: 0, u: -0.25...0.25, v: -0.25...0.25)
    #expect(circularDiskSelection(cell: wholeDiskCell, centerU: 0, centerV: 0, radius: 0.5).matchesInclude)
    #expect(circularDiskSelection(cell: wholeDiskCell, centerU: 0, centerV: 0, radius: .nan).matchesUnknown)
    #expect(circularDiskSelection(cell: wholeDiskCell, centerU: .infinity, centerV: 0, radius: 0.5).matchesUnknown)
    #expect(circularDiskSelection(cell: wholeDiskCell, centerU: 0, centerV: 0, radius: -0.5).matchesUnknown)
}

@Test func circularDiskCellClassifierPreservesExactZeroAndFailsClosedAtRangeLimits() {
    let origin = ParameterCell(column: 0, row: 0, u: 0...0, v: 0...0)
    let outside = ParameterCell(column: 1, row: 0, u: 1...1, v: 0...0)
    let subnormal = ParameterCell(column: 2, row: 0,
        u: Double.leastNonzeroMagnitude...Double.leastNonzeroMagnitude, v: 0...0)
    let largestFinite = Double.greatestFiniteMagnitude
    let overflowScale = ParameterCell(column: 3, row: 0,
        u: largestFinite...largestFinite, v: 0...0)

    #expect(circularDiskSelection(cell: origin, centerU: 0, centerV: 0, radius: 0).matchesInclude)
    #expect(circularDiskSelection(cell: outside, centerU: 0, centerV: 0, radius: 0).matchesExclude)
    #expect(circularDiskSelection(cell: subnormal, centerU: 0, centerV: 0, radius: 0).matchesUnknown)
    #expect(circularDiskSelection(cell: overflowScale,
        centerU: 0, centerV: 0, radius: largestFinite).matchesUnknown)
}

@Test func circularDiskCellClassifierMatchesDeepDyadicHoldouts() {
    let scale: Int64 = 1 << 20
    let fixtures: [(centerU: Int64, centerV: Int64, radius: Int64)] = [
        (scale / 8, -scale / 4, 5 * scale / 8),
        (0, 0, scale / 2),
        (-scale / 4, scale / 8, 3 * scale / 4),
    ]
    var state: UInt64 = 0x615_2026_1027
    func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }

    for sample in 0..<20_000 {
        let fixture = fixtures[sample % fixtures.count]
        let depth = 8 + Int(next() % 7)
        let count = 1 << depth
        let column = Int(next() % UInt64(count))
        let row = Int(next() % UInt64(count))
        let u0 = -scale + 2 * scale * Int64(column) / Int64(count)
        let u1 = -scale + 2 * scale * Int64(column + 1) / Int64(count)
        let v0 = -scale + 2 * scale * Int64(row) / Int64(count)
        let v1 = -scale + 2 * scale * Int64(row + 1) / Int64(count)
        let maximumU = max(abs(u0 - fixture.centerU), abs(u1 - fixture.centerU))
        let maximumV = max(abs(v0 - fixture.centerV), abs(v1 - fixture.centerV))
        let minimumU = u0 <= fixture.centerU && fixture.centerU <= u1
            ? 0 : min(abs(u0 - fixture.centerU), abs(u1 - fixture.centerU))
        let minimumV = v0 <= fixture.centerV && fixture.centerV <= v1
            ? 0 : min(abs(v0 - fixture.centerV), abs(v1 - fixture.centerV))
        let radiusSquared = fixture.radius * fixture.radius
        let maximumDistanceSquared = maximumU * maximumU + maximumV * maximumV
        let minimumDistanceSquared = minimumU * minimumU + minimumV * minimumV
        let expectedInclude = maximumDistanceSquared <= radiusSquared
        let expectedExclude = minimumDistanceSquared > radiusSquared
        let cell = ParameterCell(column: column, row: row,
            u: Double(u0) / Double(scale)...Double(u1) / Double(scale),
            v: Double(v0) / Double(scale)...Double(v1) / Double(scale))
        let actual = circularDiskSelection(cell: cell,
            centerU: Double(fixture.centerU) / Double(scale),
            centerV: Double(fixture.centerV) / Double(scale),
            radius: Double(fixture.radius) / Double(scale))

        if case .include = actual {
            #expect(expectedInclude, "false include at deep dyadic sample \(sample)")
        } else if case .exclude = actual {
            #expect(expectedExclude, "false exclude at deep dyadic sample \(sample)")
        }
    }
}

@Test func nvbSeedPriorityQueueOrdersErrorsAndRemovesActiveLeaves() {
    var queue = NVBSeedPriorityQueue()
    queue.insert(identity: 10, errorBound: 2)
    queue.insert(identity: 3, errorBound: 2)
    queue.insert(identity: 8, errorBound: 1)
    queue.insert(identity: 5, errorBound: 3)

    #expect(queue.remove(identity: 3)?.identity == 3)
    #expect(queue.popMax()?.identity == 5)
    #expect(queue.popMax()?.identity == 10)
    #expect(queue.popMax()?.identity == 8)
    #expect(queue.popMax() == nil)
    #expect(queue.isEmpty)
}

@Test func conditionalNormalAngleBoundEnclosesQuadraticGraphScan() {
    let p0 = (u: 0.0, v: 0.0)
    let p1 = (u: 0.01, v: 0.0)
    let p2 = (u: 0.01, v: 0.01)
    let bound = NormalAngleBound.angle(at: p0, p1, p2,
        hessianNormUpperBound: 1,
        jacobianNormUpperBound: sqrt(1 + 2 * 0.01 * 0.01),
        minimumSingularValueLowerBound: 1)
    #expect(bound != nil)
    let graphBound = NormalAngleBound.graphAngle(at: p0, p1, p2,
        hessianNormUpperBound: 1)
    #expect(graphBound != nil)

    let z0 = (p0.u * p0.u + p0.v * p0.v) / 2
    let z1 = (p1.u * p1.u + p1.v * p1.v) / 2
    let z2 = (p2.u * p2.u + p2.v * p2.v) / 2
    let interpolantGradient = (u: (z1 - z0) / 0.01, v: (z2 - z1) / 0.01)
    let interpolantNormal = normalizedTest(Vector3(-interpolantGradient.u, -interpolantGradient.v, 1))
    var maximumObservedAngle = 0.0
    for i in 0...32 {
        for j in 0...(32 - i) {
            let u = 0.01 * Double(i) / 32
            let v = 0.01 * Double(j) / 32
            let exactNormal = normalizedTest(Vector3(-u, -v, 1))
            let dot = exactNormal.x * interpolantNormal.x
                + exactNormal.y * interpolantNormal.y + exactNormal.z * interpolantNormal.z
            maximumObservedAngle = max(maximumObservedAngle, acos(min(1, max(-1, dot))))
        }
    }
    #expect(maximumObservedAngle <= (bound ?? 0) + 1e-12)
    #expect(maximumObservedAngle <= (graphBound ?? 0) + 1e-12)
}

@Test func graphNormalAngleUsesUnitSlopeToNormalLipschitzBound() {
    // For this unit right triangle, the existing Hessian-to-gradient bound is
    // δ = (sqrt(2) + 2) / 2. The graph-normal map is 1-Lipschitz in slope, so
    // δ is sufficient directly; the previous πδ/2 conversion was looser.
    let delta = (sqrt(2.0) + 2) / 2
    let bound = NormalAngleBound.graphAngle(
        at: (u: 0, v: 0),
        (u: 1, v: 0),
        (u: 1, v: 1),
        hessianNormUpperBound: 1)
    #expect(bound != nil)
    #expect(abs((bound ?? .infinity) - delta) <= 4 * delta.ulp)
    #expect((bound ?? .infinity) < Double.pi / 2 * delta)
}

@Test func graphNormalAngleAcceptsDirectGradientDeviationBound() {
    let deviation = 0.37
    #expect(NormalAngleBound.graphAngle(gradientDeviationUpperBound: deviation) == deviation.nextUp)
    #expect(NormalAngleBound.graphAngle(gradientDeviationUpperBound: 0) == 0)
    #expect(NormalAngleBound.graphAngle(gradientDeviationUpperBound: .infinity) == nil)
    #expect(NormalAngleBound.graphAngle(gradientDeviationUpperBound: -.ulpOfOne) == nil)
}

@Test func graphNormalAngleBoundsAnEnclosedGradientRectangle() {
    let angleBound = NormalAngleBound.graphAngle(
        affineGradient: (u: 1, v: -2),
        enclosedSurfaceGradientU: 0...2,
        enclosedSurfaceGradientV: -3 ... -1)
    let expected = sqrt(2.0).nextUp
    #expect(angleBound == expected)

    func graphNormal(_ slope: (u: Double, v: Double)) -> Vector3 {
        normalizedTest(Vector3(-slope.u, -slope.v, 1))
    }
    let facetNormal = graphNormal((u: 1, v: -2))
    for i in 0...8 {
        for j in 0...8 {
            let slope = (u: Double(i) / 4, v: -3 + Double(j) / 4)
            let normal = graphNormal(slope)
            let cosine = facetNormal.x * normal.x + facetNormal.y * normal.y + facetNormal.z * normal.z
            #expect(acos(min(1, max(-1, cosine))) <= (angleBound ?? 0) + 1e-12)
        }
    }
    #expect(NormalAngleBound.graphAngle(
        affineGradient: (u: .nan, v: 0),
        enclosedSurfaceGradientU: 0...1,
        enclosedSurfaceGradientV: 0...1) == nil)
}

@Test func conditionalNormalAngleBoundRejectsDegenerateOrUnresolvedTriangles() {
    #expect(NormalAngleBound.angle(at: (u: 0, v: 0), (u: 1, v: 0), (u: 2, v: 0),
        hessianNormUpperBound: 1, jacobianNormUpperBound: 2,
        minimumSingularValueLowerBound: 1) == nil)
    #expect(NormalAngleBound.angle(at: (u: 0, v: 0), (u: 1, v: 0), (u: 0, v: 1),
        hessianNormUpperBound: 100, jacobianNormUpperBound: 10,
        minimumSingularValueLowerBound: 0.1) == nil)
    #expect(NormalAngleBound.angle(at: (u: 0, v: 0), (u: 1, v: 0), (u: 0, v: 1),
        hessianNormUpperBound: 0, jacobianNormUpperBound: 0.5,
        minimumSingularValueLowerBound: 1) == nil)
}

@Test func conditionalNormalAngleBoundUsesAreaVectorTangentConeGate() {
    // For S(u,v)=(u,v,(u²+v²)/2) over this right triangle, M=1,
    // L<1.5 and sigma_min>=1. The existing derivative-perturbation formula
    // gives eta/A between 1/2 and 1, so the old A/2 gate returned unknown.
    // The radius-eta disk around the exact area vector still excludes zero,
    // and its tangent cone gives the finite asin(eta/A) angle bound.
    let bound = NormalAngleBound.angle(
        at: (u: 0.0, v: 0.0),
        (u: 0.15, v: 0.0),
        (u: 0.0, v: 0.15),
        hessianNormUpperBound: 1,
        jacobianNormUpperBound: 1.5,
        minimumSingularValueLowerBound: 1
    )
    #expect(bound != nil)
    #expect((bound ?? 0) > Double.pi / 6)
    #expect((bound ?? .infinity) < Double.pi / 2)
}

@Test func genericNormalAngleBoundRejectsReversedParameterWinding() {
    let p0 = (u: 0.0, v: 0.0)
    let p1 = (u: 1.0, v: 0.0)
    let p2 = (u: 0.0, v: 1.0)
    let valid = NormalAngleBound.angle(at: p0, p1, p2,
        hessianNormUpperBound: 0,
        jacobianNormUpperBound: 1,
        minimumSingularValueLowerBound: 1)
    let reversed = NormalAngleBound.angle(at: p0, p2, p1,
        hessianNormUpperBound: 0,
        jacobianNormUpperBound: 1,
        minimumSingularValueLowerBound: 1)
    let reversedGraph = NormalAngleBound.graphAngle(at: p0, p2, p1,
        hessianNormUpperBound: 0)

    // For S(u,v)=(u,v,0), the chart normal is +z. Reversing the parameter
    // triangle flips its oriented facet normal to -z, a π error despite zero
    // curvature. The generic certificate must fail closed on that winding.
    #expect(valid == 0)
    #expect(reversed == nil)
    #expect(reversedGraph == nil)

    let nearlyCollinear = NormalAngleBound.angle(
        at: (u: 0.0, v: 0.0),
        (u: 1.0, v: 1.0),
        (u: 1.0, v: 1.0 + Double.ulpOfOne),
        hessianNormUpperBound: 0,
        jacobianNormUpperBound: 1,
        minimumSingularValueLowerBound: 1)
    #expect(nearlyCollinear == nil)
}

@Test func genericNormalAngleOrientationFilterMatchesExactIntegerOracle() {
    var state: UInt64 = 0x399_2026_1025
    func coordinate() -> Int64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int64(state % 2_000_001) - 1_000_000
    }

    for _ in 0..<10_000 {
        let p0 = (u: coordinate(), v: coordinate())
        let p1 = (u: coordinate(), v: coordinate())
        let p2 = (u: coordinate(), v: coordinate())
        let du1 = p1.u - p0.u
        let dv1 = p1.v - p0.v
        let du2 = p2.u - p0.u
        let dv2 = p2.v - p0.v
        let exactDeterminant = du1 * dv2 - dv1 * du2
        let bound = NormalAngleBound.angle(
            at: (u: Double(p0.u), v: Double(p0.v)),
            (u: Double(p1.u), v: Double(p1.v)),
            (u: Double(p2.u), v: Double(p2.v)),
            hessianNormUpperBound: 0,
            jacobianNormUpperBound: 1,
            minimumSingularValueLowerBound: 1)
        let graphBound = NormalAngleBound.graphAngle(
            at: (u: Double(p0.u), v: Double(p0.v)),
            (u: Double(p1.u), v: Double(p1.v)),
            (u: Double(p2.u), v: Double(p2.v)),
            hessianNormUpperBound: 0)

        if exactDeterminant > 0 {
            #expect(bound == 0)
            #expect(graphBound == 0)
        } else {
            #expect(bound == nil)
            #expect(graphBound == nil)
        }
    }
}

@Test func graphNormalAngleBoundSurvivesDeterministicQuadraticHoldout() {
    var state: UInt64 = 0x381_2026
    func unitRandom() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }
    func normal(_ gradient: (u: Double, v: Double)) -> Vector3 {
        normalizedTest(Vector3(-gradient.u, -gradient.v, 1))
    }

    var checked = 0
    for _ in 0..<120 {
        let a = 8 * unitRandom() - 4
        let b = 8 * unitRandom() - 4
        let c = 8 * unitRandom() - 4
        let centerU = unitRandom() - 0.5
        let centerV = unitRandom() - 0.5
        let scale = pow(10, -3 + 2 * unitRandom())
        let points = (0..<3).map { _ in
            (u: centerU + scale * (2 * unitRandom() - 1),
             v: centerV + scale * (2 * unitRandom() - 1))
        }
        let p0 = points[0]
        var p1 = points[1], p2 = points[2]
        var e10 = (u: p1.u - p0.u, v: p1.v - p0.v)
        var e20 = (u: p2.u - p0.u, v: p2.v - p0.v)
        var determinant = e10.u * e20.v - e10.v * e20.u
        guard abs(determinant) > scale * scale * 1e-4 else { continue }
        if determinant < 0 {
            swap(&p1, &p2)
            e10 = (u: p1.u - p0.u, v: p1.v - p0.v)
            e20 = (u: p2.u - p0.u, v: p2.v - p0.v)
            determinant = e10.u * e20.v - e10.v * e20.u
        }

        let halfTrace = a + b
        let radius = hypot(a - b, c)
        let hessianNorm = abs(halfTrace) + radius
        guard let bound = NormalAngleBound.graphAngle(at: p0, p1, p2,
            hessianNormUpperBound: hessianNorm) else { continue }

        func height(_ point: (u: Double, v: Double)) -> Double {
            a * point.u * point.u + b * point.v * point.v + c * point.u * point.v
        }
        let dz1 = height(p1) - height(p0), dz2 = height(p2) - height(p0)
        let affineGradient = (
            u: (dz1 * e20.v - e10.v * dz2) / determinant,
            v: (e10.u * dz2 - dz1 * e20.u) / determinant
        )
        let facetNormal = normal(affineGradient)
        var maximumAngle = 0.0
        for i in 0...16 {
            for j in 0...(16 - i) {
                let lambda1 = Double(i) / 16
                let lambda2 = Double(j) / 16
                let lambda0 = 1 - lambda1 - lambda2
                let u = lambda0 * p0.u + lambda1 * p1.u + lambda2 * p2.u
                let v = lambda0 * p0.v + lambda1 * p1.v + lambda2 * p2.v
                let exactNormal = normal((u: 2 * a * u + c * v,
                                          v: 2 * b * v + c * u))
                let dot = exactNormal.x * facetNormal.x
                    + exactNormal.y * facetNormal.y + exactNormal.z * facetNormal.z
                maximumAngle = max(maximumAngle, acos(min(1, max(-1, dot))))
            }
        }
        #expect(maximumAngle <= bound + 2e-9)
        checked += 1
    }
    #expect(checked >= 80)
}

@Test func genericNormalAngleBoundSurvivesNonGraphQuadraticHoldout() {
    // S(u,v) is a quadratic map into R^3 whose x and y coordinates are
    // nonlinear, so the height-graph-specific path cannot validate this case.
    func position(_ p: (u: Double, v: Double)) -> Vector3 {
        Vector3(
            p.u + 0.3 * p.u * p.u + 0.2 * p.u * p.v,
            p.v + 0.15 * p.v * p.v - 0.1 * p.u * p.v,
            0.5 * p.u * p.u + 0.4 * p.u * p.v - 0.3 * p.v * p.v
        )
    }
    func derivatives(_ p: (u: Double, v: Double)) -> (Vector3, Vector3) {
        (
            Vector3(1 + 0.6 * p.u + 0.2 * p.v, -0.1 * p.v, p.u + 0.4 * p.v),
            Vector3(0.2 * p.u, 1 + 0.3 * p.v - 0.1 * p.u, 0.4 * p.u - 0.6 * p.v)
        )
    }
    func cross(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.y * b.z - a.z * b.y,
                a.z * b.x - a.x * b.z,
                a.x * b.y - a.y * b.x)
    }
    func difference(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }
    func dot(_ a: Vector3, _ b: Vector3) -> Double {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    // The vector Hessian's three coefficient vectors are
    // H_uu=(.6,0,1), H_vv=(0,.3,-.6), H_uv=(.2,-.1,.4).
    // Triangle inequality gives ||D²S|| <= ||H_uu||+||H_vv||+2||H_uv|| < 2.76.
    // Over [-.05,.05]², ||DS||₂ <= ||DS||_F < 1.46. The upper-left 2×2
    // Jacobian differs from identity in Frobenius norm by < .047, hence the
    // full 3×2 Jacobian's minimum singular value is > .95.
    let hessianBound = 2.76
    let jacobianBound = 1.46
    let minimumSingularValue = 0.95

    var state: UInt64 = 0x434_2026
    func unitRandom() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }

    var checked = 0
    var rejectedBySufficientGate = 0
    var maximumScanAngle = 0.0
    var maximumConditionalBound = 0.0
    for _ in 0..<128 {
        let p0 = (u: 0.03 * unitRandom() - 0.015,
                  v: 0.03 * unitRandom() - 0.015)
        let scale = 0.004 + 0.012 * unitRandom()
        let theta = 2 * Double.pi * unitRandom()
        let opening = 0.4 + 2.3 * unitRandom()
        let secondScale = scale * (0.5 + 1.5 * unitRandom())
        let p1 = (u: p0.u + scale * cos(theta),
                  v: p0.v + scale * sin(theta))
        let p2 = (u: p0.u + secondScale * cos(theta + opening),
                  v: p0.v + secondScale * sin(theta + opening))
        let determinant = (p1.u - p0.u) * (p2.v - p0.v)
            - (p1.v - p0.v) * (p2.u - p0.u)
        guard determinant > 0 else { continue }
        guard let bound = NormalAngleBound.angle(at: p0, p1, p2,
            hessianNormUpperBound: hessianBound,
            jacobianNormUpperBound: jacobianBound,
            minimumSingularValueLowerBound: minimumSingularValue) else {
            rejectedBySufficientGate += 1
            continue
        }

        let s0 = position(p0), s1 = position(p1), s2 = position(p2)
        let facet = normalizedTest(cross(difference(s1, s0), difference(s2, s0)))
        var scanMaximum = 0.0
        for i in 0...12 {
            for j in 0...(12 - i) {
                let lambda1 = Double(i) / 12
                let lambda2 = Double(j) / 12
                let lambda0 = 1 - lambda1 - lambda2
                let p = (u: lambda0 * p0.u + lambda1 * p1.u + lambda2 * p2.u,
                         v: lambda0 * p0.v + lambda1 * p1.v + lambda2 * p2.v)
                let (su, sv) = derivatives(p)
                let exact = normalizedTest(cross(su, sv))
                let angle = acos(min(1, max(-1, dot(exact, facet))))
                scanMaximum = max(scanMaximum, angle)
            }
        }
        #expect(scanMaximum <= bound + 2e-9)
        maximumScanAngle = max(maximumScanAngle, scanMaximum)
        maximumConditionalBound = max(maximumConditionalBound, bound)
        checked += 1
    }
    #expect(checked >= 100)
    print("GENERIC_NON_GRAPH_NORMAL checked=\(checked) rejected=\(rejectedBySufficientGate) max_scan_angle=\(maximumScanAngle) max_conditional_bound=\(maximumConditionalBound)")
}

@Test func genericNormalAngleBoundSurvivesAnisotropicParameterHoldouts() {
    // Reparameterize the same non-height quadratic immersion by
    // q=(scaleU*u, scaleV*v). The analytic derivative bounds transform as
    // M <= 2.76*maxScale², L <= 1.46*maxScale, sigma >= .95*minScale.
    let parameterScales: [(u: Double, v: Double)] = [
        (1.2, 0.8), (0.8, 1.2), (1.1, 0.9), (0.9, 1.1)
    ]

    func position(_ p: (u: Double, v: Double), scale: (u: Double, v: Double)) -> Vector3 {
        let u = scale.u * p.u
        let v = scale.v * p.v
        return Vector3(
            u + 0.3 * u * u + 0.2 * u * v,
            v + 0.15 * v * v - 0.1 * u * v,
            0.5 * u * u + 0.4 * u * v - 0.3 * v * v
        )
    }
    func derivatives(_ p: (u: Double, v: Double), scale: (u: Double, v: Double)) -> (Vector3, Vector3) {
        let u = scale.u * p.u
        let v = scale.v * p.v
        return (
            Vector3(scale.u * (1 + 0.6 * u + 0.2 * v),
                    -0.1 * scale.u * v,
                    scale.u * (u + 0.4 * v)),
            Vector3(0.2 * scale.v * u,
                    scale.v * (1 + 0.3 * v - 0.1 * u),
                    scale.v * (0.4 * u - 0.6 * v))
        )
    }
    func cross(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.y * b.z - a.z * b.y,
                a.z * b.x - a.x * b.z,
                a.x * b.y - a.y * b.x)
    }
    func difference(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }
    func dot(_ a: Vector3, _ b: Vector3) -> Double {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    var state: UInt64 = 0x436_2026
    func unitRandom() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }

    for scale in parameterScales {
        let maximumScale = max(scale.u, scale.v)
        let minimumScale = min(scale.u, scale.v)
        let hessianBound = 2.76 * maximumScale * maximumScale
        let jacobianBound = 1.46 * maximumScale
        let minimumSingularValue = 0.95 * minimumScale
        var checked = 0
        var rejected = 0
        var maximumScanAngle = 0.0
        var maximumBound = 0.0

        for _ in 0..<96 {
            let p0 = (u: 0.03 * unitRandom() - 0.015,
                      v: 0.03 * unitRandom() - 0.015)
            let size = 0.003 + 0.005 * unitRandom()
            let theta = 2 * Double.pi * unitRandom()
            let opening = 0.5 + 2.1 * unitRandom()
            let secondSize = size * (0.7 + 0.6 * unitRandom())
            let p1 = (u: p0.u + size * cos(theta),
                      v: p0.v + size * sin(theta))
            let p2 = (u: p0.u + secondSize * cos(theta + opening),
                      v: p0.v + secondSize * sin(theta + opening))
            let determinant = (p1.u - p0.u) * (p2.v - p0.v)
                - (p1.v - p0.v) * (p2.u - p0.u)
            guard determinant > 0 else { continue }
            guard let bound = NormalAngleBound.angle(at: p0, p1, p2,
                hessianNormUpperBound: hessianBound,
                jacobianNormUpperBound: jacobianBound,
                minimumSingularValueLowerBound: minimumSingularValue) else {
                rejected += 1
                continue
            }

            let s0 = position(p0, scale: scale)
            let s1 = position(p1, scale: scale)
            let s2 = position(p2, scale: scale)
            let facet = normalizedTest(cross(difference(s1, s0), difference(s2, s0)))
            var scanMaximum = 0.0
            for i in 0...12 {
                for j in 0...(12 - i) {
                    let lambda1 = Double(i) / 12
                    let lambda2 = Double(j) / 12
                    let lambda0 = 1 - lambda1 - lambda2
                    let p = (u: lambda0 * p0.u + lambda1 * p1.u + lambda2 * p2.u,
                             v: lambda0 * p0.v + lambda1 * p1.v + lambda2 * p2.v)
                    let (su, sv) = derivatives(p, scale: scale)
                    let exact = normalizedTest(cross(su, sv))
                    let angle = acos(min(1, max(-1, dot(exact, facet))))
                    scanMaximum = max(scanMaximum, angle)
                }
            }
            #expect(scanMaximum <= bound + 2e-9)
            maximumScanAngle = max(maximumScanAngle, scanMaximum)
            maximumBound = max(maximumBound, bound)
            checked += 1
        }
        #expect(checked >= 90)
        print("ANISOTROPIC_NORMAL scale=\(scale.u),\(scale.v) checked=\(checked) rejected=\(rejected) max_scan_angle=\(maximumScanAngle) max_bound=\(maximumBound)")
    }
}

@Test func trigonometricNormalRangeBoundCoversUniformMeshDiagnostics() {
    let subdivisions = 32
    var vertices: [MeshVertex] = []
    var triangles: [Triangle] = []
    for j in 0...subdivisions {
        for i in 0...subdivisions {
            let u = -1 + 2 * Double(i) / Double(subdivisions)
            let v = -1 + 2 * Double(j) / Double(subdivisions)
            vertices.append(MeshVertex(parameter: (u, v),
                position: Vector3(sin(u), sin(v), sin(u + v))))
        }
    }
    func index(_ i: Int, _ j: Int) -> Int { j * (subdivisions + 1) + i }
    for j in 0..<subdivisions {
        for i in 0..<subdivisions {
            let p00 = index(i, j), p10 = index(i + 1, j)
            let p11 = index(i + 1, j + 1), p01 = index(i, j + 1)
            triangles.append(Triangle(a: p00, b: p10, c: p11))
            triangles.append(Triangle(a: p00, b: p11, c: p01))
        }
    }

    let result = TrigonometricNormalRangeBound.bound(vertices: vertices, triangles: triangles)
    #expect(result.maximum != nil)
    #expect(result.certifiedTriangles == triangles.count)
    #expect(result.unknownTriangles == 0)
    guard let bound = result.maximum else { return }

    func cross(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.y * b.z - a.z * b.y,
                a.z * b.x - a.x * b.z,
                a.x * b.y - a.y * b.x)
    }
    func difference(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }
    func dot(_ a: Vector3, _ b: Vector3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    var scannedMaximum = 0.0
    for triangle in triangles {
        let a = vertices[triangle.a], b = vertices[triangle.b], c = vertices[triangle.c]
        let faceNormal = normalizedTest(cross(difference(b.position, a.position),
                                               difference(c.position, a.position)))
        for i in 0...6 {
            for j in 0...(6 - i) {
                let alpha = Double(i) / 6, beta = Double(j) / 6
                let gamma = 1 - alpha - beta
                let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                let cosineU = cos(u), cosineV = cos(v), cosineSum = cos(u + v)
                let exactNormal = normalizedTest(Vector3(-cosineSum * cosineV,
                                                         -cosineU * cosineSum,
                                                         cosineU * cosineV))
                scannedMaximum = max(scannedMaximum,
                    acos(min(1, max(-1, dot(faceNormal, exactNormal)))))
            }
        }
    }
    #expect(scannedMaximum <= bound + 2e-9)
}

@Test func trigonometricNormalRangeBoundFailsClosedOutsideItsFixtureDomain() {
    let invalidIndex = TrigonometricNormalRangeBound.bound(vertices: [],
        triangles: [Triangle(a: 0, b: 1, c: 2)])
    #expect(invalidIndex.maximum == nil)
    #expect(invalidIndex.certifiedTriangles == 0)
    #expect(invalidIndex.unknownTriangles == 1)

    let vertices = [
        MeshVertex(parameter: (2, 0), position: Vector3(0, 0, 0)),
        MeshVertex(parameter: (2, 1), position: Vector3(0, 0, 0)),
        MeshVertex(parameter: (1, 1), position: Vector3(0, 0, 0)),
    ]
    let outsideDomain = TrigonometricNormalRangeBound.bound(vertices: vertices,
        triangles: [Triangle(a: 0, b: 1, c: 2)])
    #expect(outsideDomain.maximum == nil)
    #expect(outsideDomain.certifiedTriangles == 0)
    #expect(outsideDomain.unknownTriangles == 1)
}

@Test func trigonometricNormalRangeCachePreservesExactCertificate() {
    let subdivisions = 8
    var vertices: [MeshVertex] = []
    var triangles: [Triangle] = []
    for j in 0...subdivisions {
        for i in 0...subdivisions {
            let u = -1 + 2 * Double(i) / Double(subdivisions)
            let v = -1 + 2 * Double(j) / Double(subdivisions)
            vertices.append(MeshVertex(parameter: (u, v),
                position: Vector3(sin(u), sin(v), sin(u + v))))
        }
    }
    func index(_ i: Int, _ j: Int) -> Int { j * (subdivisions + 1) + i }
    for j in 0..<subdivisions {
        for i in 0..<subdivisions {
            let p00 = index(i, j), p10 = index(i + 1, j)
            let p11 = index(i + 1, j + 1), p01 = index(i, j + 1)
            triangles.append(Triangle(a: p00, b: p10, c: p11))
            triangles.append(Triangle(a: p00, b: p11, c: p01))
        }
    }
    let cached = TrigonometricNormalRangeBound.bound(
        vertices: vertices, triangles: triangles, cacheCosineRanges: true)
    let uncached = TrigonometricNormalRangeBound.bound(
        vertices: vertices, triangles: triangles, cacheCosineRanges: false)
    #expect(cached.maximum == uncached.maximum)
    #expect(cached.certifiedFaceMaximum == uncached.certifiedFaceMaximum)
    #expect(cached.certifiedTriangles == uncached.certifiedTriangles)
    #expect(cached.unknownTriangles == uncached.unknownTriangles)
}

@Test func genericNormalAngleBoundSurvivesNonlinearReparameterizedHoldout() {
    // S(u,v)=(sin(u), sin(v), (sin²(u)+sin²(v))/2), on [-.5,.5]².
    // This is a smooth immersion with nonlinear chart coordinates and is not
    // a height graph over (u,v). The bounds below hold over the full domain.
    func position(_ p: (u: Double, v: Double)) -> Vector3 {
        let x = sin(p.u), y = sin(p.v)
        return Vector3(x, y, 0.5 * (x * x + y * y))
    }
    func derivatives(_ p: (u: Double, v: Double)) -> (Vector3, Vector3) {
        let (su, cu) = (sin(p.u), cos(p.u))
        let (sv, cv) = (sin(p.v), cos(p.v))
        return (Vector3(cu, 0, su * cu), Vector3(0, cv, sv * cv))
    }
    func cross(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.y * b.z - a.z * b.y,
                a.z * b.x - a.x * b.z,
                a.x * b.y - a.y * b.x)
    }
    func difference(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }
    func dot(_ a: Vector3, _ b: Vector3) -> Double {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    // ||D²S[(a,b),(a,b)]|| <= a²+b² on this patch, so M=1.
    // ||DS||₂ <= ||DS||F <= sqrt(2.5) < 1.6, and its xy projection
    // is diag(cos(u),cos(v)), giving sigma_min >= 7/8.
    let hessianBound = 1.0
    let jacobianBound = 1.6
    let minimumSingularValue = 0.875
    var state: UInt64 = 0x574_2026
    func unitRandom() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }

    var checked = 0
    var rejected = 0
    var maximumScanAngle = 0.0
    var maximumBound = 0.0
    for _ in 0..<160 {
        let p0 = (u: 0.2 * unitRandom() - 0.1,
                  v: 0.2 * unitRandom() - 0.1)
        let size = 0.008 + 0.025 * unitRandom()
        let theta = 2 * Double.pi * unitRandom()
        let opening = 0.5 + 2.0 * unitRandom()
        let secondSize = size * (0.6 + 0.8 * unitRandom())
        let p1 = (u: p0.u + size * cos(theta),
                  v: p0.v + size * sin(theta))
        let p2 = (u: p0.u + secondSize * cos(theta + opening),
                  v: p0.v + secondSize * sin(theta + opening))
        let determinant = (p1.u - p0.u) * (p2.v - p0.v)
            - (p1.v - p0.v) * (p2.u - p0.u)
        guard determinant > 0 else { continue }
        guard let bound = NormalAngleBound.angle(at: p0, p1, p2,
            hessianNormUpperBound: hessianBound,
            jacobianNormUpperBound: jacobianBound,
            minimumSingularValueLowerBound: minimumSingularValue) else {
            rejected += 1
            continue
        }

        let s0 = position(p0), s1 = position(p1), s2 = position(p2)
        let facet = normalizedTest(cross(difference(s1, s0), difference(s2, s0)))
        var scanMaximum = 0.0
        for i in 0...12 {
            for j in 0...(12 - i) {
                let lambda1 = Double(i) / 12
                let lambda2 = Double(j) / 12
                let lambda0 = 1 - lambda1 - lambda2
                let p = (u: lambda0 * p0.u + lambda1 * p1.u + lambda2 * p2.u,
                         v: lambda0 * p0.v + lambda1 * p1.v + lambda2 * p2.v)
                let (su, sv) = derivatives(p)
                let exact = normalizedTest(cross(su, sv))
                let angle = acos(min(1, max(-1, dot(exact, facet))))
                scanMaximum = max(scanMaximum, angle)
            }
        }
        #expect(scanMaximum <= bound + 2e-9)
        maximumScanAngle = max(maximumScanAngle, scanMaximum)
        maximumBound = max(maximumBound, bound)
        checked += 1
    }
    #expect(checked >= 60)
    print("NONLINEAR_REPARAM_NORMAL checked=\(checked) rejected=\(rejected) max_scan_angle=\(maximumScanAngle) max_conditional_bound=\(maximumBound)")
}

@Test func nonlinearReparameterizedNormalErrorScalesOnUniformMeshes() {
    func position(_ u: Double, _ v: Double) -> Vector3 {
        let x = sin(u), y = sin(v)
        return Vector3(x, y, 0.5 * (x * x + y * y))
    }
    func normal(_ u: Double, _ v: Double) -> Vector3 {
        normalizedTest(Vector3(-sin(u), -sin(v), 1))
    }
    func cross(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.y * b.z - a.z * b.y,
                a.z * b.x - a.x * b.z,
                a.x * b.y - a.y * b.x)
    }
    func difference(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }
    func dot(_ a: Vector3, _ b: Vector3) -> Double {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    let resolutions = [4, 8, 16, 32, 64]
    for n in resolutions {
        let step = 1.0 / Double(n)
        var maximumScanAngle = 0.0
        var maximumBound = 0.0
        var triangleCount = 0
        var unresolvedCount = 0
        for i in 0..<n {
            for j in 0..<n {
                let u0 = -0.5 + Double(i) * step
                let v0 = -0.5 + Double(j) * step
                let p00 = (u: u0, v: v0)
                let p10 = (u: u0 + step, v: v0)
                let p11 = (u: u0 + step, v: v0 + step)
                let p01 = (u: u0, v: v0 + step)
                for (p0, p1, p2) in [(p00, p10, p11), (p00, p11, p01)] {
                    guard let bound = NormalAngleBound.angle(at: p0, p1, p2,
                        hessianNormUpperBound: 1,
                        jacobianNormUpperBound: 1.6,
                        minimumSingularValueLowerBound: 0.875) else {
                        unresolvedCount += 1
                        continue
                    }
                    let s0 = position(p0.u, p0.v)
                    let s1 = position(p1.u, p1.v)
                    let s2 = position(p2.u, p2.v)
                    let facet = normalizedTest(cross(difference(s1, s0), difference(s2, s0)))
                    for a in 0...8 {
                        for b in 0...(8 - a) {
                            let l1 = Double(a) / 8
                            let l2 = Double(b) / 8
                            let l0 = 1 - l1 - l2
                            let u = l0 * p0.u + l1 * p1.u + l2 * p2.u
                            let v = l0 * p0.v + l1 * p1.v + l2 * p2.v
                            let exact = normal(u, v)
                            let angle = acos(min(1, max(-1, dot(exact, facet))))
                            maximumScanAngle = max(maximumScanAngle, angle)
                        }
                    }
                    maximumBound = max(maximumBound, bound)
                    triangleCount += 1
                }
            }
        }
        #expect(triangleCount + unresolvedCount == 2 * n * n)
        if n == 4 {
            #expect(triangleCount == 0)
            #expect(unresolvedCount == 2 * n * n)
        } else {
            #expect(triangleCount == 2 * n * n)
            #expect(unresolvedCount == 0)
            #expect(maximumScanAngle <= maximumBound + 2e-9)
            let h = step
            let closedFormBound = asin((3 * 1.6 * h + 2.25 * h * h) / (0.875 * 0.875))
            #expect(abs(maximumBound - closedFormBound) < 2e-12)
        }
        print("NONLINEAR_NORMAL_GRID n=\(n) triangles=\(triangleCount) unresolved=\(unresolvedCount) max_scan_angle=\(maximumScanAngle) max_conditional_bound=\(maximumBound)")
    }
}

@Test func subnormalPositiveCurvatureDoesNotProduceZeroNormalBound() {
    // For S(u,v)=(u,v,m*u²/2), the exact upward normal at (u,v) is
    // proportional to (-m*u, 0, 1). With m>0 and u>0 the normal angle from
    // the planar interpolant is strictly positive, even when that angle is
    // smaller than the least representable Double. The bound must round up
    // to a positive value instead of treating arithmetic underflow as proof
    // of exactly zero error.
    let curvature = Double.leastNonzeroMagnitude
    let p0 = (u: 0.0, v: 0.0)
    let p1 = (u: 0.25, v: 0.0)
    let p2 = (u: 0.0, v: 0.25)

    guard let graphBound = NormalAngleBound.graphAngle(
        at: p0, p1, p2, hessianNormUpperBound: curvature
    ) else {
        Issue.record("expected a finite graph-normal bound for the regular triangle")
        return
    }
    guard let genericBound = NormalAngleBound.angle(
        at: p0, p1, p2,
        hessianNormUpperBound: curvature,
        jacobianNormUpperBound: 2,
        minimumSingularValueLowerBound: 1
    ) else {
        Issue.record("expected a finite generic normal bound for the regular triangle")
        return
    }

    #expect(graphBound > 0)
    #expect(genericBound > 0)
    print("SUBNORMAL_NORMAL_BOUND curvature=\(curvature) graph=\(graphBound) generic=\(genericBound)")
}

@Test func measuresGenericNormalBoundKernelWhenRequested() {
    guard ProcessInfo.processInfo.environment["EMATHICA_NORMAL_BOUND_BENCHMARK"] == "1" else {
        return
    }

    let triangles: [((u: Double, v: Double), (u: Double, v: Double), (u: Double, v: Double))] =
        (0..<128).map { index in
            let i = Double(index)
            let p0 = (u: 0.01 * sin(i * 0.71), v: 0.01 * cos(i * 0.43))
            let size = 0.002 + 0.00001 * i
            let theta = 0.037 * i
            let opening = 0.7 + 0.01 * Double(index % 100)
            let aspect = 0.6 + 0.01 * Double(index % 50)
            let p1 = (u: p0.u + size * cos(theta), v: p0.v + size * sin(theta))
            let p2 = (u: p0.u + size * aspect * cos(theta + opening),
                      v: p0.v + size * aspect * sin(theta + opening))
            return (p0, p1, p2)
        }

    func runBatch() -> (available: Int, checksum: Double) {
        var available = 0
        var checksum = 0.0
        for _ in 0..<8_192 {
            for (p0, p1, p2) in triangles {
                if let bound = NormalAngleBound.angle(at: p0, p1, p2,
                    hessianNormUpperBound: 2.76,
                    jacobianNormUpperBound: 1.46,
                    minimumSingularValueLowerBound: 0.95) {
                    available += 1
                    checksum += bound
                }
            }
        }
        return (available, checksum)
    }

    for _ in 0..<5 { _ = runBatch() }
    var elapsedMilliseconds: [Double] = []
    var totalAvailable = 0
    var totalChecksum = 0.0
    for _ in 0..<31 {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = runBatch()
        let end = DispatchTime.now().uptimeNanoseconds
        elapsedMilliseconds.append(Double(end - start) / 1_000_000)
        totalAvailable += result.available
        totalChecksum += result.checksum
    }
    let sorted = elapsedMilliseconds.sorted()
    let median = sorted[sorted.count / 2]
    let p95 = sorted[Int(ceil(0.95 * Double(sorted.count))) - 1]
    print("NORMAL_BOUND_KERNEL_BENCHMARK calls_per_sample=1048576 samples=31 median_ms=\(median) p95_ms=\(p95) raw_ms=\(elapsedMilliseconds) available=\(totalAvailable) checksum=\(totalChecksum)")
}

private func normalizedTest(_ value: Vector3) -> Vector3 {
    let length = hypot(hypot(value.x, value.y), value.z)
    return Vector3(value.x / length, value.y / length, value.z / length)
}

/// Closed-form candidate set for the supremum of the interpolation error of
/// q(u,v) = (curvatureU*u² + 2*curvatureUV*u*v + curvatureV*v²)/2.
/// Candidate values are evaluated in binary64, without directed rounding.
private func quadraticGraphInterpolationSupremum(
    vertices: [MeshVertex],
    triangles: [Triangle],
    curvatureU: Double,
    curvatureUV: Double,
    curvatureV: Double
) -> Double {
    func pairCurvature(_ lhs: MeshVertex, _ rhs: MeshVertex) -> Double {
        let du = lhs.parameter.u - rhs.parameter.u
        let dv = lhs.parameter.v - rhs.parameter.v
        return curvatureU * du * du + 2 * curvatureUV * du * dv + curvatureV * dv * dv
    }
    var maximum = 0.0
    for triangle in triangles {
        let p0 = vertices[triangle.a]
        let p1 = vertices[triangle.b]
        let p2 = vertices[triangle.c]
        let a01 = pairCurvature(p0, p1)
        let a02 = pairCurvature(p0, p2)
        let a12 = pairCurvature(p1, p2)
        let mixed = (a01 + a02 - a12) / 2
        func error(_ lambda1: Double, _ lambda2: Double) -> Double {
            0.5 * a01 * lambda1 * lambda1
                + 0.5 * a02 * lambda2 * lambda2
                + mixed * lambda1 * lambda2
                - 0.5 * a01 * lambda1
                - 0.5 * a02 * lambda2
        }
        // On each edge the error is a scalar quadratic with zero endpoints;
        // its exact maximum absolute value is |dᵀHd|/8 at the midpoint.
        maximum = max(maximum, abs(a01) / 8, abs(a02) / 8, abs(a12) / 8)

        // Interior extrema can only occur at the stationary point. If the
        // Hessian is singular, every non-isolated stationary extremum reaches
        // the boundary as well, so the edge candidates already cover it.
        let determinant = a01 * a02 - mixed * mixed
        if determinant != 0, determinant.isFinite {
            let lambda1 = (0.5 * a01 * a02 - mixed * 0.5 * a02) / determinant
            let lambda2 = (0.5 * a02 * a01 - mixed * 0.5 * a01) / determinant
            if lambda1 >= 0, lambda2 >= 0, lambda1 + lambda2 <= 1 {
                maximum = max(maximum, abs(error(lambda1, lambda2)))
            }
        }
    }
    return maximum
}

@Test func exactQuadraticInterpolationFormulaCoversAnisotropicRectangularGrids() {
    let cases: [(Double, Double, Double, Double, Int, Int)] = [
        (3, 0.5, 4, 1, 3, 5),       // convex, rectangular domain and anisotropic grid
        (2, -7, 3, 0.75, 4, 2),     // saddle with unequal directional curvature
        (-4, -0.25, 1.5, 2, 2, 7),  // concave with strongly anisotropic cells
        (5, 0, 2, 3, 5, 1),         // rank-one graph, one-cell flat direction
        (0, -2, 1, 4, 1, 3),        // rank-one graph with swapped flat direction
    ]

    for (curvatureU, curvatureV, halfWidthU, halfWidthV, divisionsU, divisionsV) in cases {
        let domain = Rectangle2D(u: -halfWidthU...halfWidthU, v: -halfWidthV...halfWidthV)
        let du = 2 * halfWidthU / Double(divisionsU)
        let dv = 2 * halfWidthV / Double(divisionsV)
        var vertices: [MeshVertex] = []
        for row in 0...divisionsV {
            for column in 0...divisionsU {
                let u = domain.u.lowerBound + Double(column) * du
                let v = domain.v.lowerBound + Double(row) * dv
                let z = (curvatureU * u * u + curvatureV * v * v) / 2
                vertices.append(MeshVertex(parameter: (u, v), position: Vector3(u, v, z)))
            }
        }
        func index(_ column: Int, _ row: Int) -> Int { row * (divisionsU + 1) + column }
        var triangles: [Triangle] = []
        for row in 0..<divisionsV {
            for column in 0..<divisionsU {
                let lowerLeft = index(column, row)
                let lowerRight = index(column + 1, row)
                let upperRight = index(column + 1, row + 1)
                let upperLeft = index(column, row + 1)
                triangles.append(Triangle(a: lowerLeft, b: lowerRight, c: upperRight))
                triangles.append(Triangle(a: lowerLeft, b: upperRight, c: upperLeft))
            }
        }

        let cellA = curvatureU * du * du
        let cellB = curvatureV * dv * dv
        let predictedError = max(abs(cellA), abs(cellB), abs(cellA + cellB)) / 8
        let oracleError = quadraticGraphInterpolationSupremum(
            vertices: vertices, triangles: triangles,
            curvatureU: curvatureU, curvatureUV: 0, curvatureV: curvatureV)
        #expect(abs(oracleError - predictedError) <= 2e-12 * max(1, predictedError))
    }
}

@Test func exactQuadraticInterpolationOracleCoversMixedCurvatureAndRotatedAxes() {
    let cases: [(Double, Double, Double, Double, Double, Int, Int)] = [
        (3, -2, 5, 1, 1, 2, 2),       // rotated positive-definite Hessian
        (1, 2, 1, 1, 1, 1, 1),       // indefinite Hessian and mixed diagonal curvature
        (4, -1, 2, 1.5, 0.5, 3, 2),  // rotated saddle on a rectangular grid
        (1, 1, 1, 1, 1, 2, 2),       // rank-one Hessian
        (-3, 0.75, -2, 2, 1, 2, 2),  // negative-definite rotated Hessian
    ]

    func triangleSupremum(_ edge01: Double, _ edge02: Double, _ edge12: Double) -> Double {
        let mixed = (edge01 + edge02 - edge12) / 2
        func residual(_ x: Double, _ y: Double) -> Double {
            0.5 * edge01 * x * x + 0.5 * edge02 * y * y + mixed * x * y
                - 0.5 * edge01 * x - 0.5 * edge02 * y
        }
        var supremum = max(abs(edge01), abs(edge02), abs(edge12)) / 8
        let determinant = edge01 * edge02 - mixed * mixed
        if determinant != 0 {
            let x = 0.5 * edge02 * (edge01 - mixed) / determinant
            let y = 0.5 * edge01 * (edge02 - mixed) / determinant
            if x >= 0, y >= 0, x + y <= 1 {
                supremum = max(supremum, abs(residual(x, y)))
            }
        }
        return supremum
    }

    for (curvatureU, curvatureUV, curvatureV, halfWidthU, halfWidthV, divisionsU, divisionsV) in cases {
        let domain = Rectangle2D(u: -halfWidthU...halfWidthU, v: -halfWidthV...halfWidthV)
        let du = 2 * halfWidthU / Double(divisionsU)
        let dv = 2 * halfWidthV / Double(divisionsV)
        func height(_ u: Double, _ v: Double) -> Double {
            (curvatureU * u * u + 2 * curvatureUV * u * v + curvatureV * v * v) / 2
        }
        var vertices: [MeshVertex] = []
        for row in 0...divisionsV {
            for column in 0...divisionsU {
                let u = domain.u.lowerBound + Double(column) * du
                let v = domain.v.lowerBound + Double(row) * dv
                vertices.append(MeshVertex(parameter: (u, v), position: Vector3(u, v, height(u, v))))
            }
        }
        func index(_ column: Int, _ row: Int) -> Int { row * (divisionsU + 1) + column }
        var triangles: [Triangle] = []
        for row in 0..<divisionsV {
            for column in 0..<divisionsU {
                let lowerLeft = index(column, row)
                let lowerRight = index(column + 1, row)
                let upperRight = index(column + 1, row + 1)
                let upperLeft = index(column, row + 1)
                triangles.append(Triangle(a: lowerLeft, b: lowerRight, c: upperRight))
                triangles.append(Triangle(a: lowerLeft, b: upperRight, c: upperLeft))
            }
        }

        let exact = quadraticGraphInterpolationSupremum(
            vertices: vertices, triangles: triangles,
            curvatureU: curvatureU, curvatureUV: curvatureUV, curvatureV: curvatureV)
        let cellA = curvatureU * du * du
        let cellB = curvatureV * dv * dv
        let cellG = curvatureUV * du * dv
        let cellDiagonal = cellA + cellB + 2 * cellG
        let exactCellFormula = max(
            triangleSupremum(cellA, cellDiagonal, cellB),
            triangleSupremum(cellDiagonal, cellB, cellA))
        #expect(abs(exact - exactCellFormula) <= 2e-12 * max(1, exact))
        var scanned = 0.0
        for triangle in triangles {
            let p0 = vertices[triangle.a], p1 = vertices[triangle.b], p2 = vertices[triangle.c]
            for i in 0...32 {
                for j in 0...(32 - i) {
                    let l1 = Double(i) / 32, l2 = Double(j) / 32, l0 = 1 - l1 - l2
                    let u = l0 * p0.parameter.u + l1 * p1.parameter.u + l2 * p2.parameter.u
                    let v = l0 * p0.parameter.v + l1 * p1.parameter.v + l2 * p2.parameter.v
                    let plane = l0 * p0.position.z + l1 * p1.position.z + l2 * p2.position.z
                    scanned = max(scanned, abs(plane - height(u, v)))
                }
            }
        }
        #expect(scanned <= exact + 2e-12 * max(1, exact))

        if curvatureU == 3, curvatureUV == -2, divisionsU == 2 {
            let edgeMaximum = max(abs(curvatureU * du * du), abs(curvatureV * dv * dv),
                                  abs(curvatureU * du * du + curvatureV * dv * dv
                                      + 2 * curvatureUV * du * dv)) / 8
            #expect(exact > edgeMaximum) // interior extremum is essential for this rotated convex case
        }
    }
}

@Test func exactQuadraticInterpolationComparesBothCellDiagonals() {
    let cases: [(Double, Double, Double, Double, Double, Int, Int)] = [
        (1, 2, 1, 0.75, 0.25, 1, 1),         // rotated positive-definite
        (-8, -7, -8, 3.75, 16.0 / 15, 1, 1), // rotated negative-definite
        (-4, -5, 5, 1.125, 1.375, 1, 1),     // this aspect ratio favors positive slope
        (-4, -5, 5, 0.0978732638888889, 1.0 / 18, 3, 8), // changing aspect ratio flips the winner
    ]

    for (curvatureU, curvatureUV, curvatureV, expectedPositiveSlope, expectedNegativeSlope,
         divisionsU, divisionsV) in cases {
        func height(_ u: Double, _ v: Double) -> Double {
            (curvatureU * u * u + 2 * curvatureUV * u * v + curvatureV * v * v) / 2
        }
        var positioned: [MeshVertex] = []
        for row in 0...divisionsV {
            for column in 0...divisionsU {
                let u = Double(column) / Double(divisionsU)
                let v = Double(row) / Double(divisionsV)
                positioned.append(MeshVertex(parameter: (u, v), position: Vector3(u, v, height(u, v))))
            }
        }
        func index(_ column: Int, _ row: Int) -> Int { row * (divisionsU + 1) + column }
        var positiveSlopeDiagonal: [Triangle] = []
        var negativeSlopeDiagonal: [Triangle] = []
        for row in 0..<divisionsV {
            for column in 0..<divisionsU {
                let lowerLeft = index(column, row)
                let lowerRight = index(column + 1, row)
                let upperRight = index(column + 1, row + 1)
                let upperLeft = index(column, row + 1)
                positiveSlopeDiagonal.append(Triangle(a: lowerLeft, b: lowerRight, c: upperRight))
                positiveSlopeDiagonal.append(Triangle(a: lowerLeft, b: upperRight, c: upperLeft))
                negativeSlopeDiagonal.append(Triangle(a: lowerLeft, b: lowerRight, c: upperLeft))
                negativeSlopeDiagonal.append(Triangle(a: lowerRight, b: upperRight, c: upperLeft))
            }
        }
        let positiveError = quadraticGraphInterpolationSupremum(
            vertices: positioned, triangles: positiveSlopeDiagonal,
            curvatureU: curvatureU, curvatureUV: curvatureUV, curvatureV: curvatureV)
        let negativeError = quadraticGraphInterpolationSupremum(
            vertices: positioned, triangles: negativeSlopeDiagonal,
            curvatureU: curvatureU, curvatureUV: curvatureUV, curvatureV: curvatureV)
        #expect(abs(positiveError - expectedPositiveSlope) <= 1e-12)
        #expect(abs(negativeError - expectedNegativeSlope) <= 1e-12)
    }
}

@Test func rectangularGridPreservesSquareRequestAndBuildsConformingUnequalAxes() {
    let domain = Rectangle2D(u: 0...1, v: 0...1)
    let surface = SurfaceDefinition(
        name: "rotated-quadratic",
        domain: domain,
        evaluate: { u, v in Vector3(u, v, (-4 * u * u - 10 * u * v + 5 * v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 8 })

    for n in [1, 3, 8] {
        let legacy = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: n))
        let rectangularSquare = SurfaceGridSampler.sampleRectangular(
            surface, subdivisionsU: n, subdivisionsV: n, diagonal: .positiveSlope)
        #expect(legacy.status == rectangularSquare.status)
        #expect(legacy.vertices == rectangularSquare.vertices)
        #expect(legacy.triangles == rectangularSquare.triangles)
        #expect(legacy.cells == rectangularSquare.cells)
        #expect(legacy.evaluationCount == rectangularSquare.evaluationCount)
        #expect(legacy.hessianBoundCount == rectangularSquare.hessianBoundCount)
        #expect(legacy.peakVertexCount == rectangularSquare.peakVertexCount)
        #expect(legacy.peakTriangleCount == rectangularSquare.peakTriangleCount)
        #expect(legacy.maximumCoveredCellErrorBound == rectangularSquare.maximumCoveredCellErrorBound)
        #expect(legacy.meshValidation == rectangularSquare.meshValidation)
    }

    let mesh = SurfaceGridSampler.sampleRectangular(
        surface, subdivisionsU: 5, subdivisionsV: 4, diagonal: .positiveSlope)
    #expect(mesh.status == .completed)
    #expect(mesh.fullyResolved)
    #expect(mesh.coveredParameterAreaFraction == 1)
    #expect(mesh.cells.count == 20)
    #expect(mesh.vertices.count == 30)
    #expect(mesh.triangles.count == 40)
    #expect(mesh.evaluationCount == 30)
    #expect(mesh.meshValidation.isLocallyConsistent)
    #expect(mesh.meshValidation.boundaryEdgeCount == 18)
    #expect(countTJunctions(vertices: mesh.vertices, triangles: mesh.triangles, domain: domain) == 0)
    let exactError = quadraticGraphInterpolationSupremum(
        vertices: mesh.vertices, triangles: mesh.triangles,
        curvatureU: -4, curvatureUV: -5, curvatureV: 5)
    #expect(abs(exactError - 0.0434375) <= 1e-12)

    let budgeted = SurfaceGridSampler.sampleRectangular(
        surface, subdivisionsU: 3, subdivisionsV: 8,
        maximumEvaluations: 10, diagonal: .negativeSlope)
    #expect(budgeted.status == .budgetExceeded)
    #expect(budgeted.evaluationCount == 10)
    #expect(budgeted.cells.count == 24)
    #expect(budgeted.unexecutedCellCount > 0)
}

@Test func printsRectangularGridDiagonalStrategyFrontier() {
    let domain = Rectangle2D(u: 0...1, v: 0...1)
    let surface = SurfaceDefinition(
        name: "orientation-switch-quadratic",
        domain: domain,
        evaluate: { u, v in Vector3(u, v, (-4 * u * u - 10 * u * v + 5 * v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 8 })
    func measure(_ u: Int, _ v: Int, _ diagonal: GridDiagonal) -> (Result, Double) {
        let start = ContinuousClock.now
        let result = SurfaceGridSampler.sampleRectangular(
            surface, subdivisionsU: u, subdivisionsV: v, diagonal: diagonal)
        let duration = start.duration(to: .now).components
        let milliseconds = (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000
        return (result, milliseconds)
    }
    func supremum(_ result: Result) -> Double {
        quadraticGraphInterpolationSupremum(
            vertices: result.vertices, triangles: result.triangles,
            curvatureU: -4, curvatureUV: -5, curvatureV: 5)
    }
    func label(_ diagonal: GridDiagonal) -> String {
        diagonal == .positiveSlope ? "positive-slope" : "negative-slope"
    }

    print("RECTANGULAR_GRID_AB fixture=orientation-switch H=[[-4,-5],[-5,5]] domain=[0,1]^2")
    print("RECTANGULAR_GRID_AB_ROW epsilon,strategy,nu,nv,diagonal,vertices,triangles,evaluations,coverage,generic_bound,exact_sup_error,t_junctions,invalid,degenerate,boundary,median_ms,p95_ms")
    for (epsilon, squareN, candidateU, candidateV, diagonal) in [
        (0.1, 4, 4, 3, GridDiagonal.positiveSlope),
        (0.05, 5, 5, 4, GridDiagonal.positiveSlope),
        (0.025, 7, 5, 8, GridDiagonal.negativeSlope),
    ] {
        let strategies: [(String, Int, Int, GridDiagonal)] = [
            ("square-positive", squareN, squareN, .positiveSlope),
            ("anisotropic-selected", candidateU, candidateV, diagonal),
        ]
        var timings = Array(repeating: [Double](), count: strategies.count)
        var outputs: [(Result, Double)] = []
        for strategy in strategies {
            for _ in 0..<4 { _ = measure(strategy.1, strategy.2, strategy.3) }
            outputs.append(measure(strategy.1, strategy.2, strategy.3))
        }
        for repetition in 0..<21 {
            let order = repetition.isMultiple(of: 2) ? [0, 1] : [1, 0]
            for index in order {
                let measured = measure(strategies[index].1, strategies[index].2, strategies[index].3)
                timings[index].append(measured.1)
                outputs[index] = measured
            }
        }
        for index in strategies.indices {
            let (name, nu, nv, gridDiagonal) = strategies[index]
            let result = outputs[index].0
            let sorted = timings[index].sorted()
            let median = sorted[sorted.count / 2]
            let p95 = sorted[Int(ceil(0.95 * Double(sorted.count - 1)))]
            let junctions = countTJunctions(vertices: result.vertices, triangles: result.triangles, domain: domain)
            print("RECTANGULAR_GRID_AB_ROW \(epsilon),\(name),\(nu),\(nv),\(label(gridDiagonal)),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.coveredParameterAreaFraction),\(result.maximumCoveredCellErrorBound ?? .infinity),\(supremum(result)),\(junctions),\(result.meshValidation.invalidIndexCount),\(result.meshValidation.degenerateTriangleCount),\(result.meshValidation.boundaryEdgeCount),\(median),\(p95)")
        }
    }
}

@Test func printsNonlinearGaussianRectangularGridFrontier() {
    let narrowV = Rectangle2D(u: -1...1, v: -0.25...0.25)
    let narrowU = Rectangle2D(u: -0.25...0.25, v: -1...1)
    let fixtures: [(String, Rectangle2D, [(Double, Int, Int, Int)])] = [
        ("wide-u", narrowV, [(0.2, 9, 12, 3), (0.1, 12, 17, 4), (0.05, 17, 23, 6)]),
        ("wide-v", narrowU, [(0.2, 9, 3, 12), (0.1, 12, 4, 17), (0.05, 17, 6, 23)]),
    ]
    let height: @Sendable (Double, Double) -> Double = { u, v in exp(-10 * (u * u + v * v)) }
    let gaussianGradient: @Sendable (Double, Double) -> (Double, Double) = { u, v in
        let value = height(u, v)
        return (-20 * u * value, -20 * v * value)
    }
    func measured(_ surface: SurfaceDefinition, _ nu: Int, _ nv: Int) -> (Result, Double) {
        let start = ContinuousClock.now
        let result = SurfaceGridSampler.sampleRectangular(
            surface, subdivisionsU: nu, subdivisionsV: nv, diagonal: .positiveSlope)
        let duration = start.duration(to: .now).components
        return (result, (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000)
    }
    func qualityScans(_ result: Result) -> (position: Double, normal: Double) {
        var maximumPosition = 0.0
        var maximumNormal = 0.0
        for triangle in result.triangles {
            let p0 = result.vertices[triangle.a], p1 = result.vertices[triangle.b], p2 = result.vertices[triangle.c]
            let e1 = Vector3(p1.position.x - p0.position.x, p1.position.y - p0.position.y, p1.position.z - p0.position.z)
            let e2 = Vector3(p2.position.x - p0.position.x, p2.position.y - p0.position.y, p2.position.z - p0.position.z)
            let face = normalizedTest(Vector3(e1.y * e2.z - e1.z * e2.y,
                                             e1.z * e2.x - e1.x * e2.z,
                                             e1.x * e2.y - e1.y * e2.x))
            for i in 0...8 {
                for j in 0...(8 - i) {
                    let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                    let u = alpha * p0.parameter.u + beta * p1.parameter.u + gamma * p2.parameter.u
                    let v = alpha * p0.parameter.v + beta * p1.parameter.v + gamma * p2.parameter.v
                    let linearZ = alpha * p0.position.z + beta * p1.position.z + gamma * p2.position.z
                    maximumPosition = max(maximumPosition, abs(height(u, v) - linearZ))
                    let gradient = gaussianGradient(u, v)
                    let exactNormal = normalizedTest(Vector3(-gradient.0, -gradient.1, 1))
                    let cosine = min(1, max(-1, face.x * exactNormal.x + face.y * exactNormal.y + face.z * exactNormal.z))
                    maximumNormal = max(maximumNormal, acos(cosine))
                }
            }
        }
        return (maximumPosition, maximumNormal)
    }

    print("NONLINEAR_RECTANGULAR_AB fixture=Gaussian exp(-10(u²+v²)) global_vector_Hessian_bound=20")
    print("NONLINEAR_RECTANGULAR_AB_ROW epsilon,domain,strategy,nu,nv,vertices,triangles,evaluations,coverage,generic_bound,scan_position_E,scan_normal_rad,t_junctions,invalid,degenerate,boundary,median_ms,p95_ms")
    for (fixtureName, domain, rows) in fixtures {
        let surface = SurfaceDefinition(
            name: "gaussian-\(fixtureName)", domain: domain,
            evaluate: { u, v in Vector3(u, v, height(u, v)) },
            hessianOperatorNormUpperBound: { _ in 20 })
        for (epsilon, squareN, rectangularU, rectangularV) in rows {
            let strategies: [(String, Int, Int)] = [
                ("square", squareN, squareN), ("rectangular", rectangularU, rectangularV)
            ]
            var timings = Array(repeating: [Double](), count: strategies.count)
            var outputs: [(Result, Double)] = []
            for strategy in strategies {
                for _ in 0..<4 { _ = measured(surface, strategy.1, strategy.2) }
                outputs.append(measured(surface, strategy.1, strategy.2))
            }
            for repetition in 0..<21 {
                let order = repetition.isMultiple(of: 2) ? [0, 1] : [1, 0]
                for index in order {
                    let result = measured(surface, strategies[index].1, strategies[index].2)
                    timings[index].append(result.1)
                    outputs[index] = result
                }
            }
            for index in strategies.indices {
                let (name, nu, nv) = strategies[index]
                let result = outputs[index].0
                let scans = qualityScans(result)
                let sorted = timings[index].sorted()
                let junctions = countTJunctions(vertices: result.vertices, triangles: result.triangles, domain: domain)
                print("NONLINEAR_RECTANGULAR_AB_ROW \(epsilon),\(fixtureName),\(name),\(nu),\(nv),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.coveredParameterAreaFraction),\(result.maximumCoveredCellErrorBound ?? .infinity),\(scans.position),\(scans.normal),\(junctions),\(result.meshValidation.invalidIndexCount),\(result.meshValidation.degenerateTriangleCount),\(result.meshValidation.boundaryEdgeCount),\(sorted[10]),\(sorted[19])")
            }
        }
    }
}

@Test func printsAnisotropicGaussianGridCostHoldout() {
    let narrowV = Rectangle2D(u: -1...1, v: -0.25...0.25)
    let narrowU = Rectangle2D(u: -0.25...0.25, v: -1...1)
    let fixtures: [(String, Rectangle2D, [(Double, Int, Int, Int)])] = [
        ("wide-u", narrowV, [(0.2, 10, 15, 3), (0.1, 14, 17, 5), (0.05, 19, 25, 7)]),
        ("wide-v", narrowU, [(0.2, 10, 3, 15), (0.1, 14, 5, 17), (0.05, 19, 7, 25)]),
    ]
    let height: @Sendable (Double, Double) -> Double = { u, v in exp(-10 * u * u - 4 * v * v) }
    let gaussianGradient: @Sendable (Double, Double) -> (Double, Double) = { u, v in
        let value = height(u, v)
        return (-20 * u * value, -8 * v * value)
    }
    func measured(_ surface: SurfaceDefinition, _ nu: Int, _ nv: Int) -> (Result, Double) {
        let start = ContinuousClock.now
        let result = SurfaceGridSampler.sampleRectangular(
            surface, subdivisionsU: nu, subdivisionsV: nv, diagonal: .positiveSlope)
        let duration = start.duration(to: .now).components
        return (result, (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000)
    }
    func qualityScans(_ result: Result) -> (position: Double, normal: Double) {
        var maximumPosition = 0.0
        var maximumNormal = 0.0
        for triangle in result.triangles {
            let p0 = result.vertices[triangle.a], p1 = result.vertices[triangle.b], p2 = result.vertices[triangle.c]
            let e1 = Vector3(p1.position.x - p0.position.x, p1.position.y - p0.position.y, p1.position.z - p0.position.z)
            let e2 = Vector3(p2.position.x - p0.position.x, p2.position.y - p0.position.y, p2.position.z - p0.position.z)
            let face = normalizedTest(Vector3(e1.y * e2.z - e1.z * e2.y,
                                             e1.z * e2.x - e1.x * e2.z,
                                             e1.x * e2.y - e1.y * e2.x))
            for i in 0...8 {
                for j in 0...(8 - i) {
                    let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                    let u = alpha * p0.parameter.u + beta * p1.parameter.u + gamma * p2.parameter.u
                    let v = alpha * p0.parameter.v + beta * p1.parameter.v + gamma * p2.parameter.v
                    let linearZ = alpha * p0.position.z + beta * p1.position.z + gamma * p2.position.z
                    maximumPosition = max(maximumPosition, abs(height(u, v) - linearZ))
                    let gradient = gaussianGradient(u, v)
                    let exactNormal = normalizedTest(Vector3(-gradient.0, -gradient.1, 1))
                    let cosine = min(1, max(-1, face.x * exactNormal.x + face.y * exactNormal.y + face.z * exactNormal.z))
                    maximumNormal = max(maximumNormal, acos(cosine))
                }
            }
        }
        return (maximumPosition, maximumNormal)
    }

    print("ANISOTROPIC_GAUSSIAN_HOLDOUT fixture=exp(-10u²-4v²) global_vector_Hessian_bound=25")
    print("ANISOTROPIC_GAUSSIAN_HOLDOUT_ROW epsilon,domain,strategy,nu,nv,vertices,triangles,evaluations,coverage,generic_bound,scan_position_E,scan_normal_rad,t_junctions,invalid,degenerate,boundary,median_ms,p95_ms")
    for (fixtureName, domain, rows) in fixtures {
        let surface = SurfaceDefinition(
            name: "anisotropic-gaussian-\(fixtureName)", domain: domain,
            evaluate: { u, v in Vector3(u, v, height(u, v)) },
            hessianOperatorNormUpperBound: { _ in 25 })
        for (epsilon, squareN, rectangularU, rectangularV) in rows {
            let strategies: [(String, Int, Int)] = [
                ("square", squareN, squareN), ("rectangular", rectangularU, rectangularV)
            ]
            var timings = Array(repeating: [Double](), count: strategies.count)
            var outputs: [(Result, Double)] = []
            for strategy in strategies {
                for _ in 0..<4 { _ = measured(surface, strategy.1, strategy.2) }
                outputs.append(measured(surface, strategy.1, strategy.2))
            }
            for repetition in 0..<21 {
                let order = repetition.isMultiple(of: 2) ? [0, 1] : [1, 0]
                for index in order {
                    let result = measured(surface, strategies[index].1, strategies[index].2)
                    timings[index].append(result.1)
                    outputs[index] = result
                }
            }
            for index in strategies.indices {
                let (name, nu, nv) = strategies[index]
                let result = outputs[index].0
                let scans = qualityScans(result)
                let sorted = timings[index].sorted()
                let junctions = countTJunctions(vertices: result.vertices, triangles: result.triangles, domain: domain)
                print("ANISOTROPIC_GAUSSIAN_HOLDOUT_ROW \(epsilon),\(fixtureName),\(name),\(nu),\(nv),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.coveredParameterAreaFraction),\(result.maximumCoveredCellErrorBound ?? .infinity),\(scans.position),\(scans.normal),\(junctions),\(result.meshValidation.invalidIndexCount),\(result.meshValidation.degenerateTriangleCount),\(result.meshValidation.boundaryEdgeCount),\(sorted[10]),\(sorted[19])")
            }
        }
    }
}

@Test func printsEvaluatorWorkCostHoldout() {
    let domain = Rectangle2D(u: -1...1, v: -0.25...0.25)
    let fastHeight: @Sendable (Double, Double) -> Double = { u, v in exp(-10 * u * u - 4 * v * v) }
    let slowHeight: @Sendable (Double, Double) -> Double = { u, v in
        var value = exp(-10 * u * u - 4 * v * v)
        for _ in 0..<8 { value = sin(asin(value)) }
        return value
    }
    let fastGradient: @Sendable (Double, Double) -> (Double, Double) = { u, v in
        let value = fastHeight(u, v)
        return (-20 * u * value, -8 * v * value)
    }
    func surface(_ name: String, evaluator: @escaping @Sendable (Double, Double) -> Double) -> SurfaceDefinition {
        SurfaceDefinition(name: name, domain: domain,
            evaluate: { u, v in Vector3(u, v, evaluator(u, v)) },
            hessianOperatorNormUpperBound: { _ in 25 })
    }
    func evaluatorCost(_ evaluator: @Sendable (Double, Double) -> Double) -> (medianMicroseconds: Double, checksum: Double) {
        let count = 200_000
        var durations = [Double]()
        var checksum = 0.0
        for repetition in 0..<10 {
            let start = ContinuousClock.now
            for i in 0..<count {
                let ui = i % 1024
                let vi = (i * 37) % 1024
                let u = -1 + 2 * Double(ui) / 1023
                let v = -0.25 + 0.5 * Double(vi) / 1023
                checksum += evaluator(u, v)
            }
            let duration = start.duration(to: .now).components
            let elapsedMS = (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000
            if repetition >= 1 { durations.append(elapsedMS * 1_000 / Double(count)) }
        }
        return (durations.sorted()[durations.count / 2], checksum)
    }
    func measured(_ source: SurfaceDefinition, _ nu: Int, _ nv: Int) -> (Result, Double) {
        let start = ContinuousClock.now
        let result = SurfaceGridSampler.sampleRectangular(
            source, subdivisionsU: nu, subdivisionsV: nv, diagonal: .positiveSlope)
        let duration = start.duration(to: .now).components
        return (result, (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000)
    }
    func qualityScans(_ result: Result) -> (position: Double, normal: Double, evaluatorDelta: Double) {
        var maximumPosition = 0.0
        var maximumNormal = 0.0
        var maximumEvaluatorDelta = 0.0
        for vertex in result.vertices {
            maximumEvaluatorDelta = max(maximumEvaluatorDelta,
                abs(vertex.position.z - fastHeight(vertex.parameter.u, vertex.parameter.v)))
        }
        for triangle in result.triangles {
            let p0 = result.vertices[triangle.a], p1 = result.vertices[triangle.b], p2 = result.vertices[triangle.c]
            let e1 = Vector3(p1.position.x - p0.position.x, p1.position.y - p0.position.y, p1.position.z - p0.position.z)
            let e2 = Vector3(p2.position.x - p0.position.x, p2.position.y - p0.position.y, p2.position.z - p0.position.z)
            let face = normalizedTest(Vector3(e1.y * e2.z - e1.z * e2.y,
                                             e1.z * e2.x - e1.x * e2.z,
                                             e1.x * e2.y - e1.y * e2.x))
            for i in 0...8 {
                for j in 0...(8 - i) {
                    let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                    let u = alpha * p0.parameter.u + beta * p1.parameter.u + gamma * p2.parameter.u
                    let v = alpha * p0.parameter.v + beta * p1.parameter.v + gamma * p2.parameter.v
                    let linearZ = alpha * p0.position.z + beta * p1.position.z + gamma * p2.position.z
                    maximumPosition = max(maximumPosition, abs(fastHeight(u, v) - linearZ))
                    let gradient = fastGradient(u, v)
                    let exactNormal = normalizedTest(Vector3(-gradient.0, -gradient.1, 1))
                    let cosine = min(1, max(-1, face.x * exactNormal.x + face.y * exactNormal.y + face.z * exactNormal.z))
                    maximumNormal = max(maximumNormal, acos(cosine))
                }
            }
        }
        return (maximumPosition, maximumNormal, maximumEvaluatorDelta)
    }

    let fastSurface = surface("gaussian-exp", evaluator: fastHeight)
    let slowSurface = surface("gaussian-sin-asin-exp", evaluator: slowHeight)
    let fastCalibration = evaluatorCost(fastHeight)
    let slowCalibration = evaluatorCost(slowHeight)
    let fastCostUS = fastCalibration.medianMicroseconds
    let slowCostUS = slowCalibration.medianMicroseconds
    print("EVALUATOR_WORK_COST fast=exp slow=8x_sin(asin(exp)) mathematical_surface=exp(-10u²-4v²) evaluations_per_microbenchmark=200000")
    print("EVALUATOR_WORK_COST_ROW evaluator,median_us_per_call")
    print("EVALUATOR_WORK_COST_ROW fast,\(fastCostUS),checksum=\(fastCalibration.checksum)")
    print("EVALUATOR_WORK_COST_ROW slow,\(slowCostUS),checksum=\(slowCalibration.checksum)")
    print("EVALUATOR_WORK_COST_DELTA_US \(slowCostUS - fastCostUS)")
    print("EVALUATOR_WORK_COST_SAMPLE epsilon,domain,strategy,nu,nv,vertices,triangles,evaluations,coverage,generic_bound,scan_position_E,scan_normal_rad,max_vertex_eval_delta,t_junctions,invalid,degenerate,fast_median_ms,fast_p95_ms,slow_median_ms,slow_p95_ms")

    let rows: [(Double, Int, Int, Int)] = [(0.2, 10, 15, 3), (0.1, 14, 17, 5), (0.05, 19, 25, 7)]
    for (epsilon, squareN, rectangularU, rectangularV) in rows {
        let strategies: [(String, Int, Int)] = [
            ("square", squareN, squareN), ("rectangular", rectangularU, rectangularV)
        ]
        var fastTimings = Array(repeating: [Double](), count: 2)
        var slowTimings = Array(repeating: [Double](), count: 2)
        var outputs: [(Result, Result)] = []
        for strategy in strategies {
            for _ in 0..<4 {
                _ = measured(fastSurface, strategy.1, strategy.2)
                _ = measured(slowSurface, strategy.1, strategy.2)
            }
            outputs.append((measured(fastSurface, strategy.1, strategy.2).0,
                            measured(slowSurface, strategy.1, strategy.2).0))
        }
        for repetition in 0..<21 {
            let order = repetition.isMultiple(of: 2) ? [0, 1] : [1, 0]
            for index in order {
                let strategy = strategies[index]
                let fast: (Result, Double)
                let slow: (Result, Double)
                if repetition.isMultiple(of: 2) {
                    fast = measured(fastSurface, strategy.1, strategy.2)
                    slow = measured(slowSurface, strategy.1, strategy.2)
                } else {
                    slow = measured(slowSurface, strategy.1, strategy.2)
                    fast = measured(fastSurface, strategy.1, strategy.2)
                }
                fastTimings[index].append(fast.1)
                slowTimings[index].append(slow.1)
                outputs[index] = (fast.0, slow.0)
            }
        }
        for index in strategies.indices {
            let (name, nu, nv) = strategies[index]
            let (fast, slow) = outputs[index]
            let fastScans = qualityScans(fast), slowScans = qualityScans(slow)
            let fastSorted = fastTimings[index].sorted()
            let slowSorted = slowTimings[index].sorted()
            print("EVALUATOR_WORK_COST_SAMPLE \(epsilon),wide-u,\(name),\(nu),\(nv),\(slow.vertices.count),\(slow.triangles.count),\(slow.evaluationCount),\(slow.coveredParameterAreaFraction),\(slow.maximumCoveredCellErrorBound ?? .infinity),\(max(fastScans.position, slowScans.position)),\(max(fastScans.normal, slowScans.normal)),\(slowScans.evaluatorDelta),\(countTJunctions(vertices: slow.vertices, triangles: slow.triangles, domain: domain)),\(slow.meshValidation.invalidIndexCount),\(slow.meshValidation.degenerateTriangleCount),\(fastSorted[10]),\(fastSorted[19]),\(slowSorted[10]),\(slowSorted[19])")
        }
    }
}

@Test func printsInSamplerEvaluatorTimingAndObserverOverhead() {
    let domain = Rectangle2D(u: -1...1, v: -0.25...0.25)
    let fastHeight: @Sendable (Double, Double) -> Double = { u, v in exp(-10 * u * u - 4 * v * v) }
    let slowHeight: @Sendable (Double, Double) -> Double = { u, v in
        var value = exp(-10 * u * u - 4 * v * v)
        for _ in 0..<8 { value = sin(asin(value)) }
        return value
    }
    func makeSurface(_ name: String, evaluator: @escaping @Sendable (Double, Double) -> Double) -> SurfaceDefinition {
        SurfaceDefinition(name: name, domain: domain,
            evaluate: { u, v in Vector3(u, v, evaluator(u, v)) },
            hessianOperatorNormUpperBound: { _ in 25 })
    }
    func measured(_ source: SurfaceDefinition, _ nu: Int, _ nv: Int, instrumented: Bool)
        -> (result: Result, milliseconds: Double, metrics: EvaluatorTimingMetrics?) {
        var metrics: EvaluatorTimingMetrics?
        let start = ContinuousClock.now
        let result: Result
        if instrumented {
            metrics = EvaluatorTimingMetrics()
            result = SurfaceGridSampler.sampleRectangular(
                source, subdivisionsU: nu, subdivisionsV: nv, maximumEvaluations: .max,
                diagonal: .positiveSlope, evaluatorTiming: &metrics)
        } else {
            result = SurfaceGridSampler.sampleRectangular(
                source, subdivisionsU: nu, subdivisionsV: nv, diagonal: .positiveSlope)
        }
        let duration = start.duration(to: .now).components
        let milliseconds = (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000
        return (result, milliseconds, metrics)
    }
    func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
    func positionScan(_ result: Result) -> (error: Double, evaluatorDelta: Double) {
        var maximum = 0.0, evaluatorDelta = 0.0
        for vertex in result.vertices {
            evaluatorDelta = max(evaluatorDelta,
                abs(vertex.position.z - fastHeight(vertex.parameter.u, vertex.parameter.v)))
        }
        for triangle in result.triangles {
            let p0 = result.vertices[triangle.a], p1 = result.vertices[triangle.b], p2 = result.vertices[triangle.c]
            for i in 0...8 {
                for j in 0...(8 - i) {
                    let a = Double(i) / 8, b = Double(j) / 8, c = 1 - a - b
                    let u = a * p0.parameter.u + b * p1.parameter.u + c * p2.parameter.u
                    let v = a * p0.parameter.v + b * p1.parameter.v + c * p2.parameter.v
                    let z = a * p0.position.z + b * p1.position.z + c * p2.position.z
                    maximum = max(maximum, abs(fastHeight(u, v) - z))
                }
            }
        }
        return (maximum, evaluatorDelta)
    }

    let fastSurface = makeSurface("gaussian-exp", evaluator: fastHeight)
    let slowSurface = makeSurface("gaussian-eight-roundtrips", evaluator: slowHeight)
    print("IN_PATH_EVALUATOR_TIMER boundary=around_surface.evaluate observer=ContinuousClock start/end; metric sum excludes observer bookkeeping")
    print("IN_PATH_EVALUATOR_TIMER_ROW epsilon,strategy,nu,nv,vertices,triangles,evaluations,coverage,generic_bound,scan_position_E,max_vertex_eval_delta,t_junctions,invalid,degenerate,fast_plain_ms,slow_plain_ms,fast_timed_ms,slow_timed_ms,fast_eval_us_per_call,slow_eval_us_per_call,fast_metric_calls,slow_metric_calls")

    for (epsilon, squareN, rectangularU, rectangularV) in [
        (0.2, 10, 15, 3), (0.1, 14, 17, 5), (0.05, 19, 25, 7),
    ] {
        for (strategy, nu, nv) in [("square", squareN, squareN), ("rectangular", rectangularU, rectangularV)] {
            var fastPlain = [Double](), slowPlain = [Double]()
            var fastTimed = [Double](), slowTimed = [Double]()
            var fastEvalUS = [Double](), slowEvalUS = [Double]()
            var fastMetricCalls = 0, slowMetricCalls = 0
            var finalResults: [String: Result] = [:]
            for _ in 0..<4 {
                _ = measured(fastSurface, nu, nv, instrumented: false)
                _ = measured(slowSurface, nu, nv, instrumented: false)
                _ = measured(fastSurface, nu, nv, instrumented: true)
                _ = measured(slowSurface, nu, nv, instrumented: true)
            }
            for repetition in 0..<21 {
                let modes = repetition.isMultiple(of: 2)
                    ? ["fast-plain", "slow-plain", "fast-timed", "slow-timed"]
                    : ["slow-timed", "fast-timed", "slow-plain", "fast-plain"]
                for mode in modes {
                    let isFast = mode.hasPrefix("fast")
                    let instrumented = mode.hasSuffix("timed")
                    let sample = measured(isFast ? fastSurface : slowSurface, nu, nv, instrumented: instrumented)
                    finalResults[mode] = sample.result
                    switch mode {
                    case "fast-plain": fastPlain.append(sample.milliseconds)
                    case "slow-plain": slowPlain.append(sample.milliseconds)
                    case "fast-timed": fastTimed.append(sample.milliseconds)
                    default: slowTimed.append(sample.milliseconds)
                    }
                    if let metrics = sample.metrics, metrics.evaluationCount > 0 {
                        #expect(metrics.evaluationCount == sample.result.evaluationCount)
                        let microseconds = metrics.elapsedNanoseconds / Double(metrics.evaluationCount) / 1_000
                        if isFast {
                            fastEvalUS.append(microseconds)
                            fastMetricCalls = metrics.evaluationCount
                        } else {
                            slowEvalUS.append(microseconds)
                            slowMetricCalls = metrics.evaluationCount
                        }
                    }
                }
            }
            let fast = finalResults["fast-plain"]!, slow = finalResults["slow-plain"]!
            let scans = [positionScan(fast), positionScan(slow)]
            let maxScan = scans.map(\.error).max() ?? .infinity
            let maxEvaluatorDelta = scans.map(\.evaluatorDelta).max() ?? .infinity
            let junctions = countTJunctions(vertices: slow.vertices, triangles: slow.triangles, domain: domain)
            let fastEval = median(fastEvalUS), slowEval = median(slowEvalUS)
            print("IN_PATH_EVALUATOR_TIMER_ROW \(epsilon),\(strategy),\(nu),\(nv),\(slow.vertices.count),\(slow.triangles.count),\(slow.evaluationCount),\(slow.coveredParameterAreaFraction),\(slow.maximumCoveredCellErrorBound ?? .infinity),\(maxScan),\(maxEvaluatorDelta),\(junctions),\(slow.meshValidation.invalidIndexCount),\(slow.meshValidation.degenerateTriangleCount),\(median(fastPlain)),\(median(slowPlain)),\(median(fastTimed)),\(median(slowTimed)),\(fastEval),\(slowEval),\(fastMetricCalls),\(slowMetricCalls)")
        }
    }
}

@Test func printsInPathEvaluatorTimingIndependentWorkloadHoldout() {
    let domain = Rectangle2D(u: -1...1, v: -0.25...0.25)
    let fast: @Sendable (Double, Double) -> Double = { u, v in exp(-10 * u * u - 4 * v * v) }
    let heldOut: @Sendable (Double, Double) -> Double = { u, v in
        var value = exp(-10 * u * u - 4 * v * v)
        for _ in 0..<3 { value = sin(asin(value)) }
        return value
    }
    func surface(_ name: String, _ height: @escaping @Sendable (Double, Double) -> Double) -> SurfaceDefinition {
        SurfaceDefinition(name: name, domain: domain,
            evaluate: { u, v in Vector3(u, v, height(u, v)) },
            hessianOperatorNormUpperBound: { _ in 25 })
    }
    func sample(_ source: SurfaceDefinition, _ nu: Int, _ nv: Int, timed: Bool)
        -> (result: Result, ms: Double, evaluatorUS: Double) {
        var metrics: EvaluatorTimingMetrics?
        let start = ContinuousClock.now
        let result: Result
        if timed {
            metrics = EvaluatorTimingMetrics()
            result = SurfaceGridSampler.sampleRectangular(source, subdivisionsU: nu, subdivisionsV: nv,
                maximumEvaluations: .max, diagonal: .positiveSlope, evaluatorTiming: &metrics)
        } else {
            result = SurfaceGridSampler.sampleRectangular(source, subdivisionsU: nu, subdivisionsV: nv,
                diagonal: .positiveSlope)
        }
        let duration = start.duration(to: .now).components
        let ms = (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000
        let count = metrics?.evaluationCount ?? 0
        #expect(!timed || count == result.evaluationCount)
        let us = count > 0 ? metrics!.elapsedNanoseconds / Double(count) / 1_000 : 0
        return (result, ms, us)
    }
    func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
    let fastSurface = surface("gaussian-exp", fast)
    let holdoutSurface = surface("gaussian-three-roundtrips", heldOut)
    print("IN_PATH_HOLDOUT boundary=surface.evaluate workload=3x_sin(asin(exp))")
    print("IN_PATH_HOLDOUT_ROW epsilon,strategy,nu,nv,evaluations,coverage,bound,scan,tjunction,invalid,degenerate,fast_ms,holdout_ms,fast_eval_us,holdout_eval_us,holdout_delta_us")
    for (epsilon, grids) in [
        (0.2, [("square", 10, 10), ("rectangular", 15, 3)]),
        (0.1, [("square", 14, 14), ("rectangular", 17, 5)]),
        (0.05, [("square", 19, 19), ("rectangular", 25, 7)]),
    ] {
        for (name, nu, nv) in grids {
            var fastMS = [Double](), holdoutMS = [Double]()
            var fastUS = [Double](), holdoutUS = [Double]()
            var final: [String: Result] = [:]
            for _ in 0..<4 {
                _ = sample(fastSurface, nu, nv, timed: false)
                _ = sample(holdoutSurface, nu, nv, timed: false)
                _ = sample(fastSurface, nu, nv, timed: true)
                _ = sample(holdoutSurface, nu, nv, timed: true)
            }
            for repeatIndex in 0..<21 {
                let order = repeatIndex.isMultiple(of: 2) ? [false, true] : [true, false]
                for isHoldout in order {
                    let item = sample(isHoldout ? holdoutSurface : fastSurface, nu, nv, timed: false)
                    final[isHoldout ? "holdout" : "fast"] = item.result
                    if isHoldout { holdoutMS.append(item.ms) } else { fastMS.append(item.ms) }
                }
                for isHoldout in order {
                    let item = sample(isHoldout ? holdoutSurface : fastSurface, nu, nv, timed: true)
                    if isHoldout { holdoutUS.append(item.evaluatorUS) } else { fastUS.append(item.evaluatorUS) }
                }
            }
            let result = final["holdout"]!
            var scan = 0.0
            for triangle in result.triangles {
                let a = result.vertices[triangle.a], b = result.vertices[triangle.b], c = result.vertices[triangle.c]
                for i in 0...8 { for j in 0...(8 - i) {
                    let x = Double(i) / 8, y = Double(j) / 8, z = 1 - x - y
                    let u = x * a.parameter.u + y * b.parameter.u + z * c.parameter.u
                    let v = x * a.parameter.v + y * b.parameter.v + z * c.parameter.v
                    let plane = x * a.position.z + y * b.position.z + z * c.position.z
                    scan = max(scan, abs(fast(u, v) - plane))
                } }
            }
            let bound = result.maximumCoveredCellErrorBound ?? .infinity
            let junctions = countTJunctions(vertices: result.vertices, triangles: result.triangles, domain: domain)
            #expect(result.coveredParameterAreaFraction == 1)
            #expect(bound <= epsilon)
            #expect(scan <= bound * (1 + 1e-12))
            #expect(junctions == 0)
            #expect(result.meshValidation.invalidIndexCount == 0)
            #expect(result.meshValidation.degenerateTriangleCount == 0)
            let fastEval = median(fastUS), holdoutEval = median(holdoutUS)
            print("IN_PATH_HOLDOUT_ROW \(epsilon),\(name),\(nu),\(nv),\(result.evaluationCount),\(result.coveredParameterAreaFraction),\(bound),\(scan),\(junctions),\(result.meshValidation.invalidIndexCount),\(result.meshValidation.degenerateTriangleCount),\(median(fastMS)),\(median(holdoutMS)),\(fastEval),\(holdoutEval),\(holdoutEval-fastEval)")
        }
    }
}

@Test func printsInPathPowerExpressionEvaluatorHoldout() {
    let domain = Rectangle2D(u: -1...1, v: -0.25...0.25)
    let fast: @Sendable (Double, Double) -> Double = { u, v in exp(-10 * u * u - 4 * v * v) }
    let power: @Sendable (Double, Double) -> Double = { u, v in pow(M_E, -10 * u * u - 4 * v * v) }
    func surface(_ name: String, _ height: @escaping @Sendable (Double, Double) -> Double) -> SurfaceDefinition {
        SurfaceDefinition(name: name, domain: domain,
            evaluate: { u, v in Vector3(u, v, height(u, v)) },
            hessianOperatorNormUpperBound: { _ in 25 })
    }
    func sample(_ source: SurfaceDefinition, _ nu: Int, _ nv: Int, timed: Bool)
        -> (result: Result, ms: Double, evaluatorUS: Double) {
        var metrics: EvaluatorTimingMetrics?
        let start = ContinuousClock.now
        let result: Result
        if timed {
            metrics = EvaluatorTimingMetrics()
            result = SurfaceGridSampler.sampleRectangular(source, subdivisionsU: nu, subdivisionsV: nv,
                maximumEvaluations: .max, diagonal: .positiveSlope, evaluatorTiming: &metrics)
        } else {
            result = SurfaceGridSampler.sampleRectangular(source, subdivisionsU: nu, subdivisionsV: nv,
                diagonal: .positiveSlope)
        }
        let duration = start.duration(to: .now).components
        let ms = (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000
        let count = metrics?.evaluationCount ?? 0
        #expect(!timed || count == result.evaluationCount)
        let us = count > 0 ? metrics!.elapsedNanoseconds / Double(count) / 1_000 : 0
        return (result, ms, us)
    }
    func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
    let fastSurface = surface("gaussian-exp", fast)
    let powerSurface = surface("gaussian-power-e", power)
    print("IN_PATH_POWER boundary=surface.evaluate holdout=pow(e,exponent) calibration=epsilon_.05_square_N400")
    print("IN_PATH_POWER_ROW epsilon,strategy,nu,nv,evaluations,coverage,bound,scan,evaluator_delta,tjunction,invalid,degenerate,fast_ms,power_ms,fast_eval_us,power_eval_us,fast_metric_calls,power_metric_calls")
    for (epsilon, grids) in [
        (0.2, [("square", 10, 10), ("rectangular", 15, 3)]),
        (0.1, [("square", 14, 14), ("rectangular", 17, 5)]),
        (0.05, [("square", 19, 19), ("rectangular", 25, 7)]),
    ] {
        for (name, nu, nv) in grids {
            var fastMS = [Double](), powerMS = [Double]()
            var fastUS = [Double](), powerUS = [Double]()
            var fastCalls = 0, powerCalls = 0
            var final: [String: Result] = [:]
            for _ in 0..<4 {
                _ = sample(fastSurface, nu, nv, timed: false)
                _ = sample(powerSurface, nu, nv, timed: false)
                _ = sample(fastSurface, nu, nv, timed: true)
                _ = sample(powerSurface, nu, nv, timed: true)
            }
            for repetition in 0..<21 {
                let order = repetition.isMultiple(of: 2) ? [false, true] : [true, false]
                for isPower in order {
                    let item = sample(isPower ? powerSurface : fastSurface, nu, nv, timed: false)
                    final[isPower ? "power" : "fast"] = item.result
                    if isPower { powerMS.append(item.ms) } else { fastMS.append(item.ms) }
                }
                for isPower in order {
                    let item = sample(isPower ? powerSurface : fastSurface, nu, nv, timed: true)
                    if isPower { powerUS.append(item.evaluatorUS); powerCalls = item.result.evaluationCount }
                    else { fastUS.append(item.evaluatorUS); fastCalls = item.result.evaluationCount }
                }
            }
            let result = final["power"]!
            var scan = 0.0, evaluatorDelta = 0.0
            for vertex in result.vertices {
                evaluatorDelta = max(evaluatorDelta, abs(vertex.position.z - fast(vertex.parameter.u, vertex.parameter.v)))
            }
            for triangle in result.triangles {
                let a = result.vertices[triangle.a], b = result.vertices[triangle.b], c = result.vertices[triangle.c]
                for i in 0...8 { for j in 0...(8 - i) {
                    let x = Double(i) / 8, y = Double(j) / 8, z = 1 - x - y
                    let u = x * a.parameter.u + y * b.parameter.u + z * c.parameter.u
                    let v = x * a.parameter.v + y * b.parameter.v + z * c.parameter.v
                    let plane = x * a.position.z + y * b.position.z + z * c.position.z
                    scan = max(scan, abs(fast(u, v) - plane))
                } }
            }
            let bound = result.maximumCoveredCellErrorBound ?? .infinity
            let junctions = countTJunctions(vertices: result.vertices, triangles: result.triangles, domain: domain)
            #expect(result.coveredParameterAreaFraction == 1)
            #expect(bound <= epsilon)
            #expect(scan <= bound * (1 + 1e-12))
            #expect(evaluatorDelta <= 1e-12)
            #expect(junctions == 0)
            #expect(result.meshValidation.invalidIndexCount == 0)
            #expect(result.meshValidation.degenerateTriangleCount == 0)
            print("IN_PATH_POWER_ROW \(epsilon),\(name),\(nu),\(nv),\(result.evaluationCount),\(result.coveredParameterAreaFraction),\(bound),\(scan),\(evaluatorDelta),\(junctions),\(result.meshValidation.invalidIndexCount),\(result.meshValidation.degenerateTriangleCount),\(median(fastMS)),\(median(powerMS)),\(median(fastUS)),\(median(powerUS)),\(fastCalls),\(powerCalls)")
        }
    }
}

@Test func printsExactQuadraticSpaceStrategyFrontier() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let fixtures: [(String, Double)] = [("paraboloid", 1), ("saddle", -1)]
    let environment = ProcessInfo.processInfo.environment
    let configuredTolerances = environment["SPACE_SURFACE_EXACT_QUADRATIC_TOLERANCES"]?
        .split(separator: ",").compactMap { Double($0) }
    let tolerances = configuredTolerances?.isEmpty == false
        ? configuredTolerances! : [0.2, 0.1, 0.05]
    let quadtreeDepth = Int(environment["SPACE_SURFACE_MAX_DEPTH"] ?? "10") ?? 10
    let nvbDepth = Int(environment["SPACE_SURFACE_NVB_MAX_DEPTH"] ?? "\(quadtreeDepth)") ?? quadtreeDepth
    let timingRepetitions = max(1,
        Int(environment["SPACE_SURFACE_EXACT_QUADRATIC_REPETITIONS"] ?? "21") ?? 21)
    print("EXACT_QUADRATIC_SPACE strategy,fixture,tolerance,vertices,triangles,evaluations,coverage,conditional_bound,analytic_sup_error,median_ms,p95_ms,t_junctions,mesh_errors")

    for (fixture, curvatureVSign) in fixtures {
        let surface = SurfaceDefinition(
            name: fixture,
            domain: domain,
            evaluate: { u, v in
                Vector3(u, v, (u * u + curvatureVSign * v * v) / 2)
            },
            hessianOperatorNormUpperBound: { _ in 1 }
        )
        for tolerance in tolerances {
            let uniformDivisions = Int(ceil(sqrt(4 / (3 * tolerance))))
            let uniformRequest = Request(subdivisionsPerAxis: uniformDivisions)
            let exactUniformDivisions = curvatureVSign > 0
                ? Int(ceil(1 / sqrt(tolerance)))
                : Int(ceil(1 / sqrt(2 * tolerance)))
            let exactUniformRequest = Request(subdivisionsPerAxis: exactUniformDivisions)
            let quadtreeRequest = AdaptiveQuadtreeRequest(positionTolerance: tolerance,
                                                           maximumDepth: quadtreeDepth)
            let nvbRequest = NVBRequest(positionTolerance: tolerance, maximumDepth: nvbDepth)
            func milliseconds(since start: ContinuousClock.Instant) -> Double {
                let duration = start.duration(to: .now).components
                return Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15
            }
            for _ in 0..<3 {
                _ = SurfaceGridSampler.sample(surface, request: uniformRequest)
                _ = SurfaceGridSampler.sample(surface, request: exactUniformRequest)
                _ = AdaptiveQuadtreeSampler.sample(surface, request: quadtreeRequest)
                _ = NVBAdaptiveSampler.sample(surface, request: nvbRequest)
            }
            var uniformTimes: [Double] = []
            var exactUniformTimes: [Double] = []
            var quadtreeTimes: [Double] = []
            var nvbTimes: [Double] = []
            var uniform = SurfaceGridSampler.sample(surface, request: uniformRequest)
            var exactUniform = SurfaceGridSampler.sample(surface, request: exactUniformRequest)
            var quadtree = AdaptiveQuadtreeSampler.sample(surface, request: quadtreeRequest)
            var nvb = NVBAdaptiveSampler.sample(surface, request: nvbRequest)
            for repeatIndex in 0..<timingRepetitions {
                let order: [Int]
                switch repeatIndex % 3 {
                case 0: order = [0, 1, 2, 3]
                case 1: order = [1, 2, 3, 0]
                default: order = [2, 3, 0, 1]
                }
                for strategy in order {
                    let start = ContinuousClock.now
                    switch strategy {
                    case 0:
                        uniform = SurfaceGridSampler.sample(surface, request: uniformRequest)
                        uniformTimes.append(milliseconds(since: start))
                    case 1:
                        exactUniform = SurfaceGridSampler.sample(surface, request: exactUniformRequest)
                        exactUniformTimes.append(milliseconds(since: start))
                    case 2:
                        quadtree = AdaptiveQuadtreeSampler.sample(surface, request: quadtreeRequest)
                        quadtreeTimes.append(milliseconds(since: start))
                    default:
                        nvb = NVBAdaptiveSampler.sample(surface, request: nvbRequest)
                        nvbTimes.append(milliseconds(since: start))
                    }
                }
            }

            let uniformError = quadraticGraphInterpolationSupremum(
                vertices: uniform.vertices, triangles: uniform.triangles,
                curvatureU: 1, curvatureUV: 0, curvatureV: curvatureVSign
            )
            let exactUniformError = quadraticGraphInterpolationSupremum(
                vertices: exactUniform.vertices, triangles: exactUniform.triangles,
                curvatureU: 1, curvatureUV: 0, curvatureV: curvatureVSign
            )
            let quadtreeError = quadraticGraphInterpolationSupremum(
                vertices: quadtree.vertices, triangles: quadtree.triangles,
                curvatureU: 1, curvatureUV: 0, curvatureV: curvatureVSign
            )
            let nvbError = quadraticGraphInterpolationSupremum(
                vertices: nvb.vertices, triangles: nvb.triangles,
                curvatureU: 1, curvatureUV: 0, curvatureV: curvatureVSign
            )
            #expect(uniform.status == .completed)
            #expect(exactUniform.status == .completed)
            #expect(quadtree.status == .completed)
            #expect(nvb.status == .completed)
            #expect(uniform.coveredParameterAreaFraction == 1)
            #expect(exactUniform.coveredParameterAreaFraction == 1)
            #expect(quadtree.coverageFraction == 1)
            #expect(nvb.coverageFraction == 1)
            #expect(uniform.meshValidation.isLocallyConsistent)
            #expect(exactUniform.meshValidation.isLocallyConsistent)
            #expect(quadtree.meshValidation.isLocallyConsistent)
            #expect(nvb.meshValidation.isLocallyConsistent)
            #expect(uniformError <= (uniform.maximumCoveredCellErrorBound ?? .infinity) + 1e-12)
            #expect(exactUniformError <= tolerance + 1e-12)
            #expect(quadtreeError <= (quadtree.maximumCoveredCellErrorBound ?? .infinity) + 1e-12)
            #expect(nvbError <= (nvb.maximumCoveredCellErrorBound ?? .infinity) + 1e-12)
            #expect((uniform.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
            #expect((quadtree.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
            #expect((nvb.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
            if fixture == "paraboloid" {
                func isEqualAreaRightIsoscelesTriangulation(
                    vertices: [MeshVertex], triangles: [Triangle]
                ) -> Bool {
                    guard !triangles.isEmpty else { return false }
                    var areas: [Double] = []
                    for triangle in triangles {
                        let a = vertices[triangle.a].parameter
                        let b = vertices[triangle.b].parameter
                        let c = vertices[triangle.c].parameter
                        let lengths = [
                            (a.u - b.u) * (a.u - b.u) + (a.v - b.v) * (a.v - b.v),
                            (a.u - c.u) * (a.u - c.u) + (a.v - c.v) * (a.v - c.v),
                            (b.u - c.u) * (b.u - c.u) + (b.v - c.v) * (b.v - c.v),
                        ].sorted()
                        let scale = max(lengths[2], Double.leastNormalMagnitude)
                        guard abs(lengths[1] - lengths[0]) <= 1e-12 * scale,
                              abs(lengths[2] - lengths[0] - lengths[1]) <= 1e-12 * scale else {
                            return false
                        }
                        let doubleArea = abs((b.u - a.u) * (c.v - a.v)
                            - (b.v - a.v) * (c.u - a.u))
                        areas.append(doubleArea / 2)
                    }
                    guard let minimum = areas.min(), let maximum = areas.max(), maximum > 0 else {
                        return false
                    }
                    let equalArea = maximum - minimum <= 1e-12 * maximum
                    let domainAreaMatched = abs(maximum - domain.area / Double(triangles.count))
                        <= 1e-12 * maximum
                    return equalArea && domainAreaMatched
                }
                #expect(isEqualAreaRightIsoscelesTriangulation(
                    vertices: uniform.vertices, triangles: uniform.triangles))
                #expect(isEqualAreaRightIsoscelesTriangulation(
                    vertices: quadtree.vertices, triangles: quadtree.triangles))
                #expect(isEqualAreaRightIsoscelesTriangulation(
                    vertices: nvb.vertices, triangles: nvb.triangles))
            }
            let uniformTJunctions = countTJunctions(
                vertices: uniform.vertices, triangles: uniform.triangles, domain: domain
            )
            let quadtreeTJunctions = countTJunctions(quadtree)
            let nvbTJunctions = countTJunctions(
                vertices: nvb.vertices, triangles: nvb.triangles, domain: domain
            )
            #expect(uniformTJunctions == 0)
            #expect(quadtreeTJunctions == 0)
            #expect(nvbTJunctions == 0)

            func emit(_ strategy: String, vertices: [MeshVertex], triangles: [Triangle], evaluations: Int,
                      coverage: Double, bound: Double?, error: Double, times: [Double], tJunctions: Int,
                      meshErrors: Int) {
                let sorted = times.sorted()
                let median = sorted[sorted.count / 2]
                let p95 = sorted[Int(ceil(0.95 * Double(sorted.count))) - 1]
                print("EXACT_QUADRATIC_SPACE \(strategy),\(fixture),\(tolerance),\(vertices.count),\(triangles.count),\(evaluations),\(coverage),\(bound as Any),\(error),\(median),\(p95),\(tJunctions),\(meshErrors)")
                print("EXACT_QUADRATIC_SPACE_RAW \(strategy),\(fixture),\(tolerance),wall_ms=\(times)")
            }
            emit("uniform", vertices: uniform.vertices, triangles: uniform.triangles,
                evaluations: uniform.evaluationCount, coverage: uniform.coveredParameterAreaFraction,
                bound: uniform.maximumCoveredCellErrorBound, error: uniformError, times: uniformTimes,
                tJunctions: uniformTJunctions, meshErrors: uniform.meshValidation.invalidIndexCount
                    + uniform.meshValidation.degenerateTriangleCount + uniform.meshValidation.nonManifoldEdgeCount
                    + uniform.meshValidation.inconsistentInteriorEdgeCount)
            emit("uniform-exact-quadratic", vertices: exactUniform.vertices,
                triangles: exactUniform.triangles, evaluations: exactUniform.evaluationCount,
                coverage: exactUniform.coveredParameterAreaFraction,
                bound: exactUniform.maximumCoveredCellErrorBound, error: exactUniformError,
                times: exactUniformTimes, tJunctions: countTJunctions(
                    vertices: exactUniform.vertices, triangles: exactUniform.triangles, domain: domain),
                meshErrors: exactUniform.meshValidation.invalidIndexCount
                    + exactUniform.meshValidation.degenerateTriangleCount
                    + exactUniform.meshValidation.nonManifoldEdgeCount
                    + exactUniform.meshValidation.inconsistentInteriorEdgeCount)
            emit("quadtree", vertices: quadtree.vertices, triangles: quadtree.triangles,
                evaluations: quadtree.evaluationCount, coverage: quadtree.coverageFraction,
                bound: quadtree.maximumCoveredCellErrorBound, error: quadtreeError, times: quadtreeTimes,
                tJunctions: quadtreeTJunctions, meshErrors: quadtree.meshValidation.invalidIndexCount
                    + quadtree.meshValidation.degenerateTriangleCount + quadtree.meshValidation.nonManifoldEdgeCount
                    + quadtree.meshValidation.inconsistentInteriorEdgeCount)
            emit("nvb", vertices: nvb.vertices, triangles: nvb.triangles,
                evaluations: nvb.evaluationCount, coverage: nvb.coverageFraction,
                bound: nvb.maximumCoveredCellErrorBound, error: nvbError, times: nvbTimes,
                tJunctions: nvbTJunctions, meshErrors: nvb.meshValidation.invalidIndexCount
                    + nvb.meshValidation.degenerateTriangleCount + nvb.meshValidation.nonManifoldEdgeCount
                    + nvb.meshValidation.inconsistentInteriorEdgeCount)
        }
    }
}

@Test func planeProducesAConsistentRegularGridWithZeroBound() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "plane", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 })
    let result = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 8))

    #expect(result.status == .completed)
    #expect(result.vertices.count == 81)
    #expect(result.triangles.count == 128)
    #expect(result.evaluationCount == 81)
    #expect(result.maximumCoveredCellErrorBound == 0)
    #expect(result.coveredParameterAreaFraction == 1)
    #expect(result.meshValidation.isLocallyConsistent)
    #expect(result.meshValidation.boundaryEdgeCount == 32)
}

@Test func polynomialGraphIntervalHessianBoundsEncloseQuadraticsAndIntegrateWithUniformSampling() throws {
    var scope = SymbolScope()
    let uDeclaration = try scope.addingDeclaration(named: "u")
    scope = uDeclaration.scope
    let vDeclaration = try scope.addingDeclaration(named: "v")
    scope = vDeclaration.scope
    let u = try scope.symbol(for: uDeclaration.declaration)
    let v = try scope.symbol(for: vDeclaration.declaration)
    func n(_ numerator: Int64) throws -> Expr { .number(try ExactNumber(numerator: numerator)) }
    let uExpr = Expr.symbol(u), vExpr = Expr.symbol(v)
    let u2 = Expr.binary(.power, uExpr, try n(2))
    let v2 = Expr.binary(.power, vExpr, try n(2))
    let cell = ParameterCell(column: 0, row: 0, u: -1...1, v: -1...1)

    let plane = Expr.binary(.add,
        Expr.binary(.multiply, try n(2), uExpr),
        Expr.binary(.add, Expr.binary(.multiply, try n(-3), vExpr), try n(5)))
    #expect(PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
        of: plane, variableU: u, variableV: v, over: cell) == 0)

    let paraboloid = Expr.binary(.add, u2, v2)
    let paraboloidBound = try #require(PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
        of: paraboloid, variableU: u, variableV: v, over: cell))
    #expect(paraboloidBound >= sqrt(8))
    #expect(paraboloidBound - sqrt(8) < 1e-12)

    let uv = Expr.binary(.multiply, uExpr, vExpr)
    let negativeParaboloid = Expr.unary(.negate, paraboloid)
    let negativeBound = try #require(PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
        of: negativeParaboloid, variableU: u, variableV: v, over: cell))
    #expect(negativeBound >= sqrt(8))

    let saddle = Expr.binary(.add,
        Expr.binary(.subtract, u2, Expr.binary(.multiply, try n(2), v2)),
        Expr.binary(.multiply, try n(3), uv))
    let saddleBound = try #require(PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
        of: saddle, variableU: u, variableV: v, over: cell))
    #expect(saddleBound >= sqrt(38))
    #expect(saddleBound - sqrt(38) < 1e-12)

    let half = Expr.number(try ExactNumber(numerator: 1, denominator: 2))
    let graphHeight = Expr.binary(.multiply, half, paraboloid)
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(
        name: "expression-backed-paraboloid",
        domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { cell in
            PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
                of: graphHeight, variableU: u, variableV: v, over: cell)
        })
    let result = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 4))
    #expect(result.status == .completed)
    #expect(result.coveredParameterAreaFraction == 1)
    #expect(result.maximumCoveredCellErrorBound != nil)
    #expect((result.maximumCoveredCellErrorBound ?? .infinity) > 0)
    #expect(result.meshValidation.isLocallyConsistent)

    let quadtree = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.1, maximumDepth: 8))
    #expect(quadtree.status == .completed)
    #expect(quadtree.coverageFraction >= 1 - 1e-12)
    #expect(quadtree.maximumCoveredCellErrorBound != nil)
    #expect(quadtree.meshValidation.isLocallyConsistent)

    let nvb = NVBAdaptiveSampler.sample(surface,
        request: NVBRequest(positionTolerance: 0.1, maximumDepth: 8))
    #expect(nvb.status == .completed)
    #expect(nvb.coverageFraction >= 1 - 1e-12)
    #expect(nvb.maximumCoveredCellErrorBound != nil)
    #expect(nvb.meshValidation.isLocallyConsistent)
}

@Test func polynomialVectorIntervalHessianBoundsParametricSurface() throws {
    var scope = SymbolScope()
    let uDeclaration = try scope.addingDeclaration(named: "u")
    scope = uDeclaration.scope
    let vDeclaration = try scope.addingDeclaration(named: "v")
    scope = vDeclaration.scope
    let u = try scope.symbol(for: uDeclaration.declaration)
    let v = try scope.symbol(for: vDeclaration.declaration)
    let symbolU = u, symbolV = v
    func n(_ value: Int64) throws -> Expr { .number(try ExactNumber(numerator: value)) }
    let ue = Expr.symbol(u), ve = Expr.symbol(v)
    let u2 = Expr.binary(.power, ue, try n(2))
    let v2 = Expr.binary(.power, ve, try n(2))
    let uv = Expr.binary(.multiply, ue, ve)
    let x = Expr.binary(.subtract, u2, ve)
    let y = Expr.binary(.add, ue, v2)
    let cell = ParameterCell(column: 0, row: 0, u: -1...1, v: -1...1)
    let bound = try #require(PolynomialGraphIntervalHessianBound.vectorFrobeniusNormUpperBound(
        x: x, y: y, z: uv, variableU: u, variableV: v, over: cell))
    #expect(bound >= sqrt(10))
    #expect(bound - sqrt(10) < 1e-12)

    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "polynomial-parametric-vector-surface", domain: domain,
        evaluate: { u, v in Vector3(u * u - v, u + v * v, u * v) },
        hessianOperatorNormUpperBound: { cell in
            PolynomialGraphIntervalHessianBound.vectorFrobeniusNormUpperBound(
                x: x, y: y, z: uv, variableU: symbolU, variableV: symbolV, over: cell)
        })
    let mesh = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 4))
    #expect(mesh.status == .completed)
    #expect(mesh.coveredParameterAreaFraction == 1)
    #expect(mesh.maximumCoveredCellErrorBound != nil)
    #expect(mesh.meshValidation.isLocallyConsistent)

    let certifiedBound = try #require(mesh.maximumCoveredCellErrorBound)
    var largestScannedDeviation = 0.0
    for triangle in mesh.triangles {
        let a = mesh.vertices[triangle.a], b = mesh.vertices[triangle.b], c = mesh.vertices[triangle.c]
        for i in 0...12 {
            for j in 0...(12 - i) {
                let wa = Double(12 - i - j) / 12
                let wb = Double(i) / 12
                let wc = Double(j) / 12
                let parameterU = wa * a.parameter.u + wb * b.parameter.u + wc * c.parameter.u
                let parameterV = wa * a.parameter.v + wb * b.parameter.v + wc * c.parameter.v
                let actual = Vector3(parameterU * parameterU - parameterV,
                                    parameterU + parameterV * parameterV,
                                    parameterU * parameterV)
                let interpolated = Vector3(
                    wa * a.position.x + wb * b.position.x + wc * c.position.x,
                    wa * a.position.y + wb * b.position.y + wc * c.position.y,
                    wa * a.position.z + wb * b.position.z + wc * c.position.z)
                let deviation = hypot(hypot(actual.x - interpolated.x, actual.y - interpolated.y),
                                      actual.z - interpolated.z)
                largestScannedDeviation = max(largestScannedDeviation, deviation)
            }
        }
    }
    #expect(largestScannedDeviation <= certifiedBound + 1e-12)

    let sine = Expr.unary(.squareRoot, try n(1))
    #expect(PolynomialGraphIntervalHessianBound.vectorFrobeniusNormUpperBound(
        x: x, y: y, z: sine, variableU: u, variableV: v, over: cell) == nil)
}

@Test func polynomialGraphIntervalHessianEnclosesQuarticCellSamplesAndFailsClosedOutsideSubset() throws {
    var scope = SymbolScope()
    let uDeclaration = try scope.addingDeclaration(named: "u")
    scope = uDeclaration.scope
    let vDeclaration = try scope.addingDeclaration(named: "v")
    scope = vDeclaration.scope
    let wDeclaration = try scope.addingDeclaration(named: "w")
    scope = wDeclaration.scope
    let u = try scope.symbol(for: uDeclaration.declaration)
    let v = try scope.symbol(for: vDeclaration.declaration)
    let w = try scope.symbol(for: wDeclaration.declaration)
    func n(_ numerator: Int64) throws -> Expr { .number(try ExactNumber(numerator: numerator)) }
    let uExpr = Expr.symbol(u), vExpr = Expr.symbol(v)
    let u2 = Expr.binary(.power, uExpr, try n(2))
    let v2 = Expr.binary(.power, vExpr, try n(2))
    let radialSquare = Expr.binary(.add, u2, v2)
    let quartic = Expr.binary(.power, radialSquare, try n(2))
    let cell = ParameterCell(column: 0, row: 0, u: -0.3...0.7, v: -0.5...0.2)
    let bound = try #require(PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
        of: quartic, variableU: u, variableV: v, over: cell))
    for i in 0...40 {
        for j in 0...40 {
            let x = cell.u.lowerBound + (cell.u.upperBound - cell.u.lowerBound) * Double(i) / 40
            let y = cell.v.lowerBound + (cell.v.upperBound - cell.v.lowerBound) * Double(j) / 40
            let uu = 12 * x * x + 4 * y * y
            let uv = 8 * x * y
            let vv = 4 * x * x + 12 * y * y
            let sampledFrobenius = sqrt(uu * uu + 2 * uv * uv + vv * vv)
            #expect(sampledFrobenius <= bound)
        }
    }

    let sine = Expr.sine(uExpr)
    #expect(PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
        of: sine, variableU: u, variableV: v, over: cell) == nil)
    #expect(PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
        of: Expr.symbol(w), variableU: u, variableV: v, over: cell) == nil)
    let negativePower = Expr.binary(.power, uExpr,
        Expr.number(try ExactNumber(numerator: -1)))
    #expect(PolynomialGraphIntervalHessianBound.frobeniusNormUpperBound(
        of: negativePower, variableU: u, variableV: v, over: cell) == nil)
}

@Test func alignedQuadraticUniformMeshesMatchExactErrorCountRelations() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    for (curvatureVSign, errorFactor) in [(1.0, 1.0), (-1.0, 0.5)] {
        let surface = SurfaceDefinition(name: "quadratic-\(curvatureVSign)", domain: domain,
            evaluate: { u, v in
                Vector3(u, v, (u * u + curvatureVSign * v * v) / 2)
            },
            hessianOperatorNormUpperBound: { _ in 1 })
        for n in 1...12 {
            let result = SurfaceGridSampler.sample(surface,
                request: Request(subdivisionsPerAxis: n))
            let exactError = quadraticGraphInterpolationSupremum(
                vertices: result.vertices, triangles: result.triangles,
                curvatureU: 1, curvatureUV: 0, curvatureV: curvatureVSign)
            let expectedError = errorFactor / Double(n * n)
            #expect(result.status == .completed)
            #expect(result.coveredParameterAreaFraction == 1)
            #expect(result.triangles.count == 2 * n * n)
            #expect(abs(exactError - expectedError) < 1e-12)
        }
    }
}

@Test func paraboloidBoundEnclosesIndependentInteriorScan() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "paraboloid", domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 1 })
    let n = 8
    let result = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: n))

    #expect(result.triangles.count == 2 * n * n)
    #expect(result.maximumCoveredCellErrorBound != nil)
    let bound = result.maximumCoveredCellErrorBound ?? 0
    let step = 2.0 / Double(n)
    #expect(abs(bound - (2 * step * step / 6).nextUp) < 1e-14)

    var maximumObservedError = 0.0
    for triangle in result.triangles {
        let a = result.vertices[triangle.a]
        let b = result.vertices[triangle.b]
        let c = result.vertices[triangle.c]
        for i in 0...8 {
            for j in 0...(8 - i) {
                let alpha = Double(i) / 8
                let beta = Double(j) / 8
                let gamma = 1 - alpha - beta
                let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                let exact = Vector3(u, v, (u * u + v * v) / 2)
                let interpolated = Vector3(
                    alpha * a.position.x + beta * b.position.x + gamma * c.position.x,
                    alpha * a.position.y + beta * b.position.y + gamma * c.position.y,
                    alpha * a.position.z + beta * b.position.z + gamma * c.position.z
                )
                let error = hypot(hypot(exact.x - interpolated.x, exact.y - interpolated.y), exact.z - interpolated.z)
                maximumObservedError = max(maximumObservedError, error)
            }
        }
    }
    #expect(maximumObservedError <= bound)
    #expect(result.meshValidation.isLocallyConsistent)
}

@Test func explicitExclusionLeavesAnOpenBoundaryWithoutBridgingTheHole() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "excluded", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 },
        selection: { $0.u.lowerBound >= 0 ? .exclude : .include })
    let result = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 8))

    #expect(result.includedCellCount == 32)
    #expect(result.excludedCellCount == 32)
    #expect(result.coveredParameterAreaFraction == 0.5)
    #expect(result.triangles.count == 64)
    #expect(result.meshValidation.isLocallyConsistent)
    #expect(result.meshValidation.boundaryEdgeCount == 24)
}

@Test func foldedParameterizationCanPassLocalMeshChecksDespiteSpatialOverlap() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "folded-map", domain: domain,
        evaluate: { u, v in Vector3(u * u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 2 })

    let uniform = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 8))
    let quadtree = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.05, maximumDepth: 8))
    let nvb = NVBAdaptiveSampler.sample(surface,
        request: NVBRequest(positionTolerance: 0.05, maximumDepth: 8))

    #expect(uniform.status == .completed)
    #expect(quadtree.status == .completed)
    #expect(nvb.status == .completed)
    #expect(uniform.coveredParameterAreaFraction == 1)
    #expect(quadtree.coverageFraction == 1)
    #expect(nvb.coverageFraction == 1)
    #expect(uniform.maximumCoveredCellErrorBound ?? .infinity <= 0.05)
    #expect(quadtree.maximumCoveredCellErrorBound ?? .infinity <= 0.05)
    #expect(nvb.maximumCoveredCellErrorBound ?? .infinity <= 0.05)
    #expect(uniform.meshValidation.isLocallyConsistent)
    #expect(quadtree.meshValidation.isLocallyConsistent)
    #expect(nvb.meshValidation.isLocallyConsistent)

    // S(u,v)=(u²,v,0) is two-to-one: distinct parameters (+u,v),(-u,v)
    // map to the same point. The current local index/degeneracy checks do not
    // certify injectivity or exclude geometric self-overlap.
    let mappedPairs = uniform.vertices.filter { $0.parameter.u > 0 }
        .filter { positive in
            uniform.vertices.contains { other in
                other.parameter.u == -positive.parameter.u
                    && other.parameter.v == positive.parameter.v
                    && other.position == positive.position
            }
        }
    #expect(!mappedPairs.isEmpty)
    print("ITERATION_740_FOLDED_MAP uniform_vertices=\(uniform.vertices.count) uniform_triangles=\(uniform.triangles.count) uniform_error_bound=\(uniform.maximumCoveredCellErrorBound ?? .infinity) uniform_overlap_witnesses=\(mappedPairs.count) quadtree_triangles=\(quadtree.triangles.count) quadtree_error_bound=\(quadtree.maximumCoveredCellErrorBound ?? .infinity) nvb_triangles=\(nvb.triangles.count) nvb_error_bound=\(nvb.maximumCoveredCellErrorBound ?? .infinity) all_local_mesh_checks_pass=true spatial_map_is_injective=false")
}

@Test func missingHessianEvidenceAndUndefinedVerticesRemainUnresolved() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let noBound = SurfaceDefinition(name: "no-bound", domain: domain,
        evaluate: { u, v in Vector3(u, v, u * v) },
        hessianOperatorNormUpperBound: { _ in nil })
    let unresolved = SurfaceGridSampler.sample(noBound, request: Request(subdivisionsPerAxis: 4))
    #expect(unresolved.unresolvedCellCount == 16)
    #expect(unresolved.triangles.isEmpty)
    #expect(unresolved.maximumCoveredCellErrorBound == nil)

    let partial = SurfaceDefinition(name: "partial", domain: domain,
        evaluate: { u, v in u < 0 ? Vector3(u, v, 0) : nil },
        hessianOperatorNormUpperBound: { _ in 0 })
    let result = SurfaceGridSampler.sample(partial, request: Request(subdivisionsPerAxis: 4))
    #expect(result.unresolvedCellCount > 0)
    #expect(result.meshValidation.isLocallyConsistent)
}

@Test func evaluationBudgetCreatesExplicitUnexecutedCells() {
    let domain = Rectangle2D(u: 0...1, v: 0...1)
    let surface = SurfaceDefinition(name: "budget", domain: domain,
        evaluate: { u, v in Vector3(u, v, u * v) },
        hessianOperatorNormUpperBound: { _ in 1 })
    let result = SurfaceGridSampler.sample(surface,
        request: Request(subdivisionsPerAxis: 8, maximumEvaluations: 10))

    #expect(result.status == .budgetExceeded)
    #expect(result.evaluationCount == 10)
    #expect(result.unexecutedCellCount > 0)
    #expect(result.requestedCellCount == 64)
}

@Test func rankDropDoesNotEmitDegenerateTriangles() {
    let domain = Rectangle2D(u: 0...1, v: -1...1)
    let surface = SurfaceDefinition(name: "rank-drop", domain: domain,
        evaluate: { u, v in Vector3(u, u * v, 0) },
        hessianOperatorNormUpperBound: { _ in 1 })
    let result = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 4))

    #expect(result.unresolvedCellCount > 0)
    #expect(result.meshValidation.degenerateTriangleCount == 0)
}

@Test func numericalTriangleDegeneracyGateIsScaleInvariant() {
    for scale in [1e-100, 1.0, 1e100] {
        let origin = Vector3(0, 0, 0)
        #expect(!spatialTriangleIsNumericallyNondegenerate(
            origin, Vector3(scale, 0, 0), Vector3(scale, scale * 1e-16, 0)))
        #expect(spatialTriangleIsNumericallyNondegenerate(
            origin, Vector3(scale, 0, 0), Vector3(scale, scale * 1e-8, 0)))
    }
}

@Test func uniformGridLeavesNearDegenerateRankDropCellsUnresolved() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "rank-drop", domain: domain,
        evaluate: { u, v in Vector3(u, u * v, 0) },
        hessianOperatorNormUpperBound: { _ in 1 })
    let result = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 6))

    #expect(result.coveredParameterAreaFraction < 0.9)
    #expect(result.unresolvedCellCount > 0)
    #expect(result.meshValidation.degenerateTriangleCount == 0)
    #expect(result.triangles.allSatisfy { triangle in
        spatialTriangleIsNumericallyNondegenerate(
            result.vertices[triangle.a].position,
            result.vertices[triangle.b].position,
            result.vertices[triangle.c].position)
    })
}

@Test func adaptiveStrategiesReportRankDropCellsAsUnresolvedWithoutDegenerateTriangles() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "rank-drop", domain: domain,
        evaluate: { u, v in Vector3(u, u * v, 0) },
        hessianOperatorNormUpperBound: { _ in 1 })
    let uniform = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 6))
    let tolerance = 0.1
    let quadtree = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10))
    let nvb = NVBAdaptiveSampler.sample(surface,
        request: NVBRequest(positionTolerance: tolerance, maximumDepth: 10))

    #expect(quadtree.status == .completed)
    #expect(nvb.status == .completed)
    #expect(uniform.unresolvedCellCount > 0)
    #expect(uniform.meshValidation.degenerateTriangleCount == 0)
    #expect(quadtree.cells.contains { if case .unresolved = $0.state { true } else { false } })
    #expect(nvb.cells.contains { if case .unresolved = $0.state { true } else { false } })
    #expect(quadtree.coverageFraction < 1)
    #expect(nvb.coverageFraction < 1)
    #expect(abs(emittedParameterAreaFraction(vertices: quadtree.vertices,
        triangles: quadtree.triangles, domain: domain) - quadtree.coverageFraction) <= 1e-12)
    #expect(abs(emittedParameterAreaFraction(vertices: nvb.vertices,
        triangles: nvb.triangles, domain: domain) - nvb.coverageFraction) <= 1e-12)
    #expect(quadtree.meshValidation.degenerateTriangleCount == 0)
    #expect(nvb.meshValidation.degenerateTriangleCount == 0)
    #expect(quadtree.meshValidation.isLocallyConsistent)
    #expect(nvb.meshValidation.isLocallyConsistent)
    #expect(countTJunctions(quadtree) == 0)
    #expect(countTJunctions(vertices: nvb.vertices, triangles: nvb.triangles, domain: domain) == 0)
    #expect(Set(quadtree.triangles.flatMap { [$0.a, $0.b, $0.c] }) == Set(quadtree.vertices.indices))
    #expect(Set(nvb.triangles.flatMap { [$0.a, $0.b, $0.c] }) == Set(nvb.vertices.indices))
}

@Test func evenUniformRankDropMeshMatchesExactCoverageAndErrorRelations() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "rank-drop-bilinear", domain: domain,
        evaluate: { u, v in Vector3(u, u * v, 0) },
        hessianOperatorNormUpperBound: { _ in 1 })

    for n in [4, 6] {
        let result = SurfaceGridSampler.sample(surface,
            request: Request(subdivisionsPerAxis: n))
        let expectedCoverage = Double(n - 2) / Double(n)
        let expectedScanMaximum = 1 / Double(n * n)
        let expectedConditionalBound = 4 / (3 * Double(n * n))

        #expect(result.status == .completed)
        #expect(result.unresolvedCellCount == 2 * n)
        #expect(result.triangles.count == 2 * n * (n - 2))
        #expect(abs(result.coveredParameterAreaFraction - expectedCoverage) <= 1e-12)
        #expect(abs((result.maximumCoveredCellErrorBound ?? .infinity)
            - expectedConditionalBound) <= 1e-12)
        #expect(result.meshValidation.isLocallyConsistent)

        for triangle in result.triangles {
            let ids = [triangle.a, triangle.b, triangle.c]
            let diagonalEdge = (0..<3).first { edge in
                let a = result.vertices[ids[edge]].parameter
                let b = result.vertices[ids[(edge + 1) % 3]].parameter
                let du = b.u - a.u
                let dv = b.v - a.v
                return abs(du) > 0 && abs(du - dv) <= 1e-12
            }
            #expect(diagonalEdge != nil)
            guard let diagonalEdge else { continue }
            let a = result.vertices[ids[diagonalEdge]]
            let b = result.vertices[ids[(diagonalEdge + 1) % 3]]
            let u = (a.parameter.u + b.parameter.u) / 2
            let v = (a.parameter.v + b.parameter.v) / 2
            let exact = Vector3(u, u * v, 0)
            let chordMidpoint = Vector3(
                (a.position.x + b.position.x) / 2,
                (a.position.y + b.position.y) / 2,
                (a.position.z + b.position.z) / 2
            )
            let error = hypot(hypot(exact.x - chordMidpoint.x,
                                    exact.y - chordMidpoint.y),
                              exact.z - chordMidpoint.z)
            #expect(abs(error - expectedScanMaximum) <= 1e-12)
        }
    }
}

@Test func oddUniformRankDropGridCanCoverPositionButReverseNormals() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "rank-drop-bilinear", domain: domain,
        evaluate: { u, v in Vector3(u, u * v, 0) },
        hessianOperatorNormUpperBound: { _ in 1 })

    for n in [3, 5, 7] {
        let result = SurfaceGridSampler.sample(surface,
            request: Request(subdivisionsPerAxis: n))
        let expectedPositionError = 1 / Double(n * n)
        var maximumNormalAngle = 0.0

        #expect(result.status == .completed)
        #expect(result.unresolvedCellCount == 0)
        #expect(result.coveredParameterAreaFraction == 1)
        #expect(result.triangles.count == 2 * n * n)
        #expect(abs((result.maximumCoveredCellErrorBound ?? .infinity)
            - 4 / (3 * Double(n * n))) <= 1e-12)

        for triangle in result.triangles {
            let ids = [triangle.a, triangle.b, triangle.c]
            let vertices = ids.map { result.vertices[$0] }
            let p = vertices[0].position
            let q = vertices[1].position
            let r = vertices[2].position
            let ab = Vector3(q.x - p.x, q.y - p.y, q.z - p.z)
            let ac = Vector3(r.x - p.x, r.y - p.y, r.z - p.z)
            let faceNormal = normalizedTest(Vector3(
                ab.y * ac.z - ab.z * ac.y,
                ab.z * ac.x - ab.x * ac.z,
                ab.x * ac.y - ab.y * ac.x
            ))

            let diagonalEdge = (0..<3).first { edge in
                let a = vertices[edge].parameter
                let b = vertices[(edge + 1) % 3].parameter
                let du = b.u - a.u
                let dv = b.v - a.v
                return abs(du) > 0 && abs(du - dv) <= 1e-12
            }
            #expect(diagonalEdge != nil)
            if let diagonalEdge {
                let a = vertices[diagonalEdge]
                let b = vertices[(diagonalEdge + 1) % 3]
                let u = (a.parameter.u + b.parameter.u) / 2
                let v = (a.parameter.v + b.parameter.v) / 2
                let exact = Vector3(u, u * v, 0)
                let chordMidpoint = Vector3(
                    (a.position.x + b.position.x) / 2,
                    (a.position.y + b.position.y) / 2,
                    (a.position.z + b.position.z) / 2
                )
                let positionError = hypot(hypot(exact.x - chordMidpoint.x,
                                                exact.y - chordMidpoint.y),
                                           exact.z - chordMidpoint.z)
                #expect(abs(positionError - expectedPositionError) <= 1e-12)
            }

            for i in 0...8 {
                for j in 0...(8 - i) {
                    let alpha = Double(i) / 8
                    let beta = Double(j) / 8
                    let gamma = 1 - alpha - beta
                    let u = alpha * vertices[0].parameter.u
                        + beta * vertices[1].parameter.u + gamma * vertices[2].parameter.u
                    guard u != 0 else { continue }
                    let exactNormal = Vector3(0, 0, u > 0 ? 1 : -1)
                    let dot = faceNormal.x * exactNormal.x + faceNormal.y * exactNormal.y
                        + faceNormal.z * exactNormal.z
                    maximumNormalAngle = max(maximumNormalAngle,
                        acos(min(1, max(-1, dot))))
                }
            }
        }

        #expect(abs(maximumNormalAngle - .pi) <= 1e-12)
        #expect(result.meshValidation.isLocallyConsistent)
    }
}

@Test func gaussianIntervalHessianBoundsEncloseIndependentCellsAndDriveAdaptiveMesh() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let fixtures: [(String, Double, Double, Double, Double)] = [
        ("centered-isotropic", 80, 80, 0, 0),
        ("offset-anisotropic", 50, 120, 0.23, -0.17),
    ]
    let cells = [
        ParameterCell(column: 0, row: 0, u: -1...1, v: -1...1),
        ParameterCell(column: 1, row: 1, u: -0.1...0.1, v: -0.1...0.1),
        ParameterCell(column: 2, row: 0, u: 0.2...0.35, v: -0.25 ... -0.1),
        ParameterCell(column: 3, row: 0, u: 0.7...0.9, v: 0.65...0.85),
    ]
    for (name, scaleU, scaleV, centerU, centerV) in fixtures {
        for cell in cells {
            guard let bound = GaussianSurfaceIntervalHessianBound.frobeniusNormUpperBound(
                over: cell, scaleU: scaleU, scaleV: scaleV, centerU: centerU, centerV: centerV
            ) else {
                Issue.record("interval Hessian bound unavailable for \(name), \(cell)")
                continue
            }
            guard let seriesBound = GaussianSurfaceIntervalHessianBound.frobeniusNormUpperBoundUsingSeriesExponential(
                over: cell, scaleU: scaleU, scaleV: scaleV, centerU: centerU, centerV: centerV
            ) else {
                Issue.record("series Hessian bound unavailable for \(name), \(cell)")
                continue
            }
            var sampledMaximum = 0.0
            for i in 0...40 {
                for j in 0...40 {
                    let u = cell.u.lowerBound + (cell.u.upperBound - cell.u.lowerBound) * Double(i) / 40
                    let v = cell.v.lowerBound + (cell.v.upperBound - cell.v.lowerBound) * Double(j) / 40
                    let x = u - centerU, y = v - centerV
                    let g = exp(-scaleU * x * x - scaleV * y * y)
                    let uu = (4 * scaleU * scaleU * x * x - 2 * scaleU) * g
                    let vv = (4 * scaleV * scaleV * y * y - 2 * scaleV) * g
                    let uv = 4 * scaleU * scaleV * x * y * g
                    sampledMaximum = max(sampledMaximum, hypot(hypot(uu, vv), sqrt(2) * uv))
                }
            }
            #expect(bound >= sampledMaximum)
            #expect(seriesBound >= sampledMaximum)
            #expect(seriesBound <= bound)
        }
        let surface = SurfaceDefinition(name: "interval-\(name)", domain: domain,
            evaluate: { u, v in
                let x = u - centerU, y = v - centerV
                return Vector3(u, v, exp(-scaleU * x * x - scaleV * y * y))
            },
            hessianOperatorNormUpperBound: { cell in
                GaussianSurfaceIntervalHessianBound.frobeniusNormUpperBoundUsingSeriesExponential(
                    over: cell, scaleU: scaleU, scaleV: scaleV, centerU: centerU, centerV: centerV
                )
            })
        let result = AdaptiveQuadtreeSampler.sample(surface,
            request: AdaptiveQuadtreeRequest(positionTolerance: 0.1, maximumDepth: 12))
        #expect(result.status == .completed)
        #expect(result.coverageFraction == 1)
        #expect(result.cells.allSatisfy { if case .unresolved = $0.state { return false }; return true })
        #expect((result.maximumCoveredCellErrorBound ?? .infinity) <= 0.1)
        #expect(sampledAdaptiveError(surface: surface, result: result) <= 0.1)
        #expect(result.meshValidation.isLocallyConsistent)
        #expect(countTJunctions(result) == 0)
    }
}

@Test func localizedGaussianQuadtreeMeetsConditionalBoundWithBalancedConformingMesh() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "localized-gaussian", domain: domain,
        evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
        hessianOperatorNormUpperBound: gaussianHessianFrobeniusBound)
    let tolerance = 0.1
    let adaptive = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10))

    #expect(adaptive.status == .completed)
    #expect(adaptive.coverageFraction == 1)
    #expect(adaptive.maximumCoveredCellErrorBound != nil)
    #expect((adaptive.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
    #expect(adaptive.refinementCount > 0)
    #expect(adaptive.closureSplitCount > 0)
    #expect(adaptive.maximumNeighborLevelDifference <= 1)
    #expect(adaptive.meshValidation.isLocallyConsistent)
    #expect(countTJunctions(adaptive) == 0)
    #expect(maximumNeighborLevelDifference(adaptive) <= 1)

    var measuredMaximum = 0.0
    for triangle in adaptive.triangles {
        let a = adaptive.vertices[triangle.a]
        let b = adaptive.vertices[triangle.b]
        let c = adaptive.vertices[triangle.c]
        for i in 0...8 {
            for j in 0...(8 - i) {
                let alpha = Double(i) / 8
                let beta = Double(j) / 8
                let gamma = 1 - alpha - beta
                let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                let exact = Vector3(u, v, exp(-80 * (u * u + v * v)))
                let linear = Vector3(
                    alpha * a.position.x + beta * b.position.x + gamma * c.position.x,
                    alpha * a.position.y + beta * b.position.y + gamma * c.position.y,
                    alpha * a.position.z + beta * b.position.z + gamma * c.position.z
                )
                measuredMaximum = max(measuredMaximum,
                    hypot(hypot(exact.x - linear.x, exact.y - linear.y), exact.z - linear.z))
            }
        }
    }
    #expect(measuredMaximum <= (adaptive.maximumCoveredCellErrorBound ?? -1))

    let rootBound = gaussianHessianFrobeniusBound(ParameterCell(column: 0, row: 0, u: -1...1, v: -1...1)) ?? .infinity
    let uniformDivisions = Int(ceil(sqrt(4 * rootBound / (3 * tolerance))))
    let uniformTriangleCount = 2 * uniformDivisions * uniformDivisions
    #expect(adaptive.triangles.count < uniformTriangleCount)
}

@Test func adaptiveQuadtreeReportsBudgetAndPreservesEvaluatedPartialMesh() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "gaussian-budget", domain: domain,
        evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
        hessianOperatorNormUpperBound: gaussianHessianFrobeniusBound)
    let result = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 1e-6, maximumDepth: 10,
            maximumLeaves: 16, maximumEvaluations: 100))

    #expect(result.status == .budgetExceeded)
    #expect(result.refinementCount > 0)
    #expect(result.coverageFraction < 1)
    #expect(result.maximumNeighborLevelDifference > 1)
    #expect(result.meshValidation.isLocallyConsistent)
    #expect(countTJunctions(result) == 0)
    #expect(Set(result.triangles.flatMap { [$0.a, $0.b, $0.c] }) == Set(result.vertices.indices))
}

@Test func adaptiveQuadtreeRefinesUnknownDomainBoundaryWithoutBridgingExclusion() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "half-domain", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 },
        selection: { cell in
            if cell.u.upperBound <= 0 { return .include }
            if cell.u.lowerBound >= 0 { return .exclude }
            return .unknown
        })
    let result = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.01, maximumDepth: 8))

    #expect(result.status == .completed)
    #expect(result.coverageFraction == 0.5)
    #expect(result.cells.filter { $0.state == .excluded }.count > 0)
    #expect(result.cells.filter { if case .unresolved = $0.state { true } else { false } }.isEmpty)
    #expect(result.triangles.count == 4)
    #expect(result.meshValidation.isLocallyConsistent)
    #expect(countTJunctions(result) == 0)
    #expect(maximumNeighborLevelDifference(result) <= 1)
    #expect(result.maximumNeighborLevelDifference <= 1)
    #expect(result.triangles.allSatisfy { triangle in
        [triangle.a, triangle.b, triangle.c].allSatisfy { result.vertices[$0].parameter.u <= 0 }
    })
}

@Test func adaptiveQuadtreeCoverageFractionUsesParameterAreaForUnequalLeaves() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let radiusSquared = 0.75 * 0.75
    let surface = SurfaceDefinition(name: "circular-inclusion", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 },
        selection: { cell in
            let maxU = max(abs(cell.u.lowerBound), abs(cell.u.upperBound))
            let maxV = max(abs(cell.v.lowerBound), abs(cell.v.upperBound))
            let minU = cell.u.contains(0) ? 0 : min(abs(cell.u.lowerBound), abs(cell.u.upperBound))
            let minV = cell.v.contains(0) ? 0 : min(abs(cell.v.lowerBound), abs(cell.v.upperBound))
            if maxU * maxU + maxV * maxV <= radiusSquared { return .include }
            if minU * minU + minV * minV >= radiusSquared { return .exclude }
            return .unknown
        })
    let result = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.01, maximumDepth: 6))

    let includedArea = result.cells.reduce(0.0) { sum, record in
        guard case .included = record.state else { return sum }
        return sum + (record.cell.u.upperBound - record.cell.u.lowerBound)
            * (record.cell.v.upperBound - record.cell.v.lowerBound)
    }
    let areaFraction = includedArea / domain.area
    let leafCountFraction = Double(result.cells.filter {
        if case .included = $0.state { return true }
        return false
    }.count) / Double(result.cells.count)

    #expect(result.status == .completed)
    #expect(result.cells.contains { $0.depth != result.cells.first?.depth })
    #expect(abs(result.coverageFraction - areaFraction) <= 1e-12)
    #expect(abs(result.coverageFraction - leafCountFraction) > 0.01)
    #expect(result.meshValidation.isLocallyConsistent)
    #expect(countTJunctions(result) == 0)
    print("QUADTREE_AREA_COVERAGE leaves=\(result.cells.count) included=\(result.cells.filter { if case .included = $0.state { true } else { false } }.count) area_fraction=\(result.coverageFraction) leaf_count_fraction=\(leafCountFraction) unresolved=\(result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count)")
}

@Test func allSpaceStrategiesKeepCurvedExclusionMeshInsideTheIncludedDisk() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let radiusSquared = 0.64
    let surface = SurfaceDefinition(name: "curved-exclusion-paraboloid", domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 1 },
        selection: { cell in
            let maxU = max(abs(cell.u.lowerBound), abs(cell.u.upperBound))
            let maxV = max(abs(cell.v.lowerBound), abs(cell.v.upperBound))
            let minU = cell.u.contains(0) ? 0 : min(abs(cell.u.lowerBound), abs(cell.u.upperBound))
            let minV = cell.v.contains(0) ? 0 : min(abs(cell.v.lowerBound), abs(cell.v.upperBound))
            if maxU * maxU + maxV * maxV <= radiusSquared { return .include }
            if minU * minU + minV * minV >= radiusSquared { return .exclude }
            return .unknown
        })
    let epsilon = 0.1
    let uniform = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: 4))
    let quadtree = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: epsilon, maximumDepth: 10))
    let nvb = NVBAdaptiveSampler.sample(surface,
        request: NVBRequest(positionTolerance: epsilon, maximumDepth: 10))
    let strategyMeshes = [
        (uniform.vertices, uniform.triangles, uniform.meshValidation, uniform.maximumCoveredCellErrorBound,
         uniform.coveredParameterAreaFraction),
        (quadtree.vertices, quadtree.triangles, quadtree.meshValidation, quadtree.maximumCoveredCellErrorBound,
         quadtree.coverageFraction),
        (nvb.vertices, nvb.triangles, nvb.meshValidation, nvb.maximumCoveredCellErrorBound,
         nvb.coverageFraction),
    ]
    let exactDiskFraction = Double.pi * radiusSquared / domain.area

    #expect(uniform.status == .completed)
    #expect(quadtree.status == .completed)
    #expect(nvb.status == .completed)
    #expect(quadtree.maximumNeighborLevelDifference <= 1)
    #expect(nvb.maximumNeighborLevelDifference <= 1)
    for (vertices, triangles, validation, errorBound, coverage) in strategyMeshes {
        #expect(validation.isLocallyConsistent)
        #expect(countTJunctions(vertices: vertices, triangles: triangles, domain: domain) == 0)
        #expect(errorBound != nil && errorBound! <= epsilon)
        #expect(coverage > 0 && coverage < exactDiskFraction)
        #expect(triangles.allSatisfy { triangle in
            [triangle.a, triangle.b, triangle.c].allSatisfy { index in
                let point = vertices[index].parameter
                return point.u * point.u + point.v * point.v <= radiusSquared + 1e-14
            }
        })
    }
    #expect(quadtree.cells.contains { if case .unresolved = $0.state { true } else { false } })
    #expect(nvb.cells.contains { if case .unresolved = $0.state { true } else { false } })
}

@Test func quadtreeLargeMaximumDepthKeepsBalanceBucketsSparse() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "flat-large-depth", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 })
    let result = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.1, maximumDepth: 20))

    #expect(result.status == .completed)
    #expect(result.cells.count == 1)
    #expect(result.vertices.count == 4)
    #expect(result.triangles.count == 2)
    #expect(result.coverageFraction == 1)
    #expect(result.maximumNeighborLevelDifference == 0)
    #expect(result.meshValidation.isLocallyConsistent)
}

@Test func quadtreeUniformLeafDepthHasNoBalanceClosure() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "uniform-curvature-paraboloid", domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 1 })
    let result = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.01, maximumDepth: 10))

    #expect(result.status == .completed)
    #expect(result.cells.count == 256)
    #expect(Set(result.cells.map { $0.cell.parameterDiameter }).count == 1)
    #expect(result.closureSplitCount == 0)
    #expect(result.maximumNeighborLevelDifference == 0)
    #expect(result.coverageFraction == 1)
    #expect(result.meshValidation.isLocallyConsistent)
}

@Test func adaptiveQuadtreeEvaluationBudgetLeavesExplicitCoverageGap() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "gaussian-evaluation-cap", domain: domain,
        evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
        hessianOperatorNormUpperBound: gaussianHessianFrobeniusBound)
    let result = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.1, maximumDepth: 8,
            maximumLeaves: 10_000, maximumEvaluations: 8))

    #expect(result.status == .budgetExceeded)
    #expect(result.evaluationCount == 8)
    #expect(result.coverageFraction < 1)
    #expect(result.cells.contains { $0.state == .unexecuted })
    #expect(abs(emittedParameterAreaFraction(vertices: result.vertices,
        triangles: result.triangles, domain: domain) - result.coverageFraction) <= 1e-12)
    #expect(result.meshValidation.isLocallyConsistent)
    #expect(countTJunctions(result) == 0)
    #expect(Set(result.triangles.flatMap { [$0.a, $0.b, $0.c] }) == Set(result.vertices.indices))
}

@Test func cancellationStopsAllSpaceStrategiesAtSafeCellBoundaries() {
    let domain = Rectangle2D(u: 0...1, v: 0...1)

    let uniformToken = SamplingCancellationToken()
    let uniform = SurfaceDefinition(name: "cancel-uniform", domain: domain,
        evaluate: { u, v in
            uniformToken.cancel()
            return Vector3(u, v, 0)
        },
        hessianOperatorNormUpperBound: { _ in 0 })
    let uniformResult = SurfaceGridSampler.sample(uniform,
        request: Request(subdivisionsPerAxis: 4, cancellationToken: uniformToken))
    #expect(uniformResult.status == .cancelled)
    #expect(uniformResult.includedCellCount == 1)
    #expect(uniformResult.unexecutedCellCount == 15)
    #expect(uniformResult.meshValidation.isLocallyConsistent)

    let quadtreeToken = SamplingCancellationToken()
    let quadtreeSurface = SurfaceDefinition(name: "cancel-quadtree", domain: domain,
        evaluate: { u, v in
            quadtreeToken.cancel()
            return Vector3(u, v, (u * u + v * v) / 2)
        },
        hessianOperatorNormUpperBound: { _ in 1 })
    let quadtreeResult = AdaptiveQuadtreeSampler.sample(quadtreeSurface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.1, maximumDepth: 6,
            maximumLeaves: 20_000, cancellationToken: quadtreeToken))
    #expect(quadtreeResult.status == .cancelled)
    #expect(quadtreeResult.cells.contains { if case .included = $0.state { true } else { false } })
    #expect(quadtreeResult.cells.contains { $0.state == .unexecuted })
    #expect(quadtreeResult.coverageFraction < 1)
    #expect(quadtreeResult.meshValidation.isLocallyConsistent)

    let nvbToken = SamplingCancellationToken()
    let nvbSurface = SurfaceDefinition(name: "cancel-nvb", domain: domain,
        evaluate: { u, v in
            nvbToken.cancel()
            return Vector3(u, v, (u * u + v * v) / 2)
        },
        hessianOperatorNormUpperBound: { _ in 1 })
    let nvbResult = NVBAdaptiveSampler.sample(nvbSurface,
        request: NVBRequest(positionTolerance: 0.1, maximumDepth: 8,
            maximumTriangles: 20_000, cancellationToken: nvbToken))
    #expect(nvbResult.status == .cancelled)
    #expect(nvbResult.cells.contains { if case .included = $0.state { true } else { false } })
    #expect(nvbResult.cells.contains { $0.state == .unexecuted })
    #expect(nvbResult.coverageFraction < 1)
    #expect(nvbResult.meshValidation.isLocallyConsistent)
}

@Test func cancellationCanArriveFromConcurrentCallerDuringEvaluation() {
    let domain = Rectangle2D(u: 0...1, v: 0...1)
    let token = SamplingCancellationToken()
    let gate = FirstEvaluationGate()
    let resultBox = SurfaceGridResultBox()
    let finished = DispatchSemaphore(value: 0)
    let surface = SurfaceDefinition(name: "concurrent-cancellation", domain: domain,
        evaluate: { u, v in
            gate.blockFirstEvaluation()
            return Vector3(u, v, 0)
        },
        hessianOperatorNormUpperBound: { _ in 0 })

    DispatchQueue.global().async {
        resultBox.set(SurfaceGridSampler.sample(surface,
            request: Request(subdivisionsPerAxis: 4, cancellationToken: token)))
        finished.signal()
    }
    let started = gate.started.wait(timeout: .now() + 5)
    #expect(started == .success)
    if started == .success {
        token.cancel()
    }
    gate.release.signal()

    let completed = finished.wait(timeout: .now() + 5)
    #expect(completed == .success)
    guard let result = resultBox.get() else {
        Issue.record("sampling task did not return a result")
        return
    }
    #expect(result.status == .cancelled)
    #expect(result.includedCellCount == 1)
    #expect(result.unexecutedCellCount == 15)
    #expect(result.meshValidation.isLocallyConsistent)
}

@Test func printsSpaceCancellationResponseAcrossBoundedSynchronousEvaluators() {
    let strategies: [(String, @Sendable (SurfaceDefinition, SamplingCancellationToken) -> ExecutionStatus)] = [
        ("uniform", { surface, token in
            SurfaceGridSampler.sample(surface,
                request: Request(subdivisionsPerAxis: 128, cancellationToken: token)).status
        }),
        ("quadtree", { surface, token in
            AdaptiveQuadtreeSampler.sample(surface,
                request: AdaptiveQuadtreeRequest(positionTolerance: 0.001, maximumDepth: 10,
                    maximumLeaves: 200_000, cancellationToken: token)).status
        }),
        ("nvb", { surface, token in
            NVBAdaptiveSampler.sample(surface,
                request: NVBRequest(positionTolerance: 0.001, maximumDepth: 10,
                    maximumTriangles: 200_000, cancellationToken: token)).status
        }),
    ]
    let delays: [(String, TimeInterval)] = [("5ms", 0.005), ("20ms", 0.020), ("80ms", 0.080)]
    let repetitions = 5
    let domain = Rectangle2D(u: 0...1, v: 0...1)

    for (strategyName, sample) in strategies {
        for (delayName, delay) in delays {
            var latencies: [Double] = []
            for _ in 0..<repetitions {
                let token = SamplingCancellationToken()
                let gate = GatedFirstEvaluation()
                let surface = SurfaceDefinition(name: "cancel-latency-\(strategyName)", domain: domain,
                    evaluate: { u, v in gate.evaluate(u, v) },
                    hessianOperatorNormUpperBound: { _ in 1 })
                let statusBox = CancellationStatusBox()
                let finished = DispatchSemaphore(value: 0)
                DispatchQueue.global().async {
                    statusBox.set(sample(surface, token))
                    finished.signal()
                }
                let didStart = gate.entered.wait(timeout: .now() + 5)
                #expect(didStart == .success)
                guard didStart == .success else {
                    token.cancel()
                    gate.release.signal()
                    continue
                }
                let start = DispatchTime.now().uptimeNanoseconds
                token.cancel()
                Thread.sleep(forTimeInterval: delay)
                gate.release.signal()
                let didFinish = finished.wait(timeout: .now() + 5)
                #expect(didFinish == .success)
                guard didFinish == .success else { continue }
                let end = DispatchTime.now().uptimeNanoseconds
                #expect(statusBox.get() == .cancelled)
                latencies.append(Double(end - start) / 1_000_000)
            }
            let sorted = latencies.sorted()
            let median = sorted.isEmpty ? .infinity : sorted[sorted.count / 2]
            let p95 = sorted.isEmpty ? .infinity : sorted[min(sorted.count - 1, Int(ceil(0.95 * Double(sorted.count))) - 1)]
            print("SPACE_CANCEL_RESPONSE strategy=\(strategyName) callback_block_after_cancel=\(delayName) repetitions=\(sorted.count) median_ms=\(median) p95_ms=\(p95) raw_ms=\(sorted.map(String.init(describing:)).joined(separator: ";"))")
        }
    }
}

private final class GatedFirstEvaluation: @unchecked Sendable {
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var hasDelayed = false

    func evaluate(_ u: Double, _ v: Double) -> Vector3 {
        lock.lock()
        let shouldDelay = !hasDelayed
        hasDelayed = true
        lock.unlock()
        if shouldDelay {
            entered.signal()
            release.wait()
        }
        return Vector3(u, v, 0)
    }
}

private final class CancellationStatusBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ExecutionStatus?

    func set(_ value: ExecutionStatus) {
        lock.lock()
        self.value = value
        lock.unlock()
    }

    func get() -> ExecutionStatus? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class SurfaceGridResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: SpaceSurfacePrototype.Result?

    func set(_ result: SpaceSurfacePrototype.Result) {
        lock.lock()
        value = result
        lock.unlock()
    }

    func get() -> SpaceSurfacePrototype.Result? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class FirstEvaluationGate: @unchecked Sendable {
    let started = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var hasBlocked = false

    func blockFirstEvaluation() {
        lock.lock()
        let shouldBlock = !hasBlocked
        hasBlocked = true
        lock.unlock()
        if shouldBlock {
            started.signal()
            release.wait()
        }
    }
}

@Test func nvbEvaluationBudgetCoverageMatchesEmittedParameterArea() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "gaussian-evaluation-cap", domain: domain,
        evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
        hessianOperatorNormUpperBound: gaussianHessianFrobeniusBound)
    let result = NVBAdaptiveSampler.sample(surface,
        request: NVBRequest(positionTolerance: 0.1, maximumDepth: 8,
            maximumTriangles: 10_000, maximumEvaluations: 8))

    #expect(result.status == .budgetExceeded)
    #expect(result.evaluationCount == 8)
    #expect(result.cells.contains { $0.state == .unexecuted })
    #expect(result.coverageFraction < 1)
    #expect(abs(emittedParameterAreaFraction(vertices: result.vertices,
        triangles: result.triangles, domain: domain) - result.coverageFraction) <= 1e-12)
    #expect(result.meshValidation.isLocallyConsistent)
}

@Test func nvbInlineParameterVerticesPreserveThreePointReadAccess() {
    let domain = Rectangle2D(u: 0...1, v: 0...1)
    let surface = SurfaceDefinition(name: "inline-parameter-records", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 })
    let result = NVBAdaptiveSampler.sample(surface,
        request: NVBRequest(positionTolerance: 1, maximumDepth: 4,
            maximumTriangles: 100, maximumEvaluations: 100))

    #expect(result.status == .completed)
    #expect(result.cells.map(\.parameterVertices) == [
        [NVBParameterPoint(u: 0, v: 0), NVBParameterPoint(u: 1, v: 0), NVBParameterPoint(u: 1, v: 1)],
        [NVBParameterPoint(u: 0, v: 0), NVBParameterPoint(u: 1, v: 1), NVBParameterPoint(u: 0, v: 1)],
    ])
}

@Test func adaptiveQuadtreeRejectsFiniteEndpointsWithOverflowingDomainArea() {
    let domain = Rectangle2D(u: -1e200...1e200, v: -1e200...1e200)
    let surface = SurfaceDefinition(name: "overflowing-area", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 })
    let result = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: 0.1))

    #expect(result.status == .invalidRequest)
    #expect(result.cells.isEmpty)
    #expect(result.evaluationCount == 0)
}

@Test func offsetAnisotropicGaussianQuadtreePreservesTheLocalizedCurvatureFrontier() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "offset-anisotropic-gaussian", domain: domain,
        evaluate: { u, v in Vector3(u, v, exp(-50 * (u - 0.23) * (u - 0.23) - 120 * (v + 0.17) * (v + 0.17))) },
        hessianOperatorNormUpperBound: offsetAnisotropicGaussianHessianFrobeniusBound)
    let tolerance = 0.05
    let root = ParameterCell(column: 0, row: 0, u: domain.u, v: domain.v)
    let globalBound = offsetAnisotropicGaussianHessianFrobeniusBound(root) ?? .infinity
    let uniformN = Int(ceil(sqrt(4 * globalBound / (3 * tolerance))))
    let uniform = SurfaceGridSampler.sample(
        SurfaceDefinition(name: "uniform", domain: domain, evaluate: surface.evaluate,
            hessianOperatorNormUpperBound: { _ in globalBound }),
        request: Request(subdivisionsPerAxis: uniformN))
    let adaptive = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10))

    #expect(uniform.status == .completed)
    #expect(uniform.coveredParameterAreaFraction == 1)
    #expect((uniform.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
    #expect(adaptive.status == .completed)
    #expect(adaptive.coverageFraction == 1)
    #expect((adaptive.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
    #expect(adaptive.triangles.count < uniform.triangles.count)
    #expect(adaptive.meshValidation.isLocallyConsistent)
    #expect(adaptive.maximumNeighborLevelDifference <= 1)
    #expect(countTJunctions(adaptive) == 0)
    #expect(Set(adaptive.triangles.flatMap { [$0.a, $0.b, $0.c] }) == Set(adaptive.vertices.indices))

    let scan = sampledAdaptiveError(surface: surface, result: adaptive)
    #expect(scan <= (adaptive.maximumCoveredCellErrorBound ?? -1))
}

@Test func quarticSurfaceShowsQuadtreeCostOutsideGaussianFamily() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "quartic-position-curvature", domain: domain,
        evaluate: { u, v in Vector3(u, v, pow(u, 4) + 0.2 * pow(v, 4)) },
        hessianOperatorNormUpperBound: quarticHessianFrobeniusBound)
    let tolerance = 0.05
    let root = ParameterCell(column: 0, row: 0, u: domain.u, v: domain.v)
    let globalBound = quarticHessianFrobeniusBound(root) ?? .infinity
    let uniformN = Int(ceil(sqrt(4 * globalBound / (3 * tolerance))))
    let uniform = SurfaceGridSampler.sample(
        SurfaceDefinition(name: "uniform", domain: domain, evaluate: surface.evaluate,
            hessianOperatorNormUpperBound: { _ in globalBound }),
        request: Request(subdivisionsPerAxis: uniformN))
    let adaptive = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10))

    #expect(uniform.status == .completed)
    #expect(uniform.coveredParameterAreaFraction == 1)
    #expect((uniform.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
    #expect(adaptive.status == .completed)
    #expect(adaptive.coverageFraction == 1)
    #expect((adaptive.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
    // On this non-Gaussian family, the conforming quadtree is not a resource
    // win at epsilon=.05; keep that counterexample visible beside correctness.
    #expect(adaptive.triangles.count > uniform.triangles.count)
    #expect(adaptive.meshValidation.isLocallyConsistent)
    #expect(adaptive.maximumNeighborLevelDifference <= 1)
    #expect(countTJunctions(adaptive) == 0)
    #expect(Set(adaptive.triangles.flatMap { [$0.a, $0.b, $0.c] }) == Set(adaptive.vertices.indices))

    let scan = sampledAdaptiveError(surface: surface, result: adaptive)
    #expect(scan <= (adaptive.maximumCoveredCellErrorBound ?? -1))
}

@Test func newestVertexBisectionProducesConformingBoundedQuarticMesh() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "quartic-nvb", domain: domain,
        evaluate: { u, v in Vector3(u, v, pow(u, 4) + 0.2 * pow(v, 4)) },
        hessianOperatorNormUpperBound: quarticHessianFrobeniusBound)
    for tolerance in [0.2, 0.1, 0.05, 0.025] {
        let result = NVBAdaptiveSampler.sample(surface,
            request: NVBRequest(positionTolerance: tolerance, maximumDepth: 10, maximumTriangles: 20_000))

        #expect(result.status == .completed)
        #expect(result.coverageFraction == 1)
        #expect(result.maximumCoveredCellErrorBound != nil)
        #expect((result.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
        #expect(result.refinementCount > 0)
        #expect(result.closureSplitCount > 0)
        #expect(result.meshValidation.isLocallyConsistent)
        #expect(result.maximumNeighborLevelDifference <= 1)
        #expect(countTJunctions(vertices: result.vertices, triangles: result.triangles, domain: domain) == 0)
        #expect(Set(result.triangles.flatMap { [$0.a, $0.b, $0.c] }) == Set(result.vertices.indices))

        var measuredMaximum = 0.0
        for triangle in result.triangles {
            let a = result.vertices[triangle.a], b = result.vertices[triangle.b], c = result.vertices[triangle.c]
            for i in 0...8 {
                for j in 0...(8 - i) {
                    let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                    let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                    let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                    let exact = Vector3(u, v, pow(u, 4) + 0.2 * pow(v, 4))
                    let linear = Vector3(alpha * a.position.x + beta * b.position.x + gamma * c.position.x,
                                         alpha * a.position.y + beta * b.position.y + gamma * c.position.y,
                                         alpha * a.position.z + beta * b.position.z + gamma * c.position.z)
                    measuredMaximum = max(measuredMaximum,
                        hypot(hypot(exact.x - linear.x, exact.y - linear.y), exact.z - linear.z))
                }
            }
        }
        #expect(measuredMaximum <= (result.maximumCoveredCellErrorBound ?? -1))
    }
}

@Test func printsNVBAllocationSurfaceHoldout() {
    let environment = ProcessInfo.processInfo.environment
    let fixtureName = environment["SPACE_NVB_MEMORY_FIXTURE"] ?? "paraboloid"
    let tolerance = Double(environment["SPACE_NVB_MEMORY_EPSILON"] ?? "0.1") ?? 0.1
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface: SurfaceDefinition
    switch fixtureName {
    case "plane":
        surface = SurfaceDefinition(name: "memory-plane", domain: domain,
            evaluate: { u, v in Vector3(u, v, 0) },
            hessianOperatorNormUpperBound: { _ in 0 })
    case "paraboloid":
        surface = SurfaceDefinition(name: "memory-paraboloid", domain: domain,
            evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
            hessianOperatorNormUpperBound: { _ in 1 })
    case "saddle":
        surface = SurfaceDefinition(name: "memory-saddle", domain: domain,
            evaluate: { u, v in Vector3(u, v, (u * u - v * v) / 2) },
            hessianOperatorNormUpperBound: { _ in 1 })
    case "gaussian":
        surface = SurfaceDefinition(name: "memory-gaussian", domain: domain,
            evaluate: { u, v in Vector3(u, v, exp(-20 * (u * u + v * v))) },
            hessianOperatorNormUpperBound: gaussianHessianFrobeniusBound)
    default:
        Issue.record("Unknown SPACE_NVB_MEMORY_FIXTURE: \(fixtureName)")
        return
    }

    for _ in 0..<3 {
        _ = NVBAdaptiveSampler.sample(surface,
            request: NVBRequest(positionTolerance: tolerance, maximumDepth: 12,
                maximumTriangles: 100_000, maximumEvaluations: 1_000_000))
    }
    var before = malloc_statistics_t()
    malloc_zone_statistics(malloc_default_zone(), &before)
    let cpuStart = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
    let result = NVBAdaptiveSampler.sample(surface,
        request: NVBRequest(positionTolerance: tolerance, maximumDepth: 12,
            maximumTriangles: 100_000, maximumEvaluations: 1_000_000))
    let cpuMicroseconds = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpuStart) / 1_000
    var after = malloc_statistics_t()
    malloc_zone_statistics(malloc_default_zone(), &after)
    let tJunctions = countTJunctions(vertices: result.vertices,
        triangles: result.triangles, domain: domain)
    let unresolvedCells = result.cells.filter {
        if case .unresolved = $0.state { true } else { false }
    }.count
    let unexecutedCells = result.cells.filter { $0.state == .unexecuted }.count
    let vertexArrayCapacityBytes = result.vertices.capacity * MemoryLayout<MeshVertex>.stride
    let triangleArrayCapacityBytes = result.triangles.capacity * MemoryLayout<Triangle>.stride
    let cellArrayCapacityBytes = result.cells.capacity * MemoryLayout<NVBTriangleRecord>.stride

    #expect(result.status == .completed)
    #expect(result.coverageFraction > 0)
    #expect(result.maximumCoveredCellErrorBound != nil)
    #expect((result.maximumCoveredCellErrorBound ?? .infinity) <= tolerance)
    #expect(result.meshValidation.isLocallyConsistent)
    #expect(tJunctions == 0)
    print("NVB_MEMORY_HOLDOUT fixture=\(fixtureName) epsilon=\(tolerance) status=\(result.status) vertices=\(result.vertices.count) triangles=\(result.triangles.count) cells=\(result.cells.count) evaluations=\(result.evaluationCount) coverage=\(result.coverageFraction) unresolved_cells=\(unresolvedCells) unexecuted_cells=\(unexecutedCells) bound=\(result.maximumCoveredCellErrorBound ?? .infinity) t_junctions=\(tJunctions) mesh_errors=\(result.meshValidation.invalidIndexCount + result.meshValidation.degenerateTriangleCount + result.meshValidation.nonManifoldEdgeCount + result.meshValidation.inconsistentInteriorEdgeCount) vertex_array_capacity_bytes=\(vertexArrayCapacityBytes) triangle_array_capacity_bytes=\(triangleArrayCapacityBytes) cell_array_capacity_bytes=\(cellArrayCapacityBytes) retained_array_capacity_bytes=\(vertexArrayCapacityBytes + triangleArrayCapacityBytes + cellArrayCapacityBytes) malloc_live_bytes_delta=\(Int64(after.size_in_use) - Int64(before.size_in_use)) malloc_live_blocks_delta=\(Int64(after.blocks_in_use) - Int64(before.blocks_in_use)) cpu_us=\(cpuMicroseconds)")
}

@Test func printsSphericalPatchStrategyFrontier() {
    let domain = Rectangle2D(u: (-Double.pi / 3)...(Double.pi / 3),
                             v: (-Double.pi / 4)...(Double.pi / 4))
    let sphere: @Sendable (Double, Double) -> Vector3 = { u, v in
        Vector3(cos(v) * cos(u), cos(v) * sin(u), sin(v))
    }
    let environment = ProcessInfo.processInfo.environment
    let sphereHessianBoundVariant = environment["SPHERE_PATCH_HESSIAN_BOUND"] ?? "tight"
    #expect(["conservative", "tight"].contains(sphereHessianBoundVariant))
    // For parameter directions p,q, the Hessian terms are S_uu, S_uv and S_vv,
    // with norms |cos(v)|, |sin(v)| and 1. Since |v|<=pi/4, sin is increasing
    // on [0,max|v|]. Cauchy-Schwarz bounds |p_u q_u|+|p_v q_v|<=1 and
    // |p_u q_v+p_v q_u|<=1, giving ||D²S[p,q]|| <= (1+max|sin(v)|)||p||||q||.
    let sphereHessianBound: @Sendable (ParameterCell) -> Double? = { cell in
        let maximumAbsoluteLatitude = max(abs(cell.v.lowerBound), abs(cell.v.upperBound)).nextUp
        let mixedDerivativeNorm = sphereHessianBoundVariant == "conservative"
            ? maximumAbsoluteLatitude
            : sin(maximumAbsoluteLatitude).nextUp
        return (1 + mixedDerivativeNorm).nextUp
    }
    let surface = SurfaceDefinition(
        name: "unit-sphere-longitude-latitude-patch",
        domain: domain,
        evaluate: { u, v in sphere(u, v) },
        hessianOperatorNormUpperBound: sphereHessianBound
    )
    let cpuTimingEnabled = environment["SPHERE_PATCH_CPU_TIMING"] == "1"
    let mallocStatisticsEnabled = environment["SPHERE_PATCH_MALLOC_STATS"] == "1"
    func defaultZoneStatistics() -> malloc_statistics_t {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(malloc_default_zone(), &statistics)
        return statistics
    }
    if environment["SPHERE_PATCH_RESOURCE_BASELINE"] == "1" {
        var usage = rusage()
        let result = getrusage(RUSAGE_SELF, &usage)
        #expect(result == 0)
        print("SPHERE_PATCH_RESOURCE_BASELINE peak_rss_raw=\(usage.ru_maxrss) rusage_unit=bytes")
        return
    }

    enum CellStorage {
        case uniform([CellRecord])
        case quadtree([AdaptiveCellRecord])
        case nvb([NVBTriangleRecord])

        var count: Int {
            switch self {
            case .uniform(let cells): cells.count
            case .quadtree(let cells): cells.count
            case .nvb(let cells): cells.count
            }
        }

        var capacity: Int {
            switch self {
            case .uniform(let cells): cells.capacity
            case .quadtree(let cells): cells.capacity
            case .nvb(let cells): cells.capacity
            }
        }

        var stride: Int {
            switch self {
            case .uniform: MemoryLayout<CellRecord>.stride
            case .quadtree: MemoryLayout<AdaptiveCellRecord>.stride
            case .nvb: MemoryLayout<NVBTriangleRecord>.stride
            }
        }
    }

    struct Mesh {
        let status: String
        let vertices: [MeshVertex]
        let triangles: [Triangle]
        let cellStorage: CellStorage
        let evaluations: Int
        let hessianCalls: Int
        let refinements: Int
        let closureSplits: Int
        let maximumNeighborDifference: Int
        let coverage: Double
        let unresolvedCells: Int
        let maximumBound: Double?
        let validation: MeshValidation
        let tJunctions: Int
        let medianMS: Double
        let p95MS: Double
    }

    func measure(_ strategy: String, _ epsilon: Double, _ uniformN: Int) -> (Mesh, Double, Double?) {
        let start = ContinuousClock.now
        let cpuStart = cpuTimingEnabled ? clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) : 0
        let mesh: Mesh
        switch strategy {
        case "uniform":
            let result = SurfaceGridSampler.sample(
                surface, request: Request(subdivisionsPerAxis: uniformN))
            mesh = Mesh(status: "\(result.status)", vertices: result.vertices,
                        triangles: result.triangles, cellStorage: .uniform(result.cells),
                        evaluations: result.evaluationCount,
                        hessianCalls: result.hessianBoundCount, refinements: 0, closureSplits: 0,
                        maximumNeighborDifference: 0, coverage: result.coveredParameterAreaFraction,
                        unresolvedCells: result.unresolvedCellCount,
                        maximumBound: result.maximumCoveredCellErrorBound,
                        validation: result.meshValidation,
                        tJunctions: countTJunctions(vertices: result.vertices,
                                                    triangles: result.triangles, domain: domain),
                        medianMS: 0, p95MS: 0)
        case "nvb":
            let result = NVBAdaptiveSampler.sample(surface, request: NVBRequest(
                positionTolerance: epsilon, maximumDepth: 12,
                maximumTriangles: 100_000, maximumEvaluations: 1_000_000))
            mesh = Mesh(status: "\(result.status)", vertices: result.vertices,
                        triangles: result.triangles, cellStorage: .nvb(result.cells),
                        evaluations: result.evaluationCount,
                        hessianCalls: result.hessianBoundCount, refinements: result.refinementCount,
                        closureSplits: result.closureSplitCount,
                        maximumNeighborDifference: result.maximumNeighborLevelDifference,
                        coverage: result.coverageFraction,
                        unresolvedCells: result.cells.filter {
                            if case .unresolved = $0.state { true } else { false }
                        }.count,
                        maximumBound: result.maximumCoveredCellErrorBound,
                        validation: result.meshValidation,
                        tJunctions: countTJunctions(vertices: result.vertices,
                                                    triangles: result.triangles, domain: domain),
                        medianMS: 0, p95MS: 0)
        default:
            let result = AdaptiveQuadtreeSampler.sample(surface, request: AdaptiveQuadtreeRequest(
                positionTolerance: epsilon, maximumDepth: 12,
                maximumLeaves: 100_000, maximumEvaluations: 1_000_000))
            mesh = Mesh(status: "\(result.status)", vertices: result.vertices,
                        triangles: result.triangles, cellStorage: .quadtree(result.cells),
                        evaluations: result.evaluationCount,
                        hessianCalls: result.hessianBoundCount, refinements: result.refinementCount,
                        closureSplits: result.closureSplitCount,
                        maximumNeighborDifference: result.maximumNeighborLevelDifference,
                        coverage: result.coverageFraction,
                        unresolvedCells: result.cells.filter {
                            if case .unresolved = $0.state { true } else { false }
                        }.count,
                        maximumBound: result.maximumCoveredCellErrorBound,
                        validation: result.meshValidation,
                        tJunctions: countTJunctions(vertices: result.vertices,
                                                    triangles: result.triangles, domain: domain),
                        medianMS: 0, p95MS: 0)
        }
        let duration = start.duration(to: .now).components
        let milliseconds = Double(duration.seconds) * 1_000
            + Double(duration.attoseconds) / 1e15
        let cpuMicroseconds = cpuTimingEnabled
            ? Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpuStart) / 1_000
            : nil
        return (mesh, milliseconds, cpuMicroseconds)
    }

    func scan(_ mesh: Mesh) -> (position: Double, normal: Double, reversed: Int) {
        var maximumPosition = 0.0
        var maximumNormal = 0.0
        var reversed = 0
        func norm(_ vector: Vector3) -> Double { hypot(hypot(vector.x, vector.y), vector.z) }
        func normalized(_ vector: Vector3) -> Vector3 {
            let length = norm(vector)
            return Vector3(vector.x / length, vector.y / length, vector.z / length)
        }
        func cross(_ lhs: Vector3, _ rhs: Vector3) -> Vector3 {
            Vector3(lhs.y * rhs.z - lhs.z * rhs.y,
                    lhs.z * rhs.x - lhs.x * rhs.z,
                    lhs.x * rhs.y - lhs.y * rhs.x)
        }
        for triangle in mesh.triangles {
            let a = mesh.vertices[triangle.a], b = mesh.vertices[triangle.b], c = mesh.vertices[triangle.c]
            let ab = Vector3(b.position.x - a.position.x, b.position.y - a.position.y,
                             b.position.z - a.position.z)
            let ac = Vector3(c.position.x - a.position.x, c.position.y - a.position.y,
                             c.position.z - a.position.z)
            let face = normalized(cross(ab, ac))
            for i in 0...8 {
                for j in 0...(8 - i) {
                    let alpha = Double(i) / 8, beta = Double(j) / 8
                    let gamma = 1 - alpha - beta
                    let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                    let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                    let exact = sphere(u, v)
                    let linear = Vector3(alpha * a.position.x + beta * b.position.x + gamma * c.position.x,
                                         alpha * a.position.y + beta * b.position.y + gamma * c.position.y,
                                         alpha * a.position.z + beta * b.position.z + gamma * c.position.z)
                    maximumPosition = max(maximumPosition,
                        norm(Vector3(exact.x - linear.x, exact.y - linear.y, exact.z - linear.z)))
                    let dot = face.x * exact.x + face.y * exact.y + face.z * exact.z
                    if dot <= 0 { reversed += 1 }
                    let exactNormal = normalized(exact)
                    let sine = norm(cross(face, exactNormal))
                    maximumNormal = max(maximumNormal, atan2(sine, dot))
                }
            }
        }
        return (maximumPosition, maximumNormal, reversed)
    }

    let areaScale = domain.u.upperBound - domain.u.lowerBound
    let vScale = domain.v.upperBound - domain.v.lowerBound
    let rootCell = ParameterCell(column: 0, row: 0, u: domain.u, v: domain.v)
    let globalM = sphereHessianBound(rootCell) ?? .infinity
    let tolerances = environment["SPHERE_PATCH_EPSILON"].flatMap(Double.init).map { [$0] }
        ?? [0.1, 0.05, 0.025]
    print("SPHERE_PATCH_FRONTIER fixture=unit-sphere-latitude[-pi/4,pi/4] global_hessian_bound=\(globalM)")
    print("SPHERE_PATCH_ROW epsilon,strategy,uniform_n,vertices,triangles,evaluations,hessian_calls,refinements,closure_splits,max_neighbor_level,coverage,unresolved_cells,bound,scan_position,scan_normal_rad,reversed_normal_samples,t_junctions,invalid,degenerate,nonmanifold,inconsistent_edges,boundary_edges,median_ms,p95_ms")
    for epsilon in tolerances {
        let uniformN = max(1, Int(ceil(sqrt(globalM * (areaScale * areaScale + vScale * vScale)
                                                   / (6 * epsilon)))))
        let strategies = environment["SPHERE_PATCH_STRATEGY"].map { [$0] }
            ?? ["uniform", "nvb", "quadtree"]
        #expect(strategies.allSatisfy { ["uniform", "nvb", "quadtree"].contains($0) })
        var outputs: [Mesh] = []
        var times = Array(repeating: [Double](), count: strategies.count)
        var cpuTimes = Array(repeating: [Double](), count: strategies.count)
        for strategy in strategies {
            for _ in 0..<3 { _ = measure(strategy, epsilon, uniformN) }
            let allocationBefore = mallocStatisticsEnabled ? defaultZoneStatistics() : nil
            let measured = measure(strategy, epsilon, uniformN)
            let allocationAfter = mallocStatisticsEnabled ? defaultZoneStatistics() : nil
            outputs.append(measured.0)
            if let allocationBefore, let allocationAfter {
                print("SPHERE_PATCH_MALLOC_ROW epsilon=\(epsilon) strategy=\(strategy) default_zone_live_bytes_delta=\(Int64(allocationAfter.size_in_use) - Int64(allocationBefore.size_in_use)) default_zone_allocated_bytes_delta=\(Int64(allocationAfter.size_allocated) - Int64(allocationBefore.size_allocated)) default_zone_live_blocks_delta=\(Int64(allocationAfter.blocks_in_use) - Int64(allocationBefore.blocks_in_use))")
            }
        }
        for repetition in 0..<31 {
            let forward = Array(strategies.indices)
            let order = repetition.isMultiple(of: 2) ? forward : forward.reversed()
            for index in order {
                let measured = measure(strategies[index], epsilon, uniformN)
                #expect(measured.0.vertices == outputs[index].vertices)
                #expect(measured.0.triangles == outputs[index].triangles)
                #expect(measured.0.evaluations == outputs[index].evaluations)
                times[index].append(measured.1)
                if let cpuMicroseconds = measured.2 { cpuTimes[index].append(cpuMicroseconds) }
            }
        }
        for (index, strategy) in strategies.enumerated() {
            let mesh = outputs[index]
            let scans = scan(mesh)
            let sorted = times[index].sorted()
            #expect(mesh.status == "completed")
            #expect(mesh.coverage >= 1 - 1e-12)
            #expect(mesh.unresolvedCells == 0)
            #expect(mesh.maximumNeighborDifference <= 1)
            #expect(mesh.maximumBound != nil && (mesh.maximumBound ?? .infinity) <= epsilon)
            #expect(mesh.validation.isLocallyConsistent)
            #expect(mesh.tJunctions == 0)
            #expect(scans.reversed == 0)
            #expect(scans.position <= (mesh.maximumBound ?? -1) + 1e-12)
            let vertexArrayBytes = mesh.vertices.capacity * MemoryLayout<MeshVertex>.stride
            let triangleArrayBytes = mesh.triangles.capacity * MemoryLayout<Triangle>.stride
            let cellArrayBytes = mesh.cellStorage.capacity * mesh.cellStorage.stride
            let retainedArrayCapacityBytes = vertexArrayBytes + triangleArrayBytes + cellArrayBytes
            let retainedElementBytes = mesh.vertices.count * MemoryLayout<MeshVertex>.stride
                + mesh.triangles.count * MemoryLayout<Triangle>.stride
                + mesh.cellStorage.count * mesh.cellStorage.stride
            print("SPHERE_PATCH_STORAGE_ROW epsilon=\(epsilon) strategy=\(strategy) vertex_count=\(mesh.vertices.count) vertex_capacity=\(mesh.vertices.capacity) vertex_stride=\(MemoryLayout<MeshVertex>.stride) vertex_capacity_bytes=\(vertexArrayBytes) triangle_count=\(mesh.triangles.count) triangle_capacity=\(mesh.triangles.capacity) triangle_stride=\(MemoryLayout<Triangle>.stride) triangle_capacity_bytes=\(triangleArrayBytes) cell_count=\(mesh.cellStorage.count) cell_capacity=\(mesh.cellStorage.capacity) cell_stride=\(mesh.cellStorage.stride) cell_capacity_bytes=\(cellArrayBytes) retained_array_capacity_bytes=\(retainedArrayCapacityBytes) retained_element_bytes=\(retainedElementBytes)")
            print("SPHERE_PATCH_ROW \(epsilon),\(strategy),\(uniformN),\(mesh.vertices.count),\(mesh.triangles.count),\(mesh.evaluations),\(mesh.hessianCalls),\(mesh.refinements),\(mesh.closureSplits),\(mesh.maximumNeighborDifference),\(mesh.coverage),\(mesh.unresolvedCells),\(mesh.maximumBound ?? .infinity),\(scans.position),\(scans.normal),\(scans.reversed),\(mesh.tJunctions),\(mesh.validation.invalidIndexCount),\(mesh.validation.degenerateTriangleCount),\(mesh.validation.nonManifoldEdgeCount),\(mesh.validation.inconsistentInteriorEdgeCount),\(mesh.validation.boundaryEdgeCount),\(sorted[15]),\(sorted[29])")
            if cpuTimingEnabled {
                let sortedCPU = cpuTimes[index].sorted()
                #expect(sortedCPU.count == 31)
                print("SPHERE_PATCH_RESOURCE_ROW epsilon=\(epsilon) strategy=\(strategy) process_cpu_median_us=\(sortedCPU[15]) process_cpu_p95_us=\(sortedCPU[29]) samples=\(sortedCPU.count)")
            }
        }
    }
    if cpuTimingEnabled {
        var usage = rusage()
        let result = getrusage(RUSAGE_SELF, &usage)
        #expect(result == 0)
        print("SPHERE_PATCH_RESOURCE_PROCESS peak_rss_raw=\(usage.ru_maxrss) rusage_unit=Darwin_ru_maxrss")
    }
}

private func gaussianHessianFrobeniusBound(_ cell: ParameterCell) -> Double? {
    func maximum(_ range: ClosedRange<Double>, function: (Double) -> Double,
                critical: [Double]) -> Double {
        var points = [range.lowerBound, range.upperBound]
        points.append(contentsOf: critical.filter { range.contains($0) })
        points.append(contentsOf: critical.filter { range.contains(-$0) }.map(-))
        return points.map(function).max() ?? 0
    }
    func maxExp(_ range: ClosedRange<Double>) -> Double {
        let nearest = range.contains(0) ? 0 : min(abs(range.lowerBound), abs(range.upperBound))
        return exp(-80 * nearest * nearest)
    }
    func maxSquaredExp(_ range: ClosedRange<Double>) -> Double {
        maximum(range, function: { $0 * $0 * exp(-80 * $0 * $0) }, critical: [1 / sqrt(80)])
    }
    func maxAbsExp(_ range: ClosedRange<Double>) -> Double {
        maximum(range, function: { abs($0) * exp(-80 * $0 * $0) }, critical: [1 / sqrt(160)])
    }

    let gu = maxExp(cell.u)
    let gv = maxExp(cell.v)
    let au = 160 * gu * gv + 25_600 * maxSquaredExp(cell.u) * gv
    let av = 160 * gu * gv + 25_600 * maxSquaredExp(cell.v) * gu
    let b = 25_600 * maxAbsExp(cell.u) * maxAbsExp(cell.v)
    return (sqrt(au * au + av * av + 2 * b * b) * (1 + 1e-12)).nextUp
}

private func offsetAnisotropicGaussianHessianFrobeniusBound(_ cell: ParameterCell) -> Double? {
    let centerU = 0.23, centerV = -0.17
    let scaleU = 50.0, scaleV = 120.0
    let u = (cell.u.lowerBound - centerU)...(cell.u.upperBound - centerU)
    let v = (cell.v.lowerBound - centerV)...(cell.v.upperBound - centerV)
    func maximum(_ range: ClosedRange<Double>, function: (Double) -> Double,
                 critical: [Double]) -> Double {
        var points = [range.lowerBound, range.upperBound]
        points.append(contentsOf: critical.filter { range.contains($0) })
        points.append(contentsOf: critical.filter { range.contains(-$0) }.map(-))
        return points.map(function).max() ?? 0
    }
    func maxExp(_ range: ClosedRange<Double>, scale: Double) -> Double {
        let nearest = range.contains(0) ? 0 : min(abs(range.lowerBound), abs(range.upperBound))
        return exp(-scale * nearest * nearest)
    }
    func maxSquaredExp(_ range: ClosedRange<Double>, scale: Double) -> Double {
        maximum(range, function: { $0 * $0 * exp(-scale * $0 * $0) }, critical: [1 / sqrt(scale)])
    }
    func maxAbsExp(_ range: ClosedRange<Double>, scale: Double) -> Double {
        maximum(range, function: { abs($0) * exp(-scale * $0 * $0) }, critical: [1 / sqrt(2 * scale)])
    }

    let gu = maxExp(u, scale: scaleU), gv = maxExp(v, scale: scaleV)
    let au = 2 * scaleU * gu * gv + 4 * scaleU * scaleU * maxSquaredExp(u, scale: scaleU) * gv
    let av = 2 * scaleV * gu * gv + 4 * scaleV * scaleV * maxSquaredExp(v, scale: scaleV) * gu
    let mixed = 4 * scaleU * scaleV * maxAbsExp(u, scale: scaleU) * maxAbsExp(v, scale: scaleV)
    return (sqrt(au * au + av * av + 2 * mixed * mixed) * (1 + 1e-12)).nextUp
}

private func quarticHessianFrobeniusBound(_ cell: ParameterCell) -> Double? {
    let maxU = max(abs(cell.u.lowerBound), abs(cell.u.upperBound))
    let maxV = max(abs(cell.v.lowerBound), abs(cell.v.upperBound))
    let uu = 12 * maxU * maxU
    let vv = 2.4 * maxV * maxV
    return (hypot(uu, vv) * (1 + 1e-12)).nextUp
}

@Test func perspectivePixelMetricConvertsConditionalWorldErrorBound() {
    let metric = PinholePixelMetric(
        focalLengthXPixels: 1_200,
        focalLengthYPixels: 1_000,
        minimumDepth: 3,
        maximumAbsoluteX: 1,
        maximumAbsoluteY: 1
    )
    guard let lipschitz = metric.jacobianFrobeniusUpperBound(),
          let worldTolerance = metric.worldTolerance(forPixelTolerance: 0.25) else {
        Issue.record("valid perspective envelope did not produce finite bounds")
        return
    }

    for x in stride(from: -1.0, through: 1.0, by: 0.2) {
        for y in stride(from: -1.0, through: 1.0, by: 0.2) {
            for z in stride(from: 3.0, through: 3.2, by: 0.02) {
                let j11 = metric.focalLengthXPixels / z
                let j13 = metric.focalLengthXPixels * abs(x) / z / z
                let j22 = metric.focalLengthYPixels / z
                let j23 = metric.focalLengthYPixels * abs(y) / z / z
                let sampledFrobenius = hypot(hypot(j11, j13), hypot(j22, j23))
                #expect(sampledFrobenius <= lipschitz)
            }
        }
    }

    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "perspective-quadratic-graph", domain: domain,
        evaluate: { u, v in Vector3(u, v, 3 + 0.1 * (u * u + v * v)) },
        hessianOperatorNormUpperBound: { _ in 0.2 })
    // For this graph ||D²S[w,w]|| <= 0.2 ||w||². With a square cell
    // diameter² = 8/n², M h²/6 <= 0.2*8/(6n²).
    let subdivisions = Int(ceil(sqrt(0.2 * 8 / (6 * worldTolerance))))
    let result = SurfaceGridSampler.sample(surface,
        request: Request(subdivisionsPerAxis: subdivisions))
    #expect(result.status == .completed)
    #expect(result.coveredParameterAreaFraction == 1)
    #expect(result.meshValidation.isLocallyConsistent)
    guard let worldBound = result.maximumCoveredCellErrorBound else {
        Issue.record("completed mesh did not retain its conditional position bound")
        return
    }
    let pixelBound = lipschitz * worldBound
    #expect(pixelBound <= 0.25)

    let pixelScan = sampledProjectedGridError(surface: surface, result: result, metric: metric)
    #expect(pixelScan.isFinite)
    #expect(pixelScan <= pixelBound * (1 + 1e-10))
    print("PERSPECTIVE_PIXEL_BOUND epsilon_px=0.25 L=\(lipschitz) epsilon_world=\(worldTolerance) subdivisions=\(subdivisions) vertices=\(result.vertices.count) triangles=\(result.triangles.count) evaluations=\(result.evaluationCount) coverage=\(result.coveredParameterAreaFraction) world_bound=\(worldBound) pixel_bound=\(pixelBound) pixel_scan=\(pixelScan)")

    #expect(PinholePixelMetric(focalLengthXPixels: 1, focalLengthYPixels: 1,
        minimumDepth: 0, maximumAbsoluteX: 1, maximumAbsoluteY: 1).jacobianFrobeniusUpperBound() == nil)
    #expect(metric.worldTolerance(forPixelTolerance: 0) == nil)
}

@Test func printsPerspectivePixelStrategyFrontier() {
    struct MeshSnapshot {
        let status: String
        let vertices: [MeshVertex]
        let triangles: [Triangle]
        let evaluations: Int
        let hessianCalls: Int
        let refinements: Int
        let closureSplits: Int
        let maximumNeighborDifference: Int
        let coverage: Double
        let unresolved: Int
        let maximumBound: Double?
        let validation: MeshValidation
    }

    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface = SurfaceDefinition(name: "perspective-quadratic-frontier", domain: domain,
        evaluate: { u, v in Vector3(u, v, 3 + 0.1 * (u * u + v * v)) },
        hessianOperatorNormUpperBound: { _ in 0.2 })
    let metric = PinholePixelMetric(focalLengthXPixels: 1_200, focalLengthYPixels: 1_000,
        minimumDepth: 3, maximumAbsoluteX: 1, maximumAbsoluteY: 1)
    guard let lipschitz = metric.jacobianFrobeniusUpperBound() else {
        Issue.record("perspective envelope did not produce a finite Jacobian bound")
        return
    }
    let strategies = ["uniform", "quadtree", "nvb"]

    func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15
    }

    func measure(_ strategy: String, worldTolerance: Double,
                 uniformN: Int) -> (MeshSnapshot, Double) {
        let snapshot: MeshSnapshot
        var sampleMilliseconds = 0.0
        switch strategy {
        case "uniform":
            let request = Request(subdivisionsPerAxis: uniformN)
            let start = ContinuousClock.now
            let result = SurfaceGridSampler.sample(surface, request: request)
            sampleMilliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                hessianCalls: result.hessianBoundCount, refinements: 0, closureSplits: 0,
                maximumNeighborDifference: 0, coverage: result.coveredParameterAreaFraction,
                unresolved: result.unresolvedCellCount, maximumBound: result.maximumCoveredCellErrorBound,
                validation: result.meshValidation)
        case "quadtree":
            let request = AdaptiveQuadtreeRequest(positionTolerance: worldTolerance,
                maximumDepth: 12, maximumLeaves: 200_000, maximumEvaluations: 1_000_000)
            let start = ContinuousClock.now
            let result = AdaptiveQuadtreeSampler.sample(surface, request: request)
            sampleMilliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                hessianCalls: result.hessianBoundCount, refinements: result.refinementCount,
                closureSplits: result.closureSplitCount,
                maximumNeighborDifference: result.maximumNeighborLevelDifference,
                coverage: result.coverageFraction,
                unresolved: result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count,
                maximumBound: result.maximumCoveredCellErrorBound, validation: result.meshValidation)
        default:
            let request = NVBRequest(positionTolerance: worldTolerance,
                maximumDepth: 12, maximumTriangles: 200_000, maximumEvaluations: 1_000_000)
            let start = ContinuousClock.now
            let result = NVBAdaptiveSampler.sample(surface, request: request)
            sampleMilliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                hessianCalls: result.hessianBoundCount, refinements: result.refinementCount,
                closureSplits: result.closureSplitCount,
                maximumNeighborDifference: result.maximumNeighborLevelDifference,
                coverage: result.coverageFraction,
                unresolved: result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count,
                maximumBound: result.maximumCoveredCellErrorBound, validation: result.meshValidation)
        }
        return (snapshot, sampleMilliseconds)
    }

    print("PERSPECTIVE_PIXEL_FRONTIER L=\(lipschitz) camera=z>=3,|x|<=1,|y|<=1 focal_px=1200/1000")
    print("PERSPECTIVE_PIXEL_ROW epsilon_px,strategy,uniform_n,vertices,triangles,evaluations,hessian_calls,refinements,closure_splits,max_neighbor_level,coverage,unresolved,world_bound,pixel_bound,pixel_scan,t_junctions,invalid,degenerate,nonmanifold,inconsistent_edges,median_ms,p95_ms")
    for pixelTolerance in [0.5, 0.25, 0.1] {
        guard let worldTolerance = metric.worldTolerance(forPixelTolerance: pixelTolerance) else {
            Issue.record("pixel tolerance did not convert to a finite world tolerance")
            continue
        }
        let uniformN = max(1, Int(ceil(sqrt(0.2 * 8 / (6 * worldTolerance)))))
        var outputs: [MeshSnapshot] = []
        var times = Array(repeating: [Double](), count: strategies.count)
        for strategy in strategies {
            for _ in 0..<3 { _ = measure(strategy, worldTolerance: worldTolerance, uniformN: uniformN) }
            outputs.append(measure(strategy, worldTolerance: worldTolerance, uniformN: uniformN).0)
        }
        for repetition in 0..<31 {
            let order = repetition.isMultiple(of: 2)
                ? Array(strategies.indices) : Array(strategies.indices.reversed())
            for index in order {
                let measured = measure(strategies[index], worldTolerance: worldTolerance, uniformN: uniformN)
                #expect(measured.0.vertices == outputs[index].vertices)
                #expect(measured.0.triangles == outputs[index].triangles)
                #expect(measured.0.evaluations == outputs[index].evaluations)
                times[index].append(measured.1)
            }
        }
        for (index, strategy) in strategies.enumerated() {
            let mesh = outputs[index]
            let sorted = times[index].sorted()
            let tJunctions = countTJunctions(vertices: mesh.vertices,
                triangles: mesh.triangles, domain: domain)
            let pixelBound = lipschitz * (mesh.maximumBound ?? .infinity)
            let pixelScan = sampledProjectedError(surface: surface, vertices: mesh.vertices,
                triangles: mesh.triangles, metric: metric)
            #expect(mesh.status == "completed")
            #expect(mesh.coverage >= 1 - 1e-12)
            #expect(mesh.unresolved == 0)
            #expect(mesh.maximumNeighborDifference <= 1)
            #expect((mesh.maximumBound ?? .infinity) <= worldTolerance)
            #expect(pixelBound <= pixelTolerance)
            #expect(mesh.validation.isLocallyConsistent)
            #expect(tJunctions == 0)
            #expect(pixelScan <= pixelBound * (1 + 1e-10))
            print("PERSPECTIVE_PIXEL_ROW \(pixelTolerance),\(strategy),\(uniformN),\(mesh.vertices.count),\(mesh.triangles.count),\(mesh.evaluations),\(mesh.hessianCalls),\(mesh.refinements),\(mesh.closureSplits),\(mesh.maximumNeighborDifference),\(mesh.coverage),\(mesh.unresolved),\(mesh.maximumBound ?? .infinity),\(pixelBound),\(pixelScan),\(tJunctions),\(mesh.validation.invalidIndexCount),\(mesh.validation.degenerateTriangleCount),\(mesh.validation.nonManifoldEdgeCount),\(mesh.validation.inconsistentInteriorEdgeCount),\(sorted[15]),\(sorted[29])")
            print("PERSPECTIVE_PIXEL_RAW epsilon_px=\(pixelTolerance) strategy=\(strategy) wall_ms=\(times[index].map(String.init(describing:)).joined(separator: ";"))")
        }
    }
}

@Test func printsPerspectivePixelSphereHoldout() {
    struct MeshSnapshot {
        let status: String
        let vertices: [MeshVertex]
        let triangles: [Triangle]
        let evaluations: Int
        let refinements: Int
        let closureSplits: Int
        let maximumNeighborDifference: Int
        let coverage: Double
        let unresolved: Int
        let maximumBound: Double?
        let validation: MeshValidation
    }

    let halfPiQuarter = Double.pi / 4
    let side = Double.pi / 2
    let domain = Rectangle2D(u: -halfPiQuarter...halfPiQuarter,
                              v: -halfPiQuarter...halfPiQuarter)
    let surface = SurfaceDefinition(name: "perspective-offset-sphere-holdout", domain: domain,
        evaluate: { u, v in
            let cosU = cos(u)
            return Vector3(cosU * cos(v), cosU * sin(v), 4 + sin(u))
        },
        // For p=(a,b), q=(c,d), each pure second derivative has norm <=1
        // and the mixed derivative has norm <=1. Thus
        // ||D²S[p,q]|| <= (|a|+|b|)(|c|+|d|) <= 2||p||||q||.
        hessianOperatorNormUpperBound: { _ in 2 })
    let metric = PinholePixelMetric(focalLengthXPixels: 1_200, focalLengthYPixels: 1_000,
        minimumDepth: 3.29, maximumAbsoluteX: 1, maximumAbsoluteY: 1)
    guard let lipschitz = metric.jacobianFrobeniusUpperBound(),
          let worldTolerance = metric.worldTolerance(forPixelTolerance: 0.25) else {
        Issue.record("sphere holdout projection envelope did not produce a finite bound")
        return
    }
    let uniformN = max(1, Int(ceil(sqrt(2 * 2 * side * side / (6 * worldTolerance)))))
    let strategies = ["uniform", "quadtree", "nvb"]

    func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15
    }
    func measure(_ strategy: String) -> (MeshSnapshot, Double) {
        let snapshot: MeshSnapshot
        let milliseconds: Double
        switch strategy {
        case "uniform":
            let request = Request(subdivisionsPerAxis: uniformN)
            let start = ContinuousClock.now
            let result = SurfaceGridSampler.sample(surface, request: request)
            milliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                refinements: 0, closureSplits: 0, maximumNeighborDifference: 0,
                coverage: result.coveredParameterAreaFraction, unresolved: result.unresolvedCellCount,
                maximumBound: result.maximumCoveredCellErrorBound, validation: result.meshValidation)
        case "quadtree":
            let request = AdaptiveQuadtreeRequest(positionTolerance: worldTolerance,
                maximumDepth: 12, maximumLeaves: 200_000, maximumEvaluations: 1_000_000)
            let start = ContinuousClock.now
            let result = AdaptiveQuadtreeSampler.sample(surface, request: request)
            milliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                refinements: result.refinementCount, closureSplits: result.closureSplitCount,
                maximumNeighborDifference: result.maximumNeighborLevelDifference,
                coverage: result.coverageFraction,
                unresolved: result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count,
                maximumBound: result.maximumCoveredCellErrorBound, validation: result.meshValidation)
        default:
            let request = NVBRequest(positionTolerance: worldTolerance,
                maximumDepth: 12, maximumTriangles: 200_000, maximumEvaluations: 1_000_000)
            let start = ContinuousClock.now
            let result = NVBAdaptiveSampler.sample(surface, request: request)
            milliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                refinements: result.refinementCount, closureSplits: result.closureSplitCount,
                maximumNeighborDifference: result.maximumNeighborLevelDifference,
                coverage: result.coverageFraction,
                unresolved: result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count,
                maximumBound: result.maximumCoveredCellErrorBound, validation: result.meshValidation)
        }
        return (snapshot, milliseconds)
    }

    print("PERSPECTIVE_SPHERE epsilon_px=0.25 L=\(lipschitz) epsilon_world=\(worldTolerance) uniform_n=\(uniformN)")
    print("PERSPECTIVE_SPHERE_ROW strategy,vertices,triangles,evaluations,refinements,closure_splits,max_neighbor_level,coverage,unresolved,world_bound,pixel_bound,pixel_scan,t_junctions,invalid,degenerate,nonmanifold,median_ms,p95_ms")
    var outputs: [MeshSnapshot] = []
    var times = Array(repeating: [Double](), count: strategies.count)
    for strategy in strategies {
        for _ in 0..<3 { _ = measure(strategy) }
        outputs.append(measure(strategy).0)
    }
    for repetition in 0..<21 {
        let order = repetition.isMultiple(of: 2)
            ? Array(strategies.indices) : Array(strategies.indices.reversed())
        for index in order {
            let measured = measure(strategies[index])
            #expect(measured.0.vertices == outputs[index].vertices)
            #expect(measured.0.triangles == outputs[index].triangles)
            #expect(measured.0.evaluations == outputs[index].evaluations)
            times[index].append(measured.1)
        }
    }
    for (index, strategy) in strategies.enumerated() {
        let mesh = outputs[index]
        let sorted = times[index].sorted()
        let tJunctions = countTJunctions(vertices: mesh.vertices,
            triangles: mesh.triangles, domain: domain)
        let pixelBound = lipschitz * (mesh.maximumBound ?? .infinity)
        let pixelScan = sampledProjectedError(surface: surface, vertices: mesh.vertices,
            triangles: mesh.triangles, metric: metric)
        #expect(mesh.status == "completed")
        #expect(mesh.coverage >= 1 - 1e-12)
        #expect(mesh.unresolved == 0)
        #expect(mesh.maximumNeighborDifference <= 1)
        #expect((mesh.maximumBound ?? .infinity) <= worldTolerance)
        #expect(pixelBound <= 0.25)
        #expect(mesh.validation.isLocallyConsistent)
        #expect(tJunctions == 0)
        #expect(pixelScan <= pixelBound * (1 + 1e-10))
        print("PERSPECTIVE_SPHERE_ROW \(strategy),\(mesh.vertices.count),\(mesh.triangles.count),\(mesh.evaluations),\(mesh.refinements),\(mesh.closureSplits),\(mesh.maximumNeighborDifference),\(mesh.coverage),\(mesh.unresolved),\(mesh.maximumBound ?? .infinity),\(pixelBound),\(pixelScan),\(tJunctions),\(mesh.validation.invalidIndexCount),\(mesh.validation.degenerateTriangleCount),\(mesh.validation.nonManifoldEdgeCount),\(sorted[10]),\(sorted[19])")
        print("PERSPECTIVE_SPHERE_RAW strategy=\(strategy) wall_ms=\(times[index].map(String.init(describing:)).joined(separator: ";"))")
    }
}

@Test func printsPerspectivePixelSphereToleranceFrontier() {
    struct MeshSnapshot {
        let status: String
        let vertices: [MeshVertex]
        let triangles: [Triangle]
        let evaluations: Int
        let refinements: Int
        let closureSplits: Int
        let maximumNeighborDifference: Int
        let coverage: Double
        let unresolved: Int
        let maximumBound: Double?
        let validation: MeshValidation
    }

    let halfPiQuarter = Double.pi / 4
    let side = Double.pi / 2
    let domain = Rectangle2D(u: -halfPiQuarter...halfPiQuarter,
                              v: -halfPiQuarter...halfPiQuarter)
    let surface = SurfaceDefinition(name: "perspective-offset-sphere-tolerance-frontier", domain: domain,
        evaluate: { u, v in
            let cosU = cos(u)
            return Vector3(cosU * cos(v), cosU * sin(v), 4 + sin(u))
        },
        hessianOperatorNormUpperBound: { _ in 2 })
    let metric = PinholePixelMetric(focalLengthXPixels: 1_200, focalLengthYPixels: 1_000,
        minimumDepth: 3.29, maximumAbsoluteX: 1, maximumAbsoluteY: 1)
    guard let lipschitz = metric.jacobianFrobeniusUpperBound() else {
        Issue.record("sphere tolerance frontier projection envelope was not finite")
        return
    }
    let strategies = ["uniform", "quadtree", "nvb"]

    func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15
    }
    func measure(_ strategy: String, worldTolerance: Double,
                 uniformN: Int) -> (MeshSnapshot, Double) {
        let snapshot: MeshSnapshot
        let milliseconds: Double
        switch strategy {
        case "uniform":
            let request = Request(subdivisionsPerAxis: uniformN)
            let start = ContinuousClock.now
            let result = SurfaceGridSampler.sample(surface, request: request)
            milliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                refinements: 0, closureSplits: 0, maximumNeighborDifference: 0,
                coverage: result.coveredParameterAreaFraction, unresolved: result.unresolvedCellCount,
                maximumBound: result.maximumCoveredCellErrorBound, validation: result.meshValidation)
        case "quadtree":
            let request = AdaptiveQuadtreeRequest(positionTolerance: worldTolerance,
                maximumDepth: 20, maximumLeaves: 200_000, maximumEvaluations: 1_000_000)
            let start = ContinuousClock.now
            let result = AdaptiveQuadtreeSampler.sample(surface, request: request)
            milliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                refinements: result.refinementCount, closureSplits: result.closureSplitCount,
                maximumNeighborDifference: result.maximumNeighborLevelDifference,
                coverage: result.coverageFraction,
                unresolved: result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count,
                maximumBound: result.maximumCoveredCellErrorBound, validation: result.meshValidation)
        default:
            let request = NVBRequest(positionTolerance: worldTolerance,
                maximumDepth: 20, maximumTriangles: 200_000, maximumEvaluations: 1_000_000)
            let start = ContinuousClock.now
            let result = NVBAdaptiveSampler.sample(surface, request: request)
            milliseconds = elapsedMilliseconds(since: start)
            snapshot = MeshSnapshot(status: "\(result.status)", vertices: result.vertices,
                triangles: result.triangles, evaluations: result.evaluationCount,
                refinements: result.refinementCount, closureSplits: result.closureSplitCount,
                maximumNeighborDifference: result.maximumNeighborLevelDifference,
                coverage: result.coverageFraction,
                unresolved: result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count,
                maximumBound: result.maximumCoveredCellErrorBound, validation: result.meshValidation)
        }
        return (snapshot, milliseconds)
    }

    print("PERSPECTIVE_SPHERE_FRONTIER L=\(lipschitz) domain_side=\(side) hessian_M=2 camera=z>=3.29,|x|<=1,|y|<=1 focal_px=1200/1000")
    print("PERSPECTIVE_SPHERE_ROW epsilon_px,strategy,status,uniform_n,vertices,triangles,evaluations,refinements,closure_splits,max_neighbor_level,coverage,unresolved,world_bound,pixel_bound,pixel_scan,t_junctions,invalid,degenerate,nonmanifold,median_ms,p95_ms")
    for pixelTolerance in [0.5, 0.25, 0.1] {
        guard let worldTolerance = metric.worldTolerance(forPixelTolerance: pixelTolerance) else {
            Issue.record("sphere pixel tolerance did not convert to a finite world tolerance")
            continue
        }
        let uniformN = max(1, Int(ceil(sqrt(2 * 2 * side * side / (6 * worldTolerance)))))
        var outputs: [MeshSnapshot] = []
        var times = Array(repeating: [Double](), count: strategies.count)
        for strategy in strategies {
            for _ in 0..<3 { _ = measure(strategy, worldTolerance: worldTolerance, uniformN: uniformN) }
            outputs.append(measure(strategy, worldTolerance: worldTolerance, uniformN: uniformN).0)
        }
        for repetition in 0..<31 {
            let order = repetition.isMultiple(of: 2)
                ? Array(strategies.indices) : Array(strategies.indices.reversed())
            for index in order {
                let measured = measure(strategies[index], worldTolerance: worldTolerance, uniformN: uniformN)
                #expect(measured.0.vertices == outputs[index].vertices)
                #expect(measured.0.triangles == outputs[index].triangles)
                #expect(measured.0.evaluations == outputs[index].evaluations)
                times[index].append(measured.1)
            }
        }
        for (index, strategy) in strategies.enumerated() {
            let mesh = outputs[index]
            let sorted = times[index].sorted()
            let tJunctions = countTJunctions(vertices: mesh.vertices,
                triangles: mesh.triangles, domain: domain)
            let pixelBound = lipschitz * (mesh.maximumBound ?? .infinity)
            let pixelScan = sampledProjectedError(surface: surface, vertices: mesh.vertices,
                triangles: mesh.triangles, metric: metric)
            #expect(mesh.status == "completed")
            #expect(mesh.coverage >= 1 - 1e-12)
            #expect(mesh.unresolved == 0)
            #expect(mesh.maximumNeighborDifference <= 1)
            #expect((mesh.maximumBound ?? .infinity) <= worldTolerance)
            #expect(pixelBound <= pixelTolerance)
            #expect(mesh.validation.isLocallyConsistent)
            #expect(tJunctions == 0)
            #expect(pixelScan <= pixelBound * (1 + 1e-10))
            print("PERSPECTIVE_SPHERE_ROW \(pixelTolerance),\(strategy),\(mesh.status),\(uniformN),\(mesh.vertices.count),\(mesh.triangles.count),\(mesh.evaluations),\(mesh.refinements),\(mesh.closureSplits),\(mesh.maximumNeighborDifference),\(mesh.coverage),\(mesh.unresolved),\(mesh.maximumBound ?? .infinity),\(pixelBound),\(pixelScan),\(tJunctions),\(mesh.validation.invalidIndexCount),\(mesh.validation.degenerateTriangleCount),\(mesh.validation.nonManifoldEdgeCount),\(sorted[15]),\(sorted[29])")
            print("PERSPECTIVE_SPHERE_RAW epsilon_px=\(pixelTolerance) strategy=\(strategy) wall_ms=\(times[index].map(String.init(describing:)).joined(separator: ";"))")
        }
    }
}

@Test func printsSphereFacetNormalBoundHoldout() {
    struct Mesh {
        let vertices: [MeshVertex]
        let triangles: [Triangle]
        let status: String
        let coverage: Double
        let unresolved: Int
        let refinements: Int
        let closureSplits: Int
    }
    let boundM = 2.0
    let sigma = sqrt(0.5).nextDown.nextDown
    let side = Double.pi / 2
    let domain = Rectangle2D(u: -Double.pi / 4...Double.pi / 4,
                              v: -Double.pi / 4...Double.pi / 4)
    let surface = SurfaceDefinition(name: "sphere-facet-normal-bound-holdout", domain: domain,
        evaluate: { u, v in
            let cosU = cos(u)
            return Vector3(cosU * cos(v), cosU * sin(v), 4 + sin(u))
        },
        hessianOperatorNormUpperBound: { _ in boundM })
    let pixelMetric = PinholePixelMetric(focalLengthXPixels: 1_200, focalLengthYPixels: 1_000,
        minimumDepth: 3.29, maximumAbsoluteX: 1, maximumAbsoluteY: 1)
    guard let pixelLipschitz = pixelMetric.jacobianFrobeniusUpperBound() else {
        Issue.record("sphere normal holdout camera envelope was not finite")
        return
    }
    func sample(_ strategy: String, epsilon: Double) -> Mesh {
        switch strategy {
        case "uniform":
            let n = max(1, Int(ceil(sqrt(boundM * 2 * side * side / (6 * epsilon)))))
            let result = SurfaceGridSampler.sample(surface, request: Request(subdivisionsPerAxis: n))
            return Mesh(vertices: result.vertices, triangles: result.triangles,
                status: "\(result.status)", coverage: result.coveredParameterAreaFraction,
                unresolved: result.unresolvedCellCount, refinements: 0, closureSplits: 0)
        case "quadtree":
            let result = AdaptiveQuadtreeSampler.sample(surface, request: AdaptiveQuadtreeRequest(
                positionTolerance: epsilon, maximumDepth: 20, maximumLeaves: 200_000,
                maximumEvaluations: 1_000_000))
            return Mesh(vertices: result.vertices, triangles: result.triangles,
                status: "\(result.status)", coverage: result.coverageFraction,
                unresolved: result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count,
                refinements: result.refinementCount, closureSplits: result.closureSplitCount)
        default:
            let result = NVBAdaptiveSampler.sample(surface, request: NVBRequest(
                positionTolerance: epsilon, maximumDepth: 20, maximumTriangles: 200_000,
                maximumEvaluations: 1_000_000))
            return Mesh(vertices: result.vertices, triangles: result.triangles,
                status: "\(result.status)", coverage: result.coverageFraction,
                unresolved: result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count,
                refinements: result.refinementCount, closureSplits: result.closureSplitCount)
        }
    }
    func norm(_ value: Vector3) -> Double { hypot(hypot(value.x, value.y), value.z) }
    func cross(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
    func subtract(_ a: Vector3, _ b: Vector3) -> Vector3 {
        Vector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }
    func unit(_ value: Vector3) -> Vector3 {
        let length = norm(value)
        return Vector3(value.x / length, value.y / length, value.z / length)
    }

    print("SPHERE_NORMAL_FRONTIER assumptions=vector_Hessian_M2,J_norm_le_1,sigma_min_ge_\(sigma),induced_orientation=-outward,pixel_L=\(pixelLipschitz)")
    print("SPHERE_NORMAL_ROW epsilon_px,epsilon_world,strategy,triangles,certified_triangles,unknown_triangles,max_conditional_angle_rad,max_scan_angle_rad,reversed_samples,coverage,refinements,closure_splits")
    for pixelTolerance in [0.5, 0.25, 0.1] {
        let epsilon = pixelTolerance / pixelLipschitz
        for strategy in ["uniform", "quadtree", "nvb"] {
            let mesh = sample(strategy, epsilon: epsilon)
            var certified = 0
            var unknown = 0
            var maximumBound = 0.0
            var maximumScan = 0.0
            var reversed = 0
            for triangle in mesh.triangles {
                let a = mesh.vertices[triangle.a], b = mesh.vertices[triangle.b], c = mesh.vertices[triangle.c]
                let p0 = (u: a.parameter.u, v: a.parameter.v)
                let p1 = (u: b.parameter.u, v: b.parameter.v)
                let p2 = (u: c.parameter.u, v: c.parameter.v)
                let determinant = (p1.u - p0.u) * (p2.v - p0.v)
                    - (p1.v - p0.v) * (p2.u - p0.u)
                let ccwP1 = determinant > 0 ? p1 : p2
                let ccwP2 = determinant > 0 ? p2 : p1
                guard let angleBound = NormalAngleBound.angle(at: p0, ccwP1, ccwP2,
                    hessianNormUpperBound: boundM, jacobianNormUpperBound: 1,
                    minimumSingularValueLowerBound: sigma) else {
                    unknown += 1
                    continue
                }
                certified += 1
                maximumBound = max(maximumBound, angleBound)
                let orientedFacet = unit(cross(subtract(b.position, a.position), subtract(c.position, a.position)))
                let inducedFacet = determinant > 0 ? orientedFacet : Vector3(-orientedFacet.x, -orientedFacet.y, -orientedFacet.z)
                for i in 0...4 {
                    for j in 0...(4 - i) {
                        let alpha = Double(i) / 4
                        let beta = Double(j) / 4
                        let gamma = 1 - alpha - beta
                        let u = alpha * p0.u + beta * p1.u + gamma * p2.u
                        let v = alpha * p0.v + beta * p1.v + gamma * p2.v
                        let exact = unit(Vector3(-cos(u) * cos(v), -cos(u) * sin(v), -sin(u)))
                        let cosine = inducedFacet.x * exact.x + inducedFacet.y * exact.y + inducedFacet.z * exact.z
                        if cosine <= 0 { reversed += 1 }
                        maximumScan = max(maximumScan, atan2(norm(cross(inducedFacet, exact)), cosine))
                    }
                }
            }
            #expect(mesh.status == "completed")
            #expect(mesh.coverage >= 1 - 1e-12)
            #expect(mesh.unresolved == 0)
            #expect(certified == mesh.triangles.count)
            #expect(unknown == 0)
            #expect(reversed == 0)
            #expect(maximumScan <= maximumBound + 2e-9)
            print("SPHERE_NORMAL_ROW \(pixelTolerance),\(epsilon),\(strategy),\(mesh.triangles.count),\(certified),\(unknown),\(maximumBound),\(maximumScan),\(reversed),\(mesh.coverage),\(mesh.refinements),\(mesh.closureSplits)")
        }
    }
}

private func sampledAdaptiveError(surface: SurfaceDefinition, result: AdaptiveQuadtreeResult) -> Double {
    var maximum = 0.0
    for triangle in result.triangles {
        let a = result.vertices[triangle.a], b = result.vertices[triangle.b], c = result.vertices[triangle.c]
        for i in 0...8 {
            for j in 0...(8 - i) {
                let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                guard let exact = surface.evaluate(u, v) else { continue }
                let interpolated = Vector3(alpha * a.position.x + beta * b.position.x + gamma * c.position.x,
                                           alpha * a.position.y + beta * b.position.y + gamma * c.position.y,
                                           alpha * a.position.z + beta * b.position.z + gamma * c.position.z)
                maximum = max(maximum, hypot(hypot(exact.x - interpolated.x, exact.y - interpolated.y), exact.z - interpolated.z))
            }
        }
    }
    return maximum
}

private func sampledProjectedGridError(
    surface: SurfaceDefinition,
    result: Result,
    metric: PinholePixelMetric
) -> Double {
    sampledProjectedError(surface: surface, vertices: result.vertices,
        triangles: result.triangles, metric: metric)
}

private func sampledProjectedError(
    surface: SurfaceDefinition,
    vertices: [MeshVertex],
    triangles: [Triangle],
    metric: PinholePixelMetric
) -> Double {
    var maximum = 0.0
    for triangle in triangles {
        let a = vertices[triangle.a], b = vertices[triangle.b], c = vertices[triangle.c]
        for i in 0...8 {
            for j in 0...(8 - i) {
                let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                guard let exact = surface.evaluate(u, v),
                      let exactPixel = metric.project(exact) else { continue }
                let interpolated = Vector3(alpha * a.position.x + beta * b.position.x + gamma * c.position.x,
                                           alpha * a.position.y + beta * b.position.y + gamma * c.position.y,
                                           alpha * a.position.z + beta * b.position.z + gamma * c.position.z)
                guard let interpolatedPixel = metric.project(interpolated) else { continue }
                maximum = max(maximum,
                    hypot(exactPixel.x - interpolatedPixel.x, exactPixel.y - interpolatedPixel.y))
            }
        }
    }
    return maximum
}

private func countTJunctions(_ result: AdaptiveQuadtreeResult) -> Int {
    countTJunctions(vertices: result.vertices, triangles: result.triangles,
                    domain: Rectangle2D(u: -1...1, v: -1...1))
}

private func emittedParameterAreaFraction(
    vertices: [MeshVertex], triangles: [Triangle], domain: Rectangle2D
) -> Double {
    let emittedArea = triangles.reduce(0.0) { sum, triangle in
        let a = vertices[triangle.a].parameter
        let b = vertices[triangle.b].parameter
        let c = vertices[triangle.c].parameter
        return sum + abs((b.u - a.u) * (c.v - a.v) - (b.v - a.v) * (c.u - a.u)) / 2
    }
    return emittedArea / domain.area
}

private func countTJunctions(vertices: [MeshVertex], triangles: [Triangle], domain: Rectangle2D) -> Int {
    func grid(_ value: Double, range: ClosedRange<Double>) -> Int {
        Int(((value - range.lowerBound) / (range.upperBound - range.lowerBound) * 1024).rounded())
    }
    let points = vertices.map {
        (grid($0.parameter.u, range: domain.u), grid($0.parameter.v, range: domain.v))
    }
    var count = 0
    for triangle in triangles {
        let ids = [triangle.a, triangle.b, triangle.c]
        for edgeIndex in 0..<3 {
            let a = points[ids[edgeIndex]]
            let b = points[ids[(edgeIndex + 1) % 3]]
            let dx = b.0 - a.0, dy = b.1 - a.1
            let lengthSquared = dx * dx + dy * dy
            guard lengthSquared > 1 else { continue }
            if points.enumerated().contains(where: { index, p in
                guard index != ids[edgeIndex] && index != ids[(edgeIndex + 1) % 3] else { return false }
                let px = p.0 - a.0, py = p.1 - a.1
                return dx * py - dy * px == 0 && px * dx + py * dy > 0 && px * dx + py * dy < lengthSquared
            }) {
                count += 1
            }
        }
    }
    return count
}

private func maximumNeighborLevelDifference(_ result: AdaptiveQuadtreeResult) -> Int {
    func grid(_ value: Double) -> Int { Int(((value + 1) * 1024).rounded()) }
    var maximum = 0
    for left in result.cells.indices {
        for right in result.cells.indices where right > left {
            let a = result.cells[left], b = result.cells[right]
            let ax0 = grid(a.cell.u.lowerBound), ax1 = grid(a.cell.u.upperBound)
            let ay0 = grid(a.cell.v.lowerBound), ay1 = grid(a.cell.v.upperBound)
            let bx0 = grid(b.cell.u.lowerBound), bx1 = grid(b.cell.u.upperBound)
            let by0 = grid(b.cell.v.lowerBound), by1 = grid(b.cell.v.upperBound)
            let vertical = (ax1 == bx0 || bx1 == ax0) && max(ay0, by0) < min(ay1, by1)
            let horizontal = (ay1 == by0 || by1 == ay0) && max(ax0, bx0) < min(ax1, bx1)
            if vertical || horizontal { maximum = max(maximum, abs(a.depth - b.depth)) }
        }
    }
    return maximum
}
