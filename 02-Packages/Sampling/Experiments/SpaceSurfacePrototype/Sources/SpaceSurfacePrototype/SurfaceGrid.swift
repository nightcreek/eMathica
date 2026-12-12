import Foundation

/// Upper bound on the Euclidean norm of a vector whose nonnegative component
/// magnitudes are finite binary64 values. Every arithmetic operation is rounded
/// upward by one representable value after the default round-to-nearest result.
func outwardEuclideanDistance(_ dx: Double, _ dy: Double) -> Double {
    guard dx.isFinite, dy.isFinite, dx >= 0, dy >= 0 else { return .infinity }
    let scale = max(dx, dy)
    guard scale > 0 else { return 0 }
    let smaller = min(dx, dy)
    guard smaller > 0 else { return scale }
    let ratio = (smaller / scale).nextUp
    let ratioSquared = (ratio * ratio).nextUp
    let sum = (1 + ratioSquared).nextUp
    let root = sum.squareRoot().nextUp
    return (scale * root).nextUp
}

/// Encloses the exact nonnegative difference between two finite binary64
/// endpoints. A zero-width range remains exactly zero.
func outwardAbsoluteDifference(_ lhs: Double, _ rhs: Double) -> Double {
    guard lhs.isFinite, rhs.isFinite else { return .infinity }
    guard lhs != rhs else { return 0 }
    return abs(lhs - rhs).nextUp
}

public struct Vector3: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    fileprivate var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }

    fileprivate func subtracting(_ other: Self) -> Self {
        Self(x - other.x, y - other.y, z - other.z)
    }

    fileprivate func cross(_ other: Self) -> Self {
        Self(y * other.z - z * other.y,
             z * other.x - x * other.z,
             x * other.y - y * other.x)
    }

    fileprivate var squaredNorm: Double { x * x + y * y + z * z }
}

/// Rejects triangles whose area is too small relative to their longest edge
/// to give a stable orientation in binary64. This is a conservative numerical
/// quality gate, not a proof that the underlying exact triangle is degenerate.
func spatialTriangleIsNumericallyNondegenerate(_ p: Vector3, _ q: Vector3, _ r: Vector3) -> Bool {
    let ux = q.x - p.x, uy = q.y - p.y, uz = q.z - p.z
    let vx = r.x - p.x, vy = r.y - p.y, vz = r.z - p.z
    let wx = r.x - q.x, wy = r.y - q.y, wz = r.z - q.z
    guard ux.isFinite, uy.isFinite, uz.isFinite,
          vx.isFinite, vy.isFinite, vz.isFinite,
          wx.isFinite, wy.isFinite, wz.isFinite else { return false }
    let scale = max(max(max(abs(ux), abs(uy)), max(abs(uz), abs(vx))),
                    max(max(abs(vy), abs(vz)), max(max(abs(wx), abs(wy)), abs(wz))))
    guard scale.isFinite, scale > 0 else { return false }
    let ax = ux / scale, ay = uy / scale, az = uz / scale
    let bx = vx / scale, by = vy / scale, bz = vz / scale
    let cxEdge = wx / scale, cyEdge = wy / scale, czEdge = wz / scale
    let cx = ay * bz - az * by
    let cy = az * bx - ax * bz
    let cz = ax * by - ay * bx
    let longestEdgeSquared = max(ax * ax + ay * ay + az * az,
                                 max(bx * bx + by * by + bz * bz,
                                     cxEdge * cxEdge + cyEdge * cyEdge + czEdge * czEdge))
    guard longestEdgeSquared.isFinite, longestEdgeSquared > 0 else { return false }
    let relativeDoubleArea = hypot(hypot(cx, cy), cz) / longestEdgeSquared
    return relativeDoubleArea.isFinite && relativeDoubleArea > 64 * Double.ulpOfOne
}

public struct Rectangle2D: Equatable, Sendable {
    public let u: ClosedRange<Double>
    public let v: ClosedRange<Double>

