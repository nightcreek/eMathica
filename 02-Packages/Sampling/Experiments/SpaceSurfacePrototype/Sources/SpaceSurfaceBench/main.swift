import Foundation
import Darwin
import SpaceSurfacePrototype

let arguments = Array(CommandLine.arguments.dropFirst())
let selectedSurface = arguments.first(where: { Int($0) == nil })
let nValues = arguments.compactMap(Int.init)
let subdivisions = nValues.isEmpty ? [4, 8, 16, 32, 64, 128, 256] : nValues
let domain = Rectangle2D(u: -1...1, v: -1...1)
let surfaces: [SurfaceDefinition] = [
    SurfaceDefinition(name: "polynomial-parametric", domain: domain,
        evaluate: { u, v in Vector3(u * u - v, u + v * v, u * v) },
        hessianOperatorNormUpperBound: { _ in sqrt(10).nextUp }),
    SurfaceDefinition(name: "trigonometric-parametric", domain: domain,
        evaluate: { u, v in Vector3(sin(u), sin(v), sin(u + v)) },
        hessianOperatorNormUpperBound: { _ in sqrt(4 + 2 * sin(1) * sin(1)).nextUp }),
    SurfaceDefinition(name: "plane", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 }),
    SurfaceDefinition(name: "paraboloid", domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 1 }),
    SurfaceDefinition(name: "nonlinear-reparameterized",
        domain: Rectangle2D(u: -0.5...0.5, v: -0.5...0.5),
        evaluate: { u, v in
            let x = sin(u), y = sin(v)
            return Vector3(x, y, 0.5 * (x * x + y * y))
        },
        hessianOperatorNormUpperBound: { _ in 1 }),
    SurfaceDefinition(name: "saddle", domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u - v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 1 }),
    SurfaceDefinition(name: "high-curvature", domain: domain,
        evaluate: { u, v in Vector3(u, v, 20 * (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 20 }),
    SurfaceDefinition(name: "localized-curvature", domain: domain,
        evaluate: { u, v in
            let a = exp(-80 * (u * u + v * v))
            return Vector3(u, v, a)
        },
        hessianOperatorNormUpperBound: { cell in
            // On the benchmark domain, each second derivative entry is bounded
            // by 160 + 25,600 * 2/80; the Frobenius envelope is conservative.
            let component = 160.0 + 25_600 * (2.0 / 80.0)
            return sqrt(3) * component
        }),
    SurfaceDefinition(name: "excluded-right-half", domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 1 },
        selection: { $0.u.lowerBound >= 0 ? .exclude : .include }),
    SurfaceDefinition(name: "undefined-right-half", domain: domain,
        evaluate: { u, v in u >= 0 ? nil : Vector3(u, v, (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in 1 }),
    SurfaceDefinition(name: "rank-drop-edge", domain: domain,
        evaluate: { u, v in Vector3(u, u * v, 0) },
        hessianOperatorNormUpperBound: { _ in 1 }),
]
let selectedSurfaces = surfaces.filter { selectedSurface == nil || $0.name == selectedSurface }

func processCPUSeconds() -> Double {
    var clock = timespec()
    _ = clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &clock)
    return Double(clock.tv_sec) + Double(clock.tv_nsec) / 1e9
}

func processPeakRSSBytes() -> Int64? {
    var usage = rusage()
    guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
    // Darwin reports ru_maxrss in bytes.
    return Int64(usage.ru_maxrss)
}

func scanError(surface: SurfaceDefinition, result: Result) -> (error: Double, evaluations: Int) {
    var maximum = 0.0
    var count = 0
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
                count += 1
                guard let exact = surface.evaluate(u, v) else { continue }
                let interpolated = Vector3(
                    alpha * a.position.x + beta * b.position.x + gamma * c.position.x,
                    alpha * a.position.y + beta * b.position.y + gamma * c.position.y,
                    alpha * a.position.z + beta * b.position.z + gamma * c.position.z
                )
                let error = hypot(hypot(exact.x - interpolated.x, exact.y - interpolated.y), exact.z - interpolated.z)
                maximum = max(maximum, error)
            }
        }
    }
    return (maximum, count)
}

func normalized(_ vector: Vector3) -> Vector3? {
    let length = hypot(hypot(vector.x, vector.y), vector.z)
    guard length.isFinite, length > 0 else { return nil }
    return Vector3(vector.x / length, vector.y / length, vector.z / length)
}

func cross(_ lhs: Vector3, _ rhs: Vector3) -> Vector3 {
    Vector3(lhs.y * rhs.z - lhs.z * rhs.y,
            lhs.z * rhs.x - lhs.x * rhs.z,
            lhs.x * rhs.y - lhs.y * rhs.x)
}

func scanNormalAngle(vertices: [MeshVertex], triangles: [Triangle],
                     exactNormal: @Sendable (Double, Double) -> Vector3?) -> (maximumAngle: Double, samples: Int) {
    var maximumAngle = 0.0
    var samples = 0
    for triangle in triangles {
        let a = vertices[triangle.a], b = vertices[triangle.b], c = vertices[triangle.c]
        let ab = Vector3(b.position.x - a.position.x, b.position.y - a.position.y, b.position.z - a.position.z)
        let ac = Vector3(c.position.x - a.position.x, c.position.y - a.position.y, c.position.z - a.position.z)
        guard let meshNormal = normalized(cross(ab, ac)) else { continue }
        for i in 0...8 {
            for j in 0...(8 - i) {
                let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                guard let analyticNormal = exactNormal(u, v) else { continue }
                let dot = meshNormal.x * analyticNormal.x + meshNormal.y * analyticNormal.y + meshNormal.z * analyticNormal.z
                maximumAngle = max(maximumAngle, acos(min(1, max(-1, dot))))
                samples += 1
            }
        }
    }
    return (maximumAngle, samples)
}

func continuousNormalAngleBound(surface: SurfaceDefinition,
                                vertices: [MeshVertex], triangles: [Triangle],
                                eligible: Bool = true)
    -> (maximum: Double?, certifiedTriangles: Int, unknownTriangles: Int) {
    guard eligible else {
        return (nil, 0, triangles.count)
    }
    var maximumBound = 0.0
    var certified = 0
    var unknown = 0
    for triangle in triangles {
        let points = [vertices[triangle.a].parameter, vertices[triangle.b].parameter,
                      vertices[triangle.c].parameter]
        let cell = ParameterCell(column: 0, row: 0,
            u: points.map(\.u).min()!...points.map(\.u).max()!,
            v: points.map(\.v).min()!...points.map(\.v).max()!)
        let angleBound: Double?
        if surface.name == "offset-anisotropic-gaussian" {
            angleBound = offsetGaussianGradientRangeAngleBound(
                points: points,
                positions: [vertices[triangle.a].position,
                            vertices[triangle.b].position,
                            vertices[triangle.c].position])
        } else if surface.name == "nonlinear-reparameterized" {
            let uMaximum = min(1, max(abs(cell.u.lowerBound), abs(cell.u.upperBound)))
            let vMaximum = min(1, max(abs(cell.v.lowerBound), abs(cell.v.upperBound)))
            let uTMaximum = uMaximum * uMaximum
            let vTMaximum = vMaximum * vMaximum
            // For t=sin²(u)≤u², g(t)=1−3t+4t² is convex, so its
            // maximum on [0,t_max] is at an endpoint.
            let mU = sqrt(max(1, 1 - 3 * uTMaximum + 4 * uTMaximum * uTMaximum))
            let mV = sqrt(max(1, 1 - 3 * vTMaximum + 4 * vTMaximum * vTMaximum))
            let sigma = min(1 - 0.5 * uMaximum * uMaximum,
                            1 - 0.5 * vMaximum * vMaximum)
            angleBound = NormalAngleBound.angle(at: points[0], points[1], points[2],
                hessianNormUpperBound: max(mU, mV),
                jacobianNormUpperBound: sqrt(2),
                minimumSingularValueLowerBound: sigma)
        } else if surface.name == "nonlinear-exponential-graph" {
            // On [-1,1]², ||D²S||<4.4, ||DS||₂<3.4 and σmin(DS)>.54.
            angleBound = NormalAngleBound.angle(at: points[0], points[1], points[2],
                hessianNormUpperBound: 4.4,
                jacobianNormUpperBound: 3.4,
                minimumSingularValueLowerBound: 0.54)
        } else if surface.name == "trigonometric-parametric" {
            // Use |sin x|≤min(1,|x|) for a local Hessian bound and
            // cos x≥1−x²/2 on |x|≤1 for a local singular-value bound.
            // Projection onto x/y gives σmin(DS)≥min(cos u,cos v), while
            // ||DS||₂≤||DS||F≤2 on the full domain.
            let uMaximum = max(abs(cell.u.lowerBound), abs(cell.u.upperBound))
            let vMaximum = max(abs(cell.v.lowerBound), abs(cell.v.upperBound))
            let hessianU = min(1, uMaximum)
            let hessianV = min(1, vMaximum)
            let hessianSum = min(1, (uMaximum + vMaximum).nextUp)
            let hessianUSquare = (hessianU * hessianU).nextUp
            let hessianVSquare = (hessianV * hessianV).nextUp
            let hessianSumSquare = (hessianSum * hessianSum).nextUp
            let mixedHessian = (4 * hessianSumSquare).nextUp
            let hessianPartial = (hessianUSquare + hessianVSquare).nextUp
            let hessianSquared = (hessianPartial + mixedHessian).nextUp
            let hessianBound = sqrt(hessianSquared).nextUp
            let uSquareUpper = (uMaximum * uMaximum).nextUp
            let vSquareUpper = (vMaximum * vMaximum).nextUp
            let uHalfSquareUpper = (0.5 * uSquareUpper).nextUp
            let vHalfSquareUpper = (0.5 * vSquareUpper).nextUp
            let uCosLower = (1 - uHalfSquareUpper).nextDown
            let vCosLower = (1 - vHalfSquareUpper).nextDown
            let sigmaLower = min(uCosLower, vCosLower)
            if uMaximum > 1 || vMaximum > 1 || !hessianBound.isFinite
                || !sigmaLower.isFinite || sigmaLower <= 0 {
                angleBound = nil
            } else {
                angleBound = NormalAngleBound.angle(at: points[0], points[1], points[2],
                    hessianNormUpperBound: hessianBound,
                    jacobianNormUpperBound: 2,
                    minimumSingularValueLowerBound: sigmaLower)
            }
        } else if let hessianBound = surface.hessianOperatorNormUpperBound(cell) {
            angleBound = NormalAngleBound.graphAngle(
                at: points[0], points[1], points[2],
                hessianNormUpperBound: hessianBound)
        } else {
            angleBound = nil
        }
        guard let angleBound else {
            unknown += 1
            continue
        }
        certified += 1
        maximumBound = max(maximumBound, angleBound)
    }
    return (unknown == 0 ? maximumBound : nil, certified, unknown)
}

