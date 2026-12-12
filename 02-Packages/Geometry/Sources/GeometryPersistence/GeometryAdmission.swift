import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import MathSemantics
import Persistence

public enum GeometryArchiveAdmissionError: Error, Equatable, Sendable {
    case missingAdmissionRecord
    case unsupportedAdmissionRecord
    case invalidAdmissionRecord
    case geometryNotEditable
    case staleAdmission
    case missingPoint(EntityID)
    case missingSpatialPoint(EntityID)
    case requiredPartitionUnsupported(String)
    case unsafeToResave(AdmissionDenial)
    case unsupportedGeometryPayload
    case invalidGeometryPayload
}

public struct GeometryAdmissionRecord: Codable, Equatable, Sendable {
    public enum Relationship: Codable, Equatable, Sendable {
        case completeIndependent
        case referencesGeometryEntities([UUID])
        case unknown
    }

    public let requiredPartitionIdentifiers: [String]
    public let relationship: Relationship
    public let requiredResourceIdentifiers: [String]
    public let resourceManifestComplete: Bool

    public init(
        requiredPartitionIdentifiers: [String],
        relationship: Relationship,
        requiredResourceIdentifiers: [String],
        resourceManifestComplete: Bool
    ) {
        self.requiredPartitionIdentifiers = requiredPartitionIdentifiers
        self.relationship = relationship
        self.requiredResourceIdentifiers = requiredResourceIdentifiers
        self.resourceManifestComplete = resourceManifestComplete
    }

    fileprivate func persistenceEvidence(editedGeometryEntityIDs: Set<UUID> = []) -> ArchiveAdmissionEvidence {
        let impact: ArchiveAdmissionEvidence.Impact
        switch relationship {
        case .completeIndependent: impact = .completeKnownIndependent
        case let .referencesGeometryEntities(references):
            impact = editedGeometryEntityIDs.isEmpty || !editedGeometryEntityIDs.isDisjoint(with: references)
                ? .knownAffected
                : .completeKnownIndependent
        case .unknown: impact = .impactUnknown
        }
        return ArchiveAdmissionEvidence(
            requiredPartitionIdentifiers: Set(requiredPartitionIdentifiers),
            impact: impact,
            requiredResourceIdentifiers: Set(requiredResourceIdentifiers),
            resourceManifestComplete: resourceManifestComplete
        )
    }

    fileprivate var conservativeUnknownMetadataEvidence: GeometryAdmissionRecord {
        GeometryAdmissionRecord(
            requiredPartitionIdentifiers: requiredPartitionIdentifiers,
            relationship: .unknown,
            requiredResourceIdentifiers: requiredResourceIdentifiers,
            resourceManifestComplete: false
        )
    }

    fileprivate static var unknownSchemaEvidence: GeometryAdmissionRecord {
        GeometryAdmissionRecord(
            requiredPartitionIdentifiers: [],
            relationship: .unknown,
            requiredResourceIdentifiers: [],
            resourceManifestComplete: false
        )
    }
}

public enum GeometryPartitionCodec {
    public static let identifier = "geometry"
    public static let contentType = "org.emathica.geometry.points-circles"
    public static let version: UInt32 = 3
    public static let capability = PartitionCodecCapability(
        identifier: identifier,
        contentType: contentType,
        readableVersions: 1...version,
        writableVersion: version
    )

