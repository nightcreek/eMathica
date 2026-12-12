import Foundation
import MathSemantics

/// A caller-owned identity for a point object. Geometry never allocates the key.
public struct PointReference<Key: Hashable & Codable & Sendable>: Hashable, Codable, Sendable {
    public let key: Key

    public init(_ key: Key) {
        self.key = key
    }
}

/// Exact two-dimensional coordinates for the first Geometry consumer slice.
public struct FreePointDefinition: Equatable, Sendable {
    public let x: ExactNumber
    public let y: ExactNumber

    public init(x: ExactNumber, y: ExactNumber) {
        self.x = x
        self.y = y
    }
}

/// A point object. Its stable identity is supplied by the owning host and is separate from its label.
public struct GeometryPoint<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let id: Key
    public let label: String
    public let definition: GeometryPointDefinition

    public init(id: Key, label: String, definition: FreePointDefinition) {
        self.id = id
        self.label = label
        self.definition = .exact(definition)
    }

    public init(id: Key, label: String, definition: ApproximateFreePointDefinition) {
        self.id = id
        self.label = label
        self.definition = .approximate(definition)
    }

    public init(id: Key, label: String, definition: GeometryPointDefinition) {
        self.id = id
        self.label = label
        self.definition = definition
    }

    public var exactDefinition: FreePointDefinition? {
        guard case .exact(let definition) = definition else { return nil }
        return definition
    }

    /// Exact x/y accessors return nil for approximate coordinates.
    public var x: ExactNumber? { exactDefinition?.x }
    public var y: ExactNumber? { exactDefinition?.y }

    public var approximateDefinition: ApproximateFreePointDefinition? {
        guard case .approximate(let definition) = definition else { return nil }
        return definition
    }
}

/// A circle definition references points by identity; labels are never consulted for resolution.
public struct CircleThroughPointsDefinition<Key: Hashable & Codable & Sendable>: Equatable, Codable, Sendable {
    public let center: PointReference<Key>
    public let through: PointReference<Key>

    public init(center: PointReference<Key>, through: PointReference<Key>) {
        self.center = center
        self.through = through
    }

    /// Rewrites only references present in the explicit identity map.
    public func rewritingReferences(using mapping: [Key: Key]) -> Self {
        Self(
            center: PointReference(mapping[center.key] ?? center.key),
            through: PointReference(mapping[through.key] ?? through.key)
        )
    }
}

/// A circle object. The document/feature host supplies and persists `id`.
public struct GeometryCircle<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let id: Key
    public let label: String
    public let definition: CircleThroughPointsDefinition<Key>

    public init(id: Key, label: String, definition: CircleThroughPointsDefinition<Key>) {
        self.id = id
        self.label = label
        self.definition = definition
    }
}

public struct ResolvedCircle<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let circle: GeometryCircle<Key>
    public let center: GeometryPoint<Key>
    public let through: GeometryPoint<Key>
}

/// Consumer-visible semantic outcome for a circle evaluated against one immutable content value.
/// The case names and public API remain DRAFT. Rendering never decides these states.
public enum CircleSemanticState<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    /// The references resolve and exact coordinates prove a strictly positive radius.
    case regularCircle(radius: Expr)
    /// The references resolve and their exact coordinates prove radius zero.
    case degenerateZeroRadius(radius: ExactNumber)
    case missingReference(PointReference<Key>)
    /// Reserved for coordinate evidence that cannot prove positive or zero radius.
    case classificationUnknown
    /// Reserved for supported coordinate forms that evaluate to an undefined coordinate.
    case undefinedCoordinate
    /// The requested geometry operation or coordinate representation is not supported.
    case unsupported
}

public struct CircleEvaluation<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let circle: GeometryCircle<Key>
    public let state: CircleSemanticState<Key>
    /// Optional representative-only preview; it never changes `state` or proves degeneracy.
    public let approximatePreview: ApproximateCirclePreview?

    public init(
        circle: GeometryCircle<Key>,
        state: CircleSemanticState<Key>,
        approximatePreview: ApproximateCirclePreview? = nil
    ) {
        self.circle = circle
        self.state = state
        self.approximatePreview = approximatePreview
    }
}

