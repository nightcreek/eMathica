import DocumentModel
import Formula
import Foundation
import Geometry
import MathSemantics
import Notebook
import Persistence

/// Validation-only compatibility outcomes. They are not a production Persistence API.
public enum D04CompatibilityDisposition: String, Hashable, Sendable {
    case supported
    case preservedOpaque
    case readOnly
    case migrationRequired
    case incompatible
    case unsafeToResave
}

public enum D04CompatibilityError: Error, Equatable, Sendable {
    case missingIndex
    case unsupportedIndexVersion(UInt32)
    case unsupportedEnvelopeForDowngrade(UInt32)
    case missingPartition(String)
    case unsafeToResave
    case partitionNotEditable(String)
    case migrationRequired(from: UInt32, to: UInt32)
    case unsupportedMigration(from: UInt32, to: UInt32)
    case malformedPayload(String)
    case unknownIndexFields([String])
    case incompleteResourceClosure(String)
}

public struct D04CompatibilityAssessment: Equatable, Sendable {
    public let dispositions: Set<D04CompatibilityDisposition>
    public let canReadKnownContent: Bool
    public let editablePartitionIdentifiers: Set<String>
    public let canResaveEntireArchive: Bool
    public let opaquePartitionIdentifiers: Set<String>
}

private enum D04RelationshipKnowledge: String, Codable {
    case independentOfKnownContent
    case unknown
}

private struct D04ResourceReference: Codable, Equatable {
    let ownerPartition: String
    let resourcePartition: String
}

/// Stable bootstrap record for this probe. Its versioned fields intentionally remain local
/// to this validation package and are not the proposed .emathica manifest.
private struct D04CompatibilityIndex: Codable, Equatable {
    let manifestVersion: UInt32
    let documentSchemaVersion: UInt32
    let relationships: D04RelationshipKnowledge
    let independentlyEditablePartitions: [String]
    let resources: [D04ResourceReference]
    let resourceManifestComplete: Bool
}

private enum D04V1Schema {
    static let envelopeVersion: UInt32 = 0 // Current SnapshotArchive experimental envelope.
    static let schemaVersion: UInt32 = 1
    static let indexID = "compatibility.index"
    static let indexType = "validation.compatibility-index"
    static let notebookID = "notebook"
    static let geometryID = "validation.geometry"
    static let symbolsID = "plane-expression-with-scope"
    static let futureID = "future.partition"
    static let futureResourceID = "resource.future-1"
    static let notebookType = "validation.notebook"
    static let geometryType = "org.emathica.geometry.points-circles"
    static let symbolType = "validation.plane-semantic-scope"
    static let futureType = "org.future.integration.payload"
}

public struct D04V1OpenDocument: Sendable {
    public let snapshot: DocumentSnapshot<[PartitionPayload]>
    public let notebook: NotebookContent?
    public let geometry: GeometryContent<EntityID>?
    public let symbolPayload: PartitionPayload?
    public let assessment: D04CompatibilityAssessment

    private let opaqueIdentifiers: Set<String>

    fileprivate init(
        snapshot: DocumentSnapshot<[PartitionPayload]>,
        notebook: NotebookContent?,
        geometry: GeometryContent<EntityID>?,
        symbolPayload: PartitionPayload?,
        assessment: D04CompatibilityAssessment
    ) {
        self.snapshot = snapshot
        self.notebook = notebook
        self.geometry = geometry
        self.symbolPayload = symbolPayload
        self.assessment = assessment
        opaqueIdentifiers = assessment.opaquePartitionIdentifiers
    }

