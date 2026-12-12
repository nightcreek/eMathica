import Foundation

public struct NVBRequest: Sendable {
    public let positionTolerance: Double
    public let maximumDepth: Int
    public let maximumTriangles: Int
    public let maximumEvaluations: Int
    public let cancellationToken: SamplingCancellationToken

    public init(positionTolerance: Double, maximumDepth: Int = 12,
                maximumTriangles: Int = 100_000, maximumEvaluations: Int = 1_000_000,
                cancellationToken: SamplingCancellationToken = SamplingCancellationToken()) {
        self.positionTolerance = positionTolerance
        self.maximumDepth = maximumDepth
        self.maximumTriangles = maximumTriangles
        self.maximumEvaluations = maximumEvaluations
        self.cancellationToken = cancellationToken
    }
}

public struct NVBParameterPoint: Equatable, Sendable {
    public let u: Double
    public let v: Double

    public init(u: Double, v: Double) {
        self.u = u
        self.v = v
    }
}

public struct NVBTriangleRecord: Sendable {
    private let firstParameterVertex: NVBParameterPoint
    private let secondParameterVertex: NVBParameterPoint
    private let thirdParameterVertex: NVBParameterPoint
    public let state: CellState
    public let depth: Int

    public var parameterVertices: [NVBParameterPoint] {
        [firstParameterVertex, secondParameterVertex, thirdParameterVertex]
    }

    fileprivate init(firstParameterVertex: NVBParameterPoint,
                     secondParameterVertex: NVBParameterPoint,
                     thirdParameterVertex: NVBParameterPoint,
                     state: CellState, depth: Int) {
        self.firstParameterVertex = firstParameterVertex
        self.secondParameterVertex = secondParameterVertex
        self.thirdParameterVertex = thirdParameterVertex
        self.state = state
        self.depth = depth
    }

    fileprivate var parameterArea: Double {
        abs((secondParameterVertex.u - firstParameterVertex.u)
            * (thirdParameterVertex.v - firstParameterVertex.v)
            - (secondParameterVertex.v - firstParameterVertex.v)
            * (thirdParameterVertex.u - firstParameterVertex.u)) / 2
    }
}

public struct NVBResult: Sendable {
    public let status: ExecutionStatus
    public let vertices: [MeshVertex]
    public let triangles: [Triangle]
    public let cells: [NVBTriangleRecord]
    public let evaluationCount: Int
    public let hessianBoundCount: Int
    public let refinementCount: Int
    public let closureSplitCount: Int
    public let maximumNeighborLevelDifference: Int
    public let coverageFraction: Double
    public let maximumCoveredCellErrorBound: Double?
    public let meshValidation: MeshValidation
}

