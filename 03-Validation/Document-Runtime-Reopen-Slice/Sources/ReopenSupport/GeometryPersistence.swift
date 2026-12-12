import Foundation
import DocumentModel
import Geometry
import MathSemantics
import Persistence

public struct PersistedGeometryOwnerReference: Codable, Hashable, Sendable {
    public let documentID: UUID
    public let partitionKey: String

    public init(documentID: UUID, partitionKey: String = "geometry") {
        self.documentID = documentID
        self.partitionKey = partitionKey
    }
}

public struct PersistedGeometryObjectReference: Codable, Hashable, Sendable {
    public let owner: PersistedGeometryOwnerReference
    public let entityID: UUID

    public init(owner: PersistedGeometryOwnerReference, entityID: UUID) {
        self.owner = owner
        self.entityID = entityID
    }
}

private struct PersistedPoint: Codable, Sendable {
    let id: PersistedGeometryObjectReference
    let label: String
    let xNumerator: Int64
    let xDenominator: Int64
    let yNumerator: Int64
    let yDenominator: Int64
}

private struct PersistedCircle: Codable, Sendable {
    let id: PersistedGeometryObjectReference
    let label: String
    let center: PersistedGeometryObjectReference
    let through: PersistedGeometryObjectReference
}

private struct PersistedGeometryContent: Codable, Sendable {
    let owner: PersistedGeometryOwnerReference
    let points: [PersistedPoint]
    let circles: [PersistedCircle]
}

public enum GeometryPersistenceError: Error, Equatable, Sendable {
    case wrongOwner(expected: PersistedGeometryOwnerReference, actual: PersistedGeometryOwnerReference)
    case malformedPayload
    case malformedCoordinate
}

/// Test-only injected codec. Persistence sees opaque bytes; the domain boundary owns references.
public enum GeometryPartitionCodec {
    private static let codec = PersistenceCodec<PersistedGeometryContent>(
        identifier: "validation.geometry",
        contentType: "org.emathica.geometry.points-circles",
        version: 1,
        encode: { value in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return Array(try encoder.encode(value))
        },
        decode: { bytes in
            do { return try JSONDecoder().decode(PersistedGeometryContent.self, from: Data(bytes)) }
            catch { throw GeometryPersistenceError.malformedPayload }
        }
    )

    public static func encode(
        _ content: GeometryContent<EntityID>,
        owner: PersistedGeometryOwnerReference
    ) throws -> PartitionPayload {
        let points = content.points.map { point in
            PersistedPoint(
                id: PersistedGeometryObjectReference(owner: owner, entityID: point.id.rawValue),
                label: point.label,
                xNumerator: point.definition.x.numerator,
                xDenominator: point.definition.x.denominator,
                yNumerator: point.definition.y.numerator,
                yDenominator: point.definition.y.denominator
            )
        }.sorted { $0.id.entityID.uuidString < $1.id.entityID.uuidString }
        let circles = content.circles.map { circle in
            PersistedCircle(
                id: PersistedGeometryObjectReference(owner: owner, entityID: circle.id.rawValue),
                label: circle.label,
                center: PersistedGeometryObjectReference(owner: owner, entityID: circle.definition.center.key.rawValue),
                through: PersistedGeometryObjectReference(owner: owner, entityID: circle.definition.through.key.rawValue)
            )
        }.sorted { $0.id.entityID.uuidString < $1.id.entityID.uuidString }
        return try codec.encode(PersistedGeometryContent(owner: owner, points: points, circles: circles))
    }

    public static func decode(
        _ payload: PartitionPayload,
        expectedOwner: PersistedGeometryOwnerReference
    ) throws -> GeometryContent<EntityID> {
        let value = try codec.decode(payload)
        guard value.owner == expectedOwner else {
            throw GeometryPersistenceError.wrongOwner(expected: expectedOwner, actual: value.owner)
        }
        func requireOwner(_ reference: PersistedGeometryObjectReference) throws {
            guard reference.owner == expectedOwner else {
                throw GeometryPersistenceError.wrongOwner(expected: expectedOwner, actual: reference.owner)
            }
        }
        let points = try value.points.map { point -> GeometryPoint<EntityID> in
            try requireOwner(point.id)
            let x: ExactNumber
            let y: ExactNumber
            do {
                x = try ExactNumber(numerator: point.xNumerator, denominator: point.xDenominator)
                y = try ExactNumber(numerator: point.yNumerator, denominator: point.yDenominator)
            } catch { throw GeometryPersistenceError.malformedCoordinate }
            return GeometryPoint(
                id: EntityID(rawValue: point.id.entityID),
                label: point.label,
                definition: FreePointDefinition(x: x, y: y)
            )
        }
        let circles = try value.circles.map { circle -> GeometryCircle<EntityID> in
            try requireOwner(circle.id)
            try requireOwner(circle.center)
            try requireOwner(circle.through)
            return GeometryCircle(
                id: EntityID(rawValue: circle.id.entityID),
                label: circle.label,
                definition: CircleThroughPointsDefinition(
                    center: PointReference(EntityID(rawValue: circle.center.entityID)),
                    through: PointReference(EntityID(rawValue: circle.through.entityID))
                )
            )
        }
        do { return try GeometryContent(points: points, circles: circles) }
        catch { throw GeometryPersistenceError.malformedPayload }
    }
}

public enum GeometryReopenFixture {
    public static func make() throws -> GeometryContent<EntityID> {
        let a = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!)
        let b = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!)
        let c = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!)
        let zero = try ExactNumber(numerator: 0)
        let three = try ExactNumber(numerator: 3)
        let four = try ExactNumber(numerator: 4)
        return try GeometryContent(
            points: [
                GeometryPoint(id: a, label: "P", definition: FreePointDefinition(x: zero, y: zero)),
                GeometryPoint(id: b, label: "P", definition: FreePointDefinition(x: three, y: four)),
            ],
            circles: [
                GeometryCircle(id: c, label: "C", definition: CircleThroughPointsDefinition(
                    center: PointReference(a), through: PointReference(b)
                )),
            ]
        )
    }

    public static let ids: (a: UUID, b: UUID, c: UUID) = (
        UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!,
        UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!,
        UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!
    )
}