    /// Replaces only the typed Notebook payload. Opaque descriptors and bytes are copied
    /// verbatim from the immutable source snapshot.
    public func editingNotebook() throws -> [PartitionPayload] {
        guard assessment.canResaveEntireArchive else { throw D04CompatibilityError.unsafeToResave }
        guard assessment.editablePartitionIdentifiers.contains(D04V1Schema.notebookID),
              let notebook,
              let oldPayload = snapshot.content.first(where: { $0.identifier == D04V1Schema.notebookID }) else {
            throw D04CompatibilityError.partitionNotEditable(D04V1Schema.notebookID)
        }
        guard let formulaBlock = notebook.blocks.compactMap({ block -> FormulaBlock? in
            guard case .formula(let value) = block else { return nil }
            return value
        }).first else {
            throw D04CompatibilityError.malformedPayload(D04V1Schema.notebookID)
        }
        let formula = formulaBlock.formula
        let caret = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        let edit = try formula.apply(.insert([.number("7")], at: caret))
        let changedNotebook = try notebook.replacingFormula(
            blockID: formulaBlock.id, expectedBasis: formula.basis, with: edit
        ).content
        let changedPayload = try FixtureCodecs.notebook.encode(changedNotebook)
        let updated = snapshot.content.map { payload in
            payload.identifier == oldPayload.identifier ? changedPayload : payload
        }
        // Assert the carrier path did not silently lose/rebuild any opaque value.
        for old in snapshot.content where opaqueIdentifiers.contains(old.identifier) {
            guard updated.first(where: { $0.identifier == old.identifier }) == old else {
                throw D04CompatibilityError.malformedPayload("opaque payload changed: \(old.identifier)")
            }
        }
        return updated
    }
}

public enum D04V1CompatibilityReader {
    /// Opens current experimental envelope v0 and a validation V2 domain schema. Known
    /// supported partitions become typed values; unknown/forward content is never decoded.
    public static func open(_ snapshot: DocumentSnapshot<[PartitionPayload]>) throws -> D04V1OpenDocument {
        guard let indexPayload = snapshot.content.first(where: { $0.identifier == D04V1Schema.indexID }) else {
            throw D04CompatibilityError.missingIndex
        }
        guard indexPayload.contentType == D04V1Schema.indexType, indexPayload.version == 1 else {
            throw D04CompatibilityError.unsupportedIndexVersion(indexPayload.version)
        }
        let index: D04CompatibilityIndex
        do { index = try JSONDecoder().decode(D04CompatibilityIndex.self, from: Data(indexPayload.bytes)) }
        catch { throw D04CompatibilityError.malformedPayload(D04V1Schema.indexID) }
        guard index.manifestVersion == 1 else {
            throw D04CompatibilityError.unsupportedIndexVersion(index.manifestVersion)
        }

        var notebook: NotebookContent?
        var geometry: GeometryContent<EntityID>?
        var symbols: PartitionPayload?
        var opaque = Set<String>()
        var editable = Set<String>()
        let unknownIndexFields = try unknownFields(in: indexPayload.bytes, known: [
            "manifestVersion", "documentSchemaVersion", "relationships",
            "independentlyEditablePartitions", "resources", "resourceManifestComplete",
        ])
        if !unknownIndexFields.isEmpty { opaque.insert(D04V1Schema.indexID) }
        for payload in snapshot.content {
            switch payload.identifier {
            case D04V1Schema.indexID:
                continue
            case D04V1Schema.notebookID:
                guard payload.contentType == D04V1Schema.notebookType,
                      payload.version == FixtureCodecs.notebook.version,
                      !containsUnknownFormulaNode(payload.bytes) else {
                    opaque.insert(payload.identifier)
                    continue
                }
                do {
                    notebook = try FixtureCodecs.notebook.decode(payload)
                    editable.insert(payload.identifier)
                } catch {
                    opaque.insert(payload.identifier)
                }
            case D04V1Schema.geometryID:
                guard payload.contentType == D04V1Schema.geometryType,
                      payload.version == 1,
                      !containsUnknownGeometryField(payload.bytes) else {
                    opaque.insert(payload.identifier)
                    continue
                }
                let owner = PersistedGeometryOwnerReference(documentID: snapshot.documentID.rawValue)
                do {
                    geometry = try GeometryPartitionCodec.decode(payload, expectedOwner: owner)
                } catch {
                    opaque.insert(payload.identifier)
                }
            case D04V1Schema.symbolsID:
                guard payload.contentType == D04V1Schema.symbolType else {
                    opaque.insert(payload.identifier)
                    continue
                }
                do {
                    _ = try PlaneSymbolPersistence.decode(
                        payload, expectedScope: PlaneSymbolFixture.persistedScopeReference
                    )
                    symbols = payload
                } catch {
                    opaque.insert(payload.identifier)
                }
            default:
                // Do not dispatch unknown content to a domain decoder.
                opaque.insert(payload.identifier)
            }
        }

        let present = Set(snapshot.content.map(\.identifier))
        let resourcesClosed = index.resourceManifestComplete && index.resources.allSatisfy {
            present.contains($0.ownerPartition) && present.contains($0.resourcePartition)
        }
        let impactSafe = index.relationships == .independentOfKnownContent && unknownIndexFields.isEmpty
        let canResave = impactSafe && resourcesClosed
        let canRead = notebook != nil || geometry != nil || symbols != nil
        var dispositions: Set<D04CompatibilityDisposition> = []
        if canRead { dispositions.insert(.supported) }
        if !opaque.isEmpty { dispositions.insert(.preservedOpaque) }
        if !impactSafe { dispositions.insert(.readOnly); dispositions.insert(.unsafeToResave) }
        if !resourcesClosed {
            dispositions.insert(.readOnly)
            dispositions.insert(.unsafeToResave)
        }
        if index.documentSchemaVersion > D04V1Schema.schemaVersion {
            dispositions.insert(.migrationRequired)
        }
        if !canRead { dispositions.insert(.incompatible) }

        // Only partitions explicitly declared independent by the understood index may be
        // edited while opaque payloads are carried forward.
        if canResave {
            editable.formIntersection(Set(index.independentlyEditablePartitions))
        } else {
            editable.removeAll()
        }
        let assessment = D04CompatibilityAssessment(
            dispositions: dispositions,
            canReadKnownContent: canRead,
            editablePartitionIdentifiers: editable,
            canResaveEntireArchive: canResave,
            opaquePartitionIdentifiers: opaque
        )
        return D04V1OpenDocument(snapshot: snapshot, notebook: notebook, geometry: geometry,
                                  symbolPayload: symbols, assessment: assessment)
    }