    public init(u: ClosedRange<Double>, v: ClosedRange<Double>) {
        self.u = u
        self.v = v
    }

    public var area: Double { (u.upperBound - u.lowerBound) * (v.upperBound - v.lowerBound) }
}

public struct ParameterCell: Equatable, Sendable {
    public let column: Int
    public let row: Int
    public let u: ClosedRange<Double>
    public let v: ClosedRange<Double>

    public init(column: Int, row: Int, u: ClosedRange<Double>, v: ClosedRange<Double>) {
        self.column = column
        self.row = row
        self.u = u
        self.v = v
    }

    public var parameterDiameter: Double {
        let widthU = outwardAbsoluteDifference(u.upperBound, u.lowerBound)
        let widthV = outwardAbsoluteDifference(v.upperBound, v.lowerBound)
        return outwardEuclideanDistance(widthU, widthV)
    }

    fileprivate var corners: [(Int, Int, Double, Double)] {
        [
            (column, row, u.lowerBound, v.lowerBound),
            (column + 1, row, u.upperBound, v.lowerBound),
            (column + 1, row + 1, u.upperBound, v.upperBound),
            (column, row + 1, u.lowerBound, v.upperBound),
        ]
    }
}

public enum CellSelection: Sendable {
    case include
    case exclude
    case unknown
}

/// Conservatively classifies a rectangle against a closed circular domain.
/// The interval arithmetic encloses subtraction, squaring and addition under
/// IEEE binary64 round-to-nearest operations. Tangent-only cells remain unknown.
package func circularDiskSelection(
    cell: ParameterCell,
    centerU: Double,
    centerV: Double,
    radius: Double
) -> CellSelection {
    guard centerU.isFinite, centerV.isFinite, radius.isFinite, radius >= 0,
          cell.u.lowerBound.isFinite, cell.u.upperBound.isFinite,
          cell.v.lowerBound.isFinite, cell.v.upperBound.isFinite else { return .unknown }

    func subtractOutward(_ range: ClosedRange<Double>, _ value: Double) -> ClosedRange<Double>? {
        let lowerDifference = range.lowerBound - value
        let upperDifference = range.upperBound - value
        let lower = range.lowerBound == value ? 0 : lowerDifference.nextDown
        let upper = range.upperBound == value ? 0 : upperDifference.nextUp
        guard !lower.isNaN, !upper.isNaN, lower <= upper else { return nil }
        return lower...upper
    }

    func squaredMagnitudeBounds(_ range: ClosedRange<Double>) -> (minimum: Double, maximum: Double)? {
        let minimumMagnitude: Double
        if range.lowerBound <= 0 && range.upperBound >= 0 {
            minimumMagnitude = 0
        } else {
            minimumMagnitude = min(abs(range.lowerBound), abs(range.upperBound))
        }
        let maximumMagnitude = max(abs(range.lowerBound), abs(range.upperBound))
        let minimumSquare = minimumMagnitude == 0
            ? 0 : max(0, (minimumMagnitude * minimumMagnitude).nextDown)
        let maximumSquare = maximumMagnitude == 0
            ? 0 : (maximumMagnitude * maximumMagnitude).nextUp
        guard minimumSquare.isFinite, !maximumSquare.isNaN else { return nil }
        return (minimumSquare, maximumSquare)
    }

    func addNonnegativeOutward(_ lhs: Double, _ rhs: Double, upper: Bool) -> Double {
        if lhs == 0 { return rhs }
        if rhs == 0 { return lhs }
        let sum = lhs + rhs
        return upper ? sum.nextUp : max(0, sum.nextDown)
    }

    guard let shiftedU = subtractOutward(cell.u, centerU),
          let shiftedV = subtractOutward(cell.v, centerV),
          let uSquared = squaredMagnitudeBounds(shiftedU),
          let vSquared = squaredMagnitudeBounds(shiftedV) else { return .unknown }

    let minimumDistanceSquared = addNonnegativeOutward(uSquared.minimum, vSquared.minimum, upper: false)
    let maximumDistanceSquared = addNonnegativeOutward(uSquared.maximum, vSquared.maximum, upper: true)
    let radiusSquaredMinimum = radius == 0 ? 0 : max(0, (radius * radius).nextDown)
    let radiusSquaredMaximum = radius == 0 ? 0 : (radius * radius).nextUp
    guard !minimumDistanceSquared.isNaN, !maximumDistanceSquared.isNaN,
          !radiusSquaredMinimum.isNaN, !radiusSquaredMaximum.isNaN else { return .unknown }

    if maximumDistanceSquared <= radiusSquaredMinimum { return .include }
    if minimumDistanceSquared > radiusSquaredMaximum { return .exclude }
    return .unknown
}