/// Newest-vertex bisection on a compatible two-triangle square seed.
/// Refinement and conformity closure both bisect a triangle's reference edge;
/// non-reference dependencies are recursively split first.
public enum NVBAdaptiveSampler {
    public static func sample(_ surface: SurfaceDefinition, request: NVBRequest) -> NVBResult {
        guard request.positionTolerance.isFinite, request.positionTolerance > 0,
              (1...20).contains(request.maximumDepth), request.maximumTriangles >= 2,
              request.maximumEvaluations >= 0,
              surface.domain.u.lowerBound.isFinite, surface.domain.u.upperBound.isFinite,
              surface.domain.v.lowerBound.isFinite, surface.domain.v.upperBound.isFinite,
              surface.domain.area.isFinite, surface.domain.area > 0,
              surface.domain.u.upperBound > surface.domain.u.lowerBound,
              surface.domain.v.upperBound > surface.domain.v.lowerBound else {
            return emptyResult(status: .invalidRequest)
        }

        let gridScale = 1 << request.maximumDepth
        let p00 = NVBGridPoint(i: 0, j: 0)
        let p10 = NVBGridPoint(i: gridScale, j: 0)
        let p11 = NVBGridPoint(i: gridScale, j: gridScale)
        let p01 = NVBGridPoint(i: 0, j: gridScale)
        var nextIdentity = 2
        let topology = NVBTopology(leaves: [
            NVBLeaf(identity: 0, vertices: [p00, p10, p11], newest: p10, depth: 0,
                    state: .unresolved(reason: "not assessed"), needsRefinement: false, errorBound: nil),
            NVBLeaf(identity: 1, vertices: [p00, p11, p01], newest: p01, depth: 0,
                    state: .unresolved(reason: "not assessed"), needsRefinement: false, errorBound: nil),
        ])
        var hessianBoundCount = 0
        var refinementCount = 0
        var closureSplitCount = 0
        var budgetExceeded = false
        var cancelled = false

        func parameter(_ point: NVBGridPoint) -> NVBParameterPoint {
            NVBParameterPoint(
                u: surface.domain.u.lowerBound
                    + (surface.domain.u.upperBound - surface.domain.u.lowerBound) * Double(point.i) / Double(gridScale),
                v: surface.domain.v.lowerBound
                    + (surface.domain.v.upperBound - surface.domain.v.lowerBound) * Double(point.j) / Double(gridScale))
        }

        func record(for leaf: NVBLeaf, state: CellState) -> NVBTriangleRecord {
            NVBTriangleRecord(firstParameterVertex: parameter(leaf.vertices[0]),
                              secondParameterVertex: parameter(leaf.vertices[1]),
                              thirdParameterVertex: parameter(leaf.vertices[2]),
                              state: state, depth: leaf.depth)
        }

        func assess(_ leaf: inout NVBLeaf) {
            if !cancelled && request.cancellationToken.isCancelled { cancelled = true }
            if cancelled {
                leaf.state = .unexecuted
                leaf.needsRefinement = false
                leaf.errorBound = nil
                return
            }
            let points = leaf.vertices.map(parameter)
            let u0 = points.map(\.u).min()!, u1 = points.map(\.u).max()!
            let v0 = points.map(\.v).min()!, v1 = points.map(\.v).max()!
            let cell = ParameterCell(column: 0, row: 0, u: u0...u1, v: v0...v1)
            switch surface.selection(cell) {
            case .exclude:
                leaf.state = .excluded
                leaf.needsRefinement = false
                leaf.errorBound = nil
            case .unknown:
                if leaf.depth < request.maximumDepth {
                    leaf.state = .unresolved(reason: "selection refinement required")
                    leaf.needsRefinement = true
                } else {
                    leaf.state = .unresolved(reason: "selection remains unknown at maximum depth")
                    leaf.needsRefinement = false
                }
                leaf.errorBound = nil
            case .include:
                hessianBoundCount += 1
                guard let bound = surface.hessianOperatorNormUpperBound(cell),
                      bound.isFinite, bound >= 0 else {
                    leaf.state = .unresolved(reason: "no finite Hessian bound for the complete triangle box")
                    leaf.needsRefinement = false
                    leaf.errorBound = nil
                    return
                }
                let diameter = leaf.parameterDiameter(using: parameter)
                let squaredDiameter = (diameter * diameter).nextUp
                let error = bound == 0 ? 0 : (((bound * squaredDiameter).nextUp / 6).nextUp)
                guard error.isFinite else {
                    leaf.state = .unresolved(reason: "position bound overflowed")
                    leaf.needsRefinement = false
                    leaf.errorBound = nil
                    return
                }
                leaf.errorBound = error
                if error <= request.positionTolerance {
                    leaf.state = .included(errorBound: error)
                    leaf.needsRefinement = false
                } else if leaf.depth < request.maximumDepth {
                    leaf.state = .unresolved(reason: "refinement required")
                    leaf.needsRefinement = true
                } else {
                    leaf.state = .unresolved(reason: "maximum depth before requested position bound")
                    leaf.needsRefinement = false
                }
            }
        }

        var refinementQueue = NVBSeedPriorityQueue()
        for identity in topology.leaves.keys.sorted() {
            guard var leaf = topology.leaves[identity] else { continue }
            assess(&leaf)
            topology.leaves[identity] = leaf
            if leaf.needsRefinement {
                refinementQueue.insert(identity: leaf.identity, errorBound: leaf.errorBound ?? .infinity)
            }
        }

        while !cancelled, let selected = refinementQueue.popMax(),
              let seed = topology.leaves[selected.identity], seed.needsRefinement {
            var plan = NVBRefinementPlan(topology: topology, nextIdentity: nextIdentity,
                maximumDepth: request.maximumDepth, maximumTriangles: request.maximumTriangles,
                seedIdentity: seed.identity)
            guard plan.ensureBisected(seed.refinementEdge) else {
                if plan.exceededTriangleBudget {
                    budgetExceeded = true
                }
                if var leaf = topology.leaves[seed.identity] {
                    leaf.needsRefinement = false
                    leaf.state = .unresolved(reason: plan.failureReason ?? "NVB closure could not complete")
                    topology.leaves[seed.identity] = leaf
                }
                break
            }

            refinementCount += plan.splitCount
            closureSplitCount += plan.closureSplitCount
            nextIdentity = plan.nextIdentity
            let removedIdentities = plan.removedBaseIdentities.sorted()
            let addedLeaves = plan.addedLeaves.values.sorted { $0.identity < $1.identity }
            for identity in removedIdentities {
                topology.remove(identity)
                refinementQueue.remove(identity: identity)
            }
            for var leaf in addedLeaves {
                assess(&leaf)
                topology.insert(leaf)
                if leaf.needsRefinement {
                    refinementQueue.insert(identity: leaf.identity, errorBound: leaf.errorBound ?? .infinity)
                }
            }
        }

        let leaves = topology.orderedLeaves()

        var evaluations = 0
        var values: [NVBGridPoint: Vector3] = [:]
        var undefined = Set<NVBGridPoint>()
        var vertices: [MeshVertex] = []
        var vertexIndices: [NVBGridPoint: Int] = [:]
        var triangles: [Triangle] = []
        var records: [NVBTriangleRecord] = []
        var maximumErrorBound: Double?
        var stoppedOnEvaluationBudget = false

        func evaluate(_ point: NVBGridPoint) -> Vector3? {
            if let value = values[point] { return value }
            if undefined.contains(point) { return nil }
            guard evaluations < request.maximumEvaluations else {
                stoppedOnEvaluationBudget = true
                return nil
            }
            evaluations += 1
            let p = parameter(point)
            guard let value = surface.evaluate(p.u, p.v),
                  value.x.isFinite, value.y.isFinite, value.z.isFinite else {
                undefined.insert(point)
                return nil
            }
            values[point] = value
            return value
        }

        for var leaf in leaves {
            if !cancelled && request.cancellationToken.isCancelled { cancelled = true }
            if cancelled {
                leaf.state = .unexecuted
                records.append(record(for: leaf, state: .unexecuted))
                continue
            }
            if case .included(let bound) = leaf.state {
                var row: [Int] = []
                for point in leaf.vertices {
                    guard let position = evaluate(point) else {
                        leaf.state = stoppedOnEvaluationBudget
                            ? .unexecuted
                            : .unresolved(reason: "surface evaluator returned no finite point")
                        if stoppedOnEvaluationBudget { budgetExceeded = true }
                        break
                    }
                    let index: Int
                    if let existing = vertexIndices[point] {
                        index = existing
                    } else {
                        index = vertices.count
                        let p = parameter(point)
                        vertices.append(MeshVertex(parameter: (u: p.u, v: p.v), position: position))
                        vertexIndices[point] = index
                    }
                    row.append(index)
                }
                if row.count == 3 {
                    let triangle = Triangle(a: row[0], b: row[1], c: row[2])
                    if isNondegenerate(triangle, vertices: vertices) {
                        triangles.append(triangle)
                        maximumErrorBound = max(maximumErrorBound ?? 0, bound)
                    } else {
                        leaf.state = .unresolved(reason: "degenerate spatial triangle")
                    }
                }
            }
            records.append(record(for: leaf, state: leaf.state))
        }

        let includedArea = records.reduce(0.0) { sum, record in
            guard case .included = record.state else { return sum }
            return sum + record.parameterArea
        }
        let status: ExecutionStatus = cancelled ? .cancelled
            : budgetExceeded || stoppedOnEvaluationBudget ? .budgetExceeded : .completed
        compactMesh(vertices: &vertices, triangles: &triangles)
        return NVBResult(status: status, vertices: vertices, triangles: triangles, cells: records,
            evaluationCount: evaluations, hessianBoundCount: hessianBoundCount,
            refinementCount: refinementCount, closureSplitCount: closureSplitCount,
            maximumNeighborLevelDifference: maximumNeighborLevelDifference(leaves),
            coverageFraction: min(1, includedArea / surface.domain.area),
            maximumCoveredCellErrorBound: maximumErrorBound,
            meshValidation: validate(vertices: vertices, triangles: triangles))
    }

