import Foundation

/// Exact integer address on the dyadic parameter grid used by the experimental
/// Quadtree and NVB samplers. Topology decisions use integer predicates.
public struct SurfaceGridPoint: Hashable, Comparable, Sendable {
    public let x: Int64
    public let y: Int64

    public init(x: Int64, y: Int64) { self.x = x; self.y = y }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.x == rhs.x ? lhs.y < rhs.y : lhs.x < rhs.x
    }
}

public struct SurfaceComplexFaceInput: Sendable {
    public let vertices: [SurfaceGridPoint]
    public let state: CoverageState
    public let errorBound: Double?

    public init(vertices: [SurfaceGridPoint], state: CoverageState, errorBound: Double? = nil) {
        self.vertices = vertices; self.state = state; self.errorBound = errorBound
    }
}

public enum SurfaceComplexBuildError: Error, Equatable {
    case invalidGrid
    case invalidFace(Int)
    case arithmeticOverflow
    case invalidEdgeIncidence
    case invalidBoundary
    case incompleteDomain
    case disconnectedComplex
}

public enum SurfaceComplexAtom: Equatable, Sendable {
    case face(Int)
    case edge(Int)
    case vertex(Int)
}

public struct SurfaceComplexEdge: Equatable, Sendable {
    /// Indices into `SurfaceCellComplex.vertices`, ordered lexicographically.
    public let endpoints: (Int, Int)
    /// Faces incident to this unique, open edge atom.
    public let incidentFaces: [Int]
    public let orientationSum: Int
    public var isBoundary: Bool { incidentFaces.count == 1 }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.endpoints == rhs.endpoints && lhs.incidentFaces == rhs.incidentFaces
            && lhs.orientationSum == rhs.orientationSum
    }
}

public struct SurfaceComplexFace: Equatable, Sendable {
    public let vertices: [Int]
    public let edges: [Int]
    public let doubledGridArea: Int64
    public let state: CoverageState
    public let errorBound: Double?
}

public struct SurfaceComplexValidation: Equatable, Sendable {
    public let vertexCount: Int
    public let edgeCount: Int
    public let faceCount: Int
    public let boundaryEdgeCount: Int
    public let eulerCharacteristic: Int
    public let doubledArea: Int64
    public let boundaryConnected: Bool
    /// Pairwise exact crossing checks are performed only for bounded-size diagnostic fixtures.
    public let pairwiseCrossingCheckPerformed: Bool
    /// The incidence, simple square boundary, convex positive faces, and exact area form
    /// a polygonal 2-chain whose winding number is one throughout the parameter square.
    /// This certifies parameter-domain coverage; it says nothing about a 3D embedding.
    public let parameterDomainCoverageCertified: Bool
}

/// A 2D cell complex: disjoint face interiors, unique open edge strata, and
/// unique vertex strata. Faces can be quads or triangles. For rectilinear
/// quadtree faces, hanging-edge points split the coarse edge into unique atoms.
/// Triangle input must already be conforming on non-axis-aligned edges.
public struct SurfaceCellComplex: Sendable {
    public let gridScale: Int64
    public let gridPoints: [SurfaceGridPoint]
    public let vertices: [SurfaceGridPoint]
    public let edges: [SurfaceComplexEdge]
    public let faces: [SurfaceComplexFace]
    public let validation: SurfaceComplexValidation
    private let areaScale: Double

    public var faceAtomRange: Range<Int> { 0..<faces.count }
    public var edgeAtomRange: Range<Int> { faces.count..<(faces.count + edges.count) }
    public var vertexAtomRange: Range<Int> { (faces.count + edges.count)..<atomCount }
    public var atomCount: Int { faces.count + edges.count + vertices.count }