/// A bound provider must enclose the bilinear operator norm of the vector Hessian
/// throughout the complete parameter cell. Returning nil means no usable enclosure.
public struct SurfaceDefinition: Sendable {
    public let name: String
    public let domain: Rectangle2D
    public let evaluate: @Sendable (Double, Double) -> Vector3?
    public let hessianOperatorNormUpperBound: @Sendable (ParameterCell) -> Double?
    public let selection: @Sendable (ParameterCell) -> CellSelection

    public init(
        name: String,
        domain: Rectangle2D,
        evaluate: @escaping @Sendable (Double, Double) -> Vector3?,
        hessianOperatorNormUpperBound: @escaping @Sendable (ParameterCell) -> Double?,
        selection: @escaping @Sendable (ParameterCell) -> CellSelection = { _ in .include }
    ) {
        self.name = name
        self.domain = domain
        self.evaluate = evaluate
        self.hessianOperatorNormUpperBound = hessianOperatorNormUpperBound
        self.selection = selection
    }
}

public struct Request: Sendable {
    public let subdivisionsPerAxis: Int
    public let maximumEvaluations: Int
    public let cancellationToken: SamplingCancellationToken

    public init(subdivisionsPerAxis: Int, maximumEvaluations: Int = .max,
                cancellationToken: SamplingCancellationToken = SamplingCancellationToken()) {
        self.subdivisionsPerAxis = subdivisionsPerAxis
        self.maximumEvaluations = maximumEvaluations
        self.cancellationToken = cancellationToken
    }
}

/// Thread-safe cooperative cancellation for the experimental Space samplers.
/// Samplers poll it between cells or atomic conformity/refinement operations.
public final class SamplingCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

public struct MeshVertex: Equatable, Sendable {
    public let parameter: (u: Double, v: Double)
    public let position: Vector3

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.parameter.u == rhs.parameter.u && lhs.parameter.v == rhs.parameter.v && lhs.position == rhs.position
    }
}

public struct Triangle: Equatable, Sendable {
    public let a: Int
    public let b: Int
    public let c: Int
}

public enum CellState: Equatable, Sendable {
    case included(errorBound: Double)
    case excluded
    case unresolved(reason: String)
    case unexecuted
}

public struct CellRecord: Equatable, Sendable {
    public let column: Int
    public let row: Int
    public let state: CellState
}

public enum ExecutionStatus: Equatable, Sendable {
    case completed
    case budgetExceeded
    case cancelled
    case invalidRequest
}

public struct MeshValidation: Equatable, Sendable {
    public let invalidIndexCount: Int
    public let degenerateTriangleCount: Int
    public let nonManifoldEdgeCount: Int
    public let inconsistentInteriorEdgeCount: Int
    public let boundaryEdgeCount: Int

    public var isLocallyConsistent: Bool {
        invalidIndexCount == 0 && degenerateTriangleCount == 0
            && nonManifoldEdgeCount == 0 && inconsistentInteriorEdgeCount == 0
    }
}