    private static func maximumNeighborLevelDifference(_ leaves: [NVBLeaf]) -> Int {
        var edgeDepths: [NVBEdge: [Int]] = [:]
        for leaf in leaves {
            for edge in leaf.edges { edgeDepths[edge, default: []].append(leaf.depth) }
        }
        return edgeDepths.values.filter { $0.count == 2 }
            .map { abs($0[0] - $0[1]) }.max() ?? 0
    }

    private static func validate(vertices: [MeshVertex], triangles: [Triangle]) -> MeshValidation {
        var invalid = 0, degenerate = 0
        var edgeUses: [NVBMeshEdge: (count: Int, orientation: Int)] = [:]
        for triangle in triangles {
            let ids = [triangle.a, triangle.b, triangle.c]
            guard ids.allSatisfy(vertices.indices.contains) else { invalid += 1; continue }
            let p = vertices[triangle.a].position
            let q = vertices[triangle.b].position
            let r = vertices[triangle.c].position
            let ux = q.x - p.x, uy = q.y - p.y, uz = q.z - p.z
            let vx = r.x - p.x, vy = r.y - p.y, vz = r.z - p.z
            let cx = uy * vz - uz * vy
            let cy = uz * vx - ux * vz
            let cz = ux * vy - uy * vx
            if !cx.isFinite || !cy.isFinite || !cz.isFinite || cx * cx + cy * cy + cz * cz == 0 {
                degenerate += 1
            }
            for (a, b) in [(triangle.a, triangle.b), (triangle.b, triangle.c), (triangle.c, triangle.a)] {
                let edge = NVBMeshEdge(a, b)
                let old = edgeUses[edge] ?? (0, 0)
                edgeUses[edge] = (old.count + 1, old.orientation + (a < b ? 1 : -1))
            }
        }
        return MeshValidation(invalidIndexCount: invalid, degenerateTriangleCount: degenerate,
            nonManifoldEdgeCount: edgeUses.values.filter { $0.count > 2 }.count,
            inconsistentInteriorEdgeCount: edgeUses.values.filter { $0.count == 2 && $0.orientation != 0 }.count,
            boundaryEdgeCount: edgeUses.values.filter { $0.count == 1 }.count)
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

    private static func emptyResult(status: ExecutionStatus) -> NVBResult {
        NVBResult(status: status, vertices: [], triangles: [], cells: [], evaluationCount: 0,
            hessianBoundCount: 0, refinementCount: 0, closureSplitCount: 0,
            maximumNeighborLevelDifference: 0, coverageFraction: 0,
            maximumCoveredCellErrorBound: nil,
            meshValidation: MeshValidation(invalidIndexCount: 0, degenerateTriangleCount: 0,
                nonManifoldEdgeCount: 0, inconsistentInteriorEdgeCount: 0, boundaryEdgeCount: 0))
    }
}

private struct NVBGridPoint: Hashable {
    let i: Int
    let j: Int
}

private struct NVBEdge: Hashable {
    let low: NVBGridPoint
    let high: NVBGridPoint

