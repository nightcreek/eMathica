import Darwin
import Foundation
import SpaceSurfacePrototype

struct ProbeMetrics {
    let status: String
    let vertices: Int
    let triangles: Int
    let cells: Int
    let evaluations: Int
    let coverage: Double
    let unresolved: Int
    let unexecuted: Int
    let bound: Double?
    let meshErrors: Int
    let peakRSS: Int64
    let vertexArrayBytes: Int
    let triangleArrayBytes: Int
    let cellArrayBytes: Int
    let p50Milliseconds: Double
    let p95Milliseconds: Double
    let timedCalls: Int
    let normalAngleBound: Double?
    let normalGradientBound: Double?
    let normalScanAngle: Double?
}

func meshErrors(_ validation: MeshValidation) -> Int {
    validation.invalidIndexCount + validation.degenerateTriangleCount
        + validation.nonManifoldEdgeCount + validation.inconsistentInteriorEdgeCount
}

func milliseconds(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) * 1_000 + Double(components.attoseconds) / 1e15
}

func measure<T>(repeats: Int, operation: () -> T) -> (T, Double, Double) {
    if repeats == 1 {
        let start = ContinuousClock.now
        let result = operation()
        let elapsed = milliseconds(start.duration(to: .now))
        return (result, elapsed, elapsed)
    }
    for _ in 0..<3 { _ = operation() }
    var latest: T!
    var times = [Double]()
    for _ in 0..<repeats {
        let start = ContinuousClock.now
        latest = operation()
        times.append(milliseconds(start.duration(to: .now)))
    }
    times.sort()
    return (latest, times[times.count / 2], times[min(times.count - 1, Int(ceil(Double(times.count) * 0.95)) - 1)])
}

func anisotropicGaussianBound(_ cell: ParameterCell) -> Double? {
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
    let uu = 2 * scaleU * gu * gv + 4 * scaleU * scaleU * maxSquaredExp(u, scale: scaleU) * gv
    let vv = 2 * scaleV * gu * gv + 4 * scaleV * scaleV * maxSquaredExp(v, scale: scaleV) * gu
    let uv = 4 * scaleU * scaleV * maxAbsExp(u, scale: scaleU) * maxAbsExp(v, scale: scaleV)
    return (sqrt(uu * uu + vv * vv + 2 * uv * uv) * (1 + 1e-12)).nextUp
}

func peakRSSBytes() -> Int64 {
    var usage = rusage()
    guard getrusage(RUSAGE_SELF, &usage) == 0 else { return -1 }
    return Int64(usage.ru_maxrss)
}

func cellHessianBound(_ fixture: String, _ cell: ParameterCell) -> Double? {
    switch fixture {
    case "plane": return 0
    case "paraboloid", "saddle": return 1
    case "gaussian": return 3
    case "offset-anisotropic-gaussian": return anisotropicGaussianBound(cell)
    default: return nil
    }
}

func gradient(_ fixture: String, _ u: Double, _ v: Double) -> (Double, Double)? {
    switch fixture {
    case "plane": return (0, 0)
    case "paraboloid": return (u, v)
    case "saddle": return (u, -v)
    case "gaussian":
        let z = exp(-(u * u + v * v))
        return (-2 * u * z, -2 * v * z)
    case "offset-anisotropic-gaussian":
        let du = u - 0.23, dv = v + 0.17
        let z = exp(-50 * du * du - 120 * dv * dv)
        return (-100 * du * z, -240 * dv * z)
    default: return nil
    }
}

func gradientRanges(_ fixture: String, _ cell: ParameterCell) -> (u: ClosedRange<Double>, v: ClosedRange<Double>)? {
    switch fixture {
    case "plane": return (0...0, 0...0)
    case "paraboloid": return (cell.u, cell.v)
    case "saddle": return (cell.u, (-cell.v.upperBound)...(-cell.v.lowerBound))
    case "gaussian": return gaussianGradientRanges(cell, scaleU: 1, scaleV: 1, centerU: 0, centerV: 0)
    case "offset-anisotropic-gaussian": return gaussianGradientRanges(cell, scaleU: 50, scaleV: 120, centerU: 0.23, centerV: -0.17)
    default: return nil
    }
}