public struct Result: Sendable {
    public let status: ExecutionStatus
    public let vertices: [MeshVertex]
    public let triangles: [Triangle]
    public let cells: [CellRecord]
    public let evaluationCount: Int
    public let hessianBoundCount: Int
    public let peakVertexCount: Int
    public let peakTriangleCount: Int
    public let maximumCoveredCellErrorBound: Double?
    public let meshValidation: MeshValidation

    public var requestedCellCount: Int { cells.count }
    public var includedCellCount: Int { cells.filter { if case .included = $0.state { true } else { false } }.count }
    public var excludedCellCount: Int { cells.filter { if case .excluded = $0.state { true } else { false } }.count }
    public var unresolvedCellCount: Int { cells.filter { if case .unresolved = $0.state { true } else { false } }.count }
    public var unexecutedCellCount: Int { cells.filter { $0.state == .unexecuted }.count }

    public var coveredParameterAreaFraction: Double {
        guard !cells.isEmpty else { return 0 }
        return Double(includedCellCount) / Double(cells.count)
    }

    public var fullyResolved: Bool { unresolvedCellCount == 0 && unexecutedCellCount == 0 }
}

enum GridDiagonal: Equatable, Sendable {
    case positiveSlope
    case negativeSlope
}

struct EvaluatorTimingMetrics {
    private(set) var evaluationCount = 0
    private(set) var elapsedNanoseconds = 0.0

    mutating func record(_ duration: Duration) {
        let components = duration.components
        elapsedNanoseconds += Double(components.seconds) * 1_000_000_000
            + Double(components.attoseconds) / 1_000_000_000
        evaluationCount += 1
    }
}

public enum SurfaceGridSampler {
    public static func sample(_ surface: SurfaceDefinition, request: Request) -> Result {
        let n = request.subdivisionsPerAxis
        return sampleRectangular(surface, subdivisionsU: n, subdivisionsV: n,
            maximumEvaluations: request.maximumEvaluations, diagonal: .positiveSlope,
            cancellationToken: request.cancellationToken)
    }

    static func sampleRectangular(
        _ surface: SurfaceDefinition,
        subdivisionsU: Int,
        subdivisionsV: Int,
        maximumEvaluations: Int = .max,
        diagonal: GridDiagonal,
        cancellationToken: SamplingCancellationToken = SamplingCancellationToken()
    ) -> Result {
        var noTimingMetrics: EvaluatorTimingMetrics?
        return sampleRectangular(surface, subdivisionsU: subdivisionsU, subdivisionsV: subdivisionsV,
            maximumEvaluations: maximumEvaluations, diagonal: diagonal, cancellationToken: cancellationToken,
            evaluatorTiming: &noTimingMetrics)
    }