/// Conditional graph-normal enclosure when the caller supplies sound slope
/// ranges over every triangle's parameter bounding rectangle.
func graphNormalAngleBound(
    vertices: [MeshVertex], triangles: [Triangle], eligible: Bool,
    gradientRange: (ClosedRange<Double>, ClosedRange<Double>) ->
        (u: ClosedRange<Double>, v: ClosedRange<Double>)?
) -> (maximum: Double?, certifiedTriangles: Int, unknownTriangles: Int) {
    guard eligible else { return (nil, 0, triangles.count) }
    var maximumBound = 0.0
    var certified = 0
    var unknown = 0
    for triangle in triangles {
        let a = vertices[triangle.a], b = vertices[triangle.b], c = vertices[triangle.c]
        let dx1 = b.position.x - a.position.x
        let dy1 = b.position.y - a.position.y
        let dx2 = c.position.x - a.position.x
        let dy2 = c.position.y - a.position.y
        let left = dx1 * dy2
        let right = dy1 * dx2
        let determinant = left - right
        let determinantScale = (abs(left) + abs(right)).nextUp
        let determinantError = (8 * Double.ulpOfOne * determinantScale).nextUp
        guard determinant.isFinite, determinantScale.isFinite,
              determinant > determinantError else {
            unknown += 1
            continue
        }

        let dz1 = b.position.z - a.position.z
        let dz2 = c.position.z - a.position.z
        let gradientX = (dz1 * dy2 - dy1 * dz2) / determinant
        let gradientY = (dx1 * dz2 - dz1 * dx2) / determinant
        guard gradientX.isFinite, gradientY.isFinite else {
            unknown += 1
            continue
        }
        let uLower = min(a.parameter.u, b.parameter.u, c.parameter.u)
        let uUpper = max(a.parameter.u, b.parameter.u, c.parameter.u)
        let vLower = min(a.parameter.v, b.parameter.v, c.parameter.v)
        let vUpper = max(a.parameter.v, b.parameter.v, c.parameter.v)
        guard let gradient = gradientRange(uLower...uUpper, vLower...vUpper) else {
            unknown += 1
            continue
        }
        guard let bound = NormalAngleBound.graphAngle(
            affineGradient: (u: gradientX, v: gradientY),
            enclosedSurfaceGradientU: gradient.u,
            enclosedSurfaceGradientV: gradient.v) else {
            unknown += 1
            continue
        }
        maximumBound = max(maximumBound, bound)
        certified += 1
    }
    return (unknown == 0 ? maximumBound : nil, certified, unknown)
}

func formulaSpecificGraphNormalAngleBound(
    fixtureName: String, vertices: [MeshVertex], triangles: [Triangle]
) -> (maximum: Double?, certifiedTriangles: Int, unknownTriangles: Int) {
    switch fixtureName {
    case "adaptive-nonlinear-reparameterized":
        return graphNormalAngleBound(vertices: vertices, triangles: triangles, eligible: true) { u, v in
            (u: sin(u.lowerBound).nextDown...sin(u.upperBound).nextUp,
             v: sin(v.lowerBound).nextDown...sin(v.upperBound).nextUp)
        }
    case "adaptive-nonlinear-exponential-graph":
        return graphNormalAngleBound(vertices: vertices, triangles: triangles, eligible: true) { u, v in
            let x = sin(u.lowerBound).nextDown...sin(u.upperBound).nextUp
            let y = sin(v.lowerBound).nextDown...sin(v.upperBound).nextUp
            return (u: exp(x.lowerBound).nextDown...exp(x.upperBound).nextUp,
                    v: (2 * y.lowerBound).nextDown...(2 * y.upperBound).nextUp)
        }
    default:
        return (nil, 0, triangles.count)
    }
}

/// Per-face parametric normal bound for the nonlinear exponential graph.
/// Bounds are formed over each triangle's parameter bounding rectangle instead
/// of using the single global constants used by continuousNormalAngleBound.
func locallyConditionedExponentialGraphNormalAngleBound(
    vertices: [MeshVertex], triangles: [Triangle], eligible: Bool
) -> (maximum: Double?, certifiedFaceMaximum: Double?, certifiedTriangles: Int, unknownTriangles: Int) {
    guard eligible else { return (nil, nil, 0, triangles.count) }
    var maximumBound = 0.0
    var certified = 0
    var unknown = 0
    for triangle in triangles {
        let points = [vertices[triangle.a].parameter,
                      vertices[triangle.b].parameter,
                      vertices[triangle.c].parameter]
        let u = points.map(\.u).min()!...points.map(\.u).max()!
        let v = points.map(\.v).min()!...points.map(\.v).max()!
        let sU = sin(u.lowerBound).nextDown...sin(u.upperBound).nextUp
        let sV = sin(v.lowerBound).nextDown...sin(v.upperBound).nextUp
        let maxAbs = { (range: ClosedRange<Double>) in
            max(abs(range.lowerBound), abs(range.upperBound))
        }
        let uMaxAbs = maxAbs(u), vMaxAbs = maxAbs(v)
        let uCosLower = cos(uMaxAbs).nextDown
        let vCosLower = cos(vMaxAbs).nextDown
        let uCosUpper = (u.contains(0) ? 1 : max(cos(u.lowerBound), cos(u.upperBound))).nextUp
        let vCosUpper = (v.contains(0) ? 1 : max(cos(v.lowerBound), cos(v.upperBound))).nextUp

        // q(s)=1-s²-s is concave; extrema are at endpoints or its vertex -1/2.
        let q0 = 1 - sU.lowerBound * sU.lowerBound - sU.lowerBound
        let q1 = 1 - sU.upperBound * sU.upperBound - sU.upperBound
        let qMaximum = sU.contains(-0.5) ? max(q0, q1, 1.25) : max(q0, q1)
        let qMinimum = min(q0, q1)
        let qAbsMaximum = max(abs(qMinimum), abs(qMaximum)).nextUp
        let suuZ = exp(sU.upperBound).nextUp * qAbsMaximum
        let suuNorm = sqrt(maxAbs(sU) * maxAbs(sU) + suuZ * suuZ).nextUp

        // cos(2v)=1-2 sin²(v); its interval extrema occur at endpoints or 0.
        let c20 = 1 - 2 * sV.lowerBound * sV.lowerBound
        let c21 = 1 - 2 * sV.upperBound * sV.upperBound
        let c2Maximum = sV.contains(0) ? max(c20, c21, 1) : max(c20, c21)
        let c2Minimum = min(c20, c21)
        let c2AbsMaximum = max(abs(c2Minimum), abs(c2Maximum)).nextUp
        let svvNorm = sqrt(maxAbs(sV) * maxAbs(sV) + 4 * c2AbsMaximum * c2AbsMaximum).nextUp
        let hessianUpper = max(suuNorm, svvNorm).nextUp

        let suUpper = uCosUpper * sqrt(1 + exp(2 * sU.upperBound).nextUp).nextUp
        let svUpper = vCosUpper * sqrt(1 + 4 * maxAbs(sV) * maxAbs(sV)).nextUp
        let jacobianUpper = sqrt(suUpper * suUpper + svUpper * svUpper).nextUp
        let sigmaLower = min(uCosLower, vCosLower).nextDown
        guard hessianUpper.isFinite, jacobianUpper.isFinite,
              sigmaLower.isFinite, sigmaLower > 0 else {
            unknown += 1
            continue
        }
        guard let bound = NormalAngleBound.angle(at: points[0], points[1], points[2],
            hessianNormUpperBound: hessianUpper,
            jacobianNormUpperBound: jacobianUpper,
            minimumSingularValueLowerBound: sigmaLower) else {
            unknown += 1
            continue
        }
        maximumBound = max(maximumBound, bound)
        certified += 1
    }
    return (unknown == 0 ? maximumBound : nil, certified > 0 ? maximumBound : nil, certified, unknown)
}

func offsetGaussianGradientRangeAngleBound(
    points: [(u: Double, v: Double)], positions: [Vector3]
) -> Double? {
    guard points.count == 3, positions.count == 3 else { return nil }
    let centerU = 0.23, centerV = -0.17
    let scaleU = 50.0, scaleV = 120.0

    func signedDerivativeRange(_ range: ClosedRange<Double>, scale: Double) -> ClosedRange<Double>? {
        func derivative(_ x: Double) -> Double { -2 * scale * x * exp(-scale * x * x) }
        let critical = 1 / sqrt(2 * scale)
        var samples = [derivative(range.lowerBound), derivative(range.upperBound)]
        for point in [-critical, critical] where range.contains(point) {
            samples.append(derivative(point))
        }
        guard samples.allSatisfy(\.isFinite) else { return nil }
        return samples.min()!...samples.max()!
    }

    func exponentialRange(_ range: ClosedRange<Double>, scale: Double) -> ClosedRange<Double> {
        let nearest = range.contains(0) ? 0 : min(abs(range.lowerBound), abs(range.upperBound))
        let farthest = max(abs(range.lowerBound), abs(range.upperBound))
        return exp(-scale * farthest * farthest)...exp(-scale * nearest * nearest)
    }

    func product(_ lhs: ClosedRange<Double>, _ rhs: ClosedRange<Double>) -> ClosedRange<Double>? {
        let values = [lhs.lowerBound * rhs.lowerBound, lhs.lowerBound * rhs.upperBound,
                      lhs.upperBound * rhs.lowerBound, lhs.upperBound * rhs.upperBound]
        guard values.allSatisfy(\.isFinite) else { return nil }
        return values.min()!...values.max()!
    }

    let uRange = (points.map(\.u).min()! - centerU)...(points.map(\.u).max()! - centerU)
    let vRange = (points.map(\.v).min()! - centerV)...(points.map(\.v).max()! - centerV)
    guard let uDerivative = signedDerivativeRange(uRange, scale: scaleU),
          let vDerivative = signedDerivativeRange(vRange, scale: scaleV),
          let uGradientRange = product(uDerivative, exponentialRange(vRange, scale: scaleV)),
          let vGradientRange = product(vDerivative, exponentialRange(uRange, scale: scaleU)) else {
        return nil
    }

    let e10 = (u: points[1].u - points[0].u, v: points[1].v - points[0].v)
    let e20 = (u: points[2].u - points[0].u, v: points[2].v - points[0].v)
    let determinant = e10.u * e20.v - e10.v * e20.u
    guard determinant.isFinite, determinant > 0 else { return nil }
    let dz1 = positions[1].z - positions[0].z
    let dz2 = positions[2].z - positions[0].z
    let faceGradient = (
        u: (dz1 * e20.v - e10.v * dz2) / determinant,
        v: (e10.u * dz2 - dz1 * e20.u) / determinant
    )
    guard faceGradient.u.isFinite, faceGradient.v.isFinite else { return nil }

    guard let angle = NormalAngleBound.graphAngle(
        affineGradient: faceGradient,
        enclosedSurfaceGradientU: uGradientRange,
        enclosedSurfaceGradientV: vGradientRange
    ) else { return nil }
    return min(Double.pi, angle == 0 ? 0 : (angle * (1 + 1e-12)).nextUp)
}

func localParametricNormalAnalysis(
    fixtureName: String, strategy: String,
    vertices: [MeshVertex], triangles: [Triangle]
) -> (maximum: Double?, certifiedFaceMaximum: Double?, certifiedTriangles: Int, unknownTriangles: Int) {
    if fixtureName == "adaptive-trigonometric-parametric" {
        let start = DispatchTime.now().uptimeNanoseconds
        let cacheEnabled = ProcessInfo.processInfo.environment["SPACE_TRIG_NORMAL_CACHE"] != "0"
        let result = TrigonometricNormalRangeBound.bound(
            vertices: vertices, triangles: triangles, cacheCosineRanges: cacheEnabled)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        if ProcessInfo.processInfo.environment["SPACE_MEASURE_TRIG_NORMAL_BOUND_COST"] == "1" {
            fputs("TRIG_NORMAL_RANGE_COST,\(strategy),\(triangles.count),\(result.certifiedTriangles),\(result.unknownTriangles),\(elapsed)\n", stderr)
        }
        return result
    }
    return locallyConditionedExponentialGraphNormalAngleBound(
        vertices: vertices, triangles: triangles,
        eligible: fixtureName == "adaptive-nonlinear-exponential-graph")
}

func cellStateCounts<S>(_ states: [S], state: (S) -> CellState) -> (included: Int, excluded: Int, unresolved: Int, unexecuted: Int) {
    var counts = (included: 0, excluded: 0, unresolved: 0, unexecuted: 0)
    for record in states {
        switch state(record) {
        case .included: counts.included += 1
        case .excluded: counts.excluded += 1
        case .unresolved: counts.unresolved += 1
        case .unexecuted: counts.unexecuted += 1
        }
    }
    return counts
}

func minimumTriangleDoubleArea(vertices: [MeshVertex], triangles: [Triangle]) -> Double {
    triangles.map { triangle in
        let p = vertices[triangle.a].position, q = vertices[triangle.b].position, r = vertices[triangle.c].position
        let ux = q.x - p.x, uy = q.y - p.y, uz = q.z - p.z
        let vx = r.x - p.x, vy = r.y - p.y, vz = r.z - p.z
        let cx = uy * vz - uz * vy, cy = uz * vx - ux * vz, cz = ux * vy - uy * vx
        return hypot(hypot(cx, cy), cz)
    }.min() ?? 0
}

