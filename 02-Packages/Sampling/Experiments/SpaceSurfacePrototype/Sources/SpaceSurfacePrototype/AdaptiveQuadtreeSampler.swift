import Foundation

public struct AdaptiveQuadtreeRequest: Sendable {
    public let positionTolerance: Double
    public let maximumDepth: Int
    public let maximumLeaves: Int
    public let maximumEvaluations: Int
    public let cancellationToken: SamplingCancellationToken

    public init(positionTolerance: Double, maximumDepth: Int = 12,
                maximumLeaves: Int = 100_000, maximumEvaluations: Int = 1_000_000,
                cancellationToken: SamplingCancellationToken = SamplingCancellationToken()) {
        self.positionTolerance = positionTolerance
        self.maximumDepth = maximumDepth
        self.maximumLeaves = maximumLeaves
        self.maximumEvaluations = maximumEvaluations
        self.cancellationToken = cancellationToken
    }
}

public struct AdaptiveCellRecord: Sendable {
    public let cell: ParameterCell
    public let state: CellState
    public let depth: Int
}

public struct AdaptiveQuadtreeResult: Sendable {
    public let status: ExecutionStatus
    public let vertices: [MeshVertex]
    public let triangles: [Triangle]
    public let cells: [AdaptiveCellRecord]
    public let evaluationCount: Int
    public let hessianBoundCount: Int
    public let refinementCount: Int
    public let closureSplitCount: Int
    public let maximumNeighborLevelDifference: Int
    public let coverageFraction: Double
    public let maximumCoveredCellErrorBound: Double?
    public let meshValidation: MeshValidation
}