public enum GeometryContentError<Key: Hashable & Codable & Sendable>: Error, Equatable, Sendable {
    case duplicateObjectIdentity(Key)
    case duplicateApproximateCoordinateSlot(UUID)
    case missingObject(Key)
    case missingReference(PointReference<Key>)
    case missingSpatialReference(SpatialPointReference<Key>)
    case missingSpatialSpaceReference(SpatialSpaceReference<Key>)
    case missingCopySource(Key)
    case generatedIdentityCollision(Key)
    case externalReferences([PointReference<Key>])
    case externalSpatialSpaceReferences([SpatialSpaceReference<Key>])
    case spatialPointSpaceMismatch(expected: Key, actual: Key)
    case conflictingSpatialSpace(Key)
}

public struct GeometryCopy<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let content: GeometryContent<Key>
    public let mapping: [Key: Key]
}

/// A self-contained copied object subset and its explicit identity rewrite map.
public struct GeometrySubgraphCopy<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let content: GeometryContent<Key>
    public let mapping: [Key: Key]
}

/// Immutable, typed planar/spatial point and circle content for a geometry partition.
/// The generic key is supplied by its owner (for example Document's EntityID).
public struct GeometryContent<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let points: [GeometryPoint<Key>]
    public let spatialPoints: [GeometrySpatialPoint<Key>]
    public let spatialSpaces: [SpatialSpace<Key>]
    public let circles: [GeometryCircle<Key>]
    private let pointIndex: [Key: GeometryPoint<Key>]
    private let spatialPointIndex: [Key: GeometrySpatialPoint<Key>]
    private let spatialSpaceIndex: [Key: SpatialSpace<Key>]
    private let circleIndex: [Key: GeometryCircle<Key>]
    private let allIDs: Set<Key>

    /// Stable local bindings for the approximate coordinates in this content snapshot.
    public var approximateCoordinateBindings: [ApproximateCoordinateBinding] {
        points.flatMap { point -> [ApproximateCoordinateBinding] in
            guard let definition = point.approximateDefinition else { return [] }
            return [ApproximateCoordinateBinding(definition.x), ApproximateCoordinateBinding(definition.y)]
        }
    }

    public init(
        points: [GeometryPoint<Key>],
        spatialPoints: [GeometrySpatialPoint<Key>] = [],
        spatialSpaces: [SpatialSpace<Key>] = [],
        circles: [GeometryCircle<Key>]
    ) throws {
        var ids = Set<Key>()
        var coordinateSlots = Set<UUID>()
        for point in points {
            guard ids.insert(point.id).inserted else {
                throw GeometryContentError<Key>.duplicateObjectIdentity(point.id)
            }
            if let definition = point.approximateDefinition {
                for slot in [definition.x.localSymbolSlot, definition.y.localSymbolSlot] {
                    guard coordinateSlots.insert(slot).inserted else {
                        throw GeometryContentError<Key>.duplicateApproximateCoordinateSlot(slot)
                    }
                }
            }
        }
        for point in spatialPoints {
            guard ids.insert(point.id).inserted else {
                throw GeometryContentError<Key>.duplicateObjectIdentity(point.id)
            }
        }
        for space in spatialSpaces {
            guard ids.insert(space.id).inserted else {
                throw GeometryContentError<Key>.duplicateObjectIdentity(space.id)
            }
        }
        for circle in circles {
            guard ids.insert(circle.id).inserted else {
                throw GeometryContentError<Key>.duplicateObjectIdentity(circle.id)
            }
        }
        self.points = points
        self.spatialPoints = spatialPoints
        self.spatialSpaces = spatialSpaces
        self.circles = circles
        pointIndex = Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0) })
        spatialPointIndex = Dictionary(uniqueKeysWithValues: spatialPoints.map { ($0.id, $0) })
        spatialSpaceIndex = Dictionary(uniqueKeysWithValues: spatialSpaces.map { ($0.id, $0) })
        circleIndex = Dictionary(uniqueKeysWithValues: circles.map { ($0.id, $0) })
        allIDs = ids
    }

    public func point(for reference: PointReference<Key>) throws -> GeometryPoint<Key> {
        guard let point = pointIndex[reference.key] else {
            throw GeometryContentError<Key>.missingReference(reference)
        }
        return point
    }

    /// Adds host-identified planar points and circles as one immutable geometry candidate.
    /// Circle references must resolve against the resulting content; labels never resolve identity.
    public func adding(
        points newPoints: [GeometryPoint<Key>],
        circles newCircles: [GeometryCircle<Key>]
    ) throws -> Self {
        let candidate = try Self(
            points: points + newPoints,
            spatialPoints: spatialPoints,
            spatialSpaces: spatialSpaces,
            circles: circles + newCircles
        )
        for circle in newCircles {
            _ = try candidate.resolvedCircle(circle.id)
        }
        return candidate
    }

    /// Replaces one planar point's exact coordinates while preserving its identity and label.
    /// Referencing circles remain unchanged and derive their updated state from the new content.
    public func updatingPoint(_ id: Key, definition: FreePointDefinition) throws -> Self {
        try updatingPoint(id, definition: .exact(definition))
    }

    public func updatingPoint(_ id: Key, definition: ApproximateFreePointDefinition) throws -> Self {
        try updatingPoint(id, definition: .approximate(definition))
    }

    public func updatingPoint(_ id: Key, definition: GeometryPointDefinition) throws -> Self {
        guard let existing = pointIndex[id] else {
            throw GeometryContentError<Key>.missingObject(id)
        }
        let replacement = GeometryPoint(id: existing.id, label: existing.label, definition: definition)
        let updatedPoints = points.map { $0.id == id ? replacement : $0 }
        return try Self(points: updatedPoints, spatialPoints: spatialPoints,
                        spatialSpaces: spatialSpaces, circles: circles)
    }

    public func spatialPoint(for reference: SpatialPointReference<Key>) throws -> GeometrySpatialPoint<Key> {
        guard let point = spatialPointIndex[reference.key] else {
            throw GeometryContentError<Key>.missingSpatialReference(reference)
        }
        return point
    }

    public func addingSpatialPoint(_ point: GeometrySpatialPoint<Key>, in space: SpatialSpace<Key>) throws -> Self {
        guard point.definition.space.key == space.id else {
            throw GeometryContentError<Key>.spatialPointSpaceMismatch(
                expected: space.id, actual: point.definition.space.key
            )
        }
        if let existingSpace = spatialSpaceIndex[space.id], existingSpace != space {
            throw GeometryContentError<Key>.conflictingSpatialSpace(space.id)
        }
        let spaces = spatialSpaceIndex[space.id] == nil ? spatialSpaces + [space] : spatialSpaces
        return try Self(points: points, spatialPoints: spatialPoints + [point],
                        spatialSpaces: spaces, circles: circles)
    }

    /// Changes one spatial free point's exact coordinates without changing its identity, label, or space.
    public func updatingSpatialPoint(
        _ id: Key,
        x: ExactNumber,
        y: ExactNumber,
        z: ExactNumber
    ) throws -> Self {
        guard let existing = spatialPointIndex[id] else {
            throw GeometryContentError<Key>.missingObject(id)
        }
        let replacement = GeometrySpatialPoint(
            id: existing.id,
            label: existing.label,
            definition: SpatialFreePointDefinition(
                space: existing.definition.space,
                x: x,
                y: y,
                z: z
            )
        )
        return try Self(
            points: points,
            spatialPoints: spatialPoints.map { $0.id == id ? replacement : $0 },
            spatialSpaces: spatialSpaces,
            circles: circles
        )
    }

    public func spatialSpace(for reference: SpatialSpaceReference<Key>) throws -> SpatialSpace<Key> {
        guard let space = spatialSpaceIndex[reference.key] else {
            throw GeometryContentError<Key>.missingSpatialSpaceReference(reference)
        }
        return space
    }

    /// Resolves both the point and its declared coordinate space in this fixed content snapshot.
    public func resolvedSpatialPoint(_ reference: SpatialPointReference<Key>) throws
        -> (point: GeometrySpatialPoint<Key>, space: SpatialSpace<Key>) {
        let point = try spatialPoint(for: reference)
        let space = try spatialSpace(for: point.definition.space)
        return (point, space)
    }

    public func resolvedCircle(_ id: Key) throws -> ResolvedCircle<Key> {
        guard let circle = circleIndex[id] else { throw GeometryContentError<Key>.missingObject(id) }
        return ResolvedCircle(
            circle: circle,
            center: try point(for: circle.definition.center),
            through: try point(for: circle.definition.through)
        )
    }

    /// Derives the circle's semantic state from this immutable content snapshot.
    /// The circle definition remains only its center/through references; no radius or
    /// rendered representation is stored. Exact rational coordinates require no epsilon:
    /// equal coordinate pairs prove zero radius, and any unequal pair proves positive radius.
    public func evaluateCircle(
        _ id: Key,
        using scalarCapability: (any GeometryScalarEvaluationCapability)? = nil
    ) throws -> CircleEvaluation<Key> {
        guard let circle = circleIndex[id] else { throw GeometryContentError<Key>.missingObject(id) }
        guard let center = pointIndex[circle.definition.center.key] else {
            return CircleEvaluation(circle: circle, state: .missingReference(circle.definition.center))
        }
        guard let through = pointIndex[circle.definition.through.key] else {
            return CircleEvaluation(circle: circle, state: .missingReference(circle.definition.through))
        }

        if case .exact(let centerDefinition) = center.definition,
           case .exact(let throughDefinition) = through.definition {
            if center.id == through.id || (centerDefinition.x == throughDefinition.x && centerDefinition.y == throughDefinition.y) {
                return CircleEvaluation(circle: circle,
                                        state: .degenerateZeroRadius(radius: try ExactNumber(numerator: 0)))
            }

            let radius = Self.exactOrStructuralRadius(center: centerDefinition, through: throughDefinition)
            return CircleEvaluation(circle: circle, state: .regularCircle(radius: radius))
        }
        if center.id == through.id {
            return CircleEvaluation(circle: circle,
                                    state: .degenerateZeroRadius(radius: try ExactNumber(numerator: 0)))
        }
        let preview = scalarCapability.flatMap {
            approximateCirclePreview(center: center, through: through, using: $0)
        }
        return CircleEvaluation(circle: circle, state: .classificationUnknown, approximatePreview: preview)
    }

    private func approximateCirclePreview(
        center: GeometryPoint<Key>,
        through: GeometryPoint<Key>,
        using capability: any GeometryScalarEvaluationCapability
    ) -> ApproximateCirclePreview? {
        var scope = SymbolScope()
        var bindings: [Symbol: Double] = [:]
        var symbolsBySlot: [UUID: Symbol] = [:]

        func expression(for coordinate: ExactNumber) -> Expr { .number(coordinate) }
        func expression(for coordinate: ApproximatePlanarCoordinate) throws -> Expr {
            let symbol: Symbol
            if let existing = symbolsBySlot[coordinate.localSymbolSlot] {
                symbol = existing
            } else {
                let name = "geometry_\(coordinate.localSymbolSlot.uuidString.lowercased())"
                let declarationResult = try scope.addingDeclaration(named: name)
                scope = declarationResult.scope
                symbol = try scope.symbol(for: declarationResult.declaration)
                symbolsBySlot[coordinate.localSymbolSlot] = symbol
                bindings[symbol] = coordinate.representative
            }
            return .symbol(symbol)
        }
        func coordinates(for definition: GeometryPointDefinition) throws -> (Expr, Expr) {
            switch definition {
            case .exact(let value): return (expression(for: value.x), expression(for: value.y))
            case .approximate(let value): return (try expression(for: value.x), try expression(for: value.y))
            }
        }

        guard let centerCoordinates = try? coordinates(for: center.definition),
              let throughCoordinates = try? coordinates(for: through.definition) else { return nil }
        let dx = Expr.binary(.subtract, throughCoordinates.0, centerCoordinates.0)
        let dy = Expr.binary(.subtract, throughCoordinates.1, centerCoordinates.1)
        let radiusExpression = Expr.unary(.squareRoot, .binary(
            .add, .binary(.multiply, dx, dx), .binary(.multiply, dy, dy)
        ))

        func value(_ expression: Expr) -> Double? {
            guard case .value(let result) = capability.evaluate(expression, bindings: bindings), result.isFinite else {
                return nil
            }
            return result
        }
        guard let centerX = value(centerCoordinates.0), let centerY = value(centerCoordinates.1),
              let radius = value(radiusExpression), radius > 0,
              let preview = try? ApproximateCirclePreview(centerX: centerX, centerY: centerY, radius: radius) else {
            return nil
        }
        return preview
    }

    private static func exactOrStructuralRadius(
        center: FreePointDefinition,
        through: FreePointDefinition
    ) -> Expr {
        if let dx = subtract(through.x, center.x),
           let dy = subtract(through.y, center.y),
           let dxSquared = multiply(dx, dx),
           let dySquared = multiply(dy, dy),
           let squaredRadius = add(dxSquared, dySquared) {
            if let numeratorRoot = perfectSquareRoot(squaredRadius.numerator.magnitude),
               let denominatorRoot = perfectSquareRoot(UInt64(squaredRadius.denominator)) {
                if let radius = try? ExactNumber(
                    numerator: Int64(numeratorRoot),
                    denominator: Int64(denominatorRoot)
                ) {
                    return .number(radius)
                }
            }
            return .unary(.squareRoot, .number(squaredRadius))
        }

        let dx = Expr.binary(.subtract, .number(through.x), .number(center.x))
        let dy = Expr.binary(.subtract, .number(through.y), .number(center.y))
        let dxSquared = Expr.binary(.multiply, dx, dx)
        let dySquared = Expr.binary(.multiply, dy, dy)
        return .unary(.squareRoot, .binary(.add, dxSquared, dySquared))
    }

    private static func add(_ lhs: ExactNumber, _ rhs: ExactNumber) -> ExactNumber? {
        let (left, leftOverflow) = lhs.numerator.multipliedReportingOverflow(by: rhs.denominator)
        let (right, rightOverflow) = rhs.numerator.multipliedReportingOverflow(by: lhs.denominator)
        let (numerator, sumOverflow) = left.addingReportingOverflow(right)
        let (denominator, denominatorOverflow) = lhs.denominator.multipliedReportingOverflow(by: rhs.denominator)
        guard !leftOverflow, !rightOverflow, !sumOverflow, !denominatorOverflow else { return nil }
        return try? ExactNumber(numerator: numerator, denominator: denominator)
    }

    private static func subtract(_ lhs: ExactNumber, _ rhs: ExactNumber) -> ExactNumber? {
        guard rhs.numerator != .min else { return nil }
        guard let negative = try? ExactNumber(numerator: -rhs.numerator, denominator: rhs.denominator) else {
            return nil
        }
        return add(lhs, negative)
    }

    private static func multiply(_ lhs: ExactNumber, _ rhs: ExactNumber) -> ExactNumber? {
        let (numerator, numeratorOverflow) = lhs.numerator.multipliedReportingOverflow(by: rhs.numerator)
        let (denominator, denominatorOverflow) = lhs.denominator.multipliedReportingOverflow(by: rhs.denominator)
        guard !numeratorOverflow, !denominatorOverflow else { return nil }
        return try? ExactNumber(numerator: numerator, denominator: denominator)
    }

    private static func perfectSquareRoot(_ value: UInt64) -> UInt64? {
        var low: UInt64 = 0
        var high = min(value, UInt64(3_037_000_500))
        while low <= high {
            let middle = low + (high - low) / 2
            if middle == 0 {
                if value == 0 { return 0 }
                low = 1
                continue
            }
            let quotient = value / middle
            if middle == quotient && value % middle == 0 { return middle }
            if middle < quotient || (middle == quotient && value % middle != 0) {
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return nil
    }

    /// Deleting a point leaves dependent circle definitions and references intact.
    public func removingPoint(_ id: Key) throws -> Self {
        guard pointIndex[id] != nil else { throw GeometryContentError<Key>.missingObject(id) }
        return try Self(points: points.filter { $0.id != id }, spatialPoints: spatialPoints,
                        spatialSpaces: spatialSpaces, circles: circles)
    }

    /// Removes a circle definition without changing its referenced points.
    public func removingCircle(_ id: Key) throws -> Self {
        guard circleIndex[id] != nil else { throw GeometryContentError<Key>.missingObject(id) }
        return try Self(points: points, spatialPoints: spatialPoints, spatialSpaces: spatialSpaces,
                        circles: circles.filter { $0.id != id })
    }

    /// Deleting a spatial point does not affect other definitions or substitute a same-named object.
    public func removingSpatialPoint(_ id: Key) throws -> Self {
        guard spatialPointIndex[id] != nil else { throw GeometryContentError<Key>.missingObject(id) }
        return try Self(points: points, spatialPoints: spatialPoints.filter { $0.id != id },
                        spatialSpaces: spatialSpaces, circles: circles)
    }

    /// Removing a referenced space leaves the point's original space identity intact for diagnosis.
    public func removingSpatialSpace(_ id: Key) throws -> Self {
        guard spatialSpaceIndex[id] != nil else { throw GeometryContentError<Key>.missingObject(id) }
        return try Self(points: points, spatialPoints: spatialPoints,
                        spatialSpaces: spatialSpaces.filter { $0.id != id }, circles: circles)
    }

    /// Copies selected objects into this same owner. The owner supplies fresh identities.
    /// References to selected objects are rewritten; unselected references remain shared.
    public func copying(
        _ selected: Set<Key>,
        assigning makeID: (Key) throws -> Key
    ) throws -> GeometryCopy<Key> {
        for id in selected where !allIDs.contains(id) {
            throw GeometryContentError<Key>.missingCopySource(id)
        }

        var mapping: [Key: Key] = [:]
        var generated = Set<Key>()
        for objectID in points.map(\.id) + spatialPoints.map(\.id) + spatialSpaces.map(\.id) + circles.map(\.id) where selected.contains(objectID) {
            let newID = try makeID(objectID)
            guard !allIDs.contains(newID), generated.insert(newID).inserted else {
                throw GeometryContentError<Key>.generatedIdentityCollision(newID)
            }
            mapping[objectID] = newID
        }

        let copiedPoints = try points.compactMap { point -> GeometryPoint<Key>? in
            guard let newID = mapping[point.id] else { return nil }
            return GeometryPoint(id: newID, label: point.label,
                                 definition: try point.definition.copyingWithFreshLocalSlots())
        }
        let copiedSpatialPoints = spatialPoints.compactMap { point -> GeometrySpatialPoint<Key>? in
            guard let newID = mapping[point.id] else { return nil }
            return GeometrySpatialPoint(id: newID, label: point.label,
                                        definition: point.definition.rewritingReferences(using: mapping))
        }
        let copiedSpatialSpaces = spatialSpaces.compactMap { space -> SpatialSpace<Key>? in
            guard let newID = mapping[space.id] else { return nil }
            return SpatialSpace(id: newID, label: space.label, frame: space.frame)
        }
        let copiedCircles = circles.compactMap { circle -> GeometryCircle<Key>? in
            guard let newID = mapping[circle.id] else { return nil }
            return GeometryCircle(
                id: newID,
                label: circle.label,
                definition: circle.definition.rewritingReferences(using: mapping)
            )
        }
        return GeometryCopy(
            content: try Self(points: points + copiedPoints, spatialPoints: spatialPoints + copiedSpatialPoints,
                              spatialSpaces: spatialSpaces + copiedSpatialSpaces,
                              circles: circles + copiedCircles),
            mapping: mapping
        )
    }

    /// Copies a self-contained subset for installation under another owner.
    /// Any live reference leaving the selected set rejects the whole operation.
    /// The destination owner supplies fresh keys that do not collide with this source
    /// snapshot or the destination's existing objects.
    public func copyingClosedSubgraph(
        _ selected: Set<Key>,
        avoiding reservedIDs: Set<Key> = [],
        assigning makeID: (Key) throws -> Key
    ) throws -> GeometrySubgraphCopy<Key> {
        for id in selected where !allIDs.contains(id) {
            throw GeometryContentError<Key>.missingCopySource(id)
        }

        var externalReferences: [PointReference<Key>] = []
        var seenExternalReferences = Set<Key>()
        for circle in circles where selected.contains(circle.id) {
            for reference in [circle.definition.center, circle.definition.through] {
                guard pointIndex[reference.key] != nil else {
                    throw GeometryContentError<Key>.missingReference(reference)
                }
                if !selected.contains(reference.key), seenExternalReferences.insert(reference.key).inserted {
                    externalReferences.append(reference)
                }
            }
        }
        guard externalReferences.isEmpty else {
            throw GeometryContentError<Key>.externalReferences(externalReferences)
        }

        var externalSpaceReferences: [SpatialSpaceReference<Key>] = []
        var seenExternalSpaces = Set<Key>()
        for point in spatialPoints where selected.contains(point.id) {
            let reference = point.definition.space
            guard spatialSpaceIndex[reference.key] != nil else {
                throw GeometryContentError<Key>.missingSpatialSpaceReference(reference)
            }
            if !selected.contains(reference.key), seenExternalSpaces.insert(reference.key).inserted {
                externalSpaceReferences.append(reference)
            }
        }
        guard externalSpaceReferences.isEmpty else {
            throw GeometryContentError<Key>.externalSpatialSpaceReferences(externalSpaceReferences)
        }

        var mapping: [Key: Key] = [:]
        var generatedIDs = Set<Key>()
        for objectID in points.map(\.id) + spatialPoints.map(\.id) + spatialSpaces.map(\.id) + circles.map(\.id) where selected.contains(objectID) {
            let newID = try makeID(objectID)
            guard !allIDs.contains(newID), !reservedIDs.contains(newID), generatedIDs.insert(newID).inserted else {
                throw GeometryContentError<Key>.generatedIdentityCollision(newID)
            }
            mapping[objectID] = newID
        }

        let copiedPoints = try points.compactMap { point -> GeometryPoint<Key>? in
            guard let newID = mapping[point.id] else { return nil }
            return GeometryPoint(id: newID, label: point.label,
                                 definition: try point.definition.copyingWithFreshLocalSlots())
        }
        let copiedSpatialPoints = spatialPoints.compactMap { point -> GeometrySpatialPoint<Key>? in
            guard let newID = mapping[point.id] else { return nil }
            return GeometrySpatialPoint(id: newID, label: point.label,
                                        definition: point.definition.rewritingReferences(using: mapping))
        }
        let copiedSpatialSpaces = spatialSpaces.compactMap { space -> SpatialSpace<Key>? in
            guard let newID = mapping[space.id] else { return nil }
            return SpatialSpace(id: newID, label: space.label, frame: space.frame)
        }
        let copiedCircles = circles.compactMap { circle -> GeometryCircle<Key>? in
            guard let newID = mapping[circle.id] else { return nil }
            return GeometryCircle(
                id: newID,
                label: circle.label,
                definition: circle.definition.rewritingReferences(using: mapping)
            )
        }
        return GeometrySubgraphCopy(
            content: try Self(points: copiedPoints, spatialPoints: copiedSpatialPoints,
                              spatialSpaces: copiedSpatialSpaces, circles: copiedCircles),
            mapping: mapping
        )
    }
}