func triangleConditioningDiagnostics(vertices: [MeshVertex], triangles: [Triangle])
    -> (nearDegenerateCount: Int, minimumRelativeDoubleArea: Double) {
    let threshold = 64 * Double.ulpOfOne
    var nearDegenerate = 0
    var minimum = Double.infinity
    for triangle in triangles {
        let p = vertices[triangle.a].position, q = vertices[triangle.b].position, r = vertices[triangle.c].position
        func squaredDistance(_ a: Vector3, _ b: Vector3) -> Double {
            let x = a.x - b.x, y = a.y - b.y, z = a.z - b.z
            return x * x + y * y + z * z
        }
        let scale = max(squaredDistance(p, q), squaredDistance(q, r), squaredDistance(r, p))
        guard scale.isFinite, scale > 0 else {
            nearDegenerate += 1
            minimum = 0
            continue
        }
        let ux = q.x - p.x, uy = q.y - p.y, uz = q.z - p.z
        let vx = r.x - p.x, vy = r.y - p.y, vz = r.z - p.z
        let cx = uy * vz - uz * vy, cy = uz * vx - ux * vz, cz = ux * vy - uy * vx
        let relative = hypot(hypot(cx, cy), cz) / scale
        minimum = min(minimum, relative)
        if !relative.isFinite || relative <= threshold { nearDegenerate += 1 }
    }
    return (nearDegenerate, minimum.isFinite ? minimum : 0)
}

func maximum(_ range: ClosedRange<Double>, function: (Double) -> Double, critical: [Double]) -> Double {
    var points = [range.lowerBound, range.upperBound]
    points.append(contentsOf: critical.filter { range.contains($0) })
    points.append(contentsOf: critical.filter { range.contains(-$0) }.map(-))
    return points.map(function).max() ?? 0
}

func gaussianHessianBound(_ cell: ParameterCell) -> Double? {
    func maxExp(_ range: ClosedRange<Double>) -> Double {
        let nearest = range.contains(0) ? 0 : min(abs(range.lowerBound), abs(range.upperBound))
        return exp(-80 * nearest * nearest)
    }
    let gu = maxExp(cell.u), gv = maxExp(cell.v)
    let u2 = maximum(cell.u, function: { $0 * $0 * exp(-80 * $0 * $0) }, critical: [1 / sqrt(80)])
    let v2 = maximum(cell.v, function: { $0 * $0 * exp(-80 * $0 * $0) }, critical: [1 / sqrt(80)])
    let u1 = maximum(cell.u, function: { abs($0) * exp(-80 * $0 * $0) }, critical: [1 / sqrt(160)])
    let v1 = maximum(cell.v, function: { abs($0) * exp(-80 * $0 * $0) }, critical: [1 / sqrt(160)])
    let au = 160 * gu * gv + 25_600 * u2 * gv
    let av = 160 * gu * gv + 25_600 * v2 * gu
    let mixed = 25_600 * u1 * v1
    return (sqrt(au * au + av * av + 2 * mixed * mixed) * (1 + 1e-12)).nextUp
}

@inline(__always)
func maximumWithoutTemporaryArray(_ range: ClosedRange<Double>,
                                  function: (Double) -> Double,
                                  critical: Double) -> Double {
    var best = max(function(range.lowerBound), function(range.upperBound))
    if range.contains(critical) { best = max(best, function(critical)) }
    let negativeCritical = -critical
    if range.contains(negativeCritical) { best = max(best, function(negativeCritical)) }
    return best
}

func gaussianHessianBoundWithoutTemporaryArrays(_ cell: ParameterCell) -> Double? {
    func maxExp(_ range: ClosedRange<Double>) -> Double {
        let nearest = range.contains(0) ? 0 : min(abs(range.lowerBound), abs(range.upperBound))
        return exp(-80 * nearest * nearest)
    }
    let gu = maxExp(cell.u), gv = maxExp(cell.v)
    let u2 = maximumWithoutTemporaryArray(cell.u,
        function: { $0 * $0 * exp(-80 * $0 * $0) }, critical: 1 / sqrt(80))
    let v2 = maximumWithoutTemporaryArray(cell.v,
        function: { $0 * $0 * exp(-80 * $0 * $0) }, critical: 1 / sqrt(80))
    let u1 = maximumWithoutTemporaryArray(cell.u,
        function: { abs($0) * exp(-80 * $0 * $0) }, critical: 1 / sqrt(160))
    let v1 = maximumWithoutTemporaryArray(cell.v,
        function: { abs($0) * exp(-80 * $0 * $0) }, critical: 1 / sqrt(160))
    let au = 160 * gu * gv + 25_600 * u2 * gv
    let av = 160 * gu * gv + 25_600 * v2 * gu
    let mixed = 25_600 * u1 * v1
    return (sqrt(au * au + av * av + 2 * mixed * mixed) * (1 + 1e-12)).nextUp
}

func offsetAnisotropicGaussianHessianBound(_ cell: ParameterCell) -> Double? {
    let centerU = 0.23, centerV = -0.17
    let scaleU = 50.0, scaleV = 120.0
    let u = (cell.u.lowerBound - centerU)...(cell.u.upperBound - centerU)
    let v = (cell.v.lowerBound - centerV)...(cell.v.upperBound - centerV)
    func maxExp(_ range: ClosedRange<Double>, scale: Double) -> Double {
        let nearest = range.contains(0) ? 0 : min(abs(range.lowerBound), abs(range.upperBound))
        return exp(-scale * nearest * nearest)
    }
    let gu = maxExp(u, scale: scaleU), gv = maxExp(v, scale: scaleV)
    let u2 = maximum(u, function: { $0 * $0 * exp(-scaleU * $0 * $0) }, critical: [1 / sqrt(scaleU)])
    let v2 = maximum(v, function: { $0 * $0 * exp(-scaleV * $0 * $0) }, critical: [1 / sqrt(scaleV)])
    let u1 = maximum(u, function: { abs($0) * exp(-scaleU * $0 * $0) }, critical: [1 / sqrt(2 * scaleU)])
    let v1 = maximum(v, function: { abs($0) * exp(-scaleV * $0 * $0) }, critical: [1 / sqrt(2 * scaleV)])
    let au = 2 * scaleU * gu * gv + 4 * scaleU * scaleU * u2 * gv
    let av = 2 * scaleV * gu * gv + 4 * scaleV * scaleV * v2 * gu
    let mixed = 4 * scaleU * scaleV * u1 * v1
    return (sqrt(au * au + av * av + 2 * mixed * mixed) * (1 + 1e-12)).nextUp
}

func offsetAnisotropicGaussianHessianBoundWithoutTemporaryArrays(_ cell: ParameterCell) -> Double? {
    let centerU = 0.23, centerV = -0.17
    let scaleU = 50.0, scaleV = 120.0
    let u = (cell.u.lowerBound - centerU)...(cell.u.upperBound - centerU)
    let v = (cell.v.lowerBound - centerV)...(cell.v.upperBound - centerV)
    func maxExp(_ range: ClosedRange<Double>, scale: Double) -> Double {
        let nearest = range.contains(0) ? 0 : min(abs(range.lowerBound), abs(range.upperBound))
        return exp(-scale * nearest * nearest)
    }
    let gu = maxExp(u, scale: scaleU), gv = maxExp(v, scale: scaleV)
    let u2 = maximumWithoutTemporaryArray(u,
        function: { $0 * $0 * exp(-scaleU * $0 * $0) }, critical: 1 / sqrt(scaleU))
    let v2 = maximumWithoutTemporaryArray(v,
        function: { $0 * $0 * exp(-scaleV * $0 * $0) }, critical: 1 / sqrt(scaleV))
    let u1 = maximumWithoutTemporaryArray(u,
        function: { abs($0) * exp(-scaleU * $0 * $0) }, critical: 1 / sqrt(2 * scaleU))
    let v1 = maximumWithoutTemporaryArray(v,
        function: { abs($0) * exp(-scaleV * $0 * $0) }, critical: 1 / sqrt(2 * scaleV))
    let au = 2 * scaleU * gu * gv + 4 * scaleU * scaleU * u2 * gv
    let av = 2 * scaleV * gu * gv + 4 * scaleV * scaleV * v2 * gu
    let mixed = 4 * scaleU * scaleV * u1 * v1
    return (sqrt(au * au + av * av + 2 * mixed * mixed) * (1 + 1e-12)).nextUp
}

func quarticHessianBound(_ cell: ParameterCell) -> Double? {
    let maxU = max(abs(cell.u.lowerBound), abs(cell.u.upperBound))
    let maxV = max(abs(cell.v.lowerBound), abs(cell.v.upperBound))
    let uu = 12 * maxU * maxU
    let vv = 2.4 * maxV * maxV
    return (hypot(uu, vv) * (1 + 1e-12)).nextUp
}

func runGaussianBoundPairedComparison() {
    let tolerance = arguments.compactMap(Double.init).first ?? 0.1
    let repetitions = max(1, Int(ProcessInfo.processInfo.environment["SAMPLING_BENCH_REPETITIONS"] ?? "") ?? 21)
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let providers: [(String, @Sendable (ParameterCell) -> Double?)] = [
        ("analytic-extrema", gaussianHessianBound),
        ("analytic-extrema-no-array-candidate", gaussianHessianBoundWithoutTemporaryArrays),
        ("interval-taylor-series", { cell in
            GaussianSurfaceIntervalHessianBound.frobeniusNormUpperBoundUsingSeriesExponential(
                over: cell, scaleU: 80, scaleV: 80)
        }),
    ]
    let surfaces = providers.map { name, bound in
        SurfaceDefinition(name: name, domain: domain,
            evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
            hessianOperatorNormUpperBound: bound)
    }
    let request = AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10)
    for surface in surfaces {
        for _ in 0..<3 { _ = AdaptiveQuadtreeSampler.sample(surface, request: request) }
    }

    var wallTimes = Array(repeating: [Double](), count: surfaces.count)
    var cpuTimes = Array(repeating: [Double](), count: surfaces.count)
    var results = Array<AdaptiveQuadtreeResult?>(repeating: nil, count: surfaces.count)
    for pair in 0..<repetitions {
        let order = pair.isMultiple(of: 2) ? [0, 1] : [1, 0]
        for index in order {
            let cpuStart = processCPUSeconds()
            let start = ContinuousClock.now
            let result = AdaptiveQuadtreeSampler.sample(surfaces[index], request: request)
            let elapsed = start.duration(to: .now).components
            wallTimes[index].append((Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18) * 1_000)
            cpuTimes[index].append((processCPUSeconds() - cpuStart) * 1_000)
            results[index] = result
        }
    }

    print("provider,status,leaves,vertices,triangles,evaluations,bound_analyses,coverage,position_bound,scan_error,median_ms,p95_ms,median_cpu_ms,raw_ms")
    for index in surfaces.indices {
        guard let result = results[index] else { continue }
        let sorted = wallTimes[index].sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[min(sorted.count - 1, Int(ceil(0.95 * Double(sorted.count))) - 1)]
        let cpuMedian = cpuTimes[index].sorted()[cpuTimes[index].count / 2]
        let scan = scanAdaptiveError(surface: surfaces[index], vertices: result.vertices, triangles: result.triangles)
        print("\(providers[index].0),\(result.status),\(result.cells.count),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.hessianBoundCount),\(result.coverageFraction),\(result.maximumCoveredCellErrorBound ?? .infinity),\(scan),\(median),\(p95),\(cpuMedian),\(wallTimes[index].map(String.init(describing:)).joined(separator: ";"))")
    }
    if let baseline = results[0], let candidate = results[1] {
        let same = baseline.status == candidate.status
            && baseline.vertices == candidate.vertices
            && baseline.triangles == candidate.triangles
            && baseline.evaluationCount == candidate.evaluationCount
            && baseline.hessianBoundCount == candidate.hessianBoundCount
            && baseline.cells.map(\.state) == candidate.cells.map(\.state)
            && baseline.maximumCoveredCellErrorBound == candidate.maximumCoveredCellErrorBound
        print("RESULT_PARITY,baseline_vs_no_array_candidate,\(same),\(baseline.vertices.count),\(baseline.triangles.count),\(baseline.cells.count)")
    }
}