/// Dyadic rectangle refinement with 2:1 leaf balance and a center fan on cells
/// with hanging edge vertices. The fan shares every transition edge with its
/// finer neighbor, so emitted triangles have no T-junctions.
public enum AdaptiveQuadtreeSampler {
    public static func sample(_ surface: SurfaceDefinition,
                              request: AdaptiveQuadtreeRequest) -> AdaptiveQuadtreeResult {
        guard request.positionTolerance.isFinite, request.positionTolerance > 0,
              request.maximumDepth >= 0, request.maximumDepth <= 20,
              request.maximumLeaves >= 1, request.maximumEvaluations >= 0,
              surface.domain.u.lowerBound.isFinite, surface.domain.u.upperBound.isFinite,
              surface.domain.v.lowerBound.isFinite, surface.domain.v.upperBound.isFinite,
              surface.domain.area.isFinite, surface.domain.area > 0,
              surface.domain.u.upperBound > surface.domain.u.lowerBound,
              surface.domain.v.upperBound > surface.domain.v.lowerBound else {
            return emptyResult(status: .invalidRequest)
        }

        let gridScale = 1 << request.maximumDepth
        var leaves = [QuadLeaf(cell: QuadCell(i: 0, j: 0, depth: 0), state: .unresolved(reason: "not assessed"))]
        var hessianBoundCount = 0
        var refinements = 0
        var closureSplits = 0
        var budgetExceeded = false
        var cancelled = false

        func parameterCell(_ cell: QuadCell) -> ParameterCell {
            let factor = 1 << (request.maximumDepth - cell.depth)
            let x0 = cell.i * factor
            let x1 = (cell.i + 1) * factor
            let y0 = cell.j * factor
            let y1 = (cell.j + 1) * factor
            let uSpan = surface.domain.u.upperBound - surface.domain.u.lowerBound
            let vSpan = surface.domain.v.upperBound - surface.domain.v.lowerBound
            let u0 = surface.domain.u.lowerBound + uSpan * Double(x0) / Double(gridScale)
            let u1 = surface.domain.u.lowerBound + uSpan * Double(x1) / Double(gridScale)
            let v0 = surface.domain.v.lowerBound + vSpan * Double(y0) / Double(gridScale)
            let v1 = surface.domain.v.lowerBound + vSpan * Double(y1) / Double(gridScale)
            return ParameterCell(column: x0, row: y0, u: u0...u1, v: v0...v1)
        }

        func stateFor(_ cell: QuadCell) -> CellState {
            if !cancelled && request.cancellationToken.isCancelled { cancelled = true }
            if cancelled { return .unexecuted }
            let params = parameterCell(cell)
            switch surface.selection(params) {
            case .exclude:
                return .excluded
            case .unknown:
                return cell.depth < request.maximumDepth
                    ? .unresolved(reason: "selection refinement required")
                    : .unresolved(reason: "selection remains unknown at maximum depth")
            case .include:
                hessianBoundCount += 1
                guard let bound = surface.hessianOperatorNormUpperBound(params),
                      bound.isFinite, bound >= 0 else {
                    return .unresolved(reason: "no finite Hessian bound for the complete cell")
                }
                let diameter = params.parameterDiameter
                let squaredDiameter = (diameter * diameter).nextUp
                let error = bound == 0 ? 0 : (((bound * squaredDiameter).nextUp / 6).nextUp)
                guard error.isFinite else { return .unresolved(reason: "position bound overflowed") }
                if error <= request.positionTolerance { return .included(errorBound: error) }
                if cell.depth >= request.maximumDepth {
                    return .unresolved(reason: "maximum depth before the requested position bound")
                }
                return .unresolved(reason: "refinement required")
            }
        }

        var leafCount = 1
        func requiresRefinement(_ state: CellState) -> Bool {
            guard case .unresolved(let reason) = state else { return false }
            return reason == "refinement required" || reason == "selection refinement required"
        }
        func refineForAccuracy(_ cell: QuadCell) -> [QuadLeaf] {
            let state = stateFor(cell)
            guard requiresRefinement(state) else { return [QuadLeaf(cell: cell, state: state)] }
            guard leafCount + 3 <= request.maximumLeaves else {
                budgetExceeded = true
                return [QuadLeaf(cell: cell, state: .unresolved(reason: "leaf budget prevents required refinement"))]
            }
            leafCount += 3
            refinements += 1
            return cell.children.flatMap(refineForAccuracy)
        }
        leaves = refineForAccuracy(leaves[0].cell)

        // Build edge-neighbor groups and split every coarse leaf that violates
        // 2:1 balance in a closure wave. Reassess each closure child for accuracy.
        while true {
            let analysis = balanceAnalysis(leaves, maxDepth: request.maximumDepth)
            guard !analysis.coarseLeafIndices.isEmpty else { break }
            var replacements: [Int: [QuadLeaf]] = [:]
            for index in analysis.coarseLeafIndices.sorted() {
                guard leafCount + 3 <= request.maximumLeaves else {
                    budgetExceeded = true
                    continue
                }
                let cell = leaves[index].cell
                leafCount += 3
                closureSplits += 1
                replacements[index] = cell.children.flatMap(refineForAccuracy)
            }
            let previousLeaves = leaves
            leaves = previousLeaves.indices.flatMap { replacements[$0] ?? [previousLeaves[$0]] }
            if budgetExceeded { break }
        }

        leaves.sort {
            if $0.cell.j != $1.cell.j { return $0.cell.j < $1.cell.j }
            if $0.cell.i != $1.cell.i { return $0.cell.i < $1.cell.i }
            return $0.cell.depth < $1.cell.depth
        }

        let allBoundaryKeys = Set(leaves.flatMap { $0.cell.corners(maxDepth: request.maximumDepth) })
        var boundaryKeysByX: [Int: [GridIndex]] = [:]
        var boundaryKeysByY: [Int: [GridIndex]] = [:]
        for key in allBoundaryKeys {
            boundaryKeysByX[key.i, default: []].append(key)
            boundaryKeysByY[key.j, default: []].append(key)
        }
        for x in boundaryKeysByX.keys {
            boundaryKeysByX[x]?.sort { $0.j < $1.j }
        }
        for y in boundaryKeysByY.keys {
            boundaryKeysByY[y]?.sort { $0.i < $1.i }
        }
        var vertices: [MeshVertex] = []
        var indices: [GridIndex: Int] = [:]
        var values: [GridIndex: CachedEvaluation] = [:]
        var evaluations = 0
        var triangles: [Triangle] = []
        var records: [AdaptiveCellRecord] = []
        var maxError: Double?
        var stoppedOnEvaluationBudget = false

        func position(for key: GridIndex) -> Vector3? {
            if let cached = values[key] {
                switch cached {
                case .value(let point): return point
                case .undefined: return nil
                }
            }
            guard evaluations < request.maximumEvaluations else {
                stoppedOnEvaluationBudget = true
                return nil
            }
            let u = surface.domain.u.lowerBound
                + (surface.domain.u.upperBound - surface.domain.u.lowerBound) * Double(key.i) / Double(gridScale)
            let v = surface.domain.v.lowerBound
                + (surface.domain.v.upperBound - surface.domain.v.lowerBound) * Double(key.j) / Double(gridScale)
            evaluations += 1
            guard let point = surface.evaluate(u, v), point.x.isFinite, point.y.isFinite, point.z.isFinite else {
                values[key] = .undefined
                return nil
            }
            values[key] = .value(point)
            return point
        }

        for leaf in leaves {
            var state = leaf.state
            var cellTriangles: [Triangle] = []
            if !cancelled && request.cancellationToken.isCancelled { cancelled = true }
            if cancelled {
                records.append(AdaptiveCellRecord(cell: parameterCell(leaf.cell),
                    state: .unexecuted, depth: leaf.cell.depth))
                continue
            }
            if case .included(let bound) = state {
                let boundary = leaf.cell.boundaryKeys(fromX: boundaryKeysByX, fromY: boundaryKeysByY,
                                                       maxDepth: request.maximumDepth)
                let hasHangingVertices = boundary.count > 4
                let centerKey = leaf.cell.center(maxDepth: request.maximumDepth)
                let keys = hasHangingVertices ? boundary + [centerKey] : boundary
                var pointIndices: [GridIndex: Int] = [:]
                var pointValues: [GridIndex: Vector3] = [:]
                var failed = false
                for key in keys {
                    guard let point = position(for: key) else { failed = true; break }
                    pointValues[key] = point
                }

                if !failed {
                    for key in keys {
                        let point = pointValues[key]!
                        let index: Int
                        if let existing = indices[key] {
                            index = existing
                        } else {
                            index = vertices.count
                            vertices.append(MeshVertex(parameter: (u: parameterU(key.i), v: parameterV(key.j)), position: point))
                            indices[key] = index
                        }
                        pointIndices[key] = index
                    }
                }

                if failed {
                    if stoppedOnEvaluationBudget {
                        state = .unexecuted
                        budgetExceeded = true
                    } else {
                        state = .unresolved(reason: "surface evaluator returned no finite point")
                    }
                } else if hasHangingVertices {
                    let center = pointIndices[centerKey]!
                    for i in boundary.indices {
                        let next = (i + 1) % boundary.count
                        cellTriangles.append(Triangle(a: center, b: pointIndices[boundary[i]]!, c: pointIndices[boundary[next]]!))
                    }
                } else {
                    let corners = leaf.cell.corners(maxDepth: request.maximumDepth)
                    let ids = corners.map { pointIndices[$0]! }
                    cellTriangles = [Triangle(a: ids[0], b: ids[1], c: ids[2]),
                                     Triangle(a: ids[0], b: ids[2], c: ids[3])]
                }
                if !failed {
                    if cellTriangles.allSatisfy({ isNondegenerate($0, vertices: vertices) }) {
                        triangles.append(contentsOf: cellTriangles)
                        maxError = max(maxError ?? 0, bound)
                    } else {
                        state = .unresolved(reason: "degenerate spatial triangle")
                    }
                }
            }
            records.append(AdaptiveCellRecord(cell: parameterCell(leaf.cell), state: state, depth: leaf.cell.depth))
        }

        compactMesh(vertices: &vertices, triangles: &triangles)
        let validation = validate(vertices: vertices, triangles: triangles)
        let balanceDelta = balanceAnalysis(leaves, maxDepth: request.maximumDepth).maximumNeighborLevelDifference
        let includedArea = records.reduce(0.0) { sum, record in
            if case .included = record.state {
                return sum + (record.cell.u.upperBound - record.cell.u.lowerBound)
                    * (record.cell.v.upperBound - record.cell.v.lowerBound)
            }
            return sum
        }
        let area = surface.domain.area
        let status: ExecutionStatus = cancelled ? .cancelled
            : budgetExceeded || stoppedOnEvaluationBudget ? .budgetExceeded : .completed
        return AdaptiveQuadtreeResult(status: status, vertices: vertices, triangles: triangles,
            cells: records, evaluationCount: evaluations, hessianBoundCount: hessianBoundCount,
            refinementCount: refinements, closureSplitCount: closureSplits,
            maximumNeighborLevelDifference: balanceDelta,
            coverageFraction: min(1, includedArea / area), maximumCoveredCellErrorBound: maxError,
            meshValidation: validation)

        func parameterU(_ index: Int) -> Double {
            surface.domain.u.lowerBound
                + (surface.domain.u.upperBound - surface.domain.u.lowerBound) * Double(index) / Double(gridScale)
        }
        func parameterV(_ index: Int) -> Double {
            surface.domain.v.lowerBound
                + (surface.domain.v.upperBound - surface.domain.v.lowerBound) * Double(index) / Double(gridScale)
        }
    }