    init(_ a: NVBGridPoint, _ b: NVBGridPoint) {
        if a.i < b.i || (a.i == b.i && a.j <= b.j) { low = a; high = b }
        else { low = b; high = a }
    }
}

private struct NVBMeshEdge: Hashable {
    let low: Int
    let high: Int

    init(_ a: Int, _ b: Int) { low = min(a, b); high = max(a, b) }
}

private struct NVBLeaf {
    let identity: Int
    let vertices: [NVBGridPoint]
    let newest: NVBGridPoint
    let depth: Int
    var state: CellState
    var needsRefinement: Bool
    var errorBound: Double?

    var refinementEdge: NVBEdge {
        let endpoints = vertices.filter { $0 != newest }
        return NVBEdge(endpoints[0], endpoints[1])
    }

    var edges: [NVBEdge] {
        [NVBEdge(vertices[0], vertices[1]), NVBEdge(vertices[1], vertices[2]),
         NVBEdge(vertices[2], vertices[0])]
    }

    func contains(_ edge: NVBEdge) -> Bool { edges.contains(edge) }

    func parameterDiameter(using parameter: (NVBGridPoint) -> NVBParameterPoint) -> Double {
        let points = vertices.map(parameter)
        return max(
            edgeDiameter(points[0], points[1]),
            max(edgeDiameter(points[1], points[2]), edgeDiameter(points[2], points[0])))
    }