func runBoundProviderFamilyPairedComparison() {
    let tolerance = arguments.compactMap(Double.init).first ?? 0.1
    let repetitions = max(1, Int(ProcessInfo.processInfo.environment["SAMPLING_BENCH_REPETITIONS"] ?? "") ?? 21)
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let localized: @Sendable (Double, Double) -> Vector3 = { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) }
    let offset: @Sendable (Double, Double) -> Vector3 = { u, v in
        Vector3(u, v, exp(-50 * (u - 0.23) * (u - 0.23) - 120 * (v + 0.17) * (v + 0.17)))
    }
    let cases: [(String, String, @Sendable (Double, Double) -> Vector3, @Sendable (ParameterCell) -> Double?)] = [
        ("localized-gaussian", "array-baseline", localized, gaussianHessianBound),
        ("localized-gaussian", "scalar-candidate", localized, gaussianHessianBoundWithoutTemporaryArrays),
        ("offset-anisotropic-gaussian", "array-baseline", offset, offsetAnisotropicGaussianHessianBound),
        ("offset-anisotropic-gaussian", "scalar-candidate", offset, offsetAnisotropicGaussianHessianBoundWithoutTemporaryArrays),
    ]
    let surfaces = cases.map { family, _, evaluate, bound in
        SurfaceDefinition(name: family, domain: domain, evaluate: evaluate,
                           hessianOperatorNormUpperBound: bound)
    }
    let request = AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10)
    for surface in surfaces { for _ in 0..<3 { _ = AdaptiveQuadtreeSampler.sample(surface, request: request) } }
    var walls = Array(repeating: [Double](), count: cases.count)
    var results = Array<AdaptiveQuadtreeResult?>(repeating: nil, count: cases.count)
    for pair in 0..<repetitions {
        let order = pair.isMultiple(of: 2) ? [0, 1, 2, 3] : [3, 2, 1, 0]
        for index in order {
            let start = ContinuousClock.now
            results[index] = AdaptiveQuadtreeSampler.sample(surfaces[index], request: request)
            let elapsed = start.duration(to: .now).components
            walls[index].append((Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18) * 1_000)
        }
    }
    print("family,provider,status,leaves,vertices,triangles,evaluations,bound_analyses,coverage,position_bound,scan_error,median_ms,p95_ms,raw_ms")
    for index in cases.indices {
        guard let result = results[index] else { continue }
        let sorted = walls[index].sorted()
        let scan = scanAdaptiveError(surface: surfaces[index], vertices: result.vertices, triangles: result.triangles)
        print("\(cases[index].0),\(cases[index].1),\(result.status),\(result.cells.count),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.hessianBoundCount),\(result.coverageFraction),\(result.maximumCoveredCellErrorBound ?? .infinity),\(scan),\(sorted[sorted.count / 2]),\(sorted[min(sorted.count - 1, Int(ceil(0.95 * Double(sorted.count))) - 1)]),\(walls[index].map(String.init(describing:)).joined(separator: ";"))")
    }
    for (baselineIndex, candidateIndex) in [(0, 1), (2, 3)] {
        guard let baseline = results[baselineIndex], let candidate = results[candidateIndex] else { continue }
        let same = baseline.status == candidate.status && baseline.vertices == candidate.vertices
            && baseline.triangles == candidate.triangles
            && baseline.evaluationCount == candidate.evaluationCount
            && baseline.hessianBoundCount == candidate.hessianBoundCount
            && baseline.cells.map(\.state) == candidate.cells.map(\.state)
            && baseline.maximumCoveredCellErrorBound == candidate.maximumCoveredCellErrorBound
        print("RESULT_PARITY,\(cases[baselineIndex].0),\(same)")
    }
}

func runProviderCostPairedBatches() {
    let environment = ProcessInfo.processInfo.environment
    let tolerance = Double(environment["SPACE_BOUND_PROVIDER_TOLERANCE"] ?? "0.1") ?? 0.1
    let family = environment["SPACE_BOUND_PROVIDER_FAMILY"] ?? "localized-gaussian"
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let evaluate: @Sendable (Double, Double) -> Vector3
    let baseline: @Sendable (ParameterCell) -> Double?
    let candidate: @Sendable (ParameterCell) -> Double?
    switch family {
    case "offset-anisotropic-gaussian":
        evaluate = { u, v in Vector3(u, v, exp(-50 * (u - 0.23) * (u - 0.23) - 120 * (v + 0.17) * (v + 0.17))) }
        baseline = offsetAnisotropicGaussianHessianBound
        candidate = offsetAnisotropicGaussianHessianBoundWithoutTemporaryArrays
    default:
        evaluate = { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) }
        baseline = gaussianHessianBound
        candidate = gaussianHessianBoundWithoutTemporaryArrays
    }
    let recorder = BoundCellRecorder()
    let surface = SurfaceDefinition(name: family, domain: domain, evaluate: evaluate,
        hessianOperatorNormUpperBound: { cell in
            recorder.record(cell)
            return baseline(cell)
        })
    let sampled = AdaptiveQuadtreeSampler.sample(surface,
        request: AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10))
    let cells = recorder.snapshot()
    precondition(cells.count == sampled.hessianBoundCount,
                 "Every recorded Hessian callback must match one sampler bound analysis")
    let callsPerBatch = 48_000
    let loops = max(1, callsPerBatch / max(1, cells.count))
    let providers: [(String, @Sendable (ParameterCell) -> Double?)] = [
        ("array-baseline", baseline), ("scalar-candidate", candidate),
    ]
    let mismatches = cells.reduce(into: 0) { count, cell in
        if baseline(cell)?.bitPattern != candidate(cell)?.bitPattern { count += 1 }
    }
    var times = Array(repeating: [Double](), count: providers.count)
    var cpus = Array(repeating: [Double](), count: providers.count)
    var checksums = Array(repeating: 0.0, count: providers.count)
    for sample in 0..<31 {
        let order = sample.isMultiple(of: 2) ? [0, 1] : [1, 0]
        for index in order {
            let cpuStart = processCPUSeconds()
            let start = ContinuousClock.now
            var checksum = 0.0
            for _ in 0..<loops {
                for cell in cells { checksum += providers[index].1(cell) ?? 0 }
            }
            let duration = start.duration(to: .now).components
            times[index].append((Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000)
            cpus[index].append((processCPUSeconds() - cpuStart) * 1_000)
            checksums[index] += checksum
        }
    }
    print("family,epsilon,sampler_status,callback_cells,bound_analyses,provider,cells,calls_per_batch,samples,bitwise_mismatches,wall_median_ns_per_call,cpu_median_ns_per_call,wall_p95_batch_ms,raw_wall_batch_ms,checksum")
    for index in providers.indices {
        let sortedWall = times[index].sorted()
        let sortedCPU = cpus[index].sorted()
        let calls = cells.count * loops
        let wallMedian = sortedWall[sortedWall.count / 2]
        let cpuMedian = sortedCPU[sortedCPU.count / 2]
        let p95 = sortedWall[Int(ceil(0.95 * Double(sortedWall.count))) - 1]
        print("\(family),\(tolerance),\(sampled.status),\(cells.count),\(sampled.hessianBoundCount),\(providers[index].0),\(cells.count),\(calls),31,\(mismatches),\(wallMedian * 1e6 / Double(calls)),\(cpuMedian * 1e6 / Double(calls)),\(p95),\(times[index].map(String.init(describing:)).joined(separator: ";")),\(checksums[index])")
    }
}

func runBoundProviderProfileWorkload() {
    let environment = ProcessInfo.processInfo.environment
    let tolerance = Double(environment["SPACE_BOUND_PROVIDER_TOLERANCE"] ?? "0.0125") ?? 0.0125
    let family = environment["SPACE_BOUND_PROVIDER_FAMILY"] ?? "localized-gaussian"
    let variant = environment["SPACE_BOUND_PROVIDER_VARIANT"] ?? "array-baseline"
    let repetitions = max(1, Int(environment["SPACE_BOUND_PROFILE_REPETITIONS"] ?? "1000") ?? 1000)
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let surface: SurfaceDefinition
    if family == "offset-anisotropic-gaussian" {
        let provider = variant == "scalar-candidate"
            ? offsetAnisotropicGaussianHessianBoundWithoutTemporaryArrays
            : offsetAnisotropicGaussianHessianBound
        surface = SurfaceDefinition(name: family, domain: domain,
            evaluate: { u, v in Vector3(u, v, exp(-50 * (u - 0.23) * (u - 0.23) - 120 * (v + 0.17) * (v + 0.17))) },
            hessianOperatorNormUpperBound: provider)
    } else {
        let provider = variant == "scalar-candidate"
            ? gaussianHessianBoundWithoutTemporaryArrays
            : gaussianHessianBound
        surface = SurfaceDefinition(name: "localized-gaussian", domain: domain,
            evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
            hessianOperatorNormUpperBound: provider)
    }
    let request = AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10)
    for _ in 0..<3 { _ = AdaptiveQuadtreeSampler.sample(surface, request: request) }
    var result: AdaptiveQuadtreeResult?
    for _ in 0..<repetitions { result = AdaptiveQuadtreeSampler.sample(surface, request: request) }
    guard let result else { return }
    print("PROFILE_WORKLOAD,family,variant,epsilon,repetitions,status,leaves,vertices,triangles,evaluations,bound_analyses,coverage,position_bound")
    print("PROFILE_WORKLOAD,\(family),\(variant),\(tolerance),\(repetitions),\(result.status),\(result.cells.count),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.hessianBoundCount),\(result.coverageFraction),\(result.maximumCoveredCellErrorBound ?? .infinity)")
}

final class CallbackTimeAccumulator: @unchecked Sendable {
    private(set) var ticks: UInt64 = 0
    private(set) var calls = 0

    // This fixture invokes its provider synchronously on the sampler's calling thread.
    // Keep the probe benchmark-local and lock-free so the measured interval is not
    // dominated by synchronization.
    func measure(_ body: () -> Double?) -> Double? {
        let start = mach_absolute_time()
        let value = body()
        ticks &+= mach_absolute_time() &- start
        calls += 1
        return value
    }

    func reset() {
        ticks = 0
        calls = 0
    }
}

