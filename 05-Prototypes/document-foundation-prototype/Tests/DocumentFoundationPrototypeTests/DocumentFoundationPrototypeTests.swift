import Foundation
import Testing
import DocumentFoundationModel
import GeometryFixtureDomain
import NotebookFixtureDomain
import DocumentFoundationIntegration

private enum Fixture {
    static let a = EntityID(rawValue: "geometry.a")
    static let b = EntityID(rawValue: "geometry.b")
    static let c = EntityID(rawValue: "geometry.c")
    static let block = EntityID(rawValue: "notebook.block")

    static let geometry = GeometryDocumentPartition(
        graph: GeometryGraph(
            definitions: [
                a: .point(PointDefinition(x: 0, y: 0)),
                b: .point(PointDefinition(x: 1, y: 0)),
                c: .circle(CircleDefinition(center: a, through: b)),
            ]
        )
    )

    static let notebook = NotebookDocumentPartition(
        content: NotebookContent(blocks: [block: .entityEmbed(c)])
    )

    static func snapshot(
        documentID: DocumentID = DocumentID(rawValue: "document.one"),
        opaquePartitions: [OpaquePartition] = []
    ) throws -> DocumentSnapshot {
        try FixtureDocumentSchema.makeSnapshot(
            documentID: documentID,
            geometry: geometry,
            notebook: notebook,
            opaquePartitions: opaquePartitions
        )
    }
}

