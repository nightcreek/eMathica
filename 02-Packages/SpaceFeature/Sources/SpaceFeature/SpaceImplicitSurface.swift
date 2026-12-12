import Foundation
import Formula
import MathSemantics
import NumericalComputation
import Sampling

/// A scalar expression whose zero set is rendered as an experimental implicit surface.
public struct SpaceImplicitSurfaceExpression: Sendable {
    /// Identifies this parsed definition value so sampled meshes cannot be paired with another formula.
    let samplingIdentity = UUID()
    public let formula: Formula
    public let expression: Expr
    public let x: Symbol
    public let y: Symbol
    public let z: Symbol
    public let sourceText: String

    public func evaluate(xValue: Double, yValue: Double, zValue: Double) -> RealScalarEvaluation {
        guard xValue.isFinite, yValue.isFinite, zValue.isFinite else { return .numericalFailure }
        return RealScalarEvaluator().evaluate(expression, bindings: [x: xValue, y: yValue, z: zValue])
    }
}

/// Parses an implicit-surface scalar expression against one stable XYZ symbol scope.
public enum SpaceImplicitSurfaceExpressionParser {
    public static func parse(_ source: String) throws -> SpaceImplicitSurfaceExpression {
        var parser = InfixFormulaParser(source: source)
        let formula = try SpaceFormulaDiagnosticDescription.makeFormula(content: parser.parse())
        return try parse(formula, sourceText: source.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func parse(
        _ formula: Formula,
        sourceText: String = "Structured Formula"
    ) throws -> SpaceImplicitSurfaceExpression {
        var scope = SymbolScope()
        let xDeclaration = try scope.addingDeclaration(named: "x")
        scope = xDeclaration.scope
        let yDeclaration = try scope.addingDeclaration(named: "y")
        scope = yDeclaration.scope
        let zDeclaration = try scope.addingDeclaration(named: "z")
        scope = zDeclaration.scope
        let x = try scope.symbol(for: xDeclaration.declaration)
        let y = try scope.symbol(for: yDeclaration.declaration)
        let z = try scope.symbol(for: zDeclaration.declaration)

        switch formula.interpret(as: .expression, in: scope) {
        case .expression(let result) where result.isCurrent(for: formula, in: scope):
            return SpaceImplicitSurfaceExpression(
                formula: formula,
                expression: result.expression,
                x: x,
                y: y,
                z: z,
                sourceText: sourceText
            )
        case .failure(let diagnostic):
            throw SpaceSurfaceExpressionError.unsupportedFormula(
                SpaceFormulaDiagnosticDescription.message(for: diagnostic.reason)
            )
        case .expression, .condition:
            throw SpaceSurfaceExpressionError.unsupportedFormula("Expected a scalar expression in x, y, and z.")
        }
    }
}

/// Finite axis-aligned bounds for one implicit-surface preview request.
public struct SpaceImplicitSurfaceDomain: Equatable, Sendable, Codable {
    public let x: ClosedRange<Double>
    public let y: ClosedRange<Double>
    public let z: ClosedRange<Double>

    public init(x: ClosedRange<Double>, y: ClosedRange<Double>, z: ClosedRange<Double>) throws {
        guard [x, y, z].allSatisfy({
            $0.lowerBound.isFinite && $0.upperBound.isFinite && $0.lowerBound < $0.upperBound
        }) else { throw SpaceImplicitSurfaceSamplingError.invalidDomain }
        self.x = x
        self.y = y
        self.z = z
    }

    private enum CodingKeys: String, CodingKey { case xLower, xUpper, yLower, yUpper, zLower, zUpper }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let xLower = try values.decode(Double.self, forKey: .xLower)
        let xUpper = try values.decode(Double.self, forKey: .xUpper)
        let yLower = try values.decode(Double.self, forKey: .yLower)
        let yUpper = try values.decode(Double.self, forKey: .yUpper)
        let zLower = try values.decode(Double.self, forKey: .zLower)
        let zUpper = try values.decode(Double.self, forKey: .zUpper)
        guard xLower.isFinite, xUpper.isFinite, yLower.isFinite, yUpper.isFinite,
              zLower.isFinite, zUpper.isFinite,
              xLower < xUpper, yLower < yUpper, zLower < zUpper else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid implicit-surface domain"))
        }
        do {
            try self.init(
                x: xLower...xUpper,
                y: yLower...yUpper,
                z: zLower...zUpper
            )
        } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid implicit-surface domain"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(x.lowerBound, forKey: .xLower)
        try values.encode(x.upperBound, forKey: .xUpper)
        try values.encode(y.lowerBound, forKey: .yLower)
        try values.encode(y.upperBound, forKey: .yUpper)
        try values.encode(z.lowerBound, forKey: .zLower)
        try values.encode(z.upperBound, forKey: .zUpper)
    }
}