    public static func encode(
        _ content: GeometryContent<EntityID>,
        ownerDocumentID: DocumentID
    ) throws -> DocumentPartitionPayload {
        let wire = GeometryWireContentV3(
            ownerDocumentID: ownerDocumentID.rawValue.uuidString,
            points: content.points.map {
                GeometryWirePointV3(id: $0.id.rawValue.uuidString, label: $0.label,
                                    definition: GeometryWirePointDefinition($0.definition))
            }.sorted { $0.id < $1.id },
            circles: content.circles.map {
                GeometryWireCircle(id: $0.id.rawValue.uuidString, label: $0.label,
                                   center: $0.definition.center.key.rawValue.uuidString,
                                   through: $0.definition.through.key.rawValue.uuidString)
            }.sorted { $0.id < $1.id },
            spatialSpaces: content.spatialSpaces.map {
                GeometryWireSpatialSpace(id: $0.id.rawValue.uuidString, label: $0.label,
                                         handedness: $0.frame.handedness.rawValue,
                                         unitSymbol: $0.frame.unitSymbol)
            }.sorted { $0.id < $1.id },
            spatialPoints: content.spatialPoints.map {
                GeometryWireSpatialPoint(
                    id: $0.id.rawValue.uuidString, label: $0.label,
                    space: $0.definition.space.key.rawValue.uuidString,
                    xNumerator: $0.definition.x.numerator, xDenominator: $0.definition.x.denominator,
                    yNumerator: $0.definition.y.numerator, yDenominator: $0.definition.y.denominator,
                    zNumerator: $0.definition.z.numerator, zDenominator: $0.definition.z.denominator
                )
            }.sorted { $0.id < $1.id }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return DocumentPartitionPayload(identifier: identifier, contentType: contentType, version: version,
                                bytes: Array(try encoder.encode(wire)))
    }

    public static func decode(
        _ payload: DocumentPartitionPayload,
        ownerDocumentID: DocumentID
    ) throws -> GeometryContent<EntityID> {
        guard payload.identifier == identifier, payload.contentType == contentType,
              (1...version).contains(payload.version) else {
            throw GeometryArchiveAdmissionError.unsupportedGeometryPayload
        }
        guard payload.bytes.count <= SnapshotArchive.maximumPayloadBytes else {
            throw GeometryArchiveAdmissionError.invalidGeometryPayload
        }
        let root = try jsonObject(payload.bytes)
        let isLegacyV1 = payload.version == 1
        let isLegacyV2 = payload.version == 2
        let isLegacyCoordinates = isLegacyV1 || isLegacyV2
        try requireKeys(root, exactly: isLegacyV1
            ? ["ownerDocumentID", "points", "circles"]
            : ["ownerDocumentID", "points", "circles", "spatialSpaces", "spatialPoints"])
        guard let pointValues = root["points"] as? [[String: Any]],
              let circleValues = root["circles"] as? [[String: Any]] else {
            throw GeometryArchiveAdmissionError.invalidGeometryPayload
        }
        for point in pointValues {
            try requireKeys(point, exactly: isLegacyCoordinates
                ? ["id", "label", "xNumerator", "xDenominator", "yNumerator", "yDenominator"]
                : ["id", "label", "definition"])
            if !isLegacyCoordinates {
                guard let definition = point["definition"] as? [String: Any],
                      let coordinates = definition["coordinates"] as? [String: Any],
                      Set(definition.keys) == ["coordinates"],
                      Set(coordinates.keys) == ["x", "y"] else {
                    throw GeometryArchiveAdmissionError.invalidGeometryPayload
                }
                for coordinateKey in ["x", "y"] {
                    guard let coordinate = coordinates[coordinateKey] as? [String: Any],
                          let kind = coordinate["kind"] as? String else {
                        throw GeometryArchiveAdmissionError.invalidGeometryPayload
                    }
                    switch kind {
                    case "exact": try requireKeys(coordinate, exactly: ["kind", "numerator", "denominator"])
                    case "approximate":
                        guard let uncertainty = coordinate["uncertainty"] as? String else {
                            throw GeometryArchiveAdmissionError.invalidGeometryPayload
                        }
                        try requireKeys(coordinate, exactly: uncertainty == "unknown"
                            ? ["kind", "representative", "uncertainty", "source", "interpretation", "localSymbolSlot"]
                            : ["kind", "representative", "uncertainty", "errorBound", "source", "interpretation", "localSymbolSlot"])
                    default: throw GeometryArchiveAdmissionError.invalidGeometryPayload
                    }
                }
            }
        }
        for circle in circleValues {
            try requireKeys(circle, exactly: ["id", "label", "center", "through"])
        }
        if !isLegacyV1 {
            guard let spaces = root["spatialSpaces"] as? [[String: Any]],
                  let spatialPoints = root["spatialPoints"] as? [[String: Any]] else {
                throw GeometryArchiveAdmissionError.invalidGeometryPayload
            }
            for space in spaces {
                try requireKeys(space, exactly: ["id", "label", "handedness", "unitSymbol"])
            }
            for point in spatialPoints {
                try requireKeys(point, exactly: ["id", "label", "space", "xNumerator", "xDenominator",
                                                 "yNumerator", "yDenominator", "zNumerator", "zDenominator"])
            }
        }
        do {
            let decoder = JSONDecoder()
            let value: GeometryWireContent
            if isLegacyV1 {
                let legacy = try decoder.decode(GeometryWireContentV1.self, from: Data(payload.bytes))
                value = GeometryWireContent(ownerDocumentID: legacy.ownerDocumentID, points: legacy.points,
                                            circles: legacy.circles, spatialSpaces: [], spatialPoints: [])
            } else if isLegacyV2 {
                value = try decoder.decode(GeometryWireContent.self, from: Data(payload.bytes))
            } else {
                let wire = try decoder.decode(GeometryWireContentV3.self, from: Data(payload.bytes))
                guard wire.ownerDocumentID == ownerDocumentID.rawValue.uuidString else {
                    throw GeometryArchiveAdmissionError.invalidGeometryPayload
                }
                let points = try wire.points.map { point -> GeometryPoint<EntityID> in
                    guard let id = UUID(uuidString: point.id) else {
                        throw GeometryArchiveAdmissionError.invalidGeometryPayload
                    }
                    return GeometryPoint(id: EntityID(rawValue: id), label: point.label,
                                         definition: try point.definition.domainValue())
                }
                let circles = try wire.circles.map { circle -> GeometryCircle<EntityID> in
                    guard let id = UUID(uuidString: circle.id), let center = UUID(uuidString: circle.center),
                          let through = UUID(uuidString: circle.through) else {
                        throw GeometryArchiveAdmissionError.invalidGeometryPayload
                    }
                    return GeometryCircle(id: EntityID(rawValue: id), label: circle.label,
                                          definition: CircleThroughPointsDefinition(
                                            center: PointReference(EntityID(rawValue: center)),
                                            through: PointReference(EntityID(rawValue: through))))
                }
                let spaces = try wire.spatialSpaces.map { space -> SpatialSpace<EntityID> in
                    guard let id = UUID(uuidString: space.id),
                          let handedness = SpatialCoordinateFrame.Handedness(rawValue: space.handedness) else {
                        throw GeometryArchiveAdmissionError.invalidGeometryPayload
                    }
                    return SpatialSpace(id: EntityID(rawValue: id), label: space.label,
                                        frame: SpatialCoordinateFrame(handedness: handedness,
                                                                      unitSymbol: space.unitSymbol))
                }
                let spatialPoints = try wire.spatialPoints.map { point -> GeometrySpatialPoint<EntityID> in
                    guard let id = UUID(uuidString: point.id), let space = UUID(uuidString: point.space) else {
                        throw GeometryArchiveAdmissionError.invalidGeometryPayload
                    }
                    return GeometrySpatialPoint(id: EntityID(rawValue: id), label: point.label,
                        definition: SpatialFreePointDefinition(space: SpatialSpaceReference(EntityID(rawValue: space)),
                            x: try ExactNumber(numerator: point.xNumerator, denominator: point.xDenominator),
                            y: try ExactNumber(numerator: point.yNumerator, denominator: point.yDenominator),
                            z: try ExactNumber(numerator: point.zNumerator, denominator: point.zDenominator)))
                }
                return try GeometryContent(points: points, spatialPoints: spatialPoints,
                                           spatialSpaces: spaces, circles: circles)
            }
            guard value.ownerDocumentID == ownerDocumentID.rawValue.uuidString else {
                throw GeometryArchiveAdmissionError.invalidGeometryPayload
            }
            let points = try value.points.map { point -> GeometryPoint<EntityID> in
                guard let id = UUID(uuidString: point.id) else { throw GeometryArchiveAdmissionError.invalidGeometryPayload }
                let x = try ExactNumber(numerator: point.xNumerator, denominator: point.xDenominator)
                let y = try ExactNumber(numerator: point.yNumerator, denominator: point.yDenominator)
                return GeometryPoint(id: EntityID(rawValue: id), label: point.label,
                                     definition: FreePointDefinition(x: x, y: y))
            }
            let circles = try value.circles.map { circle -> GeometryCircle<EntityID> in
                guard let id = UUID(uuidString: circle.id), let center = UUID(uuidString: circle.center),
                      let through = UUID(uuidString: circle.through) else {
                    throw GeometryArchiveAdmissionError.invalidGeometryPayload
                }
                return GeometryCircle(
                    id: EntityID(rawValue: id), label: circle.label,
                    definition: CircleThroughPointsDefinition(
                        center: PointReference(EntityID(rawValue: center)),
                        through: PointReference(EntityID(rawValue: through))
                    )
                )
            }
            let spatialSpaces = try value.spatialSpaces.map { space -> SpatialSpace<EntityID> in
                guard let id = UUID(uuidString: space.id),
                      let handedness = SpatialCoordinateFrame.Handedness(rawValue: space.handedness) else {
                    throw GeometryArchiveAdmissionError.invalidGeometryPayload
                }
                return SpatialSpace(id: EntityID(rawValue: id), label: space.label,
                                    frame: SpatialCoordinateFrame(handedness: handedness,
                                                                  unitSymbol: space.unitSymbol))
            }
            let spatialPoints = try value.spatialPoints.map { point -> GeometrySpatialPoint<EntityID> in
                guard let id = UUID(uuidString: point.id), let space = UUID(uuidString: point.space) else {
                    throw GeometryArchiveAdmissionError.invalidGeometryPayload
                }
                let x = try ExactNumber(numerator: point.xNumerator, denominator: point.xDenominator)
                let y = try ExactNumber(numerator: point.yNumerator, denominator: point.yDenominator)
                let z = try ExactNumber(numerator: point.zNumerator, denominator: point.zDenominator)
                return GeometrySpatialPoint(
                    id: EntityID(rawValue: id), label: point.label,
                    definition: SpatialFreePointDefinition(space: SpatialSpaceReference(EntityID(rawValue: space)),
                                                          x: x, y: y, z: z)
                )
            }
            return try GeometryContent(points: points, spatialPoints: spatialPoints,
                                       spatialSpaces: spatialSpaces, circles: circles)
        } catch let error as GeometryArchiveAdmissionError {
            throw error
        } catch {
            throw GeometryArchiveAdmissionError.invalidGeometryPayload
        }
    }

    private static func jsonObject(_ bytes: [UInt8]) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any] else {
            throw GeometryArchiveAdmissionError.invalidGeometryPayload
        }
        return object
    }

    private static func requireKeys(_ object: [String: Any], exactly keys: Set<String>) throws {
        let actual = Set(object.keys)
        guard actual == keys else {
            if !actual.subtracting(keys).isEmpty { throw GeometryArchiveAdmissionError.unsupportedGeometryPayload }
            throw GeometryArchiveAdmissionError.invalidGeometryPayload
        }
    }
}