func gaussianGradientRanges(_ cell: ParameterCell, scaleU: Double, scaleV: Double,
                           centerU: Double, centerV: Double) -> (u: ClosedRange<Double>, v: ClosedRange<Double>) {
    func productRange(_ x: ClosedRange<Double>, centerX: Double, scaleX: Double,
                      y: ClosedRange<Double>, centerY: Double, scaleY: Double) -> ClosedRange<Double> {
        let shifted = (x.lowerBound - centerX)...(x.upperBound - centerX)
        var candidates = [shifted.lowerBound, shifted.upperBound]
        let critical = 1 / sqrt(2 * scaleX)
        candidates.append(contentsOf: [critical, -critical].filter(shifted.contains))
        let derivativeValues = candidates.map { -2 * scaleX * $0 * exp(-scaleX * $0 * $0) }
        let y0 = y.lowerBound - centerY, y1 = y.upperBound - centerY
        let farthestY = max(abs(y0), abs(y1))
        let nearestY = y0 <= 0 && y1 >= 0 ? 0 : min(abs(y0), abs(y1))
        let expMinimum = exp(-scaleY * farthestY * farthestY)
        let expMaximum = exp(-scaleY * nearestY * nearestY)
        let products = derivativeValues.flatMap { value in [value * expMinimum, value * expMaximum] }
        return (products.min() ?? -.infinity)...(products.max() ?? .infinity)
    }
    return (productRange(cell.u, centerX: centerU, scaleX: scaleU,
                         y: cell.v, centerY: centerV, scaleY: scaleV),
            productRange(cell.v, centerX: centerV, scaleX: scaleV,
                         y: cell.u, centerY: centerU, scaleY: scaleU))
}

func affineGradient(_ a: MeshVertex, _ b: MeshVertex, _ c: MeshVertex) -> (u: Double, v: Double)? {
    let du1 = b.parameter.u - a.parameter.u, dv1 = b.parameter.v - a.parameter.v
    let du2 = c.parameter.u - a.parameter.u, dv2 = c.parameter.v - a.parameter.v
    let dz1 = b.position.z - a.position.z, dz2 = c.position.z - a.position.z
    let determinant = du1 * dv2 - dv1 * du2
    guard determinant.isFinite, determinant != 0 else { return nil }
    let u = (dz1 * dv2 - dv1 * dz2) / determinant
    let v = (du1 * dz2 - dz1 * du2) / determinant
    guard u.isFinite, v.isFinite else { return nil }
    return (u, v)
}

func normalEvidence(fixture: String, vertices: [MeshVertex], triangles: [Triangle]) ->
    (hessianBound: Double?, gradientBound: Double?, scan: Double?) {
    var maximumBound = 0.0
    var boundsComplete = true
    var maximumGradientBound = 0.0
    var gradientBoundsComplete = true
    var maximumScan = 0.0
    var scanComplete = true
    for triangle in triangles {
        let a = vertices[triangle.a], b = vertices[triangle.b], c = vertices[triangle.c]
        let minU = min(a.parameter.u, b.parameter.u, c.parameter.u)
        let maxU = max(a.parameter.u, b.parameter.u, c.parameter.u)
        let minV = min(a.parameter.v, b.parameter.v, c.parameter.v)
        let maxV = max(a.parameter.v, b.parameter.v, c.parameter.v)
        let cell = ParameterCell(column: 0, row: 0, u: minU...maxU, v: minV...maxV)
        if let m = cellHessianBound(fixture, cell),
           let angle = NormalAngleBound.graphAngle(at: a.parameter, b.parameter, c.parameter,
                                                   hessianNormUpperBound: m) {
            maximumBound = max(maximumBound, angle)
        } else {
            boundsComplete = false
        }
        if let affine = affineGradient(a, b, c),
           let angle = subdividedGradientAngleBound(fixture: fixture,
                triangle: (a.parameter, b.parameter, c.parameter), affine: affine, depth: 2) {
            maximumGradientBound = max(maximumGradientBound, angle)
        } else {
            gradientBoundsComplete = false
        }

        let e1 = Vector3(b.position.x - a.position.x, b.position.y - a.position.y, b.position.z - a.position.z)
        let e2 = Vector3(c.position.x - a.position.x, c.position.y - a.position.y, c.position.z - a.position.z)
        let face = Vector3(e1.y * e2.z - e1.z * e2.y,
                           e1.z * e2.x - e1.x * e2.z,
                           e1.x * e2.y - e1.y * e2.x)
        let faceNorm = hypot(hypot(face.x, face.y), face.z)
        guard faceNorm.isFinite, faceNorm > 0 else { scanComplete = false; continue }
        let unitFace = Vector3(face.x / faceNorm, face.y / faceNorm, face.z / faceNorm)
        for i in 0...8 {
            for j in 0...(8 - i) {
                let alpha = Double(i) / 8, beta = Double(j) / 8, gamma = 1 - alpha - beta
                let u = alpha * a.parameter.u + beta * b.parameter.u + gamma * c.parameter.u
                let v = alpha * a.parameter.v + beta * b.parameter.v + gamma * c.parameter.v
                guard let slope = gradient(fixture, u, v) else { scanComplete = false; continue }
                let normalLength = hypot(hypot(slope.0, slope.1), 1)
                let exact = Vector3(-slope.0 / normalLength, -slope.1 / normalLength, 1 / normalLength)
                let cross = Vector3(unitFace.y * exact.z - unitFace.z * exact.y,
                                   unitFace.z * exact.x - unitFace.x * exact.z,
                                   unitFace.x * exact.y - unitFace.y * exact.x)
                let sine = hypot(hypot(cross.x, cross.y), cross.z)
                let cosine = unitFace.x * exact.x + unitFace.y * exact.y + unitFace.z * exact.z
                maximumScan = max(maximumScan, atan2(sine, cosine))
            }
        }
    }
    return (boundsComplete ? maximumBound : nil,
            gradientBoundsComplete ? maximumGradientBound : nil,
            scanComplete ? maximumScan : nil)
}