    public init(faceInputs: [SurfaceComplexFaceInput], gridScale: Int64,
                domainWidth: Double = 1, domainHeight: Double = 1,
                splitAxisAlignedEdgesAtVertices: Bool = true) throws {
        guard gridScale > 0, gridScale <= 1_000_000_000,
              domainWidth.isFinite, domainHeight.isFinite,
              domainWidth > 0, domainHeight > 0,
              (domainWidth * domainHeight).isFinite else { throw SurfaceComplexBuildError.invalidGrid }
        self.gridScale = gridScale
        self.areaScale = (domainWidth * domainHeight) / (2 * Double(gridScale) * Double(gridScale))
        guard areaScale.isFinite, areaScale > 0 else { throw SurfaceComplexBuildError.invalidGrid }

        var uniquePoints = Set<SurfaceGridPoint>()
        var areas: [Int64] = []
        areas.reserveCapacity(faceInputs.count)
        for (faceIndex, face) in faceInputs.enumerated() {
            guard face.vertices.count == 3 || face.vertices.count == 4,
                  face.vertices.allSatisfy({ (0...gridScale).contains($0.x) && (0...gridScale).contains($0.y) }),
                  Set(face.vertices).count == face.vertices.count,
                  face.errorBound.map({ $0.isFinite && $0 >= 0 }) ?? true,
                  let area = Self.doubledArea(face.vertices), area > 0,
                  Self.isStrictlyConvexCCW(face.vertices) else {
                throw SurfaceComplexBuildError.invalidFace(faceIndex)
            }
            uniquePoints.formUnion(face.vertices)
            areas.append(area)
        }
        guard !faceInputs.isEmpty else { throw SurfaceComplexBuildError.invalidFace(0) }
        let sortedPoints = uniquePoints.sorted()
        let vertexIDs = Dictionary(uniqueKeysWithValues: sortedPoints.enumerated().map { ($0.element, $0.offset) })

        var horizontal: [Int64: [Int64]] = [:]
        var vertical: [Int64: [Int64]] = [:]
        for point in sortedPoints {
            horizontal[point.y, default: []].append(point.x)
            vertical[point.x, default: []].append(point.y)
        }
        for key in horizontal.keys { horizontal[key]?.sort() }
        for key in vertical.keys { vertical[key]?.sort() }

        var edgeBuilders: [EdgeKey: EdgeBuilder] = [:]
        var faceVertexIDs: [[Int]] = []
        var faceEdgeIDs: [[Int]] = []
        faceVertexIDs.reserveCapacity(faceInputs.count)
        faceEdgeIDs.reserveCapacity(faceInputs.count)

        for (faceIndex, face) in faceInputs.enumerated() {
            let ids = face.vertices.map { vertexIDs[$0]! }
            faceVertexIDs.append(ids)
            var edgeIDs: [Int] = []
            for edgeIndex in face.vertices.indices {
                let start = face.vertices[edgeIndex]
                let end = face.vertices[(edgeIndex + 1) % face.vertices.count]
                let splitPoints = splitAxisAlignedEdgesAtVertices
                    ? Self.axisAlignedSplitPoints(start, end, horizontal: horizontal, vertical: vertical)
                    : [start, end]
                guard splitPoints.count >= 2 else { throw SurfaceComplexBuildError.invalidFace(faceIndex) }
                for segmentIndex in 0..<(splitPoints.count - 1) {
                    let from = vertexIDs[splitPoints[segmentIndex]]!
                    let to = vertexIDs[splitPoints[segmentIndex + 1]]!
                    guard from != to else { throw SurfaceComplexBuildError.invalidFace(faceIndex) }
                    let key = EdgeKey(from, to)
                    var builder = edgeBuilders[key, default: EdgeBuilder()]
                    builder.faces.append(faceIndex)
                    builder.orientationSum += from < to ? 1 : -1
                    edgeBuilders[key] = builder
                    edgeIDs.append(-1) // filled after deterministic edge ordering
                }
            }
            faceEdgeIDs.append(edgeIDs)
        }

        let sortedKeys = edgeBuilders.keys.sorted()
        let edgeIDs = Dictionary(uniqueKeysWithValues: sortedKeys.enumerated().map { ($0.element, $0.offset) })
        let builtEdges = sortedKeys.map { key -> SurfaceComplexEdge in
            let builder = edgeBuilders[key]!
            return SurfaceComplexEdge(endpoints: (key.low, key.high), incidentFaces: builder.faces,
                orientationSum: builder.orientationSum)
        }
        guard zip(sortedKeys, builtEdges).allSatisfy({ key, edge in
            switch edge.incidentFaces.count {
            case 1: Self.edgeOnDomainBoundary(sortedPoints[key.low], sortedPoints[key.high], scale: gridScale)
            case 2: edge.orientationSum == 0
            default: false
            }
        }) else { throw SurfaceComplexBuildError.invalidEdgeIncidence }

        let builtFaces = faceInputs.indices.map { index in
            let face = faceInputs[index]
            var directedEdgeIDs: [Int] = []
            for i in face.vertices.indices {
                let start = face.vertices[i], end = face.vertices[(i + 1) % face.vertices.count]
                let splitPoints = splitAxisAlignedEdgesAtVertices
                    ? Self.axisAlignedSplitPoints(start, end, horizontal: horizontal, vertical: vertical)
                    : [start, end]
                for segmentIndex in 0..<(splitPoints.count - 1) {
                    directedEdgeIDs.append(edgeIDs[EdgeKey(vertexIDs[splitPoints[segmentIndex]]!,
                        vertexIDs[splitPoints[segmentIndex + 1]]!)]!)
                }
            }
            return SurfaceComplexFace(vertices: faceVertexIDs[index], edges: directedEdgeIDs,
                doubledGridArea: areas[index], state: face.state, errorBound: face.errorBound)
        }

        var doubledArea: Int64 = 0
        for area in areas {
            let (sum, overflow) = doubledArea.addingReportingOverflow(area)
            guard !overflow else { throw SurfaceComplexBuildError.arithmeticOverflow }
            doubledArea = sum
        }
        let expectedArea = 2 * gridScale * gridScale
        guard doubledArea == expectedArea else { throw SurfaceComplexBuildError.incompleteDomain }
        let boundaryEdges = builtEdges.filter(\.isBoundary)
        let boundaryConnected = Self.boundaryFormsOneLoop(boundaryEdges)
        guard boundaryConnected,
              Self.boundarySideLengths(boundaryEdges, points: sortedPoints, scale: gridScale) else {
            throw SurfaceComplexBuildError.invalidBoundary
        }
        let euler = sortedPoints.count - builtEdges.count + builtFaces.count
        guard euler == 1 else { throw SurfaceComplexBuildError.disconnectedComplex }
        guard Self.faceAdjacencyIsConnected(builtEdges, faceCount: builtFaces.count) else {
            throw SurfaceComplexBuildError.disconnectedComplex
        }
        let crossingCheckPerformed = edgeBuilders.count <= 2_048
        if crossingCheckPerformed,
           Self.hasNonIncidentCrossing(builtEdges, points: sortedPoints) {
            throw SurfaceComplexBuildError.invalidEdgeIncidence
        }

        self.gridPoints = sortedPoints
        self.vertices = sortedPoints
        self.edges = builtEdges
        self.faces = builtFaces
        self.validation = SurfaceComplexValidation(vertexCount: sortedPoints.count,
            edgeCount: builtEdges.count, faceCount: builtFaces.count,
            boundaryEdgeCount: boundaryEdges.count, eulerCharacteristic: euler,
            doubledArea: doubledArea, boundaryConnected: boundaryConnected,
            pairwiseCrossingCheckPerformed: crossingCheckPerformed,
            parameterDomainCoverageCertified: true)
    }