private struct GeometryWireContent: Codable, Sendable {
    let ownerDocumentID: String
    let points: [GeometryWirePoint]
    let circles: [GeometryWireCircle]
    let spatialSpaces: [GeometryWireSpatialSpace]
    let spatialPoints: [GeometryWireSpatialPoint]

    init(ownerDocumentID: String, points: [GeometryWirePoint], circles: [GeometryWireCircle],
         spatialSpaces: [GeometryWireSpatialSpace], spatialPoints: [GeometryWireSpatialPoint]) {
        self.ownerDocumentID = ownerDocumentID
        self.points = points
        self.circles = circles
        self.spatialSpaces = spatialSpaces
        self.spatialPoints = spatialPoints
    }
}

private struct GeometryWireContentV1: Codable, Sendable {
    let ownerDocumentID: String
    let points: [GeometryWirePoint]
    let circles: [GeometryWireCircle]
}

private struct GeometryWirePoint: Codable, Sendable {
    let id: String
    let label: String
    let xNumerator: Int64
    let xDenominator: Int64
    let yNumerator: Int64
    let yDenominator: Int64
}

private struct GeometryWireContentV3: Codable, Sendable {
    let ownerDocumentID: String
    let points: [GeometryWirePointV3]
    let circles: [GeometryWireCircle]
    let spatialSpaces: [GeometryWireSpatialSpace]
    let spatialPoints: [GeometryWireSpatialPoint]
}