func subdividedGradientAngleBound(fixture: String,
    triangle: ((u: Double, v: Double), (u: Double, v: Double), (u: Double, v: Double)),
    affine: (u: Double, v: Double), depth: Int) -> Double? {
    let points = [triangle.0, triangle.1, triangle.2]
    let cell = ParameterCell(column: 0, row: 0,
        u: points.map(\.u).min()!...points.map(\.u).max()!,
        v: points.map(\.v).min()!...points.map(\.v).max()!)
    guard let ranges = gradientRanges(fixture, cell) else { return nil }
    if depth == 0 {
        return NormalAngleBound.graphAngle(affineGradient: affine,
            enclosedSurfaceGradientU: ranges.u, enclosedSurfaceGradientV: ranges.v)
    }
    func midpoint(_ lhs: (u: Double, v: Double), _ rhs: (u: Double, v: Double)) -> (u: Double, v: Double) {
        (lhs.u / 2 + rhs.u / 2, lhs.v / 2 + rhs.v / 2)
    }
    let ab = midpoint(triangle.0, triangle.1)
    let bc = midpoint(triangle.1, triangle.2)
    let ca = midpoint(triangle.2, triangle.0)
    let children = [(triangle.0, ab, ca), (ab, triangle.1, bc),
                    (ca, bc, triangle.2), (ab, bc, ca)]
    var maximum = 0.0
    for child in children {
        guard let bound = subdividedGradientAngleBound(fixture: fixture,
            triangle: child, affine: affine, depth: depth - 1) else { return nil }
        maximum = max(maximum, bound)
    }
    return maximum
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 3 else {
    fatalError("usage: SpaceMemoryProbe <fixture> <epsilon> <uniform|nvb|quadtree> [baseline] [repeats=N]")
}
let fixture = arguments[0]
guard let epsilon = Double(arguments[1]), epsilon.isFinite, epsilon > 0 else {
    fatalError("epsilon must be finite and positive")
}
let strategy = arguments[2]
let baseline = arguments.dropFirst(3).contains("baseline")
let repeats = arguments.compactMap { argument -> Int? in
    guard argument.hasPrefix("repeats=") else { return nil }
    return Int(argument.dropFirst("repeats=".count))
}.first ?? 1
guard repeats >= 1, repeats <= 1_000 else { fatalError("repeats must be in 1...1000") }
let domain = Rectangle2D(u: -1...1, v: -1...1)
let curvatureBound: Double
let surface: SurfaceDefinition
switch fixture {
case "plane":
    curvatureBound = 0
    surface = SurfaceDefinition(name: "memory-plane", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in curvatureBound })
case "paraboloid":
    curvatureBound = 1
    surface = SurfaceDefinition(name: "memory-paraboloid", domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u + v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in curvatureBound })