/// Committed author and display settings for one implicit-surface layer.
/// Sampled meshes are omitted and rebuilt for display after restore.
public struct SpaceImplicitSurfaceLayerDefinition: Identifiable, Equatable, Sendable, Codable {
    public let id: UUID
    public let formula: Formula
    public let domain: SpaceImplicitSurfaceDomain
    public let subdivisions: Int
    public let paletteIndex: Int
    public let isVisible: Bool

    public init(
        id: UUID,
        formula: Formula,
        domain: SpaceImplicitSurfaceDomain,
        subdivisions: Int,
        paletteIndex: Int,
        isVisible: Bool
    ) throws {
        guard (8...48).contains(subdivisions), (0..<256).contains(paletteIndex) else {
            throw SpaceImplicitSurfaceDocumentError.invalidLayerSettings
        }
        guard SpaceSamplingCoordinateSequence.make(for: domain.x, subdivisions: subdivisions) != nil,
              SpaceSamplingCoordinateSequence.make(for: domain.y, subdivisions: subdivisions) != nil,
              SpaceSamplingCoordinateSequence.make(for: domain.z, subdivisions: subdivisions) != nil else {
            throw SpaceImplicitSurfaceDocumentError.invalidLayerSettings
        }
        self.id = id
        self.formula = formula
        self.domain = domain
        self.subdivisions = subdivisions
        self.paletteIndex = paletteIndex
        self.isVisible = isVisible
    }

    private enum CodingKeys: String, CodingKey { case id, formula, domain, subdivisions, paletteIndex, isVisible }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: values.decode(UUID.self, forKey: .id),
                formula: values.decode(Formula.self, forKey: .formula),
                domain: values.decode(SpaceImplicitSurfaceDomain.self, forKey: .domain),
                subdivisions: values.decode(Int.self, forKey: .subdivisions),
                paletteIndex: values.decode(Int.self, forKey: .paletteIndex),
                isVisible: values.decode(Bool.self, forKey: .isVisible)
            )
        } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid implicit-surface layer"))
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
            && lhs.formula.content == rhs.formula.content
            && lhs.domain == rhs.domain
            && lhs.subdivisions == rhs.subdivisions
            && lhs.paletteIndex == rhs.paletteIndex
            && lhs.isVisible == rhs.isVisible
    }
}

/// The typed, persisted author state for the implicit-surface layer collection.
public struct SpaceImplicitSurfaceDocument: Equatable, Sendable, Codable {
    public let layers: [SpaceImplicitSurfaceLayerDefinition]
    public let selectedLayerID: UUID?

    public init(layers: [SpaceImplicitSurfaceLayerDefinition] = [], selectedLayerID: UUID? = nil) throws {
        guard layers.count <= SpaceImplicitSurfaceCollection.maximumLayerCount,
              Set(layers.map(\.id)).count == layers.count,
              selectedLayerID == nil || layers.contains(where: { $0.id == selectedLayerID }) else {
            throw SpaceImplicitSurfaceDocumentError.invalidCollection
        }
        self.layers = layers
        self.selectedLayerID = selectedLayerID
    }