private struct GeometryWirePointV3: Codable, Sendable {
    let id: String
    let label: String
    let definition: GeometryWirePointDefinition
}

private struct GeometryWirePointDefinition: Codable, Sendable {
    let coordinates: GeometryWireCoordinates

    init(_ definition: GeometryPointDefinition) {
        switch definition {
        case .exact(let exact):
            coordinates = GeometryWireCoordinates(x: .exact(exact.x), y: .exact(exact.y))
        case .approximate(let approximate):
            coordinates = GeometryWireCoordinates(x: .approximate(approximate.x), y: .approximate(approximate.y))
        }
    }

    func domainValue() throws -> GeometryPointDefinition {
        switch (try coordinates.x.domainValue(), try coordinates.y.domainValue()) {
        case (.exact(let x), .exact(let y)):
            return .exact(FreePointDefinition(x: x, y: y))
        case (.approximate(let x), .approximate(let y)):
            return .approximate(ApproximateFreePointDefinition(x: x, y: y))
        default:
            throw GeometryArchiveAdmissionError.invalidGeometryPayload
        }
    }
}

private struct GeometryWireCoordinates: Codable, Sendable {
    let x: GeometryWireCoordinate
    let y: GeometryWireCoordinate
}

private enum GeometryPointCoordinateValue {
    case exact(ExactNumber)
    case approximate(ApproximatePlanarCoordinate)
}

private enum GeometryWireCoordinate: Codable, Sendable {
    case exact(ExactNumber)
    case approximate(ApproximatePlanarCoordinate)

    private enum CodingKeys: String, CodingKey {
        case kind, numerator, denominator, representative, uncertainty, errorBound, source, interpretation, localSymbolSlot
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(String.self, forKey: .kind) {
        case "exact":
            self = .exact(try ExactNumber(numerator: values.decode(Int64.self, forKey: .numerator),
                                          denominator: values.decode(Int64.self, forKey: .denominator)))
        case "approximate":
            let uncertaintyKind = try values.decode(String.self, forKey: .uncertainty)
            let uncertainty: ApproximateCoordinateUncertainty
            switch uncertaintyKind {
            case "unknown": uncertainty = .unknown
            case "absoluteBound": uncertainty = .absoluteBound(try values.decode(Double.self, forKey: .errorBound))
            default: throw GeometryArchiveAdmissionError.invalidGeometryPayload
            }
            self = .approximate(try ApproximatePlanarCoordinate(
                representative: values.decode(Double.self, forKey: .representative),
                uncertainty: uncertainty,
                source: ApproximateCoordinateSource(rawValue: values.decode(String.self, forKey: .source))
                    ?? { throw GeometryArchiveAdmissionError.invalidGeometryPayload }(),
                interpretation: ApproximateCoordinateInterpretation(
                    rawValue: values.decode(String.self, forKey: .interpretation))
                    ?? { throw GeometryArchiveAdmissionError.invalidGeometryPayload }(),
                localSymbolSlot: values.decode(UUID.self, forKey: .localSymbolSlot)))
        default: throw GeometryArchiveAdmissionError.invalidGeometryPayload
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .exact(let value):
            try values.encode("exact", forKey: .kind)
            try values.encode(value.numerator, forKey: .numerator)
            try values.encode(value.denominator, forKey: .denominator)
        case .approximate(let value):
            try values.encode("approximate", forKey: .kind)
            try values.encode(value.representative, forKey: .representative)
            try values.encode(value.source.rawValue, forKey: .source)
            try values.encode(value.interpretation.rawValue, forKey: .interpretation)
            try values.encode(value.localSymbolSlot, forKey: .localSymbolSlot)
            switch value.uncertainty {
            case .unknown: try values.encode("unknown", forKey: .uncertainty)
            case .absoluteBound(let bound):
                try values.encode("absoluteBound", forKey: .uncertainty)
                try values.encode(bound, forKey: .errorBound)
            }
        }
    }

    func domainValue() throws -> GeometryPointCoordinateValue {
        switch self {
        case .exact(let value): return .exact(value)
        case .approximate(let value): return .approximate(value)
        }
    }
}

private struct GeometryWireCircle: Codable, Sendable {
    let id: String
    let label: String
    let center: String
    let through: String
}

private struct GeometryWireSpatialSpace: Codable, Sendable {
    let id: String
    let label: String
    let handedness: String
    let unitSymbol: String
}

private struct GeometryWireSpatialPoint: Codable, Sendable {
    let id: String
    let label: String
    let space: String
    let xNumerator: Int64
    let xDenominator: Int64
    let yNumerator: Int64
    let yDenominator: Int64
    let zNumerator: Int64
    let zDenominator: Int64
}

public struct GeometryAdmissionCandidate: Sendable {
    public let sourceSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>
    public let geometry: GeometryContent<EntityID>?
    public let opaquePartitions: [DocumentPartitionPayload]
    public let manifest: GeometryAdmissionRecord
    public let admission: CompatibilityAdmission
    fileprivate let opaqueControlMetadata: Bool