    private static func balanceAnalysis(_ leaves: [QuadLeaf], maxDepth: Int)
        -> (coarseLeafIndices: Set<Int>, maximumNeighborLevelDifference: Int) {
        guard let firstDepth = leaves.first?.cell.depth else { return ([], 0) }
        if leaves.dropFirst().allSatisfy({ $0.cell.depth == firstDepth }) { return ([], 0) }

        let gridScale = 1 << maxDepth
        let denseBucketCount = 2 * (gridScale + 1)
        let usesDenseBuckets = maxDepth <= 14 && leaves.count >= denseBucketCount
        // At depth 14 this table has 32,770 entries (about 512 KiB at the
        // current 16-byte EdgeBuckets stride); deeper or low-occupancy grids stay sparse.
        var denseGroups = [EdgeBuckets](repeating: EdgeBuckets(),
                                        count: usesDenseBuckets ? denseBucketCount : 0)
        var sparseGroups: [EdgeLine: EdgeBuckets] = [:]
        for (index, leaf) in leaves.enumerated() {
            let range = leaf.cell.range(maxDepth: maxDepth)
            func append(_ line: EdgeLine, negative: Bool, interval: CellEdge) {
                if usesDenseBuckets {
                    let groupIndex = line.axis == .vertical
                        ? line.coordinate
                        : gridScale + 1 + line.coordinate
                    if negative {
                        denseGroups[groupIndex].negative.append(interval)
                    } else {
                        denseGroups[groupIndex].positive.append(interval)
                    }
                } else {
                    if negative {
                        sparseGroups[line, default: EdgeBuckets()].negative.append(interval)
                    } else {
                        sparseGroups[line, default: EdgeBuckets()].positive.append(interval)
                    }
                }
            }
            append(EdgeLine(axis: .vertical, coordinate: range.x0), negative: false,
                   interval: CellEdge(leafIndex: index, lower: range.y0, upper: range.y1, depth: leaf.cell.depth))
            append(EdgeLine(axis: .vertical, coordinate: range.x1), negative: true,
                   interval: CellEdge(leafIndex: index, lower: range.y0, upper: range.y1, depth: leaf.cell.depth))
            append(EdgeLine(axis: .horizontal, coordinate: range.y0), negative: false,
                   interval: CellEdge(leafIndex: index, lower: range.x0, upper: range.x1, depth: leaf.cell.depth))
            append(EdgeLine(axis: .horizontal, coordinate: range.y1), negative: true,
                   interval: CellEdge(leafIndex: index, lower: range.x0, upper: range.x1, depth: leaf.cell.depth))
        }

        var coarse = Set<Int>()
        var maximum = 0
        func inspect(_ group: EdgeBuckets) {
            guard !group.negative.isEmpty && !group.positive.isEmpty else { return }
            let negative = group.negative.sorted { $0.lower < $1.lower }
            let positive = group.positive.sorted { $0.lower < $1.lower }
            var left = 0
            var right = 0
            while left < negative.count && right < positive.count {
                let a = negative[left], b = positive[right]
                if max(a.lower, b.lower) < min(a.upper, b.upper) {
                    let difference = abs(a.depth - b.depth)
                    maximum = max(maximum, difference)
                    if difference > 1 { coarse.insert(a.depth < b.depth ? a.leafIndex : b.leafIndex) }
                }
                if a.upper <= b.upper { left += 1 }
                if b.upper <= a.upper { right += 1 }
            }
        }
        if usesDenseBuckets {
            for group in denseGroups { inspect(group) }
        } else {
            for group in sparseGroups.values { inspect(group) }
        }
        return (coarse, maximum)
    }