case "saddle":
    curvatureBound = 1
    surface = SurfaceDefinition(name: "memory-saddle", domain: domain,
        evaluate: { u, v in Vector3(u, v, (u * u - v * v) / 2) },
        hessianOperatorNormUpperBound: { _ in curvatureBound })
case "gaussian":
    // For f=exp(-(u²+v²)), the Hessian Frobenius norm is <3 on [-1,1]².
    curvatureBound = 3
    surface = SurfaceDefinition(name: "memory-gaussian", domain: domain,
        evaluate: { u, v in Vector3(u, v, exp(-(u * u + v * v))) },
        hessianOperatorNormUpperBound: { _ in curvatureBound })
case "offset-anisotropic-gaussian":
    let root = ParameterCell(column: 0, row: 0, u: domain.u, v: domain.v)
    guard let bound = anisotropicGaussianBound(root), bound.isFinite, bound > 0 else {
        fatalError("failed to bound offset anisotropic Gaussian Hessian")
    }
    curvatureBound = bound
    surface = SurfaceDefinition(name: "memory-offset-anisotropic-gaussian", domain: domain,
        evaluate: { u, v in
            Vector3(u, v, exp(-50 * (u - 0.23) * (u - 0.23) - 120 * (v + 0.17) * (v + 0.17)))
        },
        hessianOperatorNormUpperBound: anisotropicGaussianBound)
default:
    fatalError("unsupported fixture: \(fixture)")
}
let uniformN = max(1, Int(ceil(sqrt(4 * curvatureBound / (3 * epsilon)))))
let uniformRequest = Request(subdivisionsPerAxis: uniformN)
let adaptiveRequest = AdaptiveQuadtreeRequest(positionTolerance: epsilon, maximumDepth: 12)
let nvbRequest = NVBRequest(positionTolerance: epsilon, maximumDepth: 12,
    maximumTriangles: 100_000, maximumEvaluations: 1_000_000)