    fileprivate init(
        sourceSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>,
        geometry: GeometryContent<EntityID>?,
        opaquePartitions: [DocumentPartitionPayload],
        manifest: GeometryAdmissionRecord,
        admission: CompatibilityAdmission,
        opaqueControlMetadata: Bool
    ) {
        self.sourceSnapshot = sourceSnapshot
        self.geometry = geometry
        self.opaquePartitions = opaquePartitions
        self.manifest = manifest
        self.admission = admission
        self.opaqueControlMetadata = opaqueControlMetadata
    }

    public func installEditable() throws -> GeometryAdmissionSession {
        guard admission.editableInstallEligibility == .eligible,
              let geometry,
              let record = admission.partitions.first(where: { $0.identifier == GeometryPartitionCodec.identifier }),
              record.kind == .typedKnown else {
            if let blocked = admission.partitions.first(where: { $0.kind == .unsupportedRequired }) {
                throw GeometryArchiveAdmissionError.requiredPartitionUnsupported(blocked.identifier)
            }
            throw GeometryArchiveAdmissionError.geometryNotEditable
        }
        guard admission.validateFreshness(for: persistenceSnapshot(sourceSnapshot), evidence: manifest.persistenceEvidence()) == .eligible else {
            throw GeometryArchiveAdmissionError.staleAdmission
        }
        return try GeometryAdmissionSession(snapshot: sourceSnapshot, geometry: geometry,
                                            opaquePartitions: opaquePartitions, manifest: manifest,
                                            opaqueControlMetadata: opaqueControlMetadata)
    }
}

public enum GeometryArchiveAdmission {
    public static let manifestIdentifier = "compatibility.admission"
    public static let manifestContentType = "org.emathica.compatibility.admission-record"
    public static let manifestVersion: UInt32 = 1
    /// The integration that interprets the required control record owns its schema capability.
    public static let manifestCapability = PartitionCodecCapability(
        identifier: manifestIdentifier,
        contentType: manifestContentType,
        readableVersions: manifestVersion...manifestVersion,
        writableVersion: manifestVersion
    )

    public static func makeManifestPayload(_ record: GeometryAdmissionRecord) throws -> DocumentPartitionPayload {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return DocumentPartitionPayload(identifier: manifestIdentifier, contentType: manifestContentType,
                                version: manifestVersion, bytes: Array(try encoder.encode(record)))
    }

    public static func open(_ snapshot: DocumentSnapshot<[DocumentPartitionPayload]>) throws -> GeometryAdmissionCandidate {
        guard let payload = snapshot.content.first(where: { $0.identifier == manifestIdentifier }) else {
            throw GeometryArchiveAdmissionError.missingAdmissionRecord
        }
        let inspection = inspectMetadata(payload)
        let manifest = inspection.evidenceRecord

        let geometryPayload = snapshot.content.first(where: { $0.identifier == GeometryPartitionCodec.identifier })
        var geometry: GeometryContent<EntityID>?
        var forceOpaque = Set<String>()
        var incompatible = Set<String>()
        if inspection.disposition == .unrecognized {
            forceOpaque.insert(manifestIdentifier)
        } else if inspection.disposition == .malformed {
            incompatible.insert(manifestIdentifier)
        }
        if let geometryPayload {
            do { geometry = try GeometryPartitionCodec.decode(geometryPayload, ownerDocumentID: snapshot.documentID) }
            catch GeometryArchiveAdmissionError.unsupportedGeometryPayload { forceOpaque.insert(geometryPayload.identifier) }
            catch { incompatible.insert(geometryPayload.identifier) }
        }
        let evidence = manifest.persistenceEvidence()
        let result = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(snapshot),
            capabilities: [GeometryPartitionCodec.capability, manifestCapability],
            evidence: evidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            forceOpaquePartitionIdentifiers: forceOpaque,
            incompatiblePartitionIdentifiers: incompatible
        )
        let opaque = snapshot.content.filter { $0.identifier != GeometryPartitionCodec.identifier || forceOpaque.contains($0.identifier) }
        return GeometryAdmissionCandidate(sourceSnapshot: snapshot, geometry: geometry,
                                          opaquePartitions: opaque, manifest: manifest, admission: result,
                                          opaqueControlMetadata: inspection.disposition == .unrecognized)
    }

    private enum MetadataDisposition: Equatable {
        case supported
        case unrecognized
        case malformed
    }

    private struct MetadataInspection {
        let disposition: MetadataDisposition
        let evidenceRecord: GeometryAdmissionRecord
    }

    /// Unknown control fields remain byte-preserved, but cannot authorize edits or full resave.
    private static func inspectMetadata(_ payload: DocumentPartitionPayload) -> MetadataInspection {
        guard payload.bytes.count <= SnapshotArchive.maximumPayloadBytes,
              let object = try? JSONSerialization.jsonObject(with: Data(payload.bytes)) as? [String: Any] else {
            return MetadataInspection(disposition: .malformed, evidenceRecord: .unknownSchemaEvidence)
        }

        guard payload.contentType == manifestContentType, payload.version == manifestVersion else {
            return MetadataInspection(disposition: .unrecognized, evidenceRecord: .unknownSchemaEvidence)
        }

        let keys: Set<String> = [
            "requiredPartitionIdentifiers", "relationship", "requiredResourceIdentifiers", "resourceManifestComplete",
        ]
        let actualKeys = Set(object.keys)
        guard keys.isSubset(of: actualKeys) else {
            return MetadataInspection(disposition: .malformed, evidenceRecord: .unknownSchemaEvidence)
        }

        guard let record = try? JSONDecoder().decode(GeometryAdmissionRecord.self, from: Data(payload.bytes)) else {
            return MetadataInspection(disposition: .malformed, evidenceRecord: .unknownSchemaEvidence)
        }
        guard actualKeys == keys else {
            return MetadataInspection(
                disposition: .unrecognized,
                evidenceRecord: record.conservativeUnknownMetadataEvidence
            )
        }
        return MetadataInspection(disposition: .supported, evidenceRecord: record)
    }
}