    private enum CodingKeys: String, CodingKey { case layers, selectedLayerID }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                layers: values.decode([SpaceImplicitSurfaceLayerDefinition].self, forKey: .layers),
                selectedLayerID: values.decodeIfPresent(UUID.self, forKey: .selectedLayerID)
            )
        } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid implicit-surface document"))
        }
    }
}

public enum SpaceImplicitSurfaceDocumentError: Error, Equatable, Sendable {
    case invalidLayerSettings
    case invalidCollection
}

/// Shared immutable mesh shape consumed by Space's SceneKit triangle renderer.
public protocol SpaceTriangleMesh: Sendable {
    var identity: UUID { get }
    var renderRevision: UUID { get }
    var vertices: [SpacePoint3D] { get }
    var triangleIndices: [UInt32] { get }
    var sourceText: String { get }
    var displayCoordinateScale: Double { get }
}

/// Experimental marching-tetrahedra result. It is a display approximation, not a topology proof.
/// Zero sets between grid nodes may be missed; singularities between nodes may create false faces.
public struct SpaceImplicitSurfaceMesh: SpaceTriangleMesh, Sendable {
    /// Stable identity of the authored implicit-surface layer.
    public let identity: UUID
    let definitionSamplingIdentity: UUID
    /// Distinguishes this immutable sampled result from later plots of the same layer.
    public let renderRevision = UUID()
    public let vertices: [SpacePoint3D]
    public let triangleIndices: [UInt32]
    public let sourceText: String
    public let domain: SpaceImplicitSurfaceDomain
    public let gridSideLength: Int
    public let omittedGridPoints: Int
    public let skippedCells: Int

    public var triangleCount: Int { triangleIndices.count / 3 }
    public var displayCoordinateScale: Double {
        let maximum = vertices.reduce(0.0) { max($0, abs($1.x), abs($1.y), abs($1.z)) }
        return maximum > 100 ? 100 / maximum : 1
    }
}

/// One plotted implicit definition and its display state in the current Space session.
public struct SpaceImplicitSurfaceLayer: Identifiable, Sendable {
    public let id: UUID
    public let definition: SpaceImplicitSurfaceExpression
    public let mesh: SpaceImplicitSurfaceMesh
    public let paletteIndex: Int
    public var isVisible: Bool

    public var label: String { "F = \(mesh.sourceText)" }

    fileprivate init(id: UUID? = nil, definition: SpaceImplicitSurfaceExpression, mesh: SpaceImplicitSurfaceMesh,
                     paletteIndex: Int, isVisible: Bool = true) {
        self.id = id ?? mesh.identity
        self.definition = definition
        self.mesh = mesh
        self.paletteIndex = paletteIndex
        self.isVisible = isVisible
    }
}

/// Bounded session-local collection for showing and managing several implicit surfaces together.
public struct SpaceImplicitSurfaceCollection: Sendable {
    public static let maximumLayerCount = 8
    /// Names are kept beside the layer contract so the authoring menu and renderer stay aligned.
    public static let displayPaletteNames = ["Mint", "Coral", "Blue", "Violet", "Gold"]
    public private(set) var layers: [SpaceImplicitSurfaceLayer] = []
    public private(set) var selectedLayerID: UUID?
    private var nextPaletteIndex = 0

    public init() {}

    @discardableResult
    public mutating func add(
        definition: SpaceImplicitSurfaceExpression,
        mesh: SpaceImplicitSurfaceMesh
    ) throws -> UUID {
        guard mesh.definitionSamplingIdentity == definition.samplingIdentity else {
            throw SpaceImplicitSurfaceCollectionError.definitionMismatch
        }
        guard layers.count < Self.maximumLayerCount else {
            throw SpaceImplicitSurfaceCollectionError.layerLimitReached
        }
        guard !layers.contains(where: { $0.id == mesh.identity }) else {
            throw SpaceImplicitSurfaceCollectionError.duplicateLayerIdentity
        }
        let layer = SpaceImplicitSurfaceLayer(
            definition: definition,
            mesh: mesh,
            paletteIndex: nextPaletteIndex % Self.displayPaletteNames.count
        )
        nextPaletteIndex += 1
        layers.append(layer)
        selectedLayerID = layer.id
        return layer.id
    }