    /// A V2 request to downgrade without a declared migration is never synthesized by V1.
    public static func requireExplicitDowngrade(from version: UInt32, to target: UInt32) throws {
        guard version == target else { throw D04CompatibilityError.migrationRequired(from: version, to: target) }
    }
}

public enum D04V2Fixture {
    public static func index(
        schemaVersion: UInt32 = 2,
        relationships: String = "independentOfKnownContent",
        resourceManifestComplete: Bool = true
    ) throws -> PartitionPayload {
        let wire = D04CompatibilityIndex(
            manifestVersion: 1,
            documentSchemaVersion: schemaVersion,
            relationships: D04RelationshipKnowledge(rawValue: relationships) ?? .unknown,
            independentlyEditablePartitions: [D04V1Schema.notebookID, D04V1Schema.geometryID],
            resources: [D04ResourceReference(ownerPartition: D04V1Schema.futureID,
                                             resourcePartition: D04V1Schema.futureResourceID)],
            resourceManifestComplete: resourceManifestComplete
        )
        return PartitionPayload(identifier: D04V1Schema.indexID, contentType: D04V1Schema.indexType,
                                version: 1, bytes: try sortedJSON(wire))
    }

    public static func archive(
        documentID: DocumentID = DocumentID(), revision: UInt64 = 0,
        relationships: String = "independentOfKnownContent",
        includeFutureField: Bool = true,
        includeFutureNode: Bool = false,
        includeFuturePartition: Bool = true,
        includeResource: Bool = true,
        resourceManifestComplete: Bool = true
    ) throws -> DocumentSnapshot<[PartitionPayload]> {
        let notebook = try FixtureCodecs.notebook.encode(try ReopenComparison.fixture(blocks: 1, terms: 1).notebook)
        var notebookPayload = notebook
        if includeFutureNode { notebookPayload = try addingFutureFormulaNode(to: notebook) }

        let geometry = try GeometryPartitionCodec.encode(
            GeometryReopenFixture.make(),
            owner: PersistedGeometryOwnerReference(documentID: documentID.rawValue)
        )
        let geometryPayload = includeFutureField ? try addingFutureGeometryField(to: geometry) : geometry
        let symbols = try PlaneSymbolFixture.make().payload()
        let future = PartitionPayload(identifier: D04V1Schema.futureID,
                                      contentType: D04V1Schema.futureType, version: 2,
                                      bytes: [0, 255, 128, 42, 17, 0])
        let resource = PartitionPayload(identifier: D04V1Schema.futureResourceID,
                                        contentType: "application/octet-stream", version: 3,
                                        bytes: [0x52, 0x45, 0x53, 0, 0xff, 0x10])
        var payloads = [try index(relationships: relationships,
                                  resourceManifestComplete: resourceManifestComplete),
                        notebookPayload, geometryPayload, symbols]
        if includeFuturePartition { payloads.append(future) }
        if includeResource { payloads.append(resource) }
        return DocumentSnapshot(documentID: documentID, revision: DocumentRevision(rawValue: revision), content: payloads)
    }