    private func edgeDiameter(_ lhs: NVBParameterPoint, _ rhs: NVBParameterPoint) -> Double {
        let du = outwardAbsoluteDifference(lhs.u, rhs.u)
        let dv = outwardAbsoluteDifference(lhs.v, rhs.v)
        return outwardEuclideanDistance(du, dv)
    }
}

private final class NVBTopology {
    var leaves: [Int: NVBLeaf]
    var edgeMembers: [NVBEdge: Set<Int>] = [:]

    init(leaves: [NVBLeaf]) {
        self.leaves = Dictionary(uniqueKeysWithValues: leaves.map { ($0.identity, $0) })
        for leaf in leaves {
            for edge in leaf.edges { edgeMembers[edge, default: []].insert(leaf.identity) }
        }
    }

    func orderedLeaves() -> [NVBLeaf] { leaves.values.sorted { $0.identity < $1.identity } }

    func remove(_ identity: Int) {
        guard let leaf = leaves.removeValue(forKey: identity) else { return }
        for edge in leaf.edges {
            edgeMembers[edge]?.remove(identity)
            if edgeMembers[edge]?.isEmpty == true { edgeMembers.removeValue(forKey: edge) }
        }
    }

    func insert(_ leaf: NVBLeaf) {
        leaves[leaf.identity] = leaf
        for edge in leaf.edges { edgeMembers[edge, default: []].insert(leaf.identity) }
    }
}

struct NVBSeedPriorityQueue {
    struct Entry: Equatable {
        let identity: Int
        let errorBound: Double
    }

    private var heap: [Entry] = []
    private var positions: [Int: Int] = [:]

    var isEmpty: Bool { heap.isEmpty }

    mutating func insert(identity: Int, errorBound: Double) {
        precondition(positions[identity] == nil)
        let index = heap.count
        heap.append(Entry(identity: identity, errorBound: errorBound))
        positions[identity] = index
        siftUp(from: index)
    }

    @discardableResult
    mutating func remove(identity: Int) -> Entry? {
        guard let index = positions[identity] else { return nil }
        let removed = heap[index]
        let lastIndex = heap.count - 1
        swapEntries(at: index, and: lastIndex)
        heap.removeLast()
        positions.removeValue(forKey: identity)
        if index < heap.count {
            siftUp(from: index)
            if let movedIndex = positions[heap[index].identity] {
                siftDown(from: movedIndex)
            }
        }
        return removed
    }

    mutating func popMax() -> Entry? {
        guard let first = heap.first else { return nil }
        return remove(identity: first.identity)
    }

    private func hasHigherPriority(_ lhs: Entry, than rhs: Entry) -> Bool {
        lhs.errorBound == rhs.errorBound
            ? lhs.identity < rhs.identity
            : lhs.errorBound > rhs.errorBound
    }

    private mutating func siftUp(from start: Int) {
        var index = start
        while index > 0 {
            let parent = (index - 1) / 2
            guard hasHigherPriority(heap[index], than: heap[parent]) else { break }
            swapEntries(at: index, and: parent)
            index = parent
        }
    }

    private mutating func siftDown(from start: Int) {
        var index = start
        while true {
            let left = index * 2 + 1
            guard left < heap.count else { return }
            let right = left + 1
            let child = right < heap.count && hasHigherPriority(heap[right], than: heap[left]) ? right : left
            guard hasHigherPriority(heap[child], than: heap[index]) else { return }
            swapEntries(at: index, and: child)
            index = child
        }
    }

    private mutating func swapEntries(at lhs: Int, and rhs: Int) {
        guard lhs != rhs else { return }
        heap.swapAt(lhs, rhs)
        positions[heap[lhs].identity] = lhs
        positions[heap[rhs].identity] = rhs
    }
}

private struct NVBRefinementPlan {
    private let topology: NVBTopology
    var removedBaseIdentities = Set<Int>()
    var addedLeaves: [Int: NVBLeaf] = [:]
    private var addedEdgeMembers: [NVBEdge: Set<Int>] = [:]
    var nextIdentity: Int
    private let maximumDepth: Int
    private let maximumTriangles: Int
    private let seedIdentity: Int
    var splitCount = 0
    var closureSplitCount = 0
    var exceededTriangleBudget = false
    var failureReason: String?

    init(topology: NVBTopology, nextIdentity: Int, maximumDepth: Int,
         maximumTriangles: Int, seedIdentity: Int) {
        self.topology = topology
        self.nextIdentity = nextIdentity
        self.maximumDepth = maximumDepth
        self.maximumTriangles = maximumTriangles
        self.seedIdentity = seedIdentity
    }