    public mutating func restore(
        id: UUID,
        definition: SpaceImplicitSurfaceExpression,
        mesh: SpaceImplicitSurfaceMesh,
        paletteIndex: Int,
        isVisible: Bool
    ) throws {
        guard layers.count < Self.maximumLayerCount,
              mesh.definitionSamplingIdentity == definition.samplingIdentity,
              id == mesh.identity,
              !layers.contains(where: { $0.id == id }), (0..<256).contains(paletteIndex) else {
            throw SpaceImplicitSurfaceDocumentError.invalidCollection
        }
        layers.append(SpaceImplicitSurfaceLayer(
            id: id,
            definition: definition,
            mesh: mesh,
            paletteIndex: paletteIndex,
            isVisible: isVisible
        ))
        nextPaletteIndex = max(nextPaletteIndex, paletteIndex + 1)
    }

    public mutating func selectRestored(_ id: UUID?) throws {
        guard id == nil || layers.contains(where: { $0.id == id }) else {
            throw SpaceImplicitSurfaceDocumentError.invalidCollection
        }
        selectedLayerID = id
    }

    @discardableResult
    public mutating func select(_ id: UUID) -> Bool {
        guard layers.contains(where: { $0.id == id }) else { return false }
        selectedLayerID = id
        return true
    }

    @discardableResult
    public mutating func setVisible(_ isVisible: Bool, for id: UUID) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return false }
        layers[index].isVisible = isVisible
        return true
    }

    @discardableResult
    public mutating func setPaletteIndex(_ paletteIndex: Int, for id: UUID) -> Bool {
        guard Self.displayPaletteNames.indices.contains(paletteIndex),
              let index = layers.firstIndex(where: { $0.id == id }) else { return false }
        let layer = layers[index]
        layers[index] = SpaceImplicitSurfaceLayer(
            id: layer.id,
            definition: layer.definition,
            mesh: layer.mesh,
            paletteIndex: paletteIndex,
            isVisible: layer.isVisible
        )
        return true
    }

    @discardableResult
    public mutating func remove(_ id: UUID) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return false }
        layers.remove(at: index)
        if selectedLayerID == id { selectedLayerID = layers.last?.id }
        return true
    }

    public mutating func removeAll() {
        layers.removeAll(keepingCapacity: true)
        selectedLayerID = nil
        nextPaletteIndex = 0
    }

    public var selectedLayer: SpaceImplicitSurfaceLayer? {
        guard let selectedLayerID else { return nil }
        return layers.first(where: { $0.id == selectedLayerID })
    }

    public var visibleLayers: [SpaceImplicitSurfaceLayer] { layers.filter(\.isVisible) }

    public var visibleTriangleCount: Int {
        visibleLayers.reduce(0) { $0 + $1.mesh.triangleCount }
    }
}

public enum SpaceImplicitSurfaceCollectionError: Error, Equatable, Sendable {
    case layerLimitReached
    case duplicateLayerIdentity
    case definitionMismatch
}

public enum SpaceImplicitSurfaceSamplingError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidDomain
    case invalidResolution
    case insufficientDomainPrecision
    case cancelled
    case evaluationFailure(RealScalarEvaluation)

    public var description: String {
        switch self {
        case .invalidDomain: "Enter finite, increasing bounds for x, y, and z."
        case .invalidResolution: "Choose an implicit-surface grid resolution from 8 to 48 cells per axis."
        case .insufficientDomainPrecision: "A domain is too narrow for the selected grid resolution."
        case .cancelled: "Implicit-surface sampling was cancelled."
        case .evaluationFailure(let result): SpaceSamplingEvaluationFailure(result).description
        }
    }
}