    public static func addingFutureGeometryField(to payload: PartitionPayload) throws -> PartitionPayload {
        var object = try jsonObject(payload.bytes)
        object["futureField"] = ["coordinateFrame": "future-affine", "tag": "exact"]
        return PartitionPayload(identifier: payload.identifier, contentType: payload.contentType,
                                version: payload.version, bytes: try sortedJSON(object))
    }

    public static func addingFutureFormulaNode(to payload: PartitionPayload) throws -> PartitionPayload {
        guard var blocks = try JSONSerialization.jsonObject(with: Data(payload.bytes)) as? [[String: Any]],
              !blocks.isEmpty, var nodes = blocks[0]["nodes"] as? [[String: Any]] else {
            throw D04CompatibilityError.malformedPayload(payload.identifier)
        }
        nodes.append(["futureIntegral": ["_0": ["body": "opaque future formula node"]]])
        blocks[0]["nodes"] = nodes
        return PartitionPayload(identifier: payload.identifier, contentType: payload.contentType,
                                version: payload.version, bytes: try sortedJSON(blocks))
    }
}

/// Validation-only Schema V1 document, represented in the current formal experimental envelope.
public enum D04V1Fixture {
    public static func archive(documentID: DocumentID = DocumentID(), revision: UInt64 = 0) throws
        -> DocumentSnapshot<[PartitionPayload]> {
        let notebook = try FixtureCodecs.notebook.encode(try ReopenComparison.fixture(blocks: 1, terms: 1).notebook)
        let geometry = try GeometryPartitionCodec.encode(
            GeometryReopenFixture.make(),
            owner: PersistedGeometryOwnerReference(documentID: documentID.rawValue)
        )
        let symbols = try PlaneSymbolFixture.make().payload()
        let index = try D04V2Fixture.index(schemaVersion: 1, resourceManifestComplete: true)
        // V1 has no declared resource edges and no future fields or partitions.
        let indexData = try JSONDecoder().decode(D04CompatibilityIndex.self, from: Data(index.bytes))
        let v1Index = D04CompatibilityIndex(
            manifestVersion: indexData.manifestVersion,
            documentSchemaVersion: 1,
            relationships: .independentOfKnownContent,
            independentlyEditablePartitions: [D04V1Schema.notebookID, D04V1Schema.geometryID],
            resources: [],
            resourceManifestComplete: true
        )
        return DocumentSnapshot(
            documentID: documentID,
            revision: DocumentRevision(rawValue: revision),
            content: [
                PartitionPayload(identifier: index.identifier, contentType: index.contentType,
                                 version: index.version, bytes: try sortedJSON(v1Index)),
                notebook, geometry, symbols,
            ]
        )
    }
}