@Suite("Document foundation prototype")
struct DocumentFoundationPrototypeTests {
    @Test("References are derived from Geometry and Notebook payloads")
    func referencesComeFromDomainDefinitions() throws {
        let snapshot = try Fixture.snapshot()
        let catalog = try FixtureDocumentSchema.makeCatalog()

        #expect(snapshot.record(for: Fixture.c)?.ownerPartitionID == FixtureDocumentSchema.geometryKey.identifier)
        #expect(
            try snapshot.referenceEdges(using: catalog) == [
                EntityReferenceEdge(source: Fixture.c, target: Fixture.a, role: "center"),
                EntityReferenceEdge(source: Fixture.c, target: Fixture.b, role: "through"),
                EntityReferenceEdge(source: Fixture.block, target: Fixture.c, role: "embed"),
            ]
        )
    }

    @Test("Copy rewrites references inside real Geometry and Notebook payloads")
    func copyRewritesDomainPayloads() async throws {
        let snapshot = try Fixture.snapshot()
        let catalog = try FixtureDocumentSchema.makeCatalog()
        let store = try DocumentStore(snapshot: snapshot, catalog: catalog)
        let newA = EntityID(rawValue: "copy.a")
        let newB = EntityID(rawValue: "copy.b")
        let newC = EntityID(rawValue: "copy.c")
        let newBlock = EntityID(rawValue: "copy.block")
        let mapping = [
            Fixture.a: newA,
            Fixture.b: newB,
            Fixture.c: newC,
            Fixture.block: newBlock,
        ]

        let committed = try await store.commit(basedOn: snapshot.revision) { edit in
            try edit.copyEntities(Set(mapping.keys), mapping: mapping, using: catalog)
        }
        let geometry = try committed.partitions.value(for: FixtureDocumentSchema.geometryKey)
        let notebook = try committed.partitions.value(for: FixtureDocumentSchema.notebookKey)
        let copiedCircle = try #require(geometry.graph.definitions[newC])
        guard case .circle(let circle) = copiedCircle else {
            Issue.record("Expected copied C to remain a circle")
            return
        }
        #expect(circle.center == newA)
        #expect(circle.through == newB)
        #expect(notebook.content.blocks[newBlock] == .entityEmbed(newC))
        #expect(committed.record(for: newC)?.ownerPartitionID == FixtureDocumentSchema.geometryKey.identifier)
        #expect(committed.revision == 1)
    }

    @Test("Copy preserves a reference whose target is outside the selection")
    func copyPreservesExternalReference() async throws {
        let snapshot = try Fixture.snapshot()
        let catalog = try FixtureDocumentSchema.makeCatalog()
        let store = try DocumentStore(snapshot: snapshot, catalog: catalog)
        let newC = EntityID(rawValue: "copy.only-c")

        let committed = try await store.commit(basedOn: snapshot.revision) { edit in
            try edit.copyEntities([Fixture.c], mapping: [Fixture.c: newC], using: catalog)
        }
        let geometry = try committed.partitions.value(for: FixtureDocumentSchema.geometryKey)
        guard case .circle(let circle) = try #require(geometry.graph.definitions[newC]) else {
            Issue.record("Expected copied definition to be a circle")
            return
        }
        #expect(circle.center == Fixture.a)
        #expect(circle.through == Fixture.b)
    }

    @Test("A missing dependency remains an explicit domain reference")
    func missingReferenceRemainsInDefinition() throws {
        let missing = EntityID(rawValue: "geometry.missing")
        let circle = EntityID(rawValue: "geometry.incomplete-circle")
        let geometry = GeometryDocumentPartition(
            graph: GeometryGraph(
                definitions: [
                    Fixture.a: .point(PointDefinition(x: 0, y: 0)),
                    circle: .circle(CircleDefinition(center: Fixture.a, through: missing)),
                ]
            )
        )
        let snapshot = try FixtureDocumentSchema.makeSnapshot(
            documentID: DocumentID(rawValue: "document.missing-reference"),
            geometry: geometry,
            notebook: NotebookDocumentPartition(content: NotebookContent())
        )
        let unresolved = try snapshot.unresolvedReferences(
            using: FixtureDocumentSchema.makeCatalog()
        )

        #expect(
            unresolved == [
                EntityReferenceEdge(source: circle, target: missing, role: "through")
            ]
        )
    }

    @Test("An entity address cannot resolve against another document")
    func addressIsDocumentScoped() throws {
        let first = try Fixture.snapshot(documentID: DocumentID(rawValue: "document.first"))
        let second = try Fixture.snapshot(documentID: DocumentID(rawValue: "document.second"))
        let address = try first.address(of: Fixture.c)

        #expect(throws: DocumentFoundationError.wrongDocument(
            expected: second.documentID,
            actual: first.documentID
        )) {
            try second.resolve(address)
        }
    }

    @Test("One commit publishes Geometry and Notebook changes at one revision")
    func crossPartitionCommitIsAtomic() async throws {
        let original = try Fixture.snapshot()
        let catalog = try FixtureDocumentSchema.makeCatalog()
        let store = try DocumentStore(snapshot: original, catalog: catalog)
        var geometry = Fixture.geometry
        geometry.graph.definitions[Fixture.b] = .point(PointDefinition(x: 3, y: 4))
        var notebook = Fixture.notebook
        notebook.content.blocks[Fixture.block] = .text("committed together")
        let updatedGeometry = geometry
        let updatedNotebook = notebook

        let committed = try await store.commit(basedOn: original.revision) { edit in
            try edit.replace(updatedGeometry, using: FixtureDocumentSchema.geometryCapability)
            try edit.replace(updatedNotebook, using: FixtureDocumentSchema.notebookCapability)
        }

        #expect(try committed.partitions.value(for: FixtureDocumentSchema.geometryKey) == updatedGeometry)
        #expect(try committed.partitions.value(for: FixtureDocumentSchema.notebookKey) == updatedNotebook)
        #expect(committed.revision == 1)
        #expect(try original.partitions.value(for: FixtureDocumentSchema.geometryKey) == Fixture.geometry)
        #expect(try original.partitions.value(for: FixtureDocumentSchema.notebookKey) == Fixture.notebook)
    }

    @Test("A failed second partition change publishes none of the candidate")
    func failedCrossPartitionCommitRollsBackCandidate() async throws {
        let original = try Fixture.snapshot()
        let catalog = try FixtureDocumentSchema.makeCatalog()
        let store = try DocumentStore(snapshot: original, catalog: catalog)
        var geometry = Fixture.geometry
        geometry.graph.definitions[Fixture.b] = .point(PointDefinition(x: 7, y: 8))
        let updatedGeometry = geometry

        do {
            _ = try await store.commit(basedOn: original.revision) { edit in
                try edit.replace(updatedGeometry, using: FixtureDocumentSchema.geometryCapability)
                try edit.replace(
                    Fixture.notebook,
                    using: FixtureDocumentSchema.notebookWithoutSaveCapability
                )
            }
            Issue.record("Expected an editable-but-unsavable partition to be rejected")
        } catch DocumentFoundationError.capabilityMissing(let identifier, let operation) {
            #expect(identifier == FixtureDocumentSchema.notebookKey.identifier)
            #expect(operation == .encodeForSave)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        let unchanged = await store.read()
        #expect(unchanged.revision == original.revision)
        #expect(try unchanged.partitions.value(for: FixtureDocumentSchema.geometryKey) == Fixture.geometry)
    }

    @Test("Archive and reopen preserve unknown partitions without treating them as editable")
    func unknownPartitionRoundTrips() throws {
        let descriptor = PartitionDescriptor(
            identifier: PartitionID(rawValue: "org.example.future"),
            typeIdentifier: "org.example.future.payload",
            schemaVersion: 99
        )
        let unknown = OpaquePartition(
            descriptor: descriptor,
            payload: Data([0x01, 0x02, 0x03, 0x04])
        )
        let catalog = try FixtureDocumentSchema.makeCatalog()
        let snapshot = try Fixture.snapshot(opaquePartitions: [unknown])

        let archive = try snapshot.archive(
            formatVersion: 1,
            partitionFormatVersion: 1,
            using: catalog
        )
        let bytes = try JSONEncoder().encode(archive)
        let decoded = try JSONDecoder().decode(DocumentArchive.self, from: bytes)
        let reopened = try DocumentSnapshot.reopen(decoded, using: catalog)
        let secondArchive = try reopened.archive(
            formatVersion: 1,
            partitionFormatVersion: 1,
            using: catalog
        )

        #expect(reopened.partitions.isOpaque(descriptor.identifier))
        #expect(secondArchive.partitions.partitions.contains(unknown))
    }

    @Test("Capability profile exposes runtime and save support separately")
    func capabilityProfileIsExplicit() throws {
        let profile = try FixtureDocumentSchema.makeCatalog().profile
        let geometryID = FixtureDocumentSchema.geometryKey.identifier
        let notebookID = FixtureDocumentSchema.notebookKey.identifier

        #expect(profile.supports(.extractReferences, for: geometryID))
        #expect(profile.supports(.copyAndRewrite, for: notebookID))
        #expect(profile.supports(.encodeForSave, for: notebookID))
        #expect(
            FixtureDocumentSchema.notebookWithoutSaveCapability.operations.contains(.edit)
        )
        #expect(
            FixtureDocumentSchema.notebookWithoutSaveCapability.operations.contains(.encodeForSave) == false
        )
    }
}