/// Bounded zero-set preview using a fixed six-tetrahedra decomposition of each grid cell.
public struct SpaceImplicitSurfaceSampler: Sendable {
    private static let cancellationPollingInterval = SpaceSamplingCancellationPolling.interval

    public let evaluator: RealScalarEvaluator

    public init(evaluator: RealScalarEvaluator = RealScalarEvaluator()) {
        self.evaluator = evaluator
    }

    public func sample(
        _ definition: SpaceImplicitSurfaceExpression,
        domain: SpaceImplicitSurfaceDomain,
        subdivisions: Int = 24,
        identity: UUID = UUID(),
        cancellation: SpaceSamplingCancellation = SpaceSamplingCancellation()
    ) throws -> SpaceImplicitSurfaceMesh {
        guard (8...48).contains(subdivisions) else {
            throw SpaceImplicitSurfaceSamplingError.invalidResolution
        }
        if cancellation.isCancelled { throw SpaceImplicitSurfaceSamplingError.cancelled }
        let xValues = SpaceSamplingCoordinateSequence.make(for: domain.x, subdivisions: subdivisions)
        let yValues = SpaceSamplingCoordinateSequence.make(for: domain.y, subdivisions: subdivisions)
        let zValues = SpaceSamplingCoordinateSequence.make(for: domain.z, subdivisions: subdivisions)
        guard let xValues, let yValues, let zValues else {
            throw SpaceImplicitSurfaceSamplingError.insufficientDomainPrecision
        }

        let side = subdivisions + 1
        let pointCount = side * side * side
        var values = Array(repeating: Double.nan, count: pointCount)
        var omitted = 0
        for k in 0..<side {
            if cancellation.isCancelled { throw SpaceImplicitSurfaceSamplingError.cancelled }
            for j in 0..<side {
                if cancellation.isCancelled { throw SpaceImplicitSurfaceSamplingError.cancelled }
                for i in 0..<side {
                    if i > 0,
                       i.isMultiple(of: Self.cancellationPollingInterval),
                       cancellation.isCancelled {
                        throw SpaceImplicitSurfaceSamplingError.cancelled
                    }
                    let index = gridIndex(i, j, k, side: side)
                    let evaluation = evaluator.evaluate(
                        definition.expression,
                        bindings: [definition.x: xValues[i], definition.y: yValues[j], definition.z: zValues[k]]
                    )
                    switch evaluation {
                    case .value(let value) where value.isFinite:
                        values[index] = value
                    case .undefined:
                        omitted += 1
                    case .value:
                        throw SpaceImplicitSurfaceSamplingError.evaluationFailure(.numericalFailure)
                    case .unsupported, .numericalFailure, .budgetExceeded:
                        throw SpaceImplicitSurfaceSamplingError.evaluationFailure(evaluation)
                    }
                }
            }
        }

        let tetrahedra: [[Int]] = [
            [0, 5, 1, 6], [0, 1, 2, 6], [0, 2, 3, 6],
            [0, 3, 7, 6], [0, 7, 4, 6], [0, 4, 5, 6],
        ]
        let cornerOffsets = [
            (0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0),
            (0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1),
        ]
        var vertices: [SpacePoint3D] = []
        var indices: [UInt32] = []
        var edgeVertices: [GridEdge: UInt32] = [:]
        var skippedCells = 0
        let cellCount = subdivisions * subdivisions * subdivisions
        indices.reserveCapacity(cellCount * 2)
        var corners = [Int](repeating: 0, count: 8)
        var points = [SpacePoint3D](repeating: SpacePoint3D(x: 0, y: 0, z: 0), count: 8)
        var scalarValues = [Double](repeating: 0, count: 8)
        var insideIndices: [Int] = []
        insideIndices.reserveCapacity(4)
        var outsideIndices: [Int] = []
        outsideIndices.reserveCapacity(4)

        for k in 0..<subdivisions {
            if cancellation.isCancelled { throw SpaceImplicitSurfaceSamplingError.cancelled }
            for j in 0..<subdivisions {
                if cancellation.isCancelled { throw SpaceImplicitSurfaceSamplingError.cancelled }
                for i in 0..<subdivisions {
                    if i > 0,
                       i.isMultiple(of: Self.cancellationPollingInterval),
                       cancellation.isCancelled {
                        throw SpaceImplicitSurfaceSamplingError.cancelled
                    }
                    var hasUndefined = false
                    for (corner, offset) in cornerOffsets.enumerated() {
                        let index = gridIndex(i + offset.0, j + offset.1, k + offset.2, side: side)
                        corners[corner] = index
                        let zi = index / (side * side)
                        let remainder = index - zi * side * side
                        let yi = remainder / side
                        let xi = remainder - yi * side
                        points[corner] = SpacePoint3D(x: xValues[xi], y: yValues[yi], z: zValues[zi])
                        scalarValues[corner] = values[index]
                        hasUndefined = hasUndefined || !scalarValues[corner].isFinite
                    }
                    if hasUndefined {
                        skippedCells += 1
                        continue
                    }
                    for tetrahedron in tetrahedra {
                        insideIndices.removeAll(keepingCapacity: true)
                        outsideIndices.removeAll(keepingCapacity: true)
                        for corner in tetrahedron {
                            if scalarValues[corner] <= 0 {
                                insideIndices.append(corner)
                            } else {
                                outsideIndices.append(corner)
                            }
                        }
                        guard !insideIndices.isEmpty, !outsideIndices.isEmpty else { continue }
                        let insideCenter = center(of: insideIndices, points: points)
                        let outsideCenter = center(of: outsideIndices, points: points)
                        let positiveDirection = (
                            outsideCenter.x - insideCenter.x,
                            outsideCenter.y - insideCenter.y,
                            outsideCenter.z - insideCenter.z
                        )
                        func crossing(_ a: Int, _ b: Int) -> UInt32 {
                            let globalA = corners[a]
                            let globalB = corners[b]
                            let edge = GridEdge(globalA, globalB)
                            if let existing = edgeVertices[edge] { return existing }
                            let firstValue = scalarValues[a]
                            let secondValue = scalarValues[b]
                            let firstMagnitude = abs(firstValue)
                            let secondMagnitude = abs(secondValue)
                            let magnitudeScale = max(firstMagnitude, secondMagnitude)
                            let firstRatio = firstMagnitude / magnitudeScale
                            let secondRatio = secondMagnitude / magnitudeScale
                            let fractionFromA = firstRatio / (firstRatio + secondRatio)
                            let pointA = points[a]
                            let pointB = points[b]
                            let point = SpacePoint3D(
                                x: pointA.x * (1 - fractionFromA) + pointB.x * fractionFromA,
                                y: pointA.y * (1 - fractionFromA) + pointB.y * fractionFromA,
                                z: pointA.z * (1 - fractionFromA) + pointB.z * fractionFromA
                            )
                            let vertexIndex = UInt32(vertices.count)
                            vertices.append(point)
                            edgeVertices[edge] = vertexIndex
                            return vertexIndex
                        }

                        func appendTriangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
                            let pa = vertices[Int(a)]
                            let pb = vertices[Int(b)]
                            let pc = vertices[Int(c)]
                            let ab = (pb.x - pa.x, pb.y - pa.y, pb.z - pa.z)
                            let ac = (pc.x - pa.x, pc.y - pa.y, pc.z - pa.z)
                            let edgeScale = max(
                                abs(ab.0), abs(ab.1), abs(ab.2), abs(ac.0), abs(ac.1), abs(ac.2)
                            )
                            guard edgeScale.isFinite, edgeScale > 0 else { return }
                            let scaledAB = (ab.0 / edgeScale, ab.1 / edgeScale, ab.2 / edgeScale)
                            let scaledAC = (ac.0 / edgeScale, ac.1 / edgeScale, ac.2 / edgeScale)
                            let normal = (
                                scaledAB.1 * scaledAC.2 - scaledAB.2 * scaledAC.1,
                                scaledAB.2 * scaledAC.0 - scaledAB.0 * scaledAC.2,
                                scaledAB.0 * scaledAC.1 - scaledAB.1 * scaledAC.0
                            )
                            guard normal.0.isFinite, normal.1.isFinite, normal.2.isFinite,
                                  normal.0 != 0 || normal.1 != 0 || normal.2 != 0 else { return }
                            let directionScale = max(
                                abs(positiveDirection.0), abs(positiveDirection.1), abs(positiveDirection.2)
                            )
                            var orientation = 0.0
                            if directionScale > 0 && directionScale.isFinite {
                                let directionX = positiveDirection.0 / directionScale
                                let directionY = positiveDirection.1 / directionScale
                                let directionZ = positiveDirection.2 / directionScale
                                orientation = normal.0 * directionX + normal.1 * directionY + normal.2 * directionZ
                            }
                            if orientation.isFinite, orientation < 0 {
                                indices.append(contentsOf: [a, c, b])
                            } else {
                                indices.append(contentsOf: [a, b, c])
                            }
                        }

                        if insideIndices.count == 1 {
                            let a = insideIndices[0]
                            appendTriangle(
                                crossing(a, outsideIndices[0]),
                                crossing(a, outsideIndices[1]),
                                crossing(a, outsideIndices[2])
                            )
                        } else if insideIndices.count == 3 {
                            let a = outsideIndices[0]
                            appendTriangle(
                                crossing(a, insideIndices[0]),
                                crossing(a, insideIndices[1]),
                                crossing(a, insideIndices[2])
                            )
                        } else if insideIndices.count == 2 {
                            let a = insideIndices[0]
                            let b = insideIndices[1]
                            let c = outsideIndices[0]
                            let d = outsideIndices[1]
                            let ac = crossing(a, c)
                            let ad = crossing(a, d)
                            let bc = crossing(b, c)
                            let bd = crossing(b, d)
                            appendTriangle(ac, ad, bd)
                            appendTriangle(ac, bd, bc)
                        }
                    }
                }
            }
        }