public struct GeometryAdmissionContent: Equatable, Sendable {
    public let geometry: GeometryContent<EntityID>
    public let opaquePartitions: [DocumentPartitionPayload]

    fileprivate init(geometry: GeometryContent<EntityID>, opaquePartitions: [DocumentPartitionPayload]) {
        self.geometry = geometry
        self.opaquePartitions = opaquePartitions
    }
}

public struct GeometryAdmissionSession: Sendable {
    public private(set) var history: DocumentHistory<GeometryAdmissionContent>
    public private(set) var admission: CompatibilityAdmission
    public private(set) var archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>
    public let manifest: GeometryAdmissionRecord
    private var admissionEvidence: ArchiveAdmissionEvidence
    private let opaqueControlMetadata: Bool

    fileprivate init(
        snapshot: DocumentSnapshot<[DocumentPartitionPayload]>,
        geometry: GeometryContent<EntityID>,
        opaquePartitions: [DocumentPartitionPayload],
        manifest: GeometryAdmissionRecord,
        opaqueControlMetadata: Bool
    ) throws {
        self.manifest = manifest
        self.opaqueControlMetadata = opaqueControlMetadata
        admissionEvidence = manifest.persistenceEvidence()
        let content = GeometryAdmissionContent(geometry: geometry, opaquePartitions: opaquePartitions)
        history = DocumentHistory(restoring: DocumentSnapshot(
            documentID: snapshot.documentID,
            revision: snapshot.revision,
            content: content
        ))
        archiveSnapshot = snapshot
        admission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(snapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: manifest.persistenceEvidence(),
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
    }

    /// Atomically adds host-identified planar points and circles to one admitted document revision.
    /// Every added circle must resolve its center and through references in the resulting snapshot.
    @discardableResult
    public mutating func addObjects(
        points: [GeometryPoint<EntityID>],
        circles: [GeometryCircle<EntityID>],
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        try applyHistoryChange(basedOn: expectedRevision) { history in
            let current = history.current
            let geometry = try current.content.geometry.adding(points: points, circles: circles)
            let candidate = GeometryAdmissionContent(
                geometry: geometry,
                opaquePartitions: current.content.opaquePartitions
            )
            return try history.commit(candidate, basedOn: expectedRevision)
        }
    }

    /// Removes a point while preserving dependent circle definitions and their unresolved reference.
    @discardableResult
    public mutating func removePoint(
        _ id: EntityID,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        try applyHistoryChange(basedOn: expectedRevision) { history in
            let current = history.current
            let geometry = try current.content.geometry.removingPoint(id)
            let candidate = GeometryAdmissionContent(
                geometry: geometry,
                opaquePartitions: current.content.opaquePartitions
            )
            return try history.commit(candidate, basedOn: expectedRevision)
        }
    }

    /// Removes a circle definition without removing its referenced points.
    @discardableResult
    public mutating func removeCircle(
        _ id: EntityID,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        try applyHistoryChange(basedOn: expectedRevision) { history in
            let current = history.current
            let geometry = try current.content.geometry.removingCircle(id)
            let candidate = GeometryAdmissionContent(
                geometry: geometry,
                opaquePartitions: current.content.opaquePartitions
            )
            return try history.commit(candidate, basedOn: expectedRevision)
        }
    }

    @discardableResult
    public mutating func updatePoint(
        _ id: EntityID,
        x: ExactNumber,
        y: ExactNumber,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        guard admission.validateFreshness(for: persistenceSnapshot(archiveSnapshot), evidence: admissionEvidence) == .eligible else {
            throw GeometryArchiveAdmissionError.staleAdmission
        }
        guard history.current.revision == expectedRevision else { throw DocumentHistoryError.staleRevision(expected: expectedRevision, actual: history.current.revision) }
        guard history.current.content.geometry.points.contains(where: { $0.id == id }) else {
            throw GeometryArchiveAdmissionError.missingPoint(id)
        }
        let editEvidence = manifest.persistenceEvidence(editedGeometryEntityIDs: [id.rawValue])
        let editAdmission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(archiveSnapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: editEvidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
        guard editAdmission.editEligibility == .eligible else { throw GeometryArchiveAdmissionError.geometryNotEditable }
        let points = history.current.content.geometry.points.map { point in
            point.id == id
                ? GeometryPoint(id: point.id, label: point.label, definition: FreePointDefinition(x: x, y: y))
                : point
        }
        let updatedGeometry = try GeometryContent(
            points: points,
            spatialPoints: history.current.content.geometry.spatialPoints,
            spatialSpaces: history.current.content.geometry.spatialSpaces,
            circles: history.current.content.geometry.circles
        )
        let updated = GeometryAdmissionContent(geometry: updatedGeometry,
                                                opaquePartitions: history.current.content.opaquePartitions)
        let committed = try history.commit(updated, basedOn: expectedRevision)
        archiveSnapshot = try encodeArchiveSnapshot(committed)
        admissionEvidence = editEvidence
        admission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(archiveSnapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: admissionEvidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            modifiedPartitionIdentifiers: [GeometryPartitionCodec.identifier],
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
        return committed
    }

    /// Updates a spatial free point's exact coordinates in one admitted document-history revision.
    /// The point's EntityID, label, and coordinate-space reference remain unchanged.
    @discardableResult
    public mutating func updateSpatialPoint(
        _ id: EntityID,
        x: ExactNumber,
        y: ExactNumber,
        z: ExactNumber,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        guard admission.validateFreshness(for: persistenceSnapshot(archiveSnapshot), evidence: admissionEvidence) == .eligible else {
            throw GeometryArchiveAdmissionError.staleAdmission
        }
        guard history.current.revision == expectedRevision else {
            throw DocumentHistoryError.staleRevision(expected: expectedRevision, actual: history.current.revision)
        }
        guard history.current.content.geometry.spatialPoints.contains(where: { $0.id == id }) else {
            throw GeometryArchiveAdmissionError.missingSpatialPoint(id)
        }

        let editEvidence = manifest.persistenceEvidence(editedGeometryEntityIDs: [id.rawValue])
        let editAdmission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(archiveSnapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: editEvidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
        guard editAdmission.editEligibility == .eligible else {
            throw GeometryArchiveAdmissionError.geometryNotEditable
        }

        let geometry = try history.current.content.geometry.updatingSpatialPoint(id, x: x, y: y, z: z)
        guard geometry != history.current.content.geometry else { return history.current }
        let candidate = GeometryAdmissionContent(
            geometry: geometry,
            opaquePartitions: history.current.content.opaquePartitions
        )
        var nextHistory = history
        _ = try nextHistory.commit(candidate, basedOn: expectedRevision)
        return try install(nextHistory, editedEntityIDs: [id.rawValue], evidence: editEvidence)
    }

    /// Creates one exact spatial point and its declared space in a single history revision.
    /// The host allocates both identities; Geometry never manufactures Document IDs.
    @discardableResult
    public mutating func addSpatialPoint(
        _ point: GeometrySpatialPoint<EntityID>,
        in space: SpatialSpace<EntityID>,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        guard admission.validateFreshness(for: persistenceSnapshot(archiveSnapshot), evidence: admissionEvidence) == .eligible else {
            throw GeometryArchiveAdmissionError.staleAdmission
        }
        guard history.current.revision == expectedRevision else {
            throw DocumentHistoryError.staleRevision(expected: expectedRevision, actual: history.current.revision)
        }
        let editEvidence = manifest.persistenceEvidence(editedGeometryEntityIDs: [point.id.rawValue, space.id.rawValue])
        let editAdmission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(archiveSnapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: editEvidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
        guard editAdmission.editEligibility == .eligible else {
            throw GeometryArchiveAdmissionError.geometryNotEditable
        }
        let updatedGeometry = try history.current.content.geometry.addingSpatialPoint(point, in: space)
        let updated = GeometryAdmissionContent(geometry: updatedGeometry,
                                                opaquePartitions: history.current.content.opaquePartitions)
        let committed = try history.commit(updated, basedOn: expectedRevision)
        archiveSnapshot = try encodeArchiveSnapshot(committed)
        admissionEvidence = editEvidence
        admission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(archiveSnapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: admissionEvidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            modifiedPartitionIdentifiers: [GeometryPartitionCodec.identifier],
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
        return committed
    }

    /// Removes one spatial point while retaining its declared coordinate space.
    @discardableResult
    public mutating func removeSpatialPoint(
        _ id: EntityID,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        guard admission.validateFreshness(for: persistenceSnapshot(archiveSnapshot), evidence: admissionEvidence) == .eligible else {
            throw GeometryArchiveAdmissionError.staleAdmission
        }
        guard history.current.revision == expectedRevision else {
            throw DocumentHistoryError.staleRevision(expected: expectedRevision, actual: history.current.revision)
        }
        let editEvidence = manifest.persistenceEvidence(editedGeometryEntityIDs: [id.rawValue])
        let editAdmission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(archiveSnapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: editEvidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
        guard editAdmission.editEligibility == .eligible else {
            throw GeometryArchiveAdmissionError.geometryNotEditable
        }
        let updatedGeometry = try history.current.content.geometry.removingSpatialPoint(id)
        let updated = GeometryAdmissionContent(
            geometry: updatedGeometry,
            opaquePartitions: history.current.content.opaquePartitions
        )
        var nextHistory = history
        _ = try nextHistory.commit(updated, basedOn: expectedRevision)
        return try install(nextHistory, editedEntityIDs: [id.rawValue], evidence: editEvidence)
    }

    @discardableResult
    public mutating func undo(
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        try applyHistoryChange(basedOn: expectedRevision) { try $0.undo(basedOn: expectedRevision) }
    }

    @discardableResult
    public mutating func redo(
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        try applyHistoryChange(basedOn: expectedRevision) { try $0.redo(basedOn: expectedRevision) }
    }

    public func captureForPublication(to destination: SaveDestinationIdentity) throws -> DocumentSaveCapture<GeometryAdmissionContent> {
        guard admission.fullResaveEligibility == .eligible else {
            if case let .denied(reason) = admission.fullResaveEligibility {
                throw GeometryArchiveAdmissionError.unsafeToResave(reason)
            }
            throw GeometryArchiveAdmissionError.geometryNotEditable
        }
        return history.captureCommittedForSave(to: destination)
    }

    @discardableResult
    public mutating func acknowledgePublication(
        _ capture: DocumentSaveCapture<GeometryAdmissionContent>,
        receipt: DocumentSavePublicationReceipt
    ) throws -> SaveAcknowledgement {
        try history.acknowledgeSave(capture, receipt: receipt)
    }

    public func validateArchiveSnapshotForPublication() throws -> DocumentSnapshot<[DocumentPartitionPayload]> {
        guard archiveSnapshot.documentID == history.current.documentID,
              archiveSnapshot.revision == history.current.revision,
              admission.validateFreshness(for: persistenceSnapshot(archiveSnapshot), evidence: admissionEvidence) == .eligible else {
            throw GeometryArchiveAdmissionError.staleAdmission
        }
        guard admission.fullResaveEligibility == .eligible else {
            if case let .denied(reason) = admission.fullResaveEligibility {
                throw GeometryArchiveAdmissionError.unsafeToResave(reason)
            }
            throw GeometryArchiveAdmissionError.geometryNotEditable
        }
        return archiveSnapshot
    }

    /// Marks the admitted archive's current revision as the source baseline for its file URL.
    public mutating func recordRestoredSnapshot(from destination: SaveDestinationIdentity) {
        history.recordRestoredSnapshot(from: destination)
    }

    private mutating func applyHistoryChange(
        basedOn expectedRevision: DocumentRevision,
        _ change: (inout DocumentHistory<GeometryAdmissionContent>) throws -> DocumentSnapshot<GeometryAdmissionContent>
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        guard admission.validateFreshness(for: persistenceSnapshot(archiveSnapshot), evidence: admissionEvidence) == .eligible else {
            throw GeometryArchiveAdmissionError.staleAdmission
        }
        guard history.current.revision == expectedRevision else {
            throw DocumentHistoryError.staleRevision(expected: expectedRevision, actual: history.current.revision)
        }
        var nextHistory = history
        let previous = history.current.content.geometry
        let restored = try change(&nextHistory)
        let editedIDs = changedEntityIDs(from: previous, to: restored.content.geometry)
        let editEvidence = manifest.persistenceEvidence(editedGeometryEntityIDs: editedIDs)
        let editAdmission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(archiveSnapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: editEvidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
        guard editAdmission.editEligibility == .eligible else {
            throw GeometryArchiveAdmissionError.geometryNotEditable
        }
        return try install(nextHistory, editedEntityIDs: editedIDs, evidence: editEvidence)
    }

    private mutating func install(
        _ nextHistory: DocumentHistory<GeometryAdmissionContent>,
        editedEntityIDs: Set<UUID>,
        evidence: ArchiveAdmissionEvidence
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        let nextArchiveSnapshot = try encodeArchiveSnapshot(nextHistory.current)
        let nextAdmission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(nextArchiveSnapshot),
            capabilities: [GeometryPartitionCodec.capability, GeometryArchiveAdmission.manifestCapability],
            evidence: evidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            modifiedPartitionIdentifiers: [GeometryPartitionCodec.identifier],
            forceOpaquePartitionIdentifiers: opaqueControlMetadata
                ? [GeometryArchiveAdmission.manifestIdentifier] : []
        )
        history = nextHistory
        archiveSnapshot = nextArchiveSnapshot
        admissionEvidence = evidence
        admission = nextAdmission
        return nextHistory.current
    }

    private func changedEntityIDs(
        from lhs: GeometryContent<EntityID>,
        to rhs: GeometryContent<EntityID>
    ) -> Set<UUID> {
        var result = Set<EntityID>()
        result.formUnion(changedIDs(lhs.points, rhs.points, id: \.id))
        result.formUnion(changedIDs(lhs.spatialPoints, rhs.spatialPoints, id: \.id))
        result.formUnion(changedIDs(lhs.spatialSpaces, rhs.spatialSpaces, id: \.id))
        result.formUnion(changedIDs(lhs.circles, rhs.circles, id: \.id))
        return Set(result.map(\.rawValue))
    }

    private func changedIDs<Value: Equatable>(
        _ lhs: [Value],
        _ rhs: [Value],
        id: (Value) -> EntityID
    ) -> Set<EntityID> {
        let old = Dictionary(uniqueKeysWithValues: lhs.map { (id($0), $0) })
        let new = Dictionary(uniqueKeysWithValues: rhs.map { (id($0), $0) })
        return Set(Set(old.keys).union(new.keys).filter { old[$0] != new[$0] })
    }

    private func encodeArchiveSnapshot(
        _ committed: DocumentSnapshot<GeometryAdmissionContent>
    ) throws -> DocumentSnapshot<[DocumentPartitionPayload]> {
        let geometry = try GeometryPartitionCodec.encode(committed.content.geometry,
                                                         ownerDocumentID: committed.documentID)
        var payloads = committed.content.opaquePartitions.filter { $0.identifier != GeometryPartitionCodec.identifier }
        payloads.append(geometry)
        return DocumentSnapshot(documentID: committed.documentID, revision: committed.revision, content: payloads)
    }
}

private func persistenceSnapshot(_ snapshot: DocumentSnapshot<[DocumentPartitionPayload]>) -> DocumentSnapshot<[PartitionPayload]> {
    DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision, content: snapshot.content.map {
        PartitionPayload(identifier: $0.identifier, contentType: $0.contentType, version: $0.version, bytes: $0.bytes)
    })
}