    public func atom(at index: Int) throws -> SurfaceComplexAtom {
        guard (0..<atomCount).contains(index) else { throw ContractError.invalidAtom(index) }
        if index < faces.count { return .face(index) }
        let edgeIndex = index - faces.count
        if edgeIndex < edges.count { return .edge(edgeIndex) }
        return .vertex(index - faces.count - edges.count)
    }

    public func measure(of atom: Int) throws -> Double {
        guard (0..<atomCount).contains(atom) else { throw ContractError.invalidAtom(atom) }
        guard atom < faces.count else { return 0 }
        return Double(faces[atom].doubledGridArea) * areaScale
    }

    public func dimension(of atom: Int) throws -> Int {
        switch try self.atom(at: atom) {
        case .face: 2
        case .edge: 1
        case .vertex: 0
        }
    }

    func measureUnchecked(_ atom: Int) -> Double {
        guard atom < faces.count else { return 0 }
        return Double(faces[atom].doubledGridArea) * areaScale
    }

    func dimensionUnchecked(_ atom: Int) -> Int {
        if atom < faces.count { return 2 }
        if atom < faces.count + edges.count { return 1 }
        return 0
    }

    private static func doubledArea(_ points: [SurfaceGridPoint]) -> Int64? {
        var area: Int64 = 0
        for i in points.indices {
            let current = points[i], next = points[(i + 1) % points.count]
            let (lhs, lhsOverflow) = current.x.multipliedReportingOverflow(by: next.y)
            let (rhs, rhsOverflow) = current.y.multipliedReportingOverflow(by: next.x)
            let (cross, crossOverflow) = lhs.subtractingReportingOverflow(rhs)
            let (sum, sumOverflow) = area.addingReportingOverflow(cross)
            guard !lhsOverflow, !rhsOverflow, !crossOverflow, !sumOverflow else { return nil }
            area = sum
        }
        return area
    }