        return SpaceImplicitSurfaceMesh(
            identity: identity, definitionSamplingIdentity: definition.samplingIdentity,
            vertices: vertices, triangleIndices: indices, sourceText: definition.sourceText,
            domain: domain, gridSideLength: side, omittedGridPoints: omitted, skippedCells: skippedCells
        )
    }

    private func gridIndex(_ x: Int, _ y: Int, _ z: Int, side: Int) -> Int {
        (z * side + y) * side + x
    }

    private func center(of indices: [Int], points: [SpacePoint3D]) -> SpacePoint3D {
        let divisor = Double(indices.count)
        guard let firstIndex = indices.first else { return SpacePoint3D(x: 0, y: 0, z: 0) }
        let first = points[firstIndex]
        var offsetX = 0.0
        var offsetY = 0.0
        var offsetZ = 0.0
        for index in indices.dropFirst() {
            offsetX += (points[index].x - first.x) / divisor
            offsetY += (points[index].y - first.y) / divisor
            offsetZ += (points[index].z - first.z) / divisor
        }
        return SpacePoint3D(
            x: first.x + offsetX,
            y: first.y + offsetY,
            z: first.z + offsetZ
        )
    }
}

private struct GridEdge: Hashable {
    let low: Int
    let high: Int

    init(_ a: Int, _ b: Int) {
        low = min(a, b)
        high = max(a, b)
    }
}