func runBoundProviderTimingWorkload() {
    let environment = ProcessInfo.processInfo.environment
    let family = environment["SPACE_BOUND_PROVIDER_FAMILY"] ?? "localized-gaussian"
    let tolerance = Double(environment["SPACE_BOUND_PROVIDER_TOLERANCE"] ?? "0.0125") ?? 0.0125
    let variant = environment["SPACE_BOUND_PROVIDER_VARIANT"] ?? "array-baseline"
    let timingEnabled = environment["SPACE_BOUND_PROVIDER_TIMING"] == "enabled"
    let repetitions = max(1, Int(environment["SPACE_BOUND_PROFILE_REPETITIONS"] ?? "1000") ?? 1000)
    let calibrationPairs = max(1, Int(environment["SPACE_BOUND_TIMER_CALIBRATION_PAIRS"] ?? "1000000") ?? 1000000)
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let rawProvider: @Sendable (ParameterCell) -> Double?
    let evaluate: @Sendable (Double, Double) -> Vector3?
    if family == "offset-anisotropic-gaussian" {
        rawProvider = variant == "scalar-candidate"
            ? offsetAnisotropicGaussianHessianBoundWithoutTemporaryArrays
            : offsetAnisotropicGaussianHessianBound
        evaluate = { u, v in
            Vector3(u, v, exp(-50 * (u - 0.23) * (u - 0.23) - 120 * (v + 0.17) * (v + 0.17)))
        }
    } else {
        rawProvider = variant == "scalar-candidate"
            ? gaussianHessianBoundWithoutTemporaryArrays
            : gaussianHessianBound
        evaluate = { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) }
    }
    let accumulator = CallbackTimeAccumulator()
    let provider: @Sendable (ParameterCell) -> Double?
    if timingEnabled {
        provider = { cell in
            accumulator.measure { rawProvider(cell) }
        }
    } else {
        provider = rawProvider
    }
    let surface = SurfaceDefinition(name: family, domain: domain,
        evaluate: evaluate,
        hessianOperatorNormUpperBound: provider)
    let request = AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10)
    for _ in 0..<3 { _ = AdaptiveQuadtreeSampler.sample(surface, request: request) }
    accumulator.reset()

    let cpuStart = processCPUSeconds()
    let wallStart = DispatchTime.now().uptimeNanoseconds
    var result: AdaptiveQuadtreeResult?
    for _ in 0..<repetitions { result = AdaptiveQuadtreeSampler.sample(surface, request: request) }
    let wallElapsed = DispatchTime.now().uptimeNanoseconds &- wallStart
    let cpuElapsed = processCPUSeconds() - cpuStart
    guard let result else { return }

    var timebase = mach_timebase_info_data_t()
    _ = mach_timebase_info(&timebase)
    var emptyPairTicks: UInt64 = 0
    for _ in 0..<calibrationPairs {
        let start = mach_absolute_time()
        emptyPairTicks &+= mach_absolute_time() &- start
    }
    let nanosecondsPerTick = Double(timebase.numer) / Double(timebase.denom)
    let providerNanoseconds = Double(accumulator.ticks) * nanosecondsPerTick
    let emptyPairNanoseconds = Double(emptyPairTicks) * nanosecondsPerTick / Double(calibrationPairs)
    print("PROVIDER_TIMING,family,tolerance,variant,timing,repetitions,status,leaves,vertices,triangles,evaluations,bound_analyses,coverage,position_bound,measured_provider_calls,provider_interval_ns,empty_clock_pair_ns,wall_ns,cpu_ns")
    print("PROVIDER_TIMING,\(family),\(tolerance),\(variant),\(timingEnabled ? "enabled" : "disabled"),\(repetitions),\(result.status),\(result.cells.count),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.hessianBoundCount),\(result.coverageFraction),\(result.maximumCoveredCellErrorBound ?? .infinity),\(accumulator.calls),\(providerNanoseconds),\(emptyPairNanoseconds),\(wallElapsed),\(cpuElapsed * 1e9)")
}

final class BoundCellRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var cells: [ParameterCell] = []

    func record(_ cell: ParameterCell) {
        lock.lock()
        cells.append(cell)
        lock.unlock()
    }

    func snapshot() -> [ParameterCell] {
        lock.lock()
        defer { lock.unlock() }
        return cells
    }
}