    private static func validate(vertices: [MeshVertex], triangles: [Triangle]) -> MeshValidation {
        var invalid = 0
        var degenerate = 0
        var edgeUses: [UndirectedEdge: (count: Int, orientation: Int)] = [:]
        for triangle in triangles {
            let ids = [triangle.a, triangle.b, triangle.c]
            guard ids.allSatisfy({ vertices.indices.contains($0) }) else { invalid += 1; continue }
            let p = vertices[triangle.a].position
            let q = vertices[triangle.b].position
            let r = vertices[triangle.c].position
            let ux = q.x - p.x, uy = q.y - p.y, uz = q.z - p.z
            let vx = r.x - p.x, vy = r.y - p.y, vz = r.z - p.z
            let cx = uy * vz - uz * vy
            let cy = uz * vx - ux * vz
            let cz = ux * vy - uy * vx
            if !cx.isFinite || !cy.isFinite || !cz.isFinite || cx * cx + cy * cy + cz * cz == 0 { degenerate += 1 }
            for (a, b) in [(triangle.a, triangle.b), (triangle.b, triangle.c), (triangle.c, triangle.a)] {
                let edge = UndirectedEdge(a, b)
                let old = edgeUses[edge] ?? (0, 0)
                edgeUses[edge] = (old.count + 1, old.orientation + (a < b ? 1 : -1))
            }
        }
        let nonManifold = edgeUses.values.filter { $0.count > 2 }.count
        let inconsistent = edgeUses.values.filter { $0.count == 2 && $0.orientation != 0 }.count
        let boundary = edgeUses.values.filter { $0.count == 1 }.count
        return MeshValidation(invalidIndexCount: invalid, degenerateTriangleCount: degenerate,
            nonManifoldEdgeCount: nonManifold, inconsistentInteriorEdgeCount: inconsistent, boundaryEdgeCount: boundary)
    }

