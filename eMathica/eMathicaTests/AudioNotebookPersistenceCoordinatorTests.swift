import AudioCreation
import DocumentModel
import Foundation
import Notebook
import Testing
@testable import eMathica

struct AudioNotebookPersistenceCoordinatorTests {
    @Test func independentAudioCopyPublishesNewModuleAndResourceWithClonedContents() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let populated = try await fixture.coordinator.replaceAudioLibrary(
            with: fixture.updatedLibrary,
            basedOn: fixture.initial.revision
        )
        let pageID = try #require(populated.content.pages.first?.id)
        let result = try await fixture.coordinator.copyAudioLibraryIndependently(
            to: pageID,
            basedOn: populated.revision
        )
        let source = try #require(result.snapshot.content.moduleInstance(id: fixture.initial.content.moduleInstances[0].id))
        let copy = try #require(result.snapshot.content.moduleInstance(id: result.moduleInstanceID))
        let sourceResource = try #require(source.resources.first)
        let copiedLibrary = await Self.loadedLibrary(fixture.libraryStore, at: result.resource)

        #expect(result.snapshot.revision.rawValue == populated.revision.rawValue + 1)
        #expect(result.moduleInstanceID != source.id)
        #expect(result.resource != sourceResource)
        #expect(copy.resources == [result.resource])
        #expect(copy.moduleType == source.moduleType)
        #expect(copy.displayConfiguration == source.displayConfiguration)
        #expect(await Self.loadedLibrary(fixture.libraryStore, at: sourceResource) == fixture.updatedLibrary)
        let copiedTimbre = try #require(copiedLibrary?.timbres.first)
        let sourceTimbre = try #require(fixture.updatedLibrary.timbres.first)
        #expect(copiedLibrary?.timbres.count == 1)
        #expect(copiedTimbre.id != sourceTimbre.id)
        #expect(copiedTimbre.origin == .userDefined)
        #expect(copiedTimbre.name == sourceTimbre.name)
        #expect(copiedTimbre.series == sourceTimbre.series)
        #expect(try await fixture.workspaceStore.load(at: fixture.workspaceURL) == result.snapshot)
        #expect(await fixture.coordinator.currentSnapshot() == result.snapshot)
    }

    @Test func independentAudioCopyRejectsExternalSnapshotAndRemovesUnreferencedLibrary() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let external = NotebookWorkspaceSnapshot(
            documentID: fixture.initial.documentID,
            revision: fixture.initial.revision,
            content: try fixture.initial.content.renaming(to: "External same-revision edit")
        )
        try NotebookWorkspaceArchive.encode(external).write(to: fixture.workspaceURL, options: .atomic)

        do {
            _ = try await fixture.coordinator.copyAudioLibraryIndependently(
                to: try #require(fixture.initial.content.pages.first?.id),
                basedOn: fixture.initial.revision
            )
            Issue.record("Expected the changed Notebook snapshot to reject the copy publication.")
        } catch NotebookWorkspaceFileStoreError.staleRevision {
            // The exact-basis check rejects the write and the newly created Audio library is removed.
        }

        let libraryDirectories = try FileManager.default.contentsOfDirectory(
            at: fixture.libraryDirectory.deletingLastPathComponent(),
            includingPropertiesForKeys: nil
        )
        #expect(libraryDirectories.count == 1)
        #expect(await fixture.coordinator.currentSnapshot() == fixture.initial)
        #expect(try await fixture.workspaceStore.load(at: fixture.workspaceURL) == external)
    }

    @Test func audioResourceAndNotebookReferenceAdvanceAsOneVisibleWorkspaceRevision() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let libraryRoot = root.appendingPathComponent("libraries", isDirectory: true)
        let workspaceURL = root.appendingPathComponent("notebook.json")
        let libraryStore = AudioNotebookLibraryFileStore(rootURL: libraryRoot)
        let workspaceStore = NotebookWorkspaceFileStore()
        let adapter = try AudioNotebookModuleAdapter(resourceProvider: libraryStore)
        let originalLibrary = try AudioLibrarySnapshot(timbres: [], songs: [])
        let originalResource = try await libraryStore.create(originalLibrary)
        let instanceID = NotebookModuleInstanceID()
        let instance = try adapter.makeInstance(
            id: instanceID,
            configuration: adapter.moduleConfiguration(for: originalResource),
            displayConfiguration: .empty
        )
        let consumerID = NotebookModuleInstanceID()
        let consumer = try adapter.makeInstance(
            id: consumerID,
            configuration: adapter.moduleConfiguration(for: originalResource),
            displayConfiguration: .empty
        )
        let page = try NotebookPage(title: "Audio", moduleInstanceIDs: [instanceID, consumerID])
        let workspace = try NotebookWorkspace(
            title: "Composition",
            pages: [page],
            moduleInstances: [instance, consumer],
            dependencies: [
                try NotebookDataDependency(
                    source: .resource(originalResource), consumerInstanceID: consumerID, role: "live audio"
                ),
                try NotebookDataDependency(
                    source: .resource(originalResource), consumerInstanceID: consumerID, role: "pinned audio",
                    updatePolicy: .pinSourceRevision(sourceRevision: originalResource.version ?? "initial")
                ),
            ]
        )
        let initial = NotebookWorkspaceSnapshot(
            documentID: DocumentID(), revision: .initial, content: workspace
        )
        _ = try await workspaceStore.save(initial, at: workspaceURL, condition: .createOnly)
        #expect(await adapter.load(instance, resolvedReferences: [], resolvedResources: [
            NotebookResolvedResourceReference(reference: originalResource, resolution: .resolved),
        ]) == .loaded)
        var contentEvents = adapter.observeLibraryContent(instanceID: instanceID).makeAsyncIterator()
        #expect(await contentEvents.next()?.resource == originalResource)
        let coordinator = try AudioNotebookPersistenceCoordinator(
            snapshot: initial,
            moduleInstanceID: instanceID,
            workspaceURL: workspaceURL,
            workspaceStore: workspaceStore,
            libraryStore: libraryStore,
            moduleAdapter: adapter
        )
        let dependencyEvents = await coordinator.subscribeToDependencyChanges(for: consumerID).updates
        var dependencyIterator = dependencyEvents.makeAsyncIterator()
        let timbre = try AudioTimbre(
            name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        )
        let updatedLibrary = try originalLibrary.addingTimbre(timbre)

        let committed = try await coordinator.replaceAudioLibrary(
            with: updatedLibrary,
            basedOn: initial.revision
        )
        let persisted = try await workspaceStore.load(at: workspaceURL)
        let updatedInstance = try #require(persisted.content.moduleInstance(id: instanceID))
        let updatedReference = try #require(updatedInstance.resources.first)

        #expect(committed == persisted)
        #expect(persisted.documentID == initial.documentID)
        #expect(persisted.revision.rawValue == initial.revision.rawValue + 1)
        #expect(updatedReference != originalResource)
        #expect(await Self.loadedLibrary(libraryStore, at: originalResource) == originalLibrary)
        #expect(await Self.loadedLibrary(libraryStore, at: updatedReference) == updatedLibrary)
        #expect(await adapter.loadedLibrary(for: instanceID) == AudioNotebookLoadedLibrary(
            resource: updatedReference, snapshot: updatedLibrary
        ))
        #expect(await contentEvents.next()?.resource == updatedReference)
        guard case .workspaceChanged? = await dependencyIterator.next() else {
            Issue.record("Expected a committed workspace graph update.")
            return
        }
        guard case .sourceChanged(_, let refresh)? = await dependencyIterator.next() else {
            Issue.record("Expected the follow-source Audio dependency refresh.")
            return
        }
        #expect(refresh.source == .resource(provider: updatedReference.provider, key: updatedReference.key))
        #expect(refresh.revision == updatedReference.version)
        #expect(refresh.role == "live audio")
        #expect(await coordinator.currentSnapshot() == persisted)
        #expect(await coordinator.canUndo())

        let undone = try await coordinator.undo()
        let restoredInstance = try #require(undone.content.moduleInstance(id: instanceID))
        #expect(undone.revision.rawValue == committed.revision.rawValue + 1)
        #expect(restoredInstance.resources == [originalResource])
        #expect(try await workspaceStore.load(at: workspaceURL) == undone)
        #expect(await adapter.loadedLibrary(for: instanceID) == AudioNotebookLoadedLibrary(
            resource: originalResource, snapshot: originalLibrary
        ))
        #expect(await contentEvents.next()?.resource == originalResource)
        guard case .workspaceChanged? = await dependencyIterator.next() else {
            Issue.record("Expected undo to publish the restored workspace graph.")
            return
        }
        guard case .sourceChanged(_, let undoRefresh)? = await dependencyIterator.next() else {
            Issue.record("Expected undo to publish the restored Audio source revision.")
            return
        }
        #expect(undoRefresh.revision == originalResource.version)
        #expect(undoRefresh.role == "live audio")
        #expect(await coordinator.canRedo())

        let redone = try await coordinator.redo()
        let replayedInstance = try #require(redone.content.moduleInstance(id: instanceID))
        #expect(redone.revision.rawValue == undone.revision.rawValue + 1)
        #expect(replayedInstance.resources == [updatedReference])
        #expect(try await workspaceStore.load(at: workspaceURL) == redone)
        #expect(await adapter.loadedLibrary(for: instanceID) == AudioNotebookLoadedLibrary(
            resource: updatedReference, snapshot: updatedLibrary
        ))
        #expect(await contentEvents.next()?.resource == updatedReference)
        guard case .workspaceChanged? = await dependencyIterator.next() else {
            Issue.record("Expected redo to publish the restored workspace graph.")
            return
        }
        guard case .sourceChanged(_, let redoRefresh)? = await dependencyIterator.next() else {
            Issue.record("Expected redo to publish the restored Audio source revision.")
            return
        }
        #expect(redoRefresh.revision == updatedReference.version)
        #expect(redoRefresh.role == "live audio")
        #expect(await coordinator.currentSnapshot() == redone)

        let externallyChangedLibrary = try updatedLibrary.addingTimbre(
            AudioTimbre(name: "External", series: FourierSeries(harmonics: []))
        )
        let externalResource = try await libraryStore.publish(
            externallyChangedLibrary,
            updating: updatedReference
        )
        let priorInstance = try #require(redone.content.moduleInstance(id: instanceID))
        let externalInstance = try NotebookModuleInstance(
            id: priorInstance.id,
            moduleType: priorInstance.moduleType,
            moduleVersion: priorInstance.moduleVersion,
            configuration: try adapter.moduleConfiguration(for: externalResource),
            displayConfiguration: priorInstance.displayConfiguration,
            objectReferences: priorInstance.objectReferences,
            resources: [externalResource],
            layout: priorInstance.layout
        )
        let externalWorkspace = try redone.content.replacingModuleInstance(externalInstance)
        let externalSnapshot = NotebookWorkspaceSnapshot(
            documentID: redone.documentID,
            revision: DocumentRevision(rawValue: redone.revision.rawValue + 1),
            content: externalWorkspace
        )
        try NotebookWorkspaceArchive.encode(externalSnapshot).write(to: workspaceURL, options: .atomic)

        let reloaded = try await coordinator.reloadFromDisk()
        #expect(reloaded == externalSnapshot)
        #expect(await coordinator.currentSnapshot() == externalSnapshot)
        #expect(await coordinator.canUndo() == false)
        #expect(await adapter.loadedLibrary(for: instanceID) == AudioNotebookLoadedLibrary(
            resource: externalResource,
            snapshot: externallyChangedLibrary
        ))
        #expect(await contentEvents.next()?.resource == externalResource)
        guard case .workspaceChanged? = await dependencyIterator.next() else {
            Issue.record("Expected reload to publish the external workspace graph.")
            return
        }
        guard case .sourceChanged(_, let reloadRefresh)? = await dependencyIterator.next() else {
            Issue.record("Expected reload to publish the external Audio revision.")
            return
        }
        #expect(reloadRefresh.revision == externalResource.version)
    }

    @Test func staleRevisionDoesNotAllocateOrPublishAnAudioVersion() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        do {
            _ = try await fixture.coordinator.replaceAudioLibrary(
                with: fixture.updatedLibrary,
                basedOn: DocumentRevision(rawValue: 99)
            )
            Issue.record("Expected a stale revision error.")
        } catch AudioNotebookPersistenceCoordinatorError.staleRevision {
            // Expected before any library version is published.
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.libraryDirectory.path).count == 1)
        #expect(await fixture.coordinator.currentSnapshot() == fixture.initial)
    }

    @Test func sameRevisionWorkspaceConflictDiscardsUnreferencedAudioVersionAndKeepsExternalSnapshot() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let observer = await fixture.coordinator.subscribeToDependencyChanges(
            for: NotebookModuleInstanceID()
        )
        var dependencyEvents = observer.updates.makeAsyncIterator()
        let external = NotebookWorkspaceSnapshot(
            documentID: fixture.initial.documentID,
            revision: fixture.initial.revision,
            content: try fixture.initial.content.renaming(to: "External same-revision edit")
        )
        try NotebookWorkspaceArchive.encode(external).write(to: fixture.workspaceURL, options: .atomic)

        do {
            _ = try await fixture.coordinator.replaceAudioLibrary(
                with: fixture.updatedLibrary,
                basedOn: fixture.initial.revision
            )
            Issue.record("Expected the changed Notebook snapshot to reject publication.")
        } catch NotebookWorkspaceFileStoreError.staleRevision {
            // The coordinator should preserve the external snapshot and remove its Audio version.
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.libraryDirectory.path).count == 1)
        #expect(await fixture.coordinator.currentSnapshot() == fixture.initial)
        #expect(try NotebookWorkspaceArchive.decodeSnapshot(Data(contentsOf: fixture.workspaceURL)) == external)

        let reloaded = try await fixture.coordinator.reloadFromDisk()
        #expect(reloaded == external)
        #expect(await fixture.coordinator.currentSnapshot() == external)
        #expect(await fixture.coordinator.canUndo() == false)
        guard case .workspaceChanged? = await dependencyEvents.next() else {
            Issue.record("Reloading an external snapshot must notify workspace subscribers.")
            return
        }
    }

    @Test func rollbackFailureIsReportedAndDoesNotOverwriteExternalSnapshot() async throws {
        let fixture = try await Self.fixture(
            libraryFileManager: RejectingVersionRemovalFileManager()
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let external = NotebookWorkspaceSnapshot(
            documentID: fixture.initial.documentID,
            revision: fixture.initial.revision,
            content: try fixture.initial.content.renaming(to: "External same-revision edit")
        )
        try NotebookWorkspaceArchive.encode(external).write(to: fixture.workspaceURL, options: .atomic)

        do {
            _ = try await fixture.coordinator.replaceAudioLibrary(
                with: fixture.updatedLibrary,
                basedOn: fixture.initial.revision
            )
            Issue.record("Expected rollback failure to be surfaced.")
        } catch AudioNotebookPersistenceCoordinatorError.rollbackFailed(
            let publicationFailure,
            let cleanupFailure
        ) {
            // The host receives both publication and cleanup diagnostics.
            #expect(publicationFailure.isEmpty == false)
            #expect(cleanupFailure.isEmpty == false)
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.libraryDirectory.path).count == 2)
        #expect(await fixture.coordinator.currentSnapshot() == fixture.initial)
        #expect(try NotebookWorkspaceArchive.decodeSnapshot(Data(contentsOf: fixture.workspaceURL)) == external)
    }

    @Test func reloadRejectsDifferentWorkspaceIdentityWithoutChangingSession() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let replacement = NotebookWorkspaceSnapshot(
            documentID: fixture.initial.documentID,
            revision: DocumentRevision(rawValue: fixture.initial.revision.rawValue + 1),
            content: try fixture.initial.content.copying()
        )
        try NotebookWorkspaceArchive.encode(replacement).write(to: fixture.workspaceURL, options: .atomic)

        do {
            _ = try await fixture.coordinator.reloadFromDisk()
            Issue.record("Expected reload to reject a different Notebook workspace identity.")
        } catch NotebookDependencyEventHubError.workspaceIdentityChanged {
            // History and the event hub must retain the original workspace identity.
        }

        #expect(await fixture.coordinator.currentSnapshot() == fixture.initial)
    }

    private struct Fixture {
        let root: URL
        let libraryDirectory: URL
        let workspaceURL: URL
        let workspaceStore: NotebookWorkspaceFileStore
        let libraryStore: AudioNotebookLibraryFileStore
        let initial: NotebookWorkspaceSnapshot
        let updatedLibrary: AudioLibrarySnapshot
        let coordinator: AudioNotebookPersistenceCoordinator
    }

    private static func fixture(
        libraryFileManager: FileManager = .default
    ) async throws -> Fixture {
        let root = try temporaryDirectory()
        let libraryDirectory = root.appendingPathComponent("libraries", isDirectory: true)
        let workspaceURL = root.appendingPathComponent("notebook.json")
        let libraryStore = AudioNotebookLibraryFileStore(
            rootURL: libraryDirectory,
            fileManager: libraryFileManager
        )
        let workspaceStore = NotebookWorkspaceFileStore()
        let adapter = try AudioNotebookModuleAdapter(resourceProvider: libraryStore)
        let originalLibrary = try AudioLibrarySnapshot(timbres: [], songs: [])
        let resource = try await libraryStore.create(originalLibrary)
        let instanceID = NotebookModuleInstanceID()
        let instance = try adapter.makeInstance(
            id: instanceID,
            configuration: adapter.moduleConfiguration(for: resource),
            displayConfiguration: .empty
        )
        let page = try NotebookPage(title: "Audio", moduleInstanceIDs: [instanceID])
        let workspace = try NotebookWorkspace(title: "Composition", pages: [page], moduleInstances: [instance])
        let initial = NotebookWorkspaceSnapshot(
            documentID: DocumentID(), revision: .initial, content: workspace
        )
        _ = try await workspaceStore.save(initial, at: workspaceURL, condition: .createOnly)
        let timbre = try AudioTimbre(
            name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        )
        return Fixture(
            root: root,
            libraryDirectory: libraryDirectory.appendingPathComponent(resource.key, isDirectory: true),
            workspaceURL: workspaceURL,
            workspaceStore: workspaceStore,
            libraryStore: libraryStore,
            initial: initial,
            updatedLibrary: try originalLibrary.addingTimbre(timbre),
            coordinator: try AudioNotebookPersistenceCoordinator(
                snapshot: initial,
                moduleInstanceID: instanceID,
                workspaceURL: workspaceURL,
                workspaceStore: workspaceStore,
                libraryStore: libraryStore,
                moduleAdapter: adapter
            )
        )
    }

    private static func loadedLibrary(
        _ store: AudioNotebookLibraryFileStore,
        at resource: NotebookResourceReference
    ) async -> AudioLibrarySnapshot? {
        guard case .found(let snapshot) = await store.loadAudioLibrary(for: resource) else { return nil }
        return snapshot
    }

    private static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

private final class RejectingVersionRemovalFileManager: FileManager, @unchecked Sendable {
    override func removeItem(at URL: URL) throws {
        if URL.pathExtension == "json" {
            throw RemovalError.rejected
        }
        try super.removeItem(at: URL)
    }

    private enum RemovalError: Error {
        case rejected
    }
}