func runAdaptiveComparison(strategyOnly: String? = nil) {
    let tolerance = arguments.dropFirst().compactMap(Double.init).first ?? 0.1
    let fixtureName = (selectedSurface ?? "").replacingOccurrences(of: "-uniform-only", with: "")
        .replacingOccurrences(of: "-quadtree-only", with: "")
        .replacingOccurrences(of: "-nvb-only", with: "")
    let surface: SurfaceDefinition
    let boundProvider: @Sendable (ParameterCell) -> Double?
    let exactNormal: @Sendable (Double, Double) -> Vector3?
    if fixtureName == "adaptive-trigonometric-parametric" {
        boundProvider = trigonometricParametricHessianBound
        surface = SurfaceDefinition(name: "trigonometric-parametric",
            domain: domain,
            evaluate: { u, v in Vector3(sin(u), sin(v), sin(u + v)) },
            hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in
            let cosineU = cos(u), cosineV = cos(v), cosineSum = cos(u + v)
            return normalized(Vector3(-cosineSum * cosineV,
                                      -cosineU * cosineSum,
                                      cosineU * cosineV))
        }
    } else if fixtureName == "adaptive-taylor-gaussian" {
        boundProvider = { cell in
            GaussianSurfaceIntervalHessianBound.frobeniusNormUpperBoundUsingSeriesExponential(
                over: cell, scaleU: 80, scaleV: 80)
        }
        surface = SurfaceDefinition(name: "series-enclosed-localized-gaussian", domain: domain,
            evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
            hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in
            let value = exp(-80 * (u * u + v * v))
            return normalized(Vector3(160 * u * value, 160 * v * value, 1))
        }
    } else if fixtureName == "adaptive-interval-gaussian" {
        boundProvider = { cell in
            GaussianSurfaceIntervalHessianBound.frobeniusNormUpperBound(
                over: cell, scaleU: 80, scaleV: 80)
        }
        surface = SurfaceDefinition(name: "interval-enclosed-localized-gaussian", domain: domain,
            evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
            hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in
            let value = exp(-80 * (u * u + v * v))
            return normalized(Vector3(160 * u * value, 160 * v * value, 1))
        }
    } else if fixtureName == "adaptive-plane" {
        boundProvider = { _ in 0 }
        surface = SurfaceDefinition(name: "plane", domain: domain,
            evaluate: { u, v in Vector3(u, v, 0) }, hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { _, _ in Vector3(0, 0, 1) }
    } else if fixtureName == "adaptive-paraboloid" {
        boundProvider = { _ in 1 }
        surface = SurfaceDefinition(name: "paraboloid", domain: domain,
            evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) }, hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in normalized(Vector3(-u, -v, 1)) }
    } else if fixtureName == "adaptive-nonlinear-reparameterized" {
        boundProvider = { cell in
            let uMaximum = min(1, max(abs(cell.u.lowerBound), abs(cell.u.upperBound)))
            let vMaximum = min(1, max(abs(cell.v.lowerBound), abs(cell.v.upperBound)))
            let uTMaximum = uMaximum * uMaximum
            let vTMaximum = vMaximum * vMaximum
            let mU = sqrt(max(1, 1 - 3 * uTMaximum + 4 * uTMaximum * uTMaximum))
            let mV = sqrt(max(1, 1 - 3 * vTMaximum + 4 * vTMaximum * vTMaximum))
            return max(mU, mV)
        }
        surface = SurfaceDefinition(name: "nonlinear-reparameterized", domain: domain,
            evaluate: { u, v in
                let x = sin(u), y = sin(v)
                return Vector3(x, y, 0.5 * (x * x + y * y))
            }, hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in normalized(Vector3(-sin(u), -sin(v), 1)) }
    } else if fixtureName == "adaptive-nonlinear-exponential-graph" {
        boundProvider = { _ in 4.4 }
        surface = SurfaceDefinition(name: "nonlinear-exponential-graph", domain: domain,
            evaluate: { u, v in
                let x = sin(u), y = sin(v)
                return Vector3(x, y, exp(x) + y * y)
            }, hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in normalized(Vector3(-exp(sin(u)), -2 * sin(v), 1)) }
    } else if fixtureName == "adaptive-saddle" {
        boundProvider = { _ in 1 }
        surface = SurfaceDefinition(name: "saddle", domain: domain,
            evaluate: { u, v in Vector3(u, v, (u * u - v * v) / 2) }, hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in normalized(Vector3(-u, v, 1)) }
    } else if fixtureName == "adaptive-high-curvature" {
        boundProvider = { _ in 20 }
        surface = SurfaceDefinition(name: "high-curvature", domain: domain,
            evaluate: { u, v in Vector3(u, v, 10 * (u * u + v * v)) }, hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in normalized(Vector3(-20 * u, -20 * v, 1)) }
    } else if fixtureName == "adaptive-offset" {
        boundProvider = offsetAnisotropicGaussianHessianBound
        surface = SurfaceDefinition(name: "offset-anisotropic-gaussian", domain: domain,
            evaluate: { u, v in Vector3(u, v, exp(-50 * (u - 0.23) * (u - 0.23) - 120 * (v + 0.17) * (v + 0.17))) },
            hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in
            let x = u - 0.23, y = v + 0.17
            let value = exp(-50 * x * x - 120 * y * y)
            return normalized(Vector3(100 * x * value, 240 * y * value, 1))
        }
    } else if fixtureName == "adaptive-quartic" {
        boundProvider = quarticHessianBound
        surface = SurfaceDefinition(name: "quartic-position-curvature", domain: domain,
            evaluate: { u, v in Vector3(u, v, pow(u, 4) + 0.2 * pow(v, 4)) },
            hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in normalized(Vector3(-4 * pow(u, 3), -0.8 * pow(v, 3), 1)) }
    } else if fixtureName == "adaptive-excluded-half" {
        boundProvider = { _ in 1 }
        surface = SurfaceDefinition(name: "known-excluded-right-half", domain: domain,
            evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
            hessianOperatorNormUpperBound: boundProvider,
            selection: {
                if $0.u.upperBound <= 0 { return .include }
                if $0.u.lowerBound >= 0 { return .exclude }
                return .unknown
            })
        exactNormal = { u, v in normalized(Vector3(-u, -v, 1)) }
    } else if fixtureName == "adaptive-excluded-circle" {
        boundProvider = { _ in 1 }
        let environment = ProcessInfo.processInfo.environment
        let radius = Double(environment["SPACE_CIRCLE_RADIUS"] ?? "0.8") ?? 0.8
        let centerU = Double(environment["SPACE_CIRCLE_CENTER_U"] ?? "0") ?? 0
        let centerV = Double(environment["SPACE_CIRCLE_CENTER_V"] ?? "0") ?? 0
        surface = SurfaceDefinition(name: "known-excluded-outside-circle", domain: domain,
            evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
            hessianOperatorNormUpperBound: boundProvider,
            selection: { cell in
                circularDiskSelection(cell: cell, centerU: centerU, centerV: centerV, radius: radius)
            })
        exactNormal = { u, v in normalized(Vector3(-u, -v, 1)) }
    } else if fixtureName == "adaptive-rank-drop" {
        boundProvider = { _ in 1 }
        surface = SurfaceDefinition(name: "rank-drop-parametrization", domain: domain,
            evaluate: { u, v in Vector3(u, u * v, 0) },
            hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, _ in
            guard u != 0 else { return nil }
            return Vector3(0, 0, u > 0 ? 1 : -1)
        }
    } else {
        boundProvider = gaussianHessianBound
        surface = SurfaceDefinition(name: "localized-gaussian", domain: domain,
            evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
            hessianOperatorNormUpperBound: boundProvider)
        exactNormal = { u, v in
            let value = exp(-80 * (u * u + v * v))
            return normalized(Vector3(160 * u * value, 160 * v * value, 1))
        }
    }
    let rootCell = ParameterCell(column: 0, row: 0, u: domain.u, v: domain.v)
    let globalBound = boundProvider(rootCell) ?? .infinity
    let uniformN = max(1, Int(ceil(sqrt(4 * globalBound / (3 * tolerance)))))
    // Preserve the semantic fixture identity: benchmark diagnostics use it to
    // disable graph-only normal bounds for rank-deficient parameterizations.
    let uniformBoundProvider: @Sendable (ParameterCell) -> Double?
    if fixtureName == "adaptive-nonlinear-reparameterized" {
        uniformBoundProvider = boundProvider
    } else {
        uniformBoundProvider = { _ in globalBound }
    }
    let uniformSurface = SurfaceDefinition(name: surface.name, domain: domain,
        evaluate: surface.evaluate,
        hessianOperatorNormUpperBound: uniformBoundProvider,
        selection: surface.selection)
    let uniformRequest = Request(subdivisionsPerAxis: uniformN)
    let configuredDepth = Int(ProcessInfo.processInfo.environment["SPACE_SURFACE_MAX_DEPTH"] ?? "10") ?? 10
    let configuredNVBDepth = Int(ProcessInfo.processInfo.environment["SPACE_SURFACE_NVB_MAX_DEPTH"]
        ?? "\(configuredDepth)") ?? configuredDepth
    let adaptiveRequest = AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: configuredDepth)
    for _ in 0..<3 {
        if strategyOnly == nil || strategyOnly == "uniform" {
            _ = SurfaceGridSampler.sample(uniformSurface, request: uniformRequest)
        }
        if strategyOnly == nil || strategyOnly == "quadtree" {
            _ = AdaptiveQuadtreeSampler.sample(surface, request: adaptiveRequest)
        }
        if strategyOnly == nil || strategyOnly == "nvb" {
            _ = NVBAdaptiveSampler.sample(surface,
                request: NVBRequest(positionTolerance: tolerance, maximumDepth: configuredNVBDepth))
        }
    }
    var uniformTimes: [Double] = []
    var adaptiveTimes: [Double] = []
    var uniformCPUTimes: [Double] = []
    var adaptiveCPUTimes: [Double] = []
    var nvbTimes: [Double] = []
    var nvbCPUTimes: [Double] = []
    var uniformResult: Result? = strategyOnly == "quadtree"
        || strategyOnly == "nvb" ? nil : SurfaceGridSampler.sample(uniformSurface, request: uniformRequest)
    var adaptiveResult: AdaptiveQuadtreeResult? = strategyOnly == "uniform"
        || strategyOnly == "nvb" ? nil : AdaptiveQuadtreeSampler.sample(surface, request: adaptiveRequest)
    var nvbResult: NVBResult? = strategyOnly == "uniform" || strategyOnly == "quadtree"
        ? nil : NVBAdaptiveSampler.sample(surface,
            request: NVBRequest(positionTolerance: tolerance, maximumDepth: configuredNVBDepth))
    let timingSampleCount = max(1,
        Int(ProcessInfo.processInfo.environment["SAMPLING_BENCH_REPETITIONS"] ?? "") ?? 21)
    func timed<T>(_ body: () -> T) -> (T, Double, Double) {
        let cpuStart = processCPUSeconds()
        let start = ContinuousClock.now
        let result = body()
        let duration = start.duration(to: .now).components
        let wall = (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000
        return (result, wall, (processCPUSeconds() - cpuStart) * 1_000)
    }
    for pair in 0..<timingSampleCount {
        if strategyOnly == "uniform" {
            let u = timed { SurfaceGridSampler.sample(uniformSurface, request: uniformRequest) }
            uniformResult = u.0; uniformTimes.append(u.1); uniformCPUTimes.append(u.2)
        } else if strategyOnly == "quadtree" {
            let a = timed { AdaptiveQuadtreeSampler.sample(surface, request: adaptiveRequest) }
            adaptiveResult = a.0; adaptiveTimes.append(a.1); adaptiveCPUTimes.append(a.2)
        } else if strategyOnly == "nvb" {
            let n = timed { NVBAdaptiveSampler.sample(surface,
                request: NVBRequest(positionTolerance: tolerance, maximumDepth: configuredNVBDepth)) }
            nvbResult = n.0; nvbTimes.append(n.1); nvbCPUTimes.append(n.2)
        } else if pair.isMultiple(of: 2) {
            let u = timed { SurfaceGridSampler.sample(uniformSurface, request: uniformRequest) }
            uniformResult = u.0; uniformTimes.append(u.1); uniformCPUTimes.append(u.2)
            let a = timed { AdaptiveQuadtreeSampler.sample(surface, request: adaptiveRequest) }
            adaptiveResult = a.0; adaptiveTimes.append(a.1); adaptiveCPUTimes.append(a.2)
            let n = timed { NVBAdaptiveSampler.sample(surface,
                request: NVBRequest(positionTolerance: tolerance, maximumDepth: configuredNVBDepth)) }
            nvbResult = n.0; nvbTimes.append(n.1); nvbCPUTimes.append(n.2)
        } else {
            let a = timed { AdaptiveQuadtreeSampler.sample(surface, request: adaptiveRequest) }
            adaptiveResult = a.0; adaptiveTimes.append(a.1); adaptiveCPUTimes.append(a.2)
            let n = timed { NVBAdaptiveSampler.sample(surface,
                request: NVBRequest(positionTolerance: tolerance, maximumDepth: configuredNVBDepth)) }
            nvbResult = n.0; nvbTimes.append(n.1); nvbCPUTimes.append(n.2)
            let u = timed { SurfaceGridSampler.sample(uniformSurface, request: uniformRequest) }
            uniformResult = u.0; uniformTimes.append(u.1); uniformCPUTimes.append(u.2)
        }
    }
    func summary(_ values: [Double]) -> (median: Double, p95: Double, raw: String) {
        let sorted = values.sorted()
        return (sorted[sorted.count / 2], sorted[Int(ceil(0.95 * Double(sorted.count))) - 1], values.map(String.init(describing:)).joined(separator: ";"))
    }
    let skipTJunctionDiagnostic = ProcessInfo.processInfo.environment["SPACE_SURFACE_SKIP_TJUNCTION_DIAGNOSTIC"] == "1"
    print("strategy,status,n_or_leaves,vertices,triangles,evaluations,bound_analyses,refinements,closure_splits,max_neighbor_level_delta,coverage,included,excluded,unresolved,unexecuted,position_bound,scan_E,normal_scan_E_radians,normal_scan_samples,covered_mesh_normal_angle_bound_radians,normal_bound_certified_triangles,normal_bound_unknown_triangles,mesh_errors,minimum_triangle_double_area,near_degenerate_64ulp_count,minimum_relative_double_area,t_junctions,median_ms,p95_ms,median_cpu_ms,raw_ms,surface_specific_normal_bound_radians,surface_specific_certified_triangles,surface_specific_unknown_triangles,local_parametric_normal_bound_radians,local_parametric_certified_face_max_radians,local_parametric_certified_triangles,local_parametric_unknown_triangles,peak_rss_after_sampling_bytes")
    if let result = uniformResult {
        let peakRSS = processPeakRSSBytes().map(String.init) ?? "unknown"
        let summary = summary(uniformTimes)
        let scan = scanError(surface: uniformSurface, result: result)
        let normalScan = scanNormalAngle(vertices: result.vertices,
            triangles: result.triangles, exactNormal: exactNormal)
        let normalBound = continuousNormalAngleBound(surface: uniformSurface,
            vertices: result.vertices, triangles: result.triangles,
            eligible: fixtureName != "adaptive-rank-drop")
        let surfaceSpecificNormal = formulaSpecificGraphNormalAngleBound(
            fixtureName: fixtureName, vertices: result.vertices, triangles: result.triangles)
        let localParametricNormal = localParametricNormalAnalysis(
            fixtureName: fixtureName, strategy: "uniform",
            vertices: result.vertices, triangles: result.triangles)
        let meshErrors = result.meshValidation.invalidIndexCount + result.meshValidation.degenerateTriangleCount
            + result.meshValidation.nonManifoldEdgeCount + result.meshValidation.inconsistentInteriorEdgeCount
        let normalBoundValue = normalBound.maximum.map(String.init(describing:)) ?? "unknown"
        let surfaceSpecificBoundValue = surfaceSpecificNormal.maximum.map(String.init(describing:)) ?? "unknown"
        let localParametricBoundValue = localParametricNormal.maximum.map(String.init(describing:)) ?? "unknown"
        let minimumArea = minimumTriangleDoubleArea(vertices: result.vertices, triangles: result.triangles)
        let conditioning = triangleConditioningDiagnostics(vertices: result.vertices, triangles: result.triangles)
        print("uniform,\(result.status),\(uniformN),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.hessianBoundCount),0,0,0,\(result.coveredParameterAreaFraction),\(result.includedCellCount),\(result.excludedCellCount),\(result.unresolvedCellCount),\(result.unexecutedCellCount),\(result.maximumCoveredCellErrorBound ?? .infinity),\(scan.error),\(normalScan.maximumAngle),\(normalScan.samples),\(normalBoundValue),\(normalBound.certifiedTriangles),\(normalBound.unknownTriangles),\(meshErrors),\(minimumArea),\(conditioning.nearDegenerateCount),\(conditioning.minimumRelativeDoubleArea),0,\(summary.median),\(summary.p95),\(uniformCPUTimes.sorted()[uniformCPUTimes.count / 2]),\(summary.raw),\(surfaceSpecificBoundValue),\(surfaceSpecificNormal.certifiedTriangles),\(surfaceSpecificNormal.unknownTriangles),\(localParametricBoundValue),\(localParametricNormal.certifiedFaceMaximum.map(String.init(describing:)) ?? "unknown"),\(localParametricNormal.certifiedTriangles),\(localParametricNormal.unknownTriangles),\(peakRSS)")
    }
    if let result = adaptiveResult {
        let peakRSS = processPeakRSSBytes().map(String.init) ?? "unknown"
        let summary = summary(adaptiveTimes)
        let scan = scanAdaptiveError(surface: surface, vertices: result.vertices, triangles: result.triangles)
        let normalScan = scanNormalAngle(vertices: result.vertices,
            triangles: result.triangles, exactNormal: exactNormal)
        let normalBound = continuousNormalAngleBound(surface: surface,
            vertices: result.vertices, triangles: result.triangles,
            eligible: fixtureName != "adaptive-rank-drop")
        let surfaceSpecificNormal = formulaSpecificGraphNormalAngleBound(
            fixtureName: fixtureName, vertices: result.vertices, triangles: result.triangles)
        let localParametricNormal = localParametricNormalAnalysis(
            fixtureName: fixtureName, strategy: "balanced-quadtree",
            vertices: result.vertices, triangles: result.triangles)
        let meshErrors = result.meshValidation.invalidIndexCount + result.meshValidation.degenerateTriangleCount
            + result.meshValidation.nonManifoldEdgeCount + result.meshValidation.inconsistentInteriorEdgeCount
        let normalBoundValue = normalBound.maximum.map(String.init(describing:)) ?? "unknown"
        let surfaceSpecificBoundValue = surfaceSpecificNormal.maximum.map(String.init(describing:)) ?? "unknown"
        let localParametricBoundValue = localParametricNormal.maximum.map(String.init(describing:)) ?? "unknown"
        let states = cellStateCounts(result.cells, state: \.state)
        let minimumArea = minimumTriangleDoubleArea(vertices: result.vertices, triangles: result.triangles)
        let conditioning = triangleConditioningDiagnostics(vertices: result.vertices, triangles: result.triangles)
        let tJunctions = skipTJunctionDiagnostic ? "not-run" : String(countAdaptiveTJunctions(result, domain: domain, maximumDepth: configuredDepth))
        print("balanced-quadtree,\(result.status),\(result.cells.count),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.hessianBoundCount),\(result.refinementCount),\(result.closureSplitCount),\(result.maximumNeighborLevelDifference),\(result.coverageFraction),\(states.included),\(states.excluded),\(states.unresolved),\(states.unexecuted),\(result.maximumCoveredCellErrorBound ?? .infinity),\(scan),\(normalScan.maximumAngle),\(normalScan.samples),\(normalBoundValue),\(normalBound.certifiedTriangles),\(normalBound.unknownTriangles),\(meshErrors),\(minimumArea),\(conditioning.nearDegenerateCount),\(conditioning.minimumRelativeDoubleArea),\(tJunctions),\(summary.median),\(summary.p95),\(adaptiveCPUTimes.sorted()[adaptiveCPUTimes.count / 2]),\(summary.raw),\(surfaceSpecificBoundValue),\(surfaceSpecificNormal.certifiedTriangles),\(surfaceSpecificNormal.unknownTriangles),\(localParametricBoundValue),\(localParametricNormal.certifiedFaceMaximum.map(String.init(describing:)) ?? "unknown"),\(localParametricNormal.certifiedTriangles),\(localParametricNormal.unknownTriangles),\(peakRSS)")
    }
    if let result = nvbResult {
        let peakRSS = processPeakRSSBytes().map(String.init) ?? "unknown"
        let timing = summary(nvbTimes)
        let scan = scanAdaptiveError(surface: surface, vertices: result.vertices, triangles: result.triangles)
        let normalScan = scanNormalAngle(vertices: result.vertices,
            triangles: result.triangles, exactNormal: exactNormal)
        let normalBound = continuousNormalAngleBound(surface: surface,
            vertices: result.vertices, triangles: result.triangles,
            eligible: fixtureName != "adaptive-rank-drop")
        let surfaceSpecificNormal = formulaSpecificGraphNormalAngleBound(
            fixtureName: fixtureName, vertices: result.vertices, triangles: result.triangles)
        let localParametricNormal = localParametricNormalAnalysis(
            fixtureName: fixtureName, strategy: "nvb",
            vertices: result.vertices, triangles: result.triangles)
        let meshErrors = result.meshValidation.invalidIndexCount + result.meshValidation.degenerateTriangleCount
            + result.meshValidation.nonManifoldEdgeCount + result.meshValidation.inconsistentInteriorEdgeCount
        let normalBoundValue = normalBound.maximum.map(String.init(describing:)) ?? "unknown"
        let surfaceSpecificBoundValue = surfaceSpecificNormal.maximum.map(String.init(describing:)) ?? "unknown"
        let localParametricBoundValue = localParametricNormal.maximum.map(String.init(describing:)) ?? "unknown"
        let states = cellStateCounts(result.cells, state: \.state)
        let minimumArea = minimumTriangleDoubleArea(vertices: result.vertices, triangles: result.triangles)
        let conditioning = triangleConditioningDiagnostics(vertices: result.vertices, triangles: result.triangles)
        let tJunctions = skipTJunctionDiagnostic ? "not-run" : String(countTJunctions(vertices: result.vertices, triangles: result.triangles, domain: domain, maximumDepth: configuredNVBDepth))
        print("nvb,\(result.status),\(result.cells.count),\(result.vertices.count),\(result.triangles.count),\(result.evaluationCount),\(result.hessianBoundCount),\(result.refinementCount),\(result.closureSplitCount),\(result.maximumNeighborLevelDifference),\(result.coverageFraction),\(states.included),\(states.excluded),\(states.unresolved),\(states.unexecuted),\(result.maximumCoveredCellErrorBound ?? .infinity),\(scan),\(normalScan.maximumAngle),\(normalScan.samples),\(normalBoundValue),\(normalBound.certifiedTriangles),\(normalBound.unknownTriangles),\(meshErrors),\(minimumArea),\(conditioning.nearDegenerateCount),\(conditioning.minimumRelativeDoubleArea),\(tJunctions),\(timing.median),\(timing.p95),\(nvbCPUTimes.sorted()[nvbCPUTimes.count / 2]),\(timing.raw),\(surfaceSpecificBoundValue),\(surfaceSpecificNormal.certifiedTriangles),\(surfaceSpecificNormal.unknownTriangles),\(localParametricBoundValue),\(localParametricNormal.certifiedFaceMaximum.map(String.init(describing:)) ?? "unknown"),\(localParametricNormal.certifiedTriangles),\(localParametricNormal.unknownTriangles),\(peakRSS)")
    }
}

