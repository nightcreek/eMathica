import Foundation
import DocumentFoundationModel
import GeometryFixtureDomain
import NotebookFixtureDomain

public struct GeometryDocumentPartition: DocumentPartitionValue, Codable, Sendable, Equatable {
    public var graph: GeometryGraph<EntityID>

    public init(graph: GeometryGraph<EntityID>) {
        self.graph = graph
    }
}

public struct NotebookDocumentPartition: DocumentPartitionValue, Codable, Sendable, Equatable {
    public var content: NotebookContent<EntityID>

    public init(content: NotebookContent<EntityID>) {
        self.content = content
    }
}

public enum FixtureDocumentSchema {
    public static let geometryKey = PartitionKey<GeometryDocumentPartition>(
        identifier: PartitionID(rawValue: "org.emathica.geometry"),
        typeIdentifier: "org.emathica.geometry.graph",
        schemaVersion: 1
    )

    public static let notebookKey = PartitionKey<NotebookDocumentPartition>(
        identifier: PartitionID(rawValue: "org.emathica.notebook"),
        typeIdentifier: "org.emathica.notebook.content",
        schemaVersion: 1
    )

    public static let geometryCapability = PartitionCapability<GeometryDocumentPartition>(
        key: geometryKey,
        allowsEditing: true,
        validate: { _ in },
        entityIDs: { Set($0.graph.definitions.keys) },
        extractReferences: { value in
            value.graph.definitions.flatMap { source, definition -> [EntityReferenceEdge] in
                guard case .circle(let circle) = definition else { return [] }
                return [
                    EntityReferenceEdge(source: source, target: circle.center, role: "center"),
                    EntityReferenceEdge(source: source, target: circle.through, role: "through"),
                ]
            }
        },
        copyAndRewrite: { value, selected, mapping in
            var result = value
            for source in selected {
                guard let definition = value.graph.definitions[source],
                      let target = mapping[source]
                else {
                    throw DocumentFoundationError.missingEntity(source)
                }
                let copied: GeometryDefinition<EntityID>
                switch definition {
                case .point(let point):
                    copied = .point(point)
                case .circle(let circle):
                    copied = .circle(
                        CircleDefinition(
                            center: mapping[circle.center] ?? circle.center,
                            through: mapping[circle.through] ?? circle.through
                        )
                    )
                }
                result.graph.definitions[target] = copied
            }
            return result
        },
        encode: { try JSONEncoder().encode($0) },
        decode: { try JSONDecoder().decode(GeometryDocumentPartition.self, from: $0) }
    )

    public static let notebookCapability = PartitionCapability<NotebookDocumentPartition>(
        key: notebookKey,
        allowsEditing: true,
        validate: { _ in },
        entityIDs: { Set($0.content.blocks.keys) },
        extractReferences: { value in
            value.content.blocks.compactMap { source, block in
                guard case .entityEmbed(let target) = block else { return nil }
                return EntityReferenceEdge(source: source, target: target, role: "embed")
            }
        },
        copyAndRewrite: { value, selected, mapping in
            var result = value
            for source in selected {
                guard let block = value.content.blocks[source],
                      let target = mapping[source]
                else {
                    throw DocumentFoundationError.missingEntity(source)
                }
                switch block {
                case .text(let text):
                    result.content.blocks[target] = .text(text)
                case .entityEmbed(let embedded):
                    result.content.blocks[target] = .entityEmbed(mapping[embedded] ?? embedded)
                }
            }
            return result
        },
        encode: { try JSONEncoder().encode($0) },
        decode: { try JSONDecoder().decode(NotebookDocumentPartition.self, from: $0) }
    )

    /// An intentionally incomplete capability used to prove that editable-but-unsavable state is rejected.
    public static let notebookWithoutSaveCapability = PartitionCapability<NotebookDocumentPartition>(
        key: notebookKey,
        allowsEditing: true,
        validate: { _ in },
        entityIDs: { Set($0.content.blocks.keys) },
        extractReferences: { _ in [] },
        copyAndRewrite: { value, _, _ in value },
        encode: nil,
        decode: nil
    )

    public static func makeCatalog() throws -> PartitionCapabilityCatalog {
        try PartitionCapabilityCatalog(
            erasedCapabilities: [
                AnyPartitionCapability(geometryCapability),
                AnyPartitionCapability(notebookCapability),
            ]
        )
    }

    public static func makeSnapshot(
        documentID: DocumentID,
        geometry: GeometryDocumentPartition,
        notebook: NotebookDocumentPartition,
        opaquePartitions: [OpaquePartition] = []
    ) throws -> DocumentSnapshot {
        var partitions = try RuntimePartitionSet(opaquePartitions: opaquePartitions)
        partitions = partitions.replacing(geometry, for: geometryKey)
        partitions = partitions.replacing(notebook, for: notebookKey)

        let geometryRecords = geometry.graph.definitions.keys.map {
            EntityRecord(id: $0, ownerPartitionID: geometryKey.identifier)
        }
        let notebookRecords = notebook.content.blocks.keys.map {
            EntityRecord(id: $0, ownerPartitionID: notebookKey.identifier)
        }
        let snapshot = try DocumentSnapshot(
            documentID: documentID,
            records: geometryRecords + notebookRecords,
            partitions: partitions
        )
        try makeCatalog().validate(snapshot)
        return snapshot
    }
}