    static func sampleRectangular(
        _ surface: SurfaceDefinition,
        subdivisionsU: Int,
        subdivisionsV: Int,
        maximumEvaluations: Int,
        diagonal: GridDiagonal,
        cancellationToken: SamplingCancellationToken = SamplingCancellationToken(),
        evaluatorTiming: inout EvaluatorTimingMetrics?
    ) -> Result {
        let nu = subdivisionsU, nv = subdivisionsV
        let cellCount = nu.multipliedReportingOverflow(by: nv)
        guard nu > 0, nv > 0, nu < Int.max, nv < Int.max,
              !cellCount.overflow, maximumEvaluations >= 0,
              surface.domain.area.isFinite, surface.domain.area > 0 else {
            return emptyResult(status: .invalidRequest)
        }

        let du = (surface.domain.u.upperBound - surface.domain.u.lowerBound) / Double(nu)
        let dv = (surface.domain.v.upperBound - surface.domain.v.lowerBound) / Double(nv)
        var records: [CellRecord] = []
        records.reserveCapacity(cellCount.partialValue)
        var evaluations: [GridIndex: Vector3] = [:]
        var vertices: [MeshVertex] = []
        var vertexIndices: [GridIndex: Int] = [:]
        var triangles: [Triangle] = []
        var evaluationCount = 0
        var boundCount = 0
        var maximumErrorBound: Double?
        var budgetExceeded = false
        var cancelled = false

        func cellAt(_ column: Int, _ row: Int) -> ParameterCell {
            let u0 = surface.domain.u.lowerBound + Double(column) * du
            let u1 = column == nu - 1 ? surface.domain.u.upperBound : u0 + du
            let v0 = surface.domain.v.lowerBound + Double(row) * dv
            let v1 = row == nv - 1 ? surface.domain.v.upperBound : v0 + dv
            return ParameterCell(column: column, row: row, u: u0...u1, v: v0...v1)
        }

        func evaluated(_ index: GridIndex, u: Double, v: Double) -> VertexEvaluation {
            if let cached = evaluations[index] { return .value(cached) }
            guard evaluationCount < maximumEvaluations else { return .budget }
            evaluationCount += 1
            let start = evaluatorTiming == nil ? nil : ContinuousClock.now
            let evaluatedPosition = surface.evaluate(u, v)
            if let start { evaluatorTiming?.record(start.duration(to: .now)) }
            guard let value = evaluatedPosition, value.isFinite else { return .undefined }
            evaluations[index] = value
            return .value(value)
        }

        for row in 0..<nv {
            for column in 0..<nu {
                if !cancelled && cancellationToken.isCancelled { cancelled = true }
                if cancelled {
                    records.append(CellRecord(column: column, row: row, state: .unexecuted))
                    continue
                }
                if budgetExceeded {
                    records.append(CellRecord(column: column, row: row, state: .unexecuted))
                    continue
                }
                let cell = cellAt(column, row)
                switch surface.selection(cell) {
                case .exclude:
                    records.append(CellRecord(column: column, row: row, state: .excluded))
                    continue
                case .unknown:
                    records.append(CellRecord(column: column, row: row, state: .unresolved(reason: "cell selection is unknown")))
                    continue
                case .include:
                    break
                }

                boundCount += 1
                guard let hessianBound = surface.hessianOperatorNormUpperBound(cell),
                      hessianBound.isFinite, hessianBound >= 0 else {
                    records.append(CellRecord(column: column, row: row, state: .unresolved(reason: "no finite Hessian bound for the complete cell")))
                    continue
                }

                var evaluatedCorners: [(GridIndex, Double, Double, Vector3)] = []
                var failure: VertexEvaluationFailure?
                for (i, j, u, v) in cell.corners {
                    let gridIndex = GridIndex(column: i, row: j)
                    switch evaluated(gridIndex, u: u, v: v) {
                    case .value(let position):
                        evaluatedCorners.append((gridIndex, u, v, position))
                    case .undefined:
                        failure = .undefined
                    case .budget:
                        failure = .budget
                    }
                    if failure != nil { break }
                }
                if let failure {
                    if failure == .budget {
                        budgetExceeded = true
                        records.append(CellRecord(column: column, row: row, state: .unexecuted))
                    } else {
                        records.append(CellRecord(column: column, row: row,
                            state: .unresolved(reason: "surface evaluator returned no finite point")))
                    }
                    continue
                }

                let cornerPositions = evaluatedCorners.map(\.3)
                let triangleCorners: [(Int, Int, Int)] = diagonal == .positiveSlope
                    ? [(0, 1, 2), (0, 2, 3)]
                    : [(0, 1, 3), (1, 2, 3)]
                guard triangleCorners.allSatisfy({ triangle in
                    spatialTriangleIsNumericallyNondegenerate(
                        cornerPositions[triangle.0], cornerPositions[triangle.1], cornerPositions[triangle.2])
                }) else {
                    records.append(CellRecord(column: column, row: row, state: .unresolved(reason: "degenerate spatial triangle")))
                    continue
                }

                let diameter = cell.parameterDiameter
                let errorBound = hessianBound == 0 ? 0
                    : ((hessianBound * (diameter * diameter).nextUp).nextUp / 6).nextUp
                guard errorBound.isFinite else {
                    records.append(CellRecord(column: column, row: row, state: .unresolved(reason: "position bound overflowed")))
                    continue
                }

                var cellVertices: [Int] = []
                for (gridIndex, u, v, position) in evaluatedCorners {
                    if let existing = vertexIndices[gridIndex] {
                        cellVertices.append(existing)
                    } else {
                        let index = vertices.count
                        vertices.append(MeshVertex(parameter: (u, v), position: position))
                        vertexIndices[gridIndex] = index
                        cellVertices.append(index)
                    }
                }
                for (a, b, c) in triangleCorners {
                    triangles.append(Triangle(a: cellVertices[a], b: cellVertices[b], c: cellVertices[c]))
                }
                maximumErrorBound = max(maximumErrorBound ?? 0, errorBound)
                records.append(CellRecord(column: column, row: row, state: .included(errorBound: errorBound)))
            }
        }

        let validation = validate(vertices: vertices, triangles: triangles)
        return Result(
            status: cancelled ? .cancelled : budgetExceeded ? .budgetExceeded : .completed,
            vertices: vertices,
            triangles: triangles,
            cells: records,
            evaluationCount: evaluationCount,
            hessianBoundCount: boundCount,
            peakVertexCount: vertices.count,
            peakTriangleCount: triangles.count,
            maximumCoveredCellErrorBound: maximumErrorBound,
            meshValidation: validation
        )
    }