func scanAdaptiveError(surface: SurfaceDefinition, vertices: [MeshVertex], triangles: [Triangle]) -> Double {
    var maximum = 0.0
    for triangle in triangles {
        let a = vertices[triangle.a], b = vertices[triangle.b], c = vertices[triangle.c]
        for i in 0...8 {
            for j in 0...(8 - i) {
                let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                guard let exact = surface.evaluate(u, v) else { continue }
                let linear = Vector3(alpha * a.position.x + beta * b.position.x + gamma * c.position.x,
                                     alpha * a.position.y + beta * b.position.y + gamma * c.position.y,
                                     alpha * a.position.z + beta * b.position.z + gamma * c.position.z)
                maximum = max(maximum, hypot(hypot(exact.x - linear.x, exact.y - linear.y), exact.z - linear.z))
            }
        }
    }
    return maximum
}

func countAdaptiveTJunctions(_ result: AdaptiveQuadtreeResult, domain: Rectangle2D,
                             maximumDepth: Int = 10) -> Int {
    countTJunctions(vertices: result.vertices, triangles: result.triangles,
                    domain: domain, maximumDepth: maximumDepth)
}

func countTJunctions(vertices: [MeshVertex], triangles: [Triangle], domain: Rectangle2D,
                     maximumDepth: Int) -> Int {
    countTJunctions(parameters: vertices.map { ($0.parameter.u, $0.parameter.v) },
                    triangleIndices: triangles.map { ($0.a, $0.b, $0.c) },
                    domain: domain, maximumDepth: maximumDepth)
}

func countTJunctions(parameters: [(Double, Double)], triangleIndices: [(Int, Int, Int)],
                     domain: Rectangle2D, maximumDepth: Int) -> Int {
    let scale = 1 << maximumDepth
    func grid(_ value: Double, range: ClosedRange<Double>) -> Int {
        Int(((value - range.lowerBound) / (range.upperBound - range.lowerBound)
             * Double(scale)).rounded())
    }
    let points = parameters.map {
        (grid($0.0, range: domain.u), grid($0.1, range: domain.v))
    }

    struct Direction: Hashable { let x: Int; let y: Int }
    struct Line: Hashable { let direction: Direction; let offset: Int }
    struct Edge { let line: Line; let low: Int; let high: Int }
    func gcd(_ lhs: Int, _ rhs: Int) -> Int {
        var a = abs(lhs), b = abs(rhs)
        while b != 0 { (a, b) = (b, a % b) }
        return a
    }
    func canonicalDirection(_ dx: Int, _ dy: Int) -> Direction {
        let divisor = gcd(dx, dy)
        var x = dx / divisor, y = dy / divisor
        if x < 0 || (x == 0 && y < 0) { x = -x; y = -y }
        return Direction(x: x, y: y)
    }

    // Preserve the old diagnostic's edge-incidence count: a shared edge is
    // queried once per incident triangle, and degenerate grid edges are skipped.
    var edgesByDirection: [Direction: [Edge]] = [:]
    for triangle in triangleIndices {
        let ids = [triangle.0, triangle.1, triangle.2]
        for edgeIndex in 0..<3 {
            let a = points[ids[edgeIndex]], b = points[ids[(edgeIndex + 1) % 3]]
            let dx = b.0 - a.0, dy = b.1 - a.1
            let lengthSquared = dx * dx + dy * dy
            guard lengthSquared > 1 else { continue }
            let direction = canonicalDirection(dx, dy)
            let offset = direction.x * a.1 - direction.y * a.0
            let ta = direction.x * a.0 + direction.y * a.1
            let tb = direction.x * b.0 + direction.y * b.1
            edgesByDirection[direction, default: []].append(
                Edge(line: Line(direction: direction, offset: offset),
                     low: min(ta, tb), high: max(ta, tb)))
        }
    }

    // Build one direction's index at a time to keep peak index storage O(V)
    // rather than retaining one full vertex index for every distinct direction.
    var count = 0
    for (direction, edges) in edgesByDirection {
        var verticesByLine: [Line: [Int]] = [:]
        for point in points {
            let line = Line(direction: direction,
                            offset: direction.x * point.1 - direction.y * point.0)
            verticesByLine[line, default: []].append(direction.x * point.0 + direction.y * point.1)
        }
        for line in verticesByLine.keys {
            verticesByLine[line]!.sort()
        }
        for edge in edges {
            guard let projections = verticesByLine[edge.line] else { continue }
            var low = 0, high = projections.count
            while low < high {
                let middle = low + (high - low) / 2
                if projections[middle] <= edge.low { low = middle + 1 } else { high = middle }
            }
            if low < projections.count && projections[low] < edge.high { count += 1 }
        }
    }
    if ProcessInfo.processInfo.environment["SPACE_SURFACE_VALIDATE_TJUNCTION_INDEX"] == "1",
       parameters.count <= 10_000 {
        let reference = countTJunctionsBruteForce(parameters: parameters,
                                                   triangleIndices: triangleIndices,
                                                   domain: domain, maximumDepth: maximumDepth)
        guard count == reference else {
            fatalError("indexed T-junction count \(count) differs from brute-force count \(reference)")
        }
    }
    return count
}

func countTJunctionsBruteForce(vertices: [MeshVertex], triangles: [Triangle], domain: Rectangle2D,
                               maximumDepth: Int) -> Int {
    countTJunctionsBruteForce(parameters: vertices.map { ($0.parameter.u, $0.parameter.v) },
                              triangleIndices: triangles.map { ($0.a, $0.b, $0.c) },
                              domain: domain, maximumDepth: maximumDepth)
}

func countTJunctionsBruteForce(parameters: [(Double, Double)], triangleIndices: [(Int, Int, Int)],
                               domain: Rectangle2D, maximumDepth: Int) -> Int {
    let scale = 1 << maximumDepth
    func grid(_ value: Double, range: ClosedRange<Double>) -> Int {
        Int(((value - range.lowerBound) / (range.upperBound - range.lowerBound)
             * Double(scale)).rounded())
    }
    let points = parameters.map {
        (grid($0.0, range: domain.u), grid($0.1, range: domain.v))
    }
    var count = 0
    for triangle in triangleIndices {
        let ids = [triangle.0, triangle.1, triangle.2]
        for edgeIndex in 0..<3 {
            let a = points[ids[edgeIndex]], b = points[ids[(edgeIndex + 1) % 3]]
            let dx = b.0 - a.0, dy = b.1 - a.1
            let lengthSquared = dx * dx + dy * dy
            guard lengthSquared > 1 else { continue }
            if points.enumerated().contains(where: { index, point in
                guard index != ids[edgeIndex] && index != ids[(edgeIndex + 1) % 3] else { return false }
                let px = point.0 - a.0, py = point.1 - a.1
                return dx * py - dy * px == 0 && px * dx + py * dy > 0 && px * dx + py * dy < lengthSquared
            }) { count += 1 }
        }
    }
    return count
}

func runTJunctionDiagnosticSelfCheck() {
    let domain = Rectangle2D(u: 0...1, v: 0...1)
    let fixtures: [(String, [(Double, Double)], [(Int, Int, Int)], Int)] = [
        ("horizontal-interior", [(0, 0), (1, 0), (0.5, 0), (0, 1)], [(0, 1, 3)], 1),
        ("vertical-reversed-interior", [(0, 0), (0, 1), (0, 0.5), (1, 0)], [(1, 0, 3)], 1),
        ("diagonal-interior", [(0, 0), (1, 1), (0.5, 0.5), (1, 0)], [(0, 1, 3)], 1),
        ("collinear-outside-segment", [(0, 0), (0.5, 0), (1, 0), (0, 1)], [(0, 1, 3)], 0),
    ]
    for (name, parameters, triangleIndices, expected) in fixtures {
        let indexed = countTJunctions(parameters: parameters, triangleIndices: triangleIndices,
                                      domain: domain, maximumDepth: 2)
        let reference = countTJunctionsBruteForce(parameters: parameters,
                                                   triangleIndices: triangleIndices,
                                                   domain: domain, maximumDepth: 2)
        guard indexed == expected && reference == expected else {
            fatalError("T-junction fixture \(name): expected \(expected), indexed \(indexed), reference \(reference)")
        }
        print("TJUNCTION_INDEX_SELF_CHECK,\(name),\(indexed),expected=\(expected),reference=\(reference)")
    }
}

/// Rebuild one high-resolution trigonometric mesh and run only the
/// indexed parameter-space T-junction diagnostic. This intentionally avoids
/// the per-triangle position/normal scans used by the strategy benchmark.
func runTrigonometricTJunctionOnly(strategy: String) {
    let tolerance = Double(ProcessInfo.processInfo.environment["SPACE_SURFACE_TOLERANCE"] ?? "0.0001") ?? 0.0001
    let maximumDepth = Int(ProcessInfo.processInfo.environment["SPACE_SURFACE_MAX_DEPTH"] ?? "10") ?? 10
    let surface = SurfaceDefinition(name: "trigonometric-parametric", domain: domain,
        evaluate: { u, v in Vector3(sin(u), sin(v), sin(u + v)) },
        hessianOperatorNormUpperBound: trigonometricParametricHessianBound)
    let root = ParameterCell(column: 0, row: 0, u: domain.u, v: domain.v)
    guard let globalBound = trigonometricParametricHessianBound(root), tolerance.isFinite, tolerance > 0 else {
        fatalError("invalid trigonometric fixture bound or tolerance")
    }
    let resultSummary: (ExecutionStatus, Int, Int, Int, Double, Int)
    switch strategy {
    case "uniform":
        let uniformN = max(1, Int(ceil(sqrt(4 * globalBound / (3 * tolerance)))))
        let uniformSurface = SurfaceDefinition(name: surface.name, domain: domain,
            evaluate: surface.evaluate,
            hessianOperatorNormUpperBound: { _ in globalBound })
        let result = SurfaceGridSampler.sample(uniformSurface,
            request: Request(subdivisionsPerAxis: uniformN))
        resultSummary = (result.status, result.vertices.count, result.triangles.count,
            result.evaluationCount, result.coveredParameterAreaFraction,
            countTJunctions(vertices: result.vertices, triangles: result.triangles,
                            domain: domain, maximumDepth: maximumDepth))
    case "quadtree":
        let result = AdaptiveQuadtreeSampler.sample(surface,
            request: AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: maximumDepth))
        resultSummary = (result.status, result.vertices.count, result.triangles.count,
            result.evaluationCount, result.coverageFraction,
            countAdaptiveTJunctions(result, domain: domain, maximumDepth: maximumDepth))
    case "nvb":
        let result = NVBAdaptiveSampler.sample(surface,
            request: NVBRequest(positionTolerance: tolerance, maximumDepth: maximumDepth))
        resultSummary = (result.status, result.vertices.count, result.triangles.count,
            result.evaluationCount, result.coverageFraction,
            countTJunctions(vertices: result.vertices, triangles: result.triangles,
                            domain: domain, maximumDepth: maximumDepth))
    default:
        fatalError("unknown strategy \(strategy)")
    }
    print("strategy,status,vertices,triangles,evaluations,coverage,t_junction_incidences")
    print("\(strategy),\(resultSummary.0),\(resultSummary.1),\(resultSummary.2),\(resultSummary.3),\(resultSummary.4),\(resultSummary.5)")
}