    private static func isNondegenerate(_ triangle: Triangle, vertices: [MeshVertex]) -> Bool {
        let p = vertices[triangle.a].position, q = vertices[triangle.b].position, r = vertices[triangle.c].position
        return spatialTriangleIsNumericallyNondegenerate(p, q, r)
    }

    private static func compactMesh(vertices: inout [MeshVertex], triangles: inout [Triangle]) {
        let used = Set(triangles.flatMap { [$0.a, $0.b, $0.c] })
        var remap: [Int: Int] = [:]
        var compact: [MeshVertex] = []
        for (oldIndex, vertex) in vertices.enumerated() where used.contains(oldIndex) {
            remap[oldIndex] = compact.count
            compact.append(vertex)
        }
        triangles = triangles.map { Triangle(a: remap[$0.a]!, b: remap[$0.b]!, c: remap[$0.c]!) }
        vertices = compact
    }

    private static func emptyResult(status: ExecutionStatus) -> AdaptiveQuadtreeResult {
        AdaptiveQuadtreeResult(status: status, vertices: [], triangles: [], cells: [], evaluationCount: 0,
            hessianBoundCount: 0, refinementCount: 0, closureSplitCount: 0,
            maximumNeighborLevelDifference: 0, coverageFraction: 0,
            maximumCoveredCellErrorBound: nil,
            meshValidation: MeshValidation(invalidIndexCount: 0, degenerateTriangleCount: 0,
                nonManifoldEdgeCount: 0, inconsistentInteriorEdgeCount: 0, boundaryEdgeCount: 0))
    }
}