    private static func validate(vertices: [MeshVertex], triangles: [Triangle]) -> MeshValidation {
        var invalid = 0
        var degenerate = 0
        var edgeUses: [UndirectedEdge: (count: Int, orientation: Int)] = [:]
        for triangle in triangles {
            let indices = [triangle.a, triangle.b, triangle.c]
            guard indices.allSatisfy({ vertices.indices.contains($0) }) else {
                invalid += 1
                continue
            }
            let p = vertices[triangle.a].position
            let q = vertices[triangle.b].position
            let r = vertices[triangle.c].position
            if !spatialTriangleIsNumericallyNondegenerate(p, q, r) { degenerate += 1 }
            for (a, b) in [(triangle.a, triangle.b), (triangle.b, triangle.c), (triangle.c, triangle.a)] {
                let edge = UndirectedEdge(a, b)
                let sign = a < b ? 1 : -1
                let old = edgeUses[edge] ?? (0, 0)
                edgeUses[edge] = (old.count + 1, old.orientation + sign)
            }
        }
        let nonManifold = edgeUses.values.filter { $0.count > 2 }.count
        let inconsistent = edgeUses.values.filter { $0.count == 2 && $0.orientation != 0 }.count
        let boundary = edgeUses.values.filter { $0.count == 1 }.count
        return MeshValidation(invalidIndexCount: invalid, degenerateTriangleCount: degenerate,
            nonManifoldEdgeCount: nonManifold, inconsistentInteriorEdgeCount: inconsistent,
            boundaryEdgeCount: boundary)
    }

    private static func emptyResult(status: ExecutionStatus) -> Result {
        Result(status: status, vertices: [], triangles: [], cells: [], evaluationCount: 0,
            hessianBoundCount: 0, peakVertexCount: 0, peakTriangleCount: 0,
            maximumCoveredCellErrorBound: nil,
            meshValidation: MeshValidation(invalidIndexCount: 0, degenerateTriangleCount: 0,
                nonManifoldEdgeCount: 0, inconsistentInteriorEdgeCount: 0, boundaryEdgeCount: 0))
    }
}

private struct GridIndex: Hashable {
    let column: Int
    let row: Int
}

private enum VertexEvaluation {
    case value(Vector3)
    case undefined
    case budget
}

private enum VertexEvaluationFailure: Equatable {
    case undefined
    case budget
}

private struct UndirectedEdge: Hashable {
    let low: Int
    let high: Int

    init(_ a: Int, _ b: Int) {
        low = min(a, b)
        high = max(a, b)
    }
}