    mutating func ensureBisected(_ edge: NVBEdge, visiting: Set<NVBEdge> = []) -> Bool {
        guard !visiting.contains(edge) else {
            failureReason = "incompatible NVB reference-edge dependency cycle"
            return false
        }
        var visiting = visiting
        visiting.insert(edge)
        while let identity = activeIdentities(on: edge).first, let leaf = activeLeaf(identity) {
            if leaf.refinementEdge == edge {
                guard split(leaf, along: edge) else { return false }
            } else {
                guard ensureBisected(leaf.refinementEdge, visiting: visiting) else { return false }
            }
        }
        return true
    }

    private func activeLeaf(_ identity: Int) -> NVBLeaf? {
        if let added = addedLeaves[identity] { return added }
        guard !removedBaseIdentities.contains(identity) else { return nil }
        return topology.leaves[identity]
    }

    private func activeIdentities(on edge: NVBEdge) -> [Int] {
        let base = (topology.edgeMembers[edge] ?? []).filter { !removedBaseIdentities.contains($0) }
        let added = (addedEdgeMembers[edge] ?? []).filter { addedLeaves[$0] != nil }
        return base.union(added).sorted()
    }

    private mutating func remove(_ leaf: NVBLeaf) {
        if addedLeaves.removeValue(forKey: leaf.identity) != nil {
            for edge in leaf.edges {
                addedEdgeMembers[edge]?.remove(leaf.identity)
                if addedEdgeMembers[edge]?.isEmpty == true { addedEdgeMembers.removeValue(forKey: edge) }
            }
        } else {
            removedBaseIdentities.insert(leaf.identity)
        }
    }

    private mutating func insert(_ leaf: NVBLeaf) {
        addedLeaves[leaf.identity] = leaf
        for edge in leaf.edges { addedEdgeMembers[edge, default: []].insert(leaf.identity) }
    }

    private mutating func split(_ leaf: NVBLeaf, along edge: NVBEdge) -> Bool {
        let activeLeafCount = topology.leaves.count - removedBaseIdentities.count + addedLeaves.count
        guard leaf.depth < maximumDepth else {
            failureReason = "maximum depth prevents conforming closure"
            return false
        }
        guard activeLeafCount < maximumTriangles else {
            exceededTriangleBudget = true
            failureReason = "triangle budget prevents conforming closure"
            return false
        }
        let sumI = edge.low.i + edge.high.i
        let sumJ = edge.low.j + edge.high.j
        guard sumI.isMultiple(of: 2), sumJ.isMultiple(of: 2) else {
            failureReason = "midpoint is outside the maximum-depth parameter lattice"
            return false
        }
        let midpoint = NVBGridPoint(i: sumI / 2, j: sumJ / 2)
        let opposite = leaf.newest
        // Preserve a deterministic endpoint order from the parent triangle.
        let endpoints = leaf.vertices.filter { $0 != opposite }
        let a = endpoints[0], b = endpoints[1]
        guard NVBEdge(a, b) == edge else {
            failureReason = "selected NVB edge is not the leaf reference edge"
            return false
        }
        let first = normalized([opposite, a, midpoint])
        let second = normalized([opposite, midpoint, b])
        guard activeLeaf(leaf.identity) != nil else {
            failureReason = "leaf changed during conformity closure"
            return false
        }
        remove(leaf)
        insert(NVBLeaf(identity: nextIdentity, vertices: first, newest: midpoint, depth: leaf.depth + 1,
            state: .unresolved(reason: "not assessed"), needsRefinement: false, errorBound: nil))
        nextIdentity += 1
        insert(NVBLeaf(identity: nextIdentity, vertices: second, newest: midpoint, depth: leaf.depth + 1,
            state: .unresolved(reason: "not assessed"), needsRefinement: false, errorBound: nil))
        nextIdentity += 1
        splitCount += 1
        if leaf.identity != seedIdentity { closureSplitCount += 1 }
        return true
    }

    private func normalized(_ vertices: [NVBGridPoint]) -> [NVBGridPoint] {
        let a = vertices[0], b = vertices[1], c = vertices[2]
        let cross = (b.i - a.i) * (c.j - a.j) - (b.j - a.j) * (c.i - a.i)
        return cross > 0 ? vertices : [vertices[0], vertices[2], vertices[1]]
    }
}