    private static func isStrictlyConvexCCW(_ points: [SurfaceGridPoint]) -> Bool {
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % points.count], c = points[(i + 2) % points.count]
            let first = (b.x - a.x) * (c.y - b.y)
            let second = (b.y - a.y) * (c.x - b.x)
            if first - second <= 0 { return false }
        }
        return true
    }

    private static func axisAlignedSplitPoints(_ a: SurfaceGridPoint, _ b: SurfaceGridPoint,
                                               horizontal: [Int64: [Int64]],
                                               vertical: [Int64: [Int64]]) -> [SurfaceGridPoint] {
        if a.y == b.y, let xs = horizontal[a.y] {
            let range = slice(xs, between: min(a.x, b.x), and: max(a.x, b.x))
            return (a.x <= b.x ? range : range.reversed()).map { SurfaceGridPoint(x: $0, y: a.y) }
        }
        if a.x == b.x, let ys = vertical[a.x] {
            let range = slice(ys, between: min(a.y, b.y), and: max(a.y, b.y))
            return (a.y <= b.y ? range : range.reversed()).map { SurfaceGridPoint(x: a.x, y: $0) }
        }
        return [a, b]
    }

    private static func slice(_ sorted: [Int64], between lower: Int64, and upper: Int64) -> [Int64] {
        func bound(_ value: Int64, afterEqual: Bool) -> Int {
            var low = 0, high = sorted.count
            while low < high {
                let mid = low + (high - low) / 2
                if sorted[mid] < value || (afterEqual && sorted[mid] == value) { low = mid + 1 }
                else { high = mid }
            }
            return low
        }
        return Array(sorted[bound(lower, afterEqual: false)..<bound(upper, afterEqual: true)])
    }

    private static func edgeOnDomainBoundary(_ a: SurfaceGridPoint, _ b: SurfaceGridPoint, scale: Int64) -> Bool {
        (a.x == b.x && (a.x == 0 || a.x == scale))
            || (a.y == b.y && (a.y == 0 || a.y == scale))
    }

    private static func boundaryFormsOneLoop(_ edges: [SurfaceComplexEdge]) -> Bool {
        var adjacency: [Int: [Int]] = [:]
        for edge in edges {
            adjacency[edge.endpoints.0, default: []].append(edge.endpoints.1)
            adjacency[edge.endpoints.1, default: []].append(edge.endpoints.0)
        }
        guard !adjacency.isEmpty, adjacency.values.allSatisfy({ $0.count == 2 }),
              let start = adjacency.keys.min() else { return false }
        var seen: Set<Int> = [start], stack = [start]
        while let node = stack.popLast() {
            for next in adjacency[node] ?? [] where seen.insert(next).inserted { stack.append(next) }
        }
        return seen.count == adjacency.count
    }

    private static func boundarySideLengths(_ edges: [SurfaceComplexEdge], points: [SurfaceGridPoint], scale: Int64) -> Bool {
        var bottom: Int64 = 0, top: Int64 = 0, left: Int64 = 0, right: Int64 = 0
        for edge in edges {
            let a = points[edge.endpoints.0], b = points[edge.endpoints.1]
            if a.y == 0 && b.y == 0 { bottom += abs(a.x - b.x) }
            else if a.y == scale && b.y == scale { top += abs(a.x - b.x) }
            else if a.x == 0 && b.x == 0 { left += abs(a.y - b.y) }
            else if a.x == scale && b.x == scale { right += abs(a.y - b.y) }
            else { return false }
        }
        return bottom == scale && top == scale && left == scale && right == scale
    }

    private static func faceAdjacencyIsConnected(_ edges: [SurfaceComplexEdge], faceCount: Int) -> Bool {
        guard faceCount > 0 else { return false }
        var adjacency = Array(repeating: [Int](), count: faceCount)
        for edge in edges where edge.incidentFaces.count == 2 {
            adjacency[edge.incidentFaces[0]].append(edge.incidentFaces[1])
            adjacency[edge.incidentFaces[1]].append(edge.incidentFaces[0])
        }
        var seen: Set<Int> = [0], stack = [0]
        while let face = stack.popLast() {
            for next in adjacency[face] where seen.insert(next).inserted { stack.append(next) }
        }
        return seen.count == faceCount
    }

    private static func hasNonIncidentCrossing(_ edges: [SurfaceComplexEdge], points: [SurfaceGridPoint]) -> Bool {
        guard edges.count > 1 else { return false }
        for i in edges.indices {
            let first = edges[i]
            for j in edges.index(after: i)..<edges.endIndex {
                let second = edges[j]
                let a = points[first.endpoints.0], b = points[first.endpoints.1]
                let c = points[second.endpoints.0], d = points[second.endpoints.1]
                if segmentsIntersectOutsideSharedEndpoint(a, b, c, d) { return true }
            }
        }
        return false
    }

    private static func segmentsIntersectOutsideSharedEndpoint(_ a: SurfaceGridPoint, _ b: SurfaceGridPoint,
                                                               _ c: SurfaceGridPoint, _ d: SurfaceGridPoint) -> Bool {
        func orient(_ p: SurfaceGridPoint, _ q: SurfaceGridPoint, _ r: SurfaceGridPoint) -> Int64 {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        func liesOn(_ p: SurfaceGridPoint, _ q: SurfaceGridPoint, _ r: SurfaceGridPoint) -> Bool {
            min(p.x, q.x) <= r.x && r.x <= max(p.x, q.x)
                && min(p.y, q.y) <= r.y && r.y <= max(p.y, q.y)
        }
        let o1 = orient(a, b, c), o2 = orient(a, b, d), o3 = orient(c, d, a), o4 = orient(c, d, b)
        if o1 < 0 && o2 > 0 || o1 > 0 && o2 < 0 {
            if o3 < 0 && o4 > 0 || o3 > 0 && o4 < 0 { return true }
        }
        for point in [a, b] where orient(c, d, point) == 0 && liesOn(c, d, point) {
            if point != c && point != d { return true }
        }
        for point in [c, d] where orient(a, b, point) == 0 && liesOn(a, b, point) {
            if point != a && point != b { return true }
        }
        return false
    }
}

private struct EdgeKey: Hashable, Comparable {
    let low: Int
    let high: Int
    init(_ a: Int, _ b: Int) { low = min(a, b); high = max(a, b) }
    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.low == rhs.low ? lhs.high < rhs.high : lhs.low < rhs.low
    }
}

private struct EdgeBuilder {
    var faces: [Int] = []
    var orientationSum = 0
}