private struct QuadCell: Equatable {
    let i: Int
    let j: Int
    let depth: Int

    var children: [QuadCell] {
        let next = depth + 1
        return [QuadCell(i: 2 * i, j: 2 * j, depth: next),
                QuadCell(i: 2 * i + 1, j: 2 * j, depth: next),
                QuadCell(i: 2 * i + 1, j: 2 * j + 1, depth: next),
                QuadCell(i: 2 * i, j: 2 * j + 1, depth: next)]
    }

    func range(maxDepth: Int) -> (x0: Int, x1: Int, y0: Int, y1: Int) {
        let scale = 1 << (maxDepth - depth)
        return (i * scale, (i + 1) * scale, j * scale, (j + 1) * scale)
    }

    func touches(_ other: QuadCell, maxDepth: Int) -> Bool {
        let a = range(maxDepth: maxDepth), b = other.range(maxDepth: maxDepth)
        let vertical = (a.x1 == b.x0 || b.x1 == a.x0) && max(a.y0, b.y0) < min(a.y1, b.y1)
        let horizontal = (a.y1 == b.y0 || b.y1 == a.y0) && max(a.x0, b.x0) < min(a.x1, b.x1)
        return vertical || horizontal
    }

    func corners(maxDepth: Int) -> [GridIndex] {
        let r = range(maxDepth: maxDepth)
        return [GridIndex(i: r.x0, j: r.y0), GridIndex(i: r.x1, j: r.y0),
                GridIndex(i: r.x1, j: r.y1), GridIndex(i: r.x0, j: r.y1)]
    }

    func center(maxDepth: Int) -> GridIndex {
        let r = range(maxDepth: maxDepth)
        return GridIndex(i: (r.x0 + r.x1) / 2, j: (r.y0 + r.y1) / 2)
    }

    func boundaryKeys(fromX byX: [Int: [GridIndex]], fromY byY: [Int: [GridIndex]],
                      maxDepth: Int) -> [GridIndex] {
        let r = range(maxDepth: maxDepth)
        let bottom = (byY[r.y0] ?? []).filter { $0.i >= r.x0 && $0.i <= r.x1 }
        let right = (byX[r.x1] ?? []).filter { $0.j > r.y0 && $0.j <= r.y1 }
        let top = (byY[r.y1] ?? []).filter { $0.i < r.x1 && $0.i >= r.x0 }.reversed()
        let left = (byX[r.x0] ?? []).filter { $0.j > r.y0 && $0.j < r.y1 }.reversed()
        return bottom + right + top + left
    }
}

private struct QuadLeaf {
    let cell: QuadCell
    var state: CellState
}

private enum EdgeAxis: Hashable {
    case horizontal
    case vertical
}

private struct EdgeLine: Hashable {
    let axis: EdgeAxis
    let coordinate: Int
}

private struct EdgeBuckets {
    var negative: [CellEdge] = []
    var positive: [CellEdge] = []
}

private struct CellEdge {
    let leafIndex: Int
    let lower: Int
    let upper: Int
    let depth: Int
}

private struct GridIndex: Hashable {
    let i: Int
    let j: Int
}

private enum CachedEvaluation {
    case value(Vector3)
    case undefined
}

private struct UndirectedEdge: Hashable {
    let low: Int
    let high: Int
    init(_ a: Int, _ b: Int) { low = min(a, b); high = max(a, b) }
}