/// A single explicit migration. It transforms a V1 geometry payload to V2 and leaves all
/// other payloads untouched. It never mutates or publishes over its input.
public enum D04V1ToV2Migration {
    public static func migrate(_ source: DocumentSnapshot<[PartitionPayload]>, from: UInt32, to: UInt32) throws
        -> DocumentSnapshot<[PartitionPayload]> {
        guard from == 1, to == 2 else { throw D04CompatibilityError.unsupportedMigration(from: from, to: to) }
        guard let index = source.content.first(where: { $0.identifier == D04V1Schema.indexID }) else {
            throw D04CompatibilityError.missingIndex
        }
        let decoded: D04CompatibilityIndex
        do { decoded = try JSONDecoder().decode(D04CompatibilityIndex.self, from: Data(index.bytes)) }
        catch { throw D04CompatibilityError.malformedPayload(D04V1Schema.indexID) }
        let unknownFields = try unknownFields(in: index.bytes, known: [
            "manifestVersion", "documentSchemaVersion", "relationships",
            "independentlyEditablePartitions", "resources", "resourceManifestComplete",
        ])
        guard unknownFields.isEmpty else { throw D04CompatibilityError.unknownIndexFields(unknownFields.sorted()) }
        guard decoded.documentSchemaVersion == from else {
            throw D04CompatibilityError.migrationRequired(from: decoded.documentSchemaVersion, to: to)
        }
        guard let geometry = source.content.first(where: { $0.identifier == D04V1Schema.geometryID }),
              geometry.contentType == D04V1Schema.geometryType, geometry.version == 1 else {
            throw D04CompatibilityError.missingPartition(D04V1Schema.geometryID)
        }
        var geometryObject = try jsonObject(geometry.bytes)
        geometryObject["coordinateModel"] = "exact-rational-v2"
        let migratedGeometry = PartitionPayload(identifier: geometry.identifier,
                                                contentType: geometry.contentType,
                                                version: 2,
                                                bytes: try sortedJSON(geometryObject))
        let migratedIndex = D04CompatibilityIndex(
            manifestVersion: decoded.manifestVersion,
            documentSchemaVersion: to,
            relationships: decoded.relationships,
            independentlyEditablePartitions: decoded.independentlyEditablePartitions,
            resources: decoded.resources,
            resourceManifestComplete: decoded.resourceManifestComplete
        )
        let indexPayload = PartitionPayload(identifier: index.identifier, contentType: index.contentType,
                                            version: index.version, bytes: try sortedJSON(migratedIndex))
        let migrated = source.content.map { payload in
            switch payload.identifier {
            case D04V1Schema.geometryID: migratedGeometry
            case D04V1Schema.indexID: indexPayload
            default: payload
            }
        }
        let nextRevision = source.revision.rawValue.addingReportingOverflow(1)
        guard !nextRevision.overflow else { throw D04CompatibilityError.malformedPayload("revision overflow") }
        let candidate = DocumentSnapshot(documentID: source.documentID,
                                         revision: DocumentRevision(rawValue: nextRevision.partialValue),
                                         content: migrated)
        _ = try SnapshotArchive.encode(candidate) // Bounded output validation before publication.
        return candidate
    }
}

private func containsUnknownFormulaNode(_ bytes: [UInt8]) -> Bool {
    guard let blocks = try? JSONSerialization.jsonObject(with: Data(bytes)) as? [[String: Any]] else { return true }
    let known: Set<String> = ["symbol", "operation", "number", "pi", "incomplete", "sine", "cosine", "root",
                              "fraction", "group", "superscript", "subscripted", "slot", "comparison", "allOf", "isDefined"]
    for block in blocks {
        guard let nodes = block["nodes"] as? [[String: Any]] else { return true }
        if nodes.contains(where: { $0.keys.count != 1 || !known.contains($0.keys.first ?? "") }) { return true }
    }
    return false
}

private func containsUnknownGeometryField(_ bytes: [UInt8]) -> Bool {
    guard let object = try? jsonObject(bytes) else { return true }
    return !Set(["owner", "points", "circles"]).isSuperset(of: Set(object.keys))
}

private func jsonObject(_ bytes: [UInt8]) throws -> [String: Any] {
    guard let object = try JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any] else {
        throw D04CompatibilityError.malformedPayload("expected JSON object")
    }
    return object
}

private func unknownFields(in bytes: [UInt8], known: Set<String>) throws -> [String] {
    let object = try jsonObject(bytes)
    return Set(object.keys).subtracting(known).sorted()
}

private func sortedJSON<Value: Encodable>(_ value: Value) throws -> [UInt8] {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return Array(try encoder.encode(value))
}

private func sortedJSON(_ value: Any) throws -> [UInt8] {
    try Array(JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]))
}