/// Conditional local Frobenius-Hessian enclosure for
/// S(u,v)=(sin(u), sin(v), sin(u+v)) on the benchmark domain [-1,1]^2.
/// The endpoint sine values are widened and the 1-Lipschitz property expands
/// each range by its full width; this is deliberately conservative.
func trigonometricParametricHessianBound(_ cell: ParameterCell) -> Double? {
    func sineMagnitudeUpper(_ range: ClosedRange<Double>) -> Double? {
        guard range.lowerBound.isFinite, range.upperBound.isFinite,
              range.lowerBound <= range.upperBound,
              range.lowerBound >= -2.1, range.upperBound <= 2.1 else { return nil }
        let endpointMaximum = max(abs(sin(range.lowerBound)), abs(sin(range.upperBound))).nextUp
        let width = (range.upperBound - range.lowerBound).nextUp
        guard endpointMaximum.isFinite, width.isFinite else { return nil }
        return min(1, (endpointMaximum + width).nextUp)
    }

    guard let sineU = sineMagnitudeUpper(cell.u),
          let sineV = sineMagnitudeUpper(cell.v) else { return nil }
    let sumLower = (cell.u.lowerBound + cell.v.lowerBound).nextDown
    let sumUpper = (cell.u.upperBound + cell.v.upperBound).nextUp
    guard let sineSum = sineMagnitudeUpper(sumLower...sumUpper) else { return nil }
    let uu = (sineU * sineU).nextUp
    let vv = (sineV * sineV).nextUp
    let sumSquare = (sineSum * sineSum).nextUp
    let mixedContribution = (4 * sumSquare).nextUp
    let firstSum = (uu + vv).nextUp
    let total = (firstSum + mixedContribution).nextUp
    guard total.isFinite, total >= 0 else { return nil }
    return total == 0 ? 0 : total.squareRoot().nextUp
}

if selectedSurface == "tjunction-index-selfcheck" {
    runTJunctionDiagnosticSelfCheck()
} else if selectedSurface == "tjunction-trig-uniform" {
    runTrigonometricTJunctionOnly(strategy: "uniform")
} else if selectedSurface == "tjunction-trig-quadtree" {
    runTrigonometricTJunctionOnly(strategy: "quadtree")
} else if selectedSurface == "tjunction-trig-nvb" {
    runTrigonometricTJunctionOnly(strategy: "nvb")
} else if selectedSurface == "adaptive-gaussian-paired" {
    runGaussianBoundPairedComparison()
} else if selectedSurface == "adaptive-bound-provider-family-paired" {
    runBoundProviderFamilyPairedComparison()
} else if selectedSurface == "bound-provider-cost-paired" {
    runProviderCostPairedBatches()
} else if selectedSurface == "adaptive-bound-provider-profile" {
    runBoundProviderProfileWorkload()
} else if selectedSurface == "adaptive-bound-provider-timing" {
    runBoundProviderTimingWorkload()
} else if selectedSurface == "bound-provider-cost" {
    runBoundProviderCostBenchmark()
} else if ["adaptive-plane", "adaptive-paraboloid", "adaptive-nonlinear-reparameterized", "adaptive-nonlinear-exponential-graph", "adaptive-saddle", "adaptive-high-curvature",
    "adaptive-interval-gaussian", "adaptive-taylor-gaussian",
    "adaptive-localized", "adaptive-offset", "adaptive-quartic", "adaptive-trigonometric-parametric", "adaptive-excluded-half",
    "adaptive-excluded-circle", "adaptive-rank-drop"]
    .contains(where: { selectedSurface == $0 }) {
    runAdaptiveComparison()
} else if selectedSurface?.hasSuffix("-uniform-only") == true {
    runAdaptiveComparison(strategyOnly: "uniform")
} else if selectedSurface?.hasSuffix("-quadtree-only") == true {
    runAdaptiveComparison(strategyOnly: "quadtree")
} else if selectedSurface?.hasSuffix("-nvb-only") == true {
    runAdaptiveComparison(strategyOnly: "nvb")
} else {
    print("surface,n,vertices,triangles,evaluations,hessian_bounds,included,excluded,unresolved,unexecuted,coverage,position_bound,scan_E,scan_evaluations,boundary_edges,degenerate,median_wall_ms,p95_wall_ms,raw_wall_ms,cpu_ms,evaluator_only_median_ms,evaluator_only_p95_ms,evaluator_checksum,process_peak_rss_bytes")
    for surface in selectedSurfaces {
        for n in subdivisions {
            let request = Request(subdivisionsPerAxis: n)
            for _ in 0..<3 { _ = SurfaceGridSampler.sample(surface, request: request) }
            var timings: [Double] = []
            var finalResult = SurfaceGridSampler.sample(surface, request: request)
            let cpuStart = processCPUSeconds()
            for _ in 0..<9 {
                let start = ContinuousClock.now
                finalResult = SurfaceGridSampler.sample(surface, request: request)
                let duration = start.duration(to: .now).components
                timings.append((Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000)
            }
            let cpuMilliseconds = (processCPUSeconds() - cpuStart) * 1_000
            let sorted = timings.sorted()
            let coordinates = (0...n).flatMap { row in
                (0...n).map { column in
                    (surface.domain.u.lowerBound
                        + (surface.domain.u.upperBound - surface.domain.u.lowerBound) * Double(column) / Double(n),
                     surface.domain.v.lowerBound
                        + (surface.domain.v.upperBound - surface.domain.v.lowerBound) * Double(row) / Double(n))
                }
            }
            let evaluatorLoops = max(1, 1_000_000 / coordinates.count)
            var evaluatorTimes: [Double] = []
            var evaluatorChecksum = 0.0
            for repetition in 0..<12 {
                let start = ContinuousClock.now
                for _ in 0..<evaluatorLoops {
                    for (u, v) in coordinates {
                        if let position = surface.evaluate(u, v) {
                            evaluatorChecksum += position.x * 0.25 + position.y * 0.5 + position.z
                        }
                    }
                }
                let duration = start.duration(to: .now).components
                if repetition >= 3 {
                    let totalMilliseconds = (Double(duration.seconds)
                        + Double(duration.attoseconds) / 1e18) * 1_000
                    evaluatorTimes.append(totalMilliseconds / Double(evaluatorLoops))
                }
            }
            let sortedEvaluator = evaluatorTimes.sorted()
            let diagnostic = scanError(surface: surface, result: finalResult)
            let evaluatorP95 = sortedEvaluator[Int(ceil(0.95 * Double(sortedEvaluator.count))) - 1]
            print("\(surface.name),\(n),\(finalResult.vertices.count),\(finalResult.triangles.count),\(finalResult.evaluationCount),\(finalResult.hessianBoundCount),\(finalResult.includedCellCount),\(finalResult.excludedCellCount),\(finalResult.unresolvedCellCount),\(finalResult.unexecutedCellCount),\(finalResult.coveredParameterAreaFraction),\(finalResult.maximumCoveredCellErrorBound ?? .infinity),\(diagnostic.error),\(diagnostic.evaluations),\(finalResult.meshValidation.boundaryEdgeCount),\(finalResult.meshValidation.degenerateTriangleCount),\(sorted[4]),\(sorted[8]),\(timings.map(String.init(describing:)).joined(separator: ";")),\(cpuMilliseconds / 9),\(sortedEvaluator[4]),\(evaluatorP95),\(evaluatorChecksum),\(processPeakRSSBytes() ?? -1)")
        }
    }
}

@inline(never)
func measureBoundProvider(_ provider: @Sendable (ParameterCell) -> Double?,
                          cells: [ParameterCell], loops: Int, samples: Int)
    -> (wall: [Double], cpu: [Double], checksum: Double) {
    var wall: [Double] = []
    var cpu: [Double] = []
    var checksum = 0.0
    for _ in 0..<samples {
        let cpuStart = processCPUSeconds()
        let start = ContinuousClock.now
        for _ in 0..<loops {
            for cell in cells { checksum += provider(cell) ?? 0 }
        }
        let duration = start.duration(to: .now).components
        wall.append((Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1_000)
        cpu.append((processCPUSeconds() - cpuStart) * 1_000)
    }
    return (wall, cpu, checksum)
}

func runBoundProviderCostBenchmark() {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let localized = SurfaceDefinition(name: "localized-gaussian", domain: domain,
        evaluate: { u, v in Vector3(u, v, exp(-80 * (u * u + v * v))) },
        hessianOperatorNormUpperBound: gaussianHessianBound)
    let environment = ProcessInfo.processInfo.environment
    let tolerance = Double(environment["SPACE_BOUND_PROVIDER_TOLERANCE"] ?? "0.1") ?? 0.1
    let sampled = AdaptiveQuadtreeSampler.sample(localized,
        request: AdaptiveQuadtreeRequest(positionTolerance: tolerance, maximumDepth: 10))
    let cells = sampled.cells.map(\.cell)
    let callsPerSample = 48_800
    let loops = max(1, callsPerSample / max(1, cells.count))
    let samples = 31
    let providers: [(String, @Sendable (ParameterCell) -> Double?)] = [
        ("localized-gaussian-hessian", { gaussianHessianBound($0) }),
        ("localized-gaussian-no-array-candidate", { gaussianHessianBoundWithoutTemporaryArrays($0) }),
        ("light-cell-traversal-control", { $0.u.lowerBound + $0.v.lowerBound }),
    ]
    let candidateMismatchCount = cells.reduce(into: 0) { count, cell in
        let baseline = gaussianHessianBound(cell)
        let candidate = gaussianHessianBoundWithoutTemporaryArrays(cell)
        if baseline?.bitPattern != candidate?.bitPattern { count += 1 }
    }
    print("equivalence,epsilon,cells,bitwise_mismatches\ngaussian-provider,\(tolerance),\(cells.count),\(candidateMismatchCount)")
    print("provider,epsilon,status,cells,calls_per_sample,samples,wall_median_ms,wall_p95_ms,cpu_median_ms,cpu_p95_ms,wall_ns_per_call,checksum")
    for (name, provider) in providers {
        let warmup = measureBoundProvider(provider, cells: cells, loops: 3, samples: 1)
        let result = measureBoundProvider(provider, cells: cells, loops: loops, samples: samples)
        let sortedWall = result.wall.sorted()
        let sortedCPU = result.cpu.sorted()
        let medianWall = sortedWall[sortedWall.count / 2]
        let p95Wall = sortedWall[Int(ceil(0.95 * Double(sortedWall.count))) - 1]
        let medianCPU = sortedCPU[sortedCPU.count / 2]
        let p95CPU = sortedCPU[Int(ceil(0.95 * Double(sortedCPU.count))) - 1]
        let calls = cells.count * loops
        print("\(name),\(tolerance),\(sampled.status),\(cells.count),\(calls),\(samples),\(medianWall),\(p95Wall),\(medianCPU),\(p95CPU),\(medianWall * 1e6 / Double(calls)),\(result.checksum + warmup.checksum)")
    }
}