let metrics: ProbeMetrics?
let baselineRSS: Int64?
if baseline {
    metrics = nil
    baselineRSS = peakRSSBytes()
} else {
    baselineRSS = nil
    switch strategy {
    case "uniform":
        let (result, p50, p95) = measure(repeats: repeats) {
            SurfaceGridSampler.sample(surface, request: uniformRequest)
        }
        let peakRSS = peakRSSBytes()
        let normals = normalEvidence(fixture: fixture, vertices: result.vertices, triangles: result.triangles)
        metrics = ProbeMetrics(status: String(describing: result.status),
            vertices: result.vertices.count, triangles: result.triangles.count,
            cells: result.cells.count, evaluations: result.evaluationCount,
            coverage: result.coveredParameterAreaFraction,
            unresolved: result.unresolvedCellCount, unexecuted: result.unexecutedCellCount,
            bound: result.maximumCoveredCellErrorBound, meshErrors: meshErrors(result.meshValidation),
            peakRSS: peakRSS,
            vertexArrayBytes: result.vertices.capacity * MemoryLayout<MeshVertex>.stride,
            triangleArrayBytes: result.triangles.capacity * MemoryLayout<Triangle>.stride,
            cellArrayBytes: result.cells.capacity * MemoryLayout<CellRecord>.stride,
            p50Milliseconds: p50, p95Milliseconds: p95, timedCalls: repeats,
            normalAngleBound: normals.hessianBound, normalGradientBound: normals.gradientBound,
            normalScanAngle: normals.scan)
    case "quadtree":
        let (result, p50, p95) = measure(repeats: repeats) {
            AdaptiveQuadtreeSampler.sample(surface, request: adaptiveRequest)
        }
        let unresolved = result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count
        let unexecuted = result.cells.filter { $0.state == .unexecuted }.count
        let peakRSS = peakRSSBytes()
        let normals = normalEvidence(fixture: fixture, vertices: result.vertices, triangles: result.triangles)
        metrics = ProbeMetrics(status: String(describing: result.status),
            vertices: result.vertices.count, triangles: result.triangles.count,
            cells: result.cells.count, evaluations: result.evaluationCount,
            coverage: result.coverageFraction, unresolved: unresolved, unexecuted: unexecuted,
            bound: result.maximumCoveredCellErrorBound, meshErrors: meshErrors(result.meshValidation),
            peakRSS: peakRSS,
            vertexArrayBytes: result.vertices.capacity * MemoryLayout<MeshVertex>.stride,
            triangleArrayBytes: result.triangles.capacity * MemoryLayout<Triangle>.stride,
            cellArrayBytes: result.cells.capacity * MemoryLayout<AdaptiveCellRecord>.stride,
            p50Milliseconds: p50, p95Milliseconds: p95, timedCalls: repeats,
            normalAngleBound: normals.hessianBound, normalGradientBound: normals.gradientBound,
            normalScanAngle: normals.scan)
    case "nvb":
        let (result, p50, p95) = measure(repeats: repeats) {
            NVBAdaptiveSampler.sample(surface, request: nvbRequest)
        }
        let unresolved = result.cells.filter { if case .unresolved = $0.state { true } else { false } }.count
        let unexecuted = result.cells.filter { $0.state == .unexecuted }.count
        let peakRSS = peakRSSBytes()
        let normals = normalEvidence(fixture: fixture, vertices: result.vertices, triangles: result.triangles)
        metrics = ProbeMetrics(status: String(describing: result.status),
            vertices: result.vertices.count, triangles: result.triangles.count,
            cells: result.cells.count, evaluations: result.evaluationCount,
            coverage: result.coverageFraction, unresolved: unresolved, unexecuted: unexecuted,
            bound: result.maximumCoveredCellErrorBound, meshErrors: meshErrors(result.meshValidation),
            peakRSS: peakRSS,
            vertexArrayBytes: result.vertices.capacity * MemoryLayout<MeshVertex>.stride,
            triangleArrayBytes: result.triangles.capacity * MemoryLayout<Triangle>.stride,
            cellArrayBytes: result.cells.capacity * MemoryLayout<NVBTriangleRecord>.stride,
            p50Milliseconds: p50, p95Milliseconds: p95, timedCalls: repeats,
            normalAngleBound: normals.hessianBound, normalGradientBound: normals.gradientBound,
            normalScanAngle: normals.scan)
    default:
        fatalError("unsupported strategy: \(strategy)")
    }
}
if let metrics {
    let bound = metrics.bound.map(String.init(describing:)) ?? "unknown"
    let normalBound = metrics.normalAngleBound.map(String.init(describing:)) ?? "unknown"
    let normalGradientBound = metrics.normalGradientBound.map(String.init(describing:)) ?? "unknown"
    let normalScan = metrics.normalScanAngle.map(String.init(describing:)) ?? "unknown"
    print("SPACE_MEMORY_PROBE mode=sample fixture=\(fixture) epsilon=\(epsilon) strategy=\(strategy) status=\(metrics.status) vertices=\(metrics.vertices) triangles=\(metrics.triangles) cells=\(metrics.cells) evaluations=\(metrics.evaluations) evaluations_per_call=\(metrics.evaluations) timed_calls=\(metrics.timedCalls) p50_ms=\(metrics.p50Milliseconds) p95_ms=\(metrics.p95Milliseconds) coverage=\(metrics.coverage) unresolved=\(metrics.unresolved) unexecuted=\(metrics.unexecuted) bound=\(bound) normal_angle_hessian_bound=\(normalBound) normal_angle_gradient_bound=\(normalGradientBound) normal_scan_rad=\(normalScan) mesh_errors=\(metrics.meshErrors) vertex_array_bytes=\(metrics.vertexArrayBytes) triangle_array_bytes=\(metrics.triangleArrayBytes) cell_array_bytes=\(metrics.cellArrayBytes) arrays_total_bytes=\(metrics.vertexArrayBytes + metrics.triangleArrayBytes + metrics.cellArrayBytes) peak_rss_bytes=\(metrics.peakRSS)")
} else {
    print("SPACE_MEMORY_PROBE mode=baseline fixture=\(fixture) epsilon=\(epsilon) strategy=\(strategy) peak_rss_bytes=\(baselineRSS ?? -1)")
}
