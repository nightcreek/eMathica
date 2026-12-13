import DocumentRuntime
import DocumentModel
import Formula
import Foundation
import Notebook
import NotebookFileCoordinationTestSupport
import Testing

@Suite("Notebook workspace")
struct NotebookWorkspaceTests {
    private func fixture() throws -> (NotebookWorkspace, NotebookPageID, NotebookPageID, NotebookModuleInstanceID, NotebookModuleInstanceID) {
        let pageA = try NotebookPage(title: "Page A")
        let pageB = try NotebookPage(title: "Page B")
        let first = try NotebookModuleInstance(moduleType: NotebookModuleTypeID(rawValue: "plane.plot"), moduleVersion: "1")
        let second = try NotebookModuleInstance(moduleType: NotebookModuleTypeID(rawValue: "plane.plot"), moduleVersion: "1")
        let workspace = try NotebookWorkspace(title: "Study", pages: [pageA, pageB])
            .addingModuleInstance(first, to: pageA.id)
            .addingModuleInstance(second, to: pageA.id)
        return (workspace, pageA.id, pageB.id, first.id, second.id)
    }

    @Test func standaloneLayoutDecodingRejectsNonPositiveDimensions() {
        let malformed = Data(#"{"x":0,"y":0,"width":-1,"height":10,"zIndex":0}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookLayoutMetadata.self, from: malformed)
        }
    }

    @Test func standaloneObjectReferenceDecodingRejectsEmptyRole() {
        let malformed = Data(#"{"entityID":{"rawValue":"00000000-0000-0000-0000-000000000001"},"role":"  "}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookObjectReference.self, from: malformed)
        }
    }

    @Test func standaloneDependencyDecodingRejectsEmptyRole() throws {
        let valid = try NotebookDataDependency(
            source: .moduleInstance(NotebookModuleInstanceID()),
            consumerInstanceID: NotebookModuleInstanceID(), role: "input"
        )
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(valid)) as? [String: Any])
        object["role"] = "  "
        let malformed = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookDataDependency.self, from: malformed)
        }
    }

    @Test func pageRenameKeepsWorkspaceTitleAndMoveCopyReorderPreservePlacement() throws {
        let (workspace, pageA, pageB, first, second) = try fixture()
        let workspaceCopy = try workspace.copying()
        #expect(workspaceCopy.id != workspace.id)
        #expect(workspaceCopy.pages == workspace.pages)
        #expect(workspaceCopy.moduleInstances == workspace.moduleInstances)
        let renamed = try workspace.renamingPage(id: pageA, to: "Renamed")
        #expect(renamed.title == "Study")
        #expect(renamed.page(id: pageA)?.title == "Renamed")

        let moved = try renamed.movingModuleInstance(id: first, to: pageB, at: 0)
        let copied = try moved.copyingModuleInstance(id: second, to: pageB)
        let page = try #require(copied.page(id: pageB))
        #expect(page.moduleInstanceIDs.count == 2)
        #expect(page.moduleInstanceIDs[0] == first)
        let reordered = try copied.reorderingModuleInstances(on: pageA, as: [second])
        #expect(reordered.page(id: pageA)?.moduleInstanceIDs == [second])
        #expect(reordered.moduleInstances.count == 3)
    }

    @Test func movingEmbeddedCalculatorMovesAllItsWindowsWithTheModule() throws {
        let pageA = try NotebookPage(title: "Source")
        let pageB = try NotebookPage(title: "Destination")
        let instance = try NotebookModuleInstance(
            moduleType: NotebookModuleTypeID(rawValue: "plane.plot"), moduleVersion: "1"
        )
        let firstWindow = NotebookCanvasObject(
            id: UUID(), transform: try NotebookCanvasTransform(x: 10, y: 20, width: 200, height: 100),
            zIndex: 3, content: .embeddedCalculator(instance.id)
        )
        let secondWindow = NotebookCanvasObject(
            id: UUID(), transform: try NotebookCanvasTransform(x: -20, y: 15, width: 180, height: 120, rotationRadians: 0.4),
            zIndex: 7, content: .embeddedCalculator(instance.id)
        )
        let initial = try NotebookWorkspace(title: "Study", pages: [pageA, pageB])
            .addingEmbeddedCalculator(instance, object: firstWindow, to: pageA.id)
        let sourceWithTwoWindows = try #require(initial.page(id: pageA.id))
            .insertingCanvasObject(secondWindow)
        let original = try initial.replacingPage(sourceWithTwoWindows)

        let moved = try original.movingModuleInstance(id: instance.id, to: pageB.id, at: 0)

        #expect(original.page(id: pageA.id)?.canvas.objects == [firstWindow, secondWindow])
        #expect(original.page(id: pageB.id)?.canvas.objects.isEmpty == true)
        #expect(moved.page(id: pageA.id)?.moduleInstanceIDs.isEmpty == true)
        #expect(moved.page(id: pageA.id)?.canvas.objects.isEmpty == true)
        #expect(moved.page(id: pageB.id)?.moduleInstanceIDs == [instance.id])
        #expect(moved.page(id: pageB.id)?.canvas.objects == [firstWindow, secondWindow])
        #expect(moved.moduleInstance(id: instance.id) == instance)
        try moved.validating()
    }

    @Test func dependenciesAreExplicitAndRemovalCanRejectOrRemoveIncidentEdges() throws {
        let (workspace, _, _, first, second) = try fixture()
        let edge = try NotebookDataDependency(
            source: .moduleInstance(first), consumerInstanceID: second, role: "function"
        )
        let connected = try workspace.addingDependency(edge)
        #expect(throws: NotebookWorkspaceError.moduleHasDependencies(second, [edge.id])) {
            try connected.removingModuleInstance(id: second)
        }
        let removal = try connected.removingModuleInstance(id: second, dependencyPolicy: .removeIncidentDependencies)
        #expect(removal.removedDependencyIDs == [edge.id])
        #expect(removal.workspace.dependencies.isEmpty)
        #expect(removal.workspace.moduleInstance(id: second) == nil)
    }

    @Test func removingEmbeddedModuleRemovesWindowsAndReportsOnlyUnreferencedResources() throws {
        let pageID = NotebookPageID()
        let removedID = NotebookModuleInstanceID()
        let survivorID = NotebookModuleInstanceID()
        let exclusiveResource = try NotebookResourceReference(provider: "test", key: "exclusive")
        let sharedResource = try NotebookResourceReference(provider: "test", key: "shared")
        let dependencyResource = try NotebookResourceReference(provider: "test", key: "dependency")
        let removedModule = try NotebookModuleInstance(
            id: removedID, moduleType: NotebookModuleTypeID(rawValue: "fixture.calc"), moduleVersion: "1",
            resources: [exclusiveResource, sharedResource]
        )
        let survivorModule = try NotebookModuleInstance(
            id: survivorID, moduleType: NotebookModuleTypeID(rawValue: "fixture.calc"), moduleVersion: "1",
            resources: [sharedResource]
        )
        let firstWindow = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 0, y: 0, width: 100, height: 80),
            content: .embeddedCalculator(removedID)
        )
        let secondWindow = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 120, y: 0, width: 100, height: 80),
            content: .embeddedCalculator(removedID)
        )
        let dependency = try NotebookDataDependency(
            source: .resource(dependencyResource), consumerInstanceID: removedID, role: "fixture-resource"
        )
        let page = try NotebookPage(id: pageID, title: "Page", moduleInstanceIDs: [removedID, survivorID])
        let initial = try NotebookWorkspace(
            title: "Study", pages: [page], moduleInstances: [removedModule, survivorModule], dependencies: [dependency]
        )
        let pageWithWindows = try page.insertingCanvasObject(firstWindow).insertingCanvasObject(secondWindow)
        let original = try initial.replacingPage(pageWithWindows)

        #expect(throws: NotebookWorkspaceError.moduleHasDependencies(removedID, [dependency.id])) {
            try original.removingModuleInstance(id: removedID)
        }
        let edit = try original.removingModuleInstance(id: removedID, dependencyPolicy: .removeIncidentDependencies)

        #expect(original.moduleInstance(id: removedID) == removedModule)
        #expect(original.page(id: pageID)?.canvas.objects == [firstWindow, secondWindow])
        #expect(edit.workspace.moduleInstance(id: removedID) == nil)
        #expect(edit.workspace.moduleInstance(id: survivorID) == survivorModule)
        #expect(edit.workspace.page(id: page.id)?.moduleInstanceIDs == [survivorID])
        #expect(edit.workspace.page(id: page.id)?.canvas.objects.isEmpty == true)
        #expect(edit.workspace.dependencies.isEmpty)
        #expect(edit.removedModuleInstanceIDs == [removedID])
        #expect(edit.removedDependencyIDs == [dependency.id])
        #expect(Set(edit.removedCanvasObjectIDs) == [firstWindow.id, secondWindow.id])
        #expect(edit.unreferencedResourceCandidates == [dependencyResource, exclusiveResource])
        try edit.workspace.validating()
    }

    @Test func dependencyCapabilityCheckUsesConsumerModuleAdapter() throws {
        let (workspace, _, _, sourceID, consumerID) = try fixture()
        let dependency = try NotebookDataDependency(
            source: .moduleInstance(sourceID), consumerInstanceID: consumerID, role: "function"
        )
        let moduleType = NotebookModuleTypeID(rawValue: "plane.plot")

        let unsupported = try NotebookModuleCatalog(adapters: [FixtureModuleAdapter(typeID: moduleType)])
        #expect(throws: NotebookModuleCatalogError.dependencyCapabilityNotSupported(moduleType)) {
            try unsupported.validateDependencyConsumer(of: dependency, in: workspace)
        }

        let supported = try NotebookModuleCatalog(adapters: [
            FixtureModuleAdapter(typeID: moduleType, supportsDependencies: true)
        ])
        try supported.validateDependencyConsumer(of: dependency, in: workspace)

        let unregistered = try NotebookModuleCatalog(adapters: [])
        #expect(throws: NotebookModuleLoadError.unavailable(.providerNotRegistered)) {
            try unregistered.validateDependencyConsumer(of: dependency, in: workspace)
        }
    }

    @Test func changeSetReportsStableIDsForPageAndModulePlacementChanges() throws {
        let (workspace, pageA, pageB, first, second) = try fixture()
        let dependency = try NotebookDataDependency(
            source: .moduleInstance(first), consumerInstanceID: second, role: "function"
        )
        let candidate = try workspace
            .movingModuleInstance(id: first, to: pageB, at: 0)
            .addingDependency(dependency)
            .renamingPage(id: pageA, to: "Renamed")
        let changes = try NotebookWorkspaceChangeSet(from: workspace, to: candidate)

        #expect(changes.workspaceID == workspace.id)
        #expect(changes.titleChanged == false)
        #expect(changes.insertedPageIDs.isEmpty)
        #expect(changes.removedPageIDs.isEmpty)
        #expect(changes.updatedPageIDs == [pageA, pageB])
        #expect(changes.movedModuleInstanceIDs == [first, second])
        #expect(changes.updatedModuleInstanceIDs.isEmpty)
        #expect(changes.insertedDependencyIDs == [dependency.id])
        #expect(changes.removedDependencyIDs.isEmpty)
        #expect(changes.isEmpty == false)
        #expect(try NotebookWorkspaceChangeSet(from: workspace, to: workspace).isEmpty)
        #expect(throws: NotebookWorkspaceError.changeSetAcrossDifferentWorkspaces) {
            try NotebookWorkspaceChangeSet(from: workspace, to: workspace.copying())
        }
    }

    @Test func committedWorkspaceTransitionProducesRoundTrippableChangeRecord() throws {
        let (workspace, pageA, _, _, _) = try fixture()
        var history = DocumentHistory(content: workspace)
        let before = history.current
        let candidate = try workspace.renamingPage(id: pageA, to: "Renamed")
        let after = try history.commit(candidate, basedOn: before.revision)
        let timestamp = Date(timeIntervalSince1970: 1_800_000_000)
        let record = try NotebookWorkspaceChangeRecord(
            from: before,
            to: after,
            cause: .edit,
            recordedAt: timestamp
        )

        #expect(record.documentID == before.documentID)
        #expect(record.workspaceID == workspace.id)
        #expect(record.baseRevision == before.revision)
        #expect(record.revision == after.revision)
        #expect(record.cause == .edit)
        #expect(record.changes.updatedPageIDs == [pageA])
        let archived = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(NotebookWorkspaceChangeRecord.self, from: archived) == record)
    }

    @Test func changeRecordRejectsUncommittedOrCrossIdentityTransitions() throws {
        let (workspace, pageA, _, _, _) = try fixture()
        let before = DocumentHistory(content: workspace).current
        let changedWorkspace = try workspace.renamingPage(id: pageA, to: "Renamed")
        let uncommitted = NotebookWorkspaceSnapshot(
            documentID: before.documentID,
            revision: before.revision,
            content: changedWorkspace
        )
        #expect(throws: NotebookWorkspaceError.changeRecordDidNotAdvanceRevision) {
            try NotebookWorkspaceChangeRecord(from: before, to: uncommitted, cause: .edit)
        }

        let nextRevision = DocumentRevision(rawValue: before.revision.rawValue + 1)
        let otherDocument = NotebookWorkspaceSnapshot(
            documentID: DocumentID(), revision: nextRevision, content: changedWorkspace
        )
        #expect(throws: NotebookWorkspaceError.changeRecordAcrossDocuments) {
            try NotebookWorkspaceChangeRecord(from: before, to: otherDocument, cause: .edit)
        }

        let otherWorkspace = try changedWorkspace.copying()
        let differentWorkspace = NotebookWorkspaceSnapshot(
            documentID: before.documentID, revision: nextRevision, content: otherWorkspace
        )
        #expect(throws: NotebookWorkspaceError.changeRecordAcrossWorkspaces) {
            try NotebookWorkspaceChangeRecord(from: before, to: differentWorkspace, cause: .edit)
        }
    }

    @Test func dependencyRouterNotifiesOnlyFollowSourceConsumers() throws {
        let (workspace, _, _, sourceID, consumerID) = try fixture()
        let followed = try NotebookDataDependency(
            source: .moduleInstance(sourceID), consumerInstanceID: consumerID, role: "function"
        )
        let pinned = try NotebookDataDependency(
            source: .moduleInstance(sourceID), consumerInstanceID: consumerID, role: "snapshot",
            updatePolicy: .pinSourceRevision(sourceRevision: "r1")
        )
        let connected = try workspace.addingDependency(followed).addingDependency(pinned)
        let change = try NotebookDependencySourceChange(
            source: .moduleInstance(sourceID), revision: "r2"
        )

        let refreshes = try NotebookDependencyRouter.route(change, in: connected)
        #expect(refreshes == [NotebookDependencyRefresh(
            dependencyID: followed.id, consumerInstanceID: consumerID,
            source: .moduleInstance(sourceID), revision: "r2", role: "function"
        )])
        #expect(throws: NotebookDependencyRouterError.emptySourceRevision) {
            try NotebookDependencySourceChange(source: .moduleInstance(sourceID), revision: "  ")
        }
    }

    @Test func dependencyRouterMatchesDocumentEntitiesAndVersionedResourceKeys() throws {
        let (workspace, _, _, _, consumerID) = try fixture()
        let entityID = EntityID()
        let objectReference = try NotebookObjectReference(entityID: entityID, role: "function")
        let resource = try NotebookResourceReference(provider: "asset-store", key: "plot-data", version: "v1")
        let objectDependency = try NotebookDataDependency(
            source: .documentObject(objectReference), consumerInstanceID: consumerID, role: "function"
        )
        let resourceDependency = try NotebookDataDependency(
            source: .resource(resource), consumerInstanceID: consumerID, role: "dataset"
        )
        let connected = try workspace.addingDependency(objectDependency).addingDependency(resourceDependency)

        let objectRefreshes = try NotebookDependencyRouter.route(
            NotebookDependencySourceChange(source: .documentObject(entityID), revision: "doc-r2"),
            in: connected
        )
        #expect(objectRefreshes.map(\.dependencyID) == [objectDependency.id])
        let resourceRefreshes = try NotebookDependencyRouter.route(
            NotebookDependencySourceChange(source: .resource(provider: "asset-store", key: "plot-data"), revision: "v2"),
            in: connected
        )
        #expect(resourceRefreshes.map(\.dependencyID) == [resourceDependency.id])
    }

    @Test func resourceReferencesRejectPathsAndURLsDuringConstructionAndDecoding() throws {
        let stable = try NotebookResourceReference(provider: "notebook.media", key: "asset-123", version: "v1")
        #expect(stable.key == "asset-123")
        #expect(throws: NotebookWorkspaceError.invalidResourceReference) {
            try NotebookResourceReference(provider: "notebook.media", key: "/tmp/app-cache/photo.png")
        }
        #expect(throws: NotebookWorkspaceError.invalidResourceReference) {
            try NotebookResourceReference(provider: "web", key: "https://example.com/image.png")
        }
        #expect(throws: NotebookWorkspaceError.invalidResourceReference) {
            try NotebookResourceReference(provider: "store", key: "asset-123", version: "file:///tmp/media")
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookResourceReference.self,
                from: Data(#"{"provider":"notebook.media","key":"/tmp/app-cache/photo.png","version":null}"#.utf8))
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookResourceReference.self,
                from: Data(#"{"provider":"web","key":"https://example.com/image.png","version":null}"#.utf8))
        }
    }

    @Test func dependencyEventHubPublishesChangesAndSignalsSlowSubscriberResync() async throws {
        let (workspace, _, _, sourceID, consumerID) = try fixture()
        let dependency = try NotebookDataDependency(
            source: .moduleInstance(sourceID), consumerInstanceID: consumerID, role: "function"
        )
        let connected = try workspace.addingDependency(dependency)
        let hub = try NotebookDependencyEventHub(workspace: connected, maximumBufferedEvents: 1)
        let subscription = await hub.subscribe(to: consumerID)
        var events = subscription.updates.makeAsyncIterator()
        let firstChange = try NotebookDependencySourceChange(
            source: .moduleInstance(sourceID), revision: "r2"
        )
        #expect(try await hub.publish(firstChange) == 1)
        guard case .sourceChanged(let firstSequence, let firstRefresh)? = await events.next() else {
            Issue.record("Expected a source change event.")
            return
        }
        #expect(firstSequence == 1)
        #expect(firstRefresh.dependencyID == dependency.id)

        _ = try await hub.publish(NotebookDependencySourceChange(
            source: .moduleInstance(sourceID), revision: "r3"
        ))
        _ = try await hub.publish(NotebookDependencySourceChange(
            source: .moduleInstance(sourceID), revision: "r4"
        ))
        guard case .resyncRequired(let missedSequence)? = await events.next() else {
            Issue.record("A bounded subscriber must be told when it misses revisions.")
            return
        }
        #expect(missedSequence == 3)
        await hub.acknowledgeResync(for: subscription)
        _ = try await hub.publish(NotebookDependencySourceChange(
            source: .moduleInstance(sourceID), revision: "r5"
        ))
        guard case .sourceChanged(let resumedSequence, let resumedRefresh)? = await events.next() else {
            Issue.record("Expected source events to resume after a resync acknowledgement.")
            return
        }
        #expect(resumedSequence == 4)
        #expect(resumedRefresh.revision == "r5")
        let renamedWorkspace = try connected.renaming(to: "Updated")
        try await hub.replaceWorkspace(renamedWorkspace)
        guard case .workspaceChanged(let workspaceSequence)? = await events.next() else {
            Issue.record("Expected a committed workspace graph change event.")
            return
        }
        #expect(workspaceSequence == 5)
        #expect(await hub.currentWorkspace() == renamedWorkspace)
        await hub.close()
    }

    @Test func dependencyEventHubRejectsInvalidCapacityAndWorkspaceReplacementIdentity() async throws {
        let (workspace, _, _, _, _) = try fixture()
        #expect(throws: NotebookDependencyEventHubError.invalidBufferCapacity) {
            try NotebookDependencyEventHub(workspace: workspace, maximumBufferedEvents: 0)
        }
        let hub = try NotebookDependencyEventHub(workspace: workspace)
        do {
            try await hub.replaceWorkspace(workspace.copying())
            Issue.record("Expected replacement across Notebook identities to fail.")
        } catch NotebookDependencyEventHubError.workspaceIdentityChanged {
            // Expected identity guard.
        } catch {
            Issue.record("Unexpected workspace replacement error: \(error)")
        }
    }

    @Test func archiveRoundTripsAndRejectsUnknownVersions() throws {
        let (workspace, _, _, _, _) = try fixture()
        let archive = try NotebookWorkspaceArchive.encode(workspace)
        #expect(try NotebookWorkspaceArchive.decode(archive) == workspace)
        var futureEnvelope = try #require(JSONSerialization.jsonObject(with: archive) as? [String: Any])
        futureEnvelope["version"] = 99
        let futureVersion = try JSONSerialization.data(withJSONObject: futureEnvelope)
        #expect(throws: NotebookWorkspaceArchiveError.unsupportedVersion(99)) {
            try NotebookWorkspaceArchive.decode(futureVersion)
        }
        #expect(throws: NotebookWorkspaceArchiveError.malformedArchive) {
            try NotebookWorkspaceArchive.decode(Data("{}".utf8))
        }
    }

    @Test func versionOneArchiveWithoutCanvasRestoresAnEmptyPageCanvas() throws {
        let page = try NotebookPage(title: "Legacy page")
        let workspace = try NotebookWorkspace(title: "Legacy notebook", pages: [page])
        let archive = try NotebookWorkspaceArchive.encode(workspace)
        var envelope = try #require(JSONSerialization.jsonObject(with: archive) as? [String: Any])
        var archivedWorkspace = try #require(envelope["workspace"] as? [String: Any])
        var pages = try #require(archivedWorkspace["pages"] as? [[String: Any]])
        envelope["version"] = 1
        pages[0].removeValue(forKey: "canvas")
        archivedWorkspace["pages"] = pages
        envelope["workspace"] = archivedWorkspace
        let legacyArchive = try JSONSerialization.data(withJSONObject: envelope)

        let restored = try NotebookWorkspaceArchive.decode(legacyArchive)
        #expect(restored.id == workspace.id)
        #expect(restored.pages.count == 1)
        #expect(restored.pages[0].id == page.id)
        #expect(restored.pages[0].title == page.title)
        #expect(restored.pages[0].canvas.objects.isEmpty)

        let rewritten = try NotebookWorkspaceArchive.encode(restored)
        let rewrittenEnvelope = try #require(JSONSerialization.jsonObject(with: rewritten) as? [String: Any])
        #expect(rewrittenEnvelope["version"] as? Int == NotebookWorkspaceArchive.currentVersion)
        #expect(try NotebookWorkspaceArchive.decode(rewritten) == restored)
    }

    @Test func versionOneSnapshotMigratesToVersionTwoOnTheNextCommittedSave() async throws {
        let page = try NotebookPage(title: "Legacy snapshot")
        let workspace = try NotebookWorkspace(title: "Legacy study", pages: [page])
        let snapshot = DocumentSnapshot(
            documentID: DocumentID(), revision: DocumentRevision(rawValue: 12), content: workspace
        )
        let currentArchive = try NotebookWorkspaceArchive.encode(snapshot)
        var envelope = try #require(JSONSerialization.jsonObject(with: currentArchive) as? [String: Any])
        var archivedWorkspace = try #require(envelope["workspace"] as? [String: Any])
        var pages = try #require(archivedWorkspace["pages"] as? [[String: Any]])
        envelope["version"] = 1
        pages[0].removeValue(forKey: "canvas")
        archivedWorkspace["pages"] = pages
        envelope["workspace"] = archivedWorkspace
        let legacyArchive = try JSONSerialization.data(withJSONObject: envelope)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("legacy-v1.notebook")
        try legacyArchive.write(to: url)
        let store = NotebookWorkspaceFileStore()
        let restored = try await store.load(at: url)
        #expect(restored.documentID == snapshot.documentID)
        #expect(restored.revision == snapshot.revision)
        #expect(restored.content.id == workspace.id)
        #expect(restored.content.pages.first?.id == page.id)
        #expect(restored.content.pages.first?.canvas.objects.isEmpty == true)

        var history = DocumentHistory(restoring: restored)
        let renamed = try restored.content.renaming(to: "Migrated study")
        let committed = try history.commit(renamed, basedOn: restored.revision)
        _ = try await store.save(committed, at: url,
            condition: .replace(documentID: restored.documentID, expectedRevision: restored.revision))
        let rewritten = try await store.load(at: url)
        let rewrittenData = try Data(contentsOf: url)
        let rewrittenEnvelope = try #require(JSONSerialization.jsonObject(with: rewrittenData) as? [String: Any])
        #expect(rewrittenEnvelope["version"] as? Int == NotebookWorkspaceArchive.currentVersion)
        #expect(rewritten.documentID == restored.documentID)
        #expect(rewritten.revision == committed.revision)
        #expect(rewritten.content.title == "Migrated study")
        #expect(rewritten.content.page(id: page.id)?.canvas.objects.isEmpty == true)
    }

    @Test func versionOneArchiveWithCanvasPreservesEarlierDevelopmentArchives() throws {
        let transform = try NotebookCanvasTransform(x: 5, y: 8, width: 90, height: 40)
        let object = NotebookCanvasObject(transform: transform, content: .text(NotebookTextContent(paragraphs: [
            NotebookTextParagraph(runs: [NotebookTextRun(text: "existing canvas")])
        ])))
        let page = try NotebookPage(title: "Canvas already present", canvas: NotebookCanvas(objects: [object]))
        let workspace = try NotebookWorkspace(title: "Pre-release archive", pages: [page])
        let currentArchive = try NotebookWorkspaceArchive.encode(workspace)
        var envelope = try #require(JSONSerialization.jsonObject(with: currentArchive) as? [String: Any])
        envelope["version"] = 1
        let legacyArchive = try JSONSerialization.data(withJSONObject: envelope)

        let restored = try NotebookWorkspaceArchive.decode(legacyArchive)
        #expect(restored == workspace)
    }

    @Test func snapshotArchivePreservesDocumentIdentityAndRevision() throws {
        let (workspace, _, _, _, _) = try fixture()
        let snapshot = DocumentSnapshot(
            documentID: DocumentID(), revision: DocumentRevision(rawValue: 7), content: workspace
        )
        let restored = try NotebookWorkspaceArchive.decodeSnapshot(NotebookWorkspaceArchive.encode(snapshot))
        #expect(restored.documentID == snapshot.documentID)
        #expect(restored.revision == snapshot.revision)
        #expect(restored.content == workspace)
        let history = DocumentHistory(restoring: restored)
        #expect(history.current.revision == snapshot.revision)
        #expect(history.canUndo == false)
    }

    @Test func fileStoreCreatesReloadsReplacesCopiesAndDeletesWithRevisionChecks() async throws {
        let page = try NotebookPage(title: "Start")
        let workspace = try NotebookWorkspace(title: "Stored", pages: [page])
        let original = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: workspace)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.notebook")
        let copyURL = directory.appendingPathComponent("copy.notebook")
        let store = NotebookWorkspaceFileStore()

        _ = try await store.save(original, at: sourceURL, condition: .createOnly)
        #expect(try await store.load(at: sourceURL) == original)

        let competingSnapshot = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: try NotebookWorkspace(title: "Competing create", pages: [])
        )
        do {
            try await store.save(competingSnapshot, at: sourceURL, condition: .createOnly)
            Issue.record("Expected create-only save to preserve an existing workspace.")
        } catch NotebookWorkspaceFileStoreError.destinationAlreadyExists {
            #expect(try await store.load(at: sourceURL) == original)
        } catch {
            Issue.record("Unexpected create-only collision error: \(error)")
        }

        let updatedWorkspace = try workspace.renamingPage(id: page.id, to: "Updated")
        let changedWithoutRevision = DocumentSnapshot(
            documentID: original.documentID, revision: .initial, content: updatedWorkspace
        )
        do {
            try await store.save(
                changedWithoutRevision, at: sourceURL,
                condition: .replace(documentID: original.documentID, expectedRevision: .initial)
            )
            Issue.record("Expected same-revision content mutation to be rejected.")
        } catch NotebookWorkspaceFileStoreError.staleRevision {
            // Content cannot change without an advanced Document revision.
        } catch {
            Issue.record("Unexpected same-revision save error: \(error)")
        }
        let updated = DocumentSnapshot(
            documentID: original.documentID, revision: DocumentRevision(rawValue: 1), content: updatedWorkspace
        )
        _ = try await store.save(
            updated, at: sourceURL,
            condition: .replace(documentID: original.documentID, expectedRevision: .initial)
        )
        do {
            try await store.save(
                original, at: sourceURL,
                condition: .replace(documentID: original.documentID, expectedRevision: .initial)
            )
            Issue.record("Expected stale revision rejection.")
        } catch NotebookWorkspaceFileStoreError.staleRevision {
            // Expected optimistic concurrency rejection.
        } catch {
            Issue.record("Unexpected replacement error: \(error)")
        }

        let copy = try await store.copy(from: sourceURL, to: copyURL)
        #expect(copy.documentID != updated.documentID)
        #expect(copy.revision == .initial)
        #expect(copy.content.id != updated.content.id)
        #expect(copy.content.pages == updated.content.pages)
        _ = try await store.delete(
            at: copyURL, expectingDocumentID: copy.documentID, expectedRevision: copy.revision
        )
        do {
            _ = try await store.load(at: copyURL)
            Issue.record("Expected deleted workspace to be missing.")
        } catch NotebookWorkspaceFileStoreError.sourceNotFound {
            // Expected after delete.
        } catch {
            Issue.record("Unexpected missing-file error: \(error)")
        }
    }

    @Test func workspaceFileStoreReopensMixedCanvasObjectsAndEmbeddedModule() async throws {
        let color = try NotebookCanvasColor(red: 0.2, green: 0.3, blue: 0.4)
        let style = try NotebookCanvasStrokeStyle(color: color, width: 3, opacity: 0.8, brush: .pen)
        let transform = try NotebookCanvasTransform(x: 35, y: 50, width: 240, height: 120,
                                                    rotationRadians: 0.35)
        let inkPoints = try [
            NotebookStrokePoint(x: 0.1, y: 0.2, timestamp: 1, pressure: 0.3),
            NotebookStrokePoint(x: 0.8, y: 0.9, timestamp: 2, pressure: 0.7),
        ]
        let ink = NotebookCanvasObject(transform: transform, content: .handwriting(
            try NotebookHandwritingContent(strokes: [try NotebookStyledStroke(points: inkPoints, style: style, order: 0)])))
        let formulaValue = try Formula(content: [.symbol("x")])
        let formula = NotebookCanvasObject(transform: transform, content: .formula(formulaValue))
        let text = NotebookCanvasObject(transform: transform, content: .text(NotebookTextContent(paragraphs: [
            NotebookTextParagraph(runs: [NotebookTextRun(text: "Quadratic", style: try NotebookTextStyle(pointSize: 18, color: color, bold: true))], listKind: .unordered),
        ])))
        let shape = NotebookCanvasObject(transform: transform, content: .shape(try NotebookShapeContent(
            kind: .circle,
            points: [try NotebookCanvasPoint(x: 0.5, y: 0.5), try NotebookCanvasPoint(x: 0.9, y: 0.5)],
            stroke: style,
            fill: try NotebookCanvasFillStyle(color: color, opacity: 0.2)
        )))
        let table = NotebookCanvasObject(transform: transform, content: .table(try NotebookTableContent(rows: [
            [NotebookTableCell(text: "x"), NotebookTableCell(formula: formulaValue)],
            [NotebookTableCell(text: "2"), NotebookTableCell(text: "4")],
        ])))
        let root = NotebookMindMapNode(text: "Quadratic", position: try NotebookCanvasPoint(x: 0, y: 0))
        let mindMap = NotebookCanvasObject(transform: transform, content: .mindMap(
            try NotebookMindMapContent(nodes: [root])))
        let mediaReference = try NotebookResourceReference(provider: "notebook.media", key: "image-key", version: "image-v1")
        let media = NotebookCanvasObject(transform: transform, content: .media(NotebookMediaResource(
            kind: .image, reference: mediaReference, access: .embedded,
            metadata: try NotebookMediaMetadata(originalWidth: 640, originalHeight: 480, mediaType: "image/png")
        )))
        let plane = try NotebookModuleInstance(moduleType: NotebookModuleTypeID(rawValue: "plane.plot"), moduleVersion: "1")
        let embeddedObject = NotebookCanvasObject(transform: transform, content: .embeddedCalculator(plane.id))
        let page = try NotebookPage(title: "Mixed content", moduleInstanceIDs: [plane.id], canvas: NotebookCanvas(
            objects: [ink, formula, text, shape, table, mindMap, media, embeddedObject]))
        let workspace = try NotebookWorkspace(title: "File reopen", pages: [page], moduleInstances: [plane])
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: DocumentRevision(rawValue: 4), content: workspace)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("mixed.notebook")
        let store = NotebookWorkspaceFileStore()
        _ = try await store.save(snapshot, at: url, condition: .createOnly)
        let restored = try await store.load(at: url)

        #expect(restored.documentID == snapshot.documentID)
        #expect(restored.revision == snapshot.revision)
        #expect(restored.content.id == workspace.id)
        #expect(restored.content.pages[0].canvas.objects.map(\.id) == [ink, formula, text, shape, table, mindMap, media, embeddedObject].map(\.id))
        #expect(restored.content.pages[0].canvas.objects.allSatisfy { $0.transform == transform })
        #expect(restored.content.moduleInstance(id: plane.id) == plane)
        #expect(restored.content.allResourceReferences == [mediaReference])
        guard case .handwriting(let restoredInk)? = restored.content.pages[0].canvas.object(id: ink.id)?.content,
              case .formula(let restoredFormula)? = restored.content.pages[0].canvas.object(id: formula.id)?.content,
              case .text(let restoredText)? = restored.content.pages[0].canvas.object(id: text.id)?.content,
              case .shape(let restoredShape)? = restored.content.pages[0].canvas.object(id: shape.id)?.content,
              case .table(let restoredTable)? = restored.content.pages[0].canvas.object(id: table.id)?.content,
              case .mindMap(let restoredMap)? = restored.content.pages[0].canvas.object(id: mindMap.id)?.content,
              case .media(let restoredMedia)? = restored.content.pages[0].canvas.object(id: media.id)?.content,
              case .embeddedCalculator(let restoredModuleID)? = restored.content.pages[0].canvas.object(id: embeddedObject.id)?.content else {
            Issue.record("Expected all canvas payloads to be restored by the actual file store")
            return
        }
        #expect(restoredInk.strokes.count == 1)
        #expect(restoredFormula.content == formulaValue.content)
        #expect(restoredText.paragraphs.first?.runs.first?.text == "Quadratic")
        #expect(restoredShape.kind == .circle)
        #expect(restoredTable.rowCount == 2 && restoredTable.columnCount == 2)
        #expect(restoredMap.nodes.map(\.id) == [root.id])
        #expect(restoredMedia.reference == mediaReference)
        #expect(restoredModuleID == plane.id)
    }

    @Test func whiteboardEditUndoRedoAndFileReopenPreserveCanvasContentAndSpace() async throws {
        let color = try NotebookCanvasColor(red: 0.15, green: 0.35, blue: 0.75)
        let style = try NotebookCanvasStrokeStyle(color: color, width: 2.5, opacity: 0.8, brush: .pen)
        let frame = try NotebookCanvasTransform(x: 20, y: 30, width: 180, height: 100, rotationRadians: 0.2)
        let targetStroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 0, y: 0, timestamp: 0, pressure: 0.1),
            NotebookStrokePoint(x: 10, y: 0, timestamp: 10, pressure: 0.9),
        ], style: style, order: 0)
        let retainedStroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 0, y: 3, timestamp: 11, pressure: 0.3),
            NotebookStrokePoint(x: 10, y: 3, timestamp: 12, pressure: 0.6),
        ], style: style, order: 1)
        let inkObject = NotebookCanvasObject(transform: frame, zIndex: 2, content: .handwriting(
            try NotebookHandwritingContent(strokes: [targetStroke, retainedStroke])))
        let formulaValue = try Formula(content: [.symbol("x")])
        let formulaObject = NotebookCanvasObject(transform: frame, zIndex: 3, content: .formula(formulaValue))
        let originalText = NotebookCanvasObject(transform: frame, zIndex: 4, content: .text(
            NotebookTextContent(paragraphs: [
                NotebookTextParagraph(runs: [NotebookTextRun(text: "Draft")])
            ])))
        let shapeObject = NotebookCanvasObject(transform: frame, zIndex: 1, content: .shape(
            try NotebookShapeContent(kind: .rectangle, points: [
                try NotebookCanvasPoint(x: 0, y: 0), try NotebookCanvasPoint(x: 1, y: 1),
            ], stroke: style)))
        let page = try NotebookPage(title: "Whiteboard", canvas: NotebookCanvas(
            objects: [inkObject, formulaObject, originalText, shapeObject]))
        let workspace = try NotebookWorkspace(title: "Math notes", pages: [page])
        var history = DocumentHistory(content: workspace)
        let original = history.current

        let changedText = try originalText.replacingText(NotebookTextContent(paragraphs: [
            NotebookTextParagraph(runs: [NotebookTextRun(text: "Revised note")])
        ])).moving(to: try NotebookCanvasTransform(x: 42, y: 56, width: 220, height: 90))
        let movedShape = shapeObject.moving(to: try NotebookCanvasTransform(
            x: -15, y: 70, width: 90, height: 60, rotationRadians: 0.5))
        let formulaEnd = try formulaValue.position(at: FormulaAddress(location: .sequenceGap(1)))
        let formulaEdit = try formulaValue.apply(.insert([.symbol("y")], at: formulaEnd))
        let editedFormulaPage = try page.replacingCanvasFormula(
            objectID: formulaObject.id, expectedBasis: formulaValue.basis, with: formulaEdit
        ).page
        let editedPage = try editedFormulaPage.replacingCanvasObjects([changedText, movedShape])
            .erasingStroke(objectID: inkObject.id, strokeID: targetStroke.id,
                centeredAt: try NotebookCanvasPoint(x: 5, y: 0), radius: 2)
        let candidate = try workspace.replacingPage(editedPage)
        let committed = try history.commit(candidate, basedOn: original.revision)

        let editedInkObject = try #require(editedPage.canvas.object(id: inkObject.id))
        guard case .handwriting(let editedInk) = editedInkObject.content else {
            Issue.record("Expected edited handwriting payload")
            return
        }
        #expect(editedInk.strokes.count == 3)
        #expect(editedInk.strokes[0].id == targetStroke.id)
        #expect(editedInk.strokes[1].id != targetStroke.id)
        #expect(editedInk.strokes[2] == retainedStroke)
        guard case .formula(let editedFormula)? = editedPage.canvas.object(id: formulaObject.id)?.content else {
            Issue.record("Expected Formula-owned canvas edit result")
            return
        }
        #expect(editedFormula.content == formulaEdit.formula.content)
        #expect(editedPage.canvas.object(id: originalText.id)?.transform == changedText.transform)
        #expect(editedPage.canvas.object(id: shapeObject.id)?.transform == movedShape.transform)
        guard case .text(let editedText)? = editedPage.canvas.object(id: originalText.id)?.content else {
            Issue.record("Expected edited text payload")
            return
        }
        #expect(editedText.paragraphs.first?.runs.first?.text == "Revised note")

        let undone = try history.undo(basedOn: committed.revision)
        #expect(undone.content == workspace)
        let redone = try history.redo(basedOn: undone.revision)
        #expect(redone.content == candidate)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("whiteboard.notebook")
        let store = NotebookWorkspaceFileStore()
        _ = try await store.save(history.current, at: url, condition: .createOnly)
        let restored = try await store.load(at: url)

        #expect(restored.documentID == history.current.documentID)
        #expect(restored.revision == history.current.revision)
        let restoredPage = try #require(restored.content.page(id: page.id))
        #expect(restoredPage.canvas.objects.map(\.id) == [inkObject.id, formulaObject.id, originalText.id, shapeObject.id])
        #expect(restoredPage.canvas.object(id: originalText.id)?.transform == changedText.transform)
        #expect(restoredPage.canvas.object(id: shapeObject.id)?.transform == movedShape.transform)
        guard case .handwriting(let reopenedInk)? = restoredPage.canvas.object(id: inkObject.id)?.content,
              case .formula(let reopenedFormula)? = restoredPage.canvas.object(id: formulaObject.id)?.content,
              case .text(let reopenedText)? = restoredPage.canvas.object(id: originalText.id)?.content,
              case .shape(let reopenedShape)? = restoredPage.canvas.object(id: shapeObject.id)?.content else {
            Issue.record("Expected edited whiteboard payloads after reopening the saved workspace")
            return
        }
        #expect(reopenedInk.strokes == editedInk.strokes)
        #expect(reopenedFormula.content == formulaEdit.formula.content)
        #expect(reopenedText.paragraphs.first?.runs.first?.text == "Revised note")
        #expect(reopenedShape.kind == .rectangle)
        #expect(reopenedShape.points == [try NotebookCanvasPoint(x: 0, y: 0), try NotebookCanvasPoint(x: 1, y: 1)])
    }

    @Test func multiPageCopyReorderDeleteAndReopenRetainIdentityAndSharedResources() async throws {
        let color = try NotebookCanvasColor(red: 0.2, green: 0.45, blue: 0.6)
        let style = try NotebookCanvasStrokeStyle(color: color, width: 3, opacity: 0.7, brush: .highlighter)
        let frame = try NotebookCanvasTransform(x: 14, y: 26, width: 200, height: 110, rotationRadians: 0.15)
        let groupID = UUID()
        let stroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 0.1, y: 0.2, timestamp: 1, pressure: 0.3),
            NotebookStrokePoint(x: 0.8, y: 0.7, timestamp: 2, pressure: 0.8),
        ], style: style, order: 0, groupID: UUID())
        let ink = NotebookCanvasObject(transform: frame, groupID: groupID,
            content: .handwriting(try NotebookHandwritingContent(strokes: [stroke])))
        let sharedImage = try NotebookResourceReference(provider: "notebook.media", key: "two-page-image", version: "v1")
        let media = NotebookCanvasObject(transform: frame, groupID: groupID, content: .media(NotebookMediaResource(
            kind: .image, reference: sharedImage, access: .embedded,
            metadata: try NotebookMediaMetadata(originalWidth: 640, originalHeight: 480, mediaType: "image/png")
        )))
        let firstPage = try NotebookPage(title: "Sketch", canvas: NotebookCanvas(objects: [ink, media]))
        let formulaValue = try Formula(content: [.symbol("f")])
        let formula = NotebookCanvasObject(transform: frame, content: .formula(formulaValue))
        let text = NotebookCanvasObject(transform: frame, content: .text(NotebookTextContent(paragraphs: [
            NotebookTextParagraph(runs: [NotebookTextRun(text: "Function notes")])
        ])))
        let secondPage = try NotebookPage(title: "Analysis", canvas: NotebookCanvas(objects: [formula, text]))
        let workspace = try NotebookWorkspace(title: "Two page study", pages: [firstPage, secondPage])
        var history = DocumentHistory(content: workspace)

        let copiedPageID = NotebookPageID()
        let copied = try workspace.copyingPage(id: firstPage.id, as: copiedPageID,
            title: "Sketch copy", moduleCopies: [:])
        let copiedObjects = try #require(copied.page(id: copiedPageID)?.canvas.objects)
        let copiedInk = try #require(copiedObjects.first(where: {
            if case .handwriting = $0.content { return true }
            return false
        }))
        let copiedMedia = try #require(copiedObjects.first(where: {
            if case .media = $0.content { return true }
            return false
        }))
        let reordered = try copied.movingPage(id: copiedPageID, to: 0)
        let deletion = try reordered.removingPageAndContents(id: firstPage.id)
        let candidate = deletion.workspace

        #expect(copied.pages.map(\.id) == [firstPage.id, copiedPageID, secondPage.id])
        #expect(copiedInk.id != ink.id && copiedMedia.id != media.id)
        #expect(copiedInk.transform == ink.transform && copiedMedia.transform == media.transform)
        #expect(copiedInk.groupID == copiedMedia.groupID && copiedInk.groupID != groupID)
        guard case .handwriting(let copiedInkContent) = copiedInk.content,
              case .handwriting(let originalInkContent) = ink.content,
              case .media(let copiedMediaContent) = copiedMedia.content else {
            Issue.record("Expected copied page handwriting and media")
            return
        }
        #expect(copiedInkContent.strokes.first?.id != originalInkContent.strokes.first?.id)
        #expect(copiedMediaContent.reference == sharedImage)
        #expect(reordered.pages.map(\.id) == [copiedPageID, firstPage.id, secondPage.id])
        #expect(deletion.removedCanvasObjectIDs == [ink.id, media.id])
        #expect(deletion.unreferencedResourceCandidates.isEmpty)
        #expect(candidate.pages.map(\.id) == [copiedPageID, secondPage.id])

        let committed = try history.commit(candidate, basedOn: history.current.revision)
        let undone = try history.undo(basedOn: committed.revision)
        #expect(undone.content == workspace)
        let redone = try history.redo(basedOn: undone.revision)
        #expect(redone.content == candidate)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("two-page-study.notebook")
        let store = NotebookWorkspaceFileStore()
        _ = try await store.save(history.current, at: url, condition: .createOnly)
        let restored = try await store.load(at: url)
        #expect(restored.documentID == history.current.documentID)
        #expect(restored.revision == history.current.revision)
        #expect(restored.content.pages.map(\.id) == [copiedPageID, secondPage.id])
        #expect(restored.content.page(id: firstPage.id) == nil)
        #expect(restored.content.allResourceReferences == [sharedImage])

        let restoredCopy = try #require(restored.content.page(id: copiedPageID))
        let restoredAnalysis = try #require(restored.content.page(id: secondPage.id))
        #expect(restoredCopy.canvas.objects.map(\.id) == [copiedInk.id, copiedMedia.id])
        #expect(restoredCopy.canvas.objects.allSatisfy { $0.transform == frame })
        guard case .media(let restoredMedia)? = restoredCopy.canvas.object(id: copiedMedia.id)?.content,
              case .formula(let restoredFormula)? = restoredAnalysis.canvas.object(id: formula.id)?.content,
              case .text(let restoredText)? = restoredAnalysis.canvas.object(id: text.id)?.content else {
            Issue.record("Expected copied media and second-page formula/text to reopen")
            return
        }
        #expect(restoredMedia.reference == sharedImage)
        #expect(restoredFormula.content == formulaValue.content)
        #expect(restoredText.paragraphs.first?.runs.first?.text == "Function notes")
    }

    @Test func exactSnapshotReplacementRejectsContentChangedAtTheSameRevision() async throws {
        let page = try NotebookPage(title: "Original")
        let originalWorkspace = try NotebookWorkspace(title: "Stored", pages: [page])
        let original = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial, content: originalWorkspace
        )
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("workspace.notebook")
        let store = NotebookWorkspaceFileStore()
        _ = try await store.save(original, at: url, condition: .createOnly)

        let external = DocumentSnapshot(
            documentID: original.documentID,
            revision: original.revision,
            content: try originalWorkspace.renaming(to: "Untracked external change")
        )
        try NotebookWorkspaceArchive.encode(external).write(to: url, options: .atomic)
        let candidate = DocumentSnapshot(
            documentID: original.documentID,
            revision: DocumentRevision(rawValue: 1),
            content: try originalWorkspace.renaming(to: "Candidate")
        )

        do {
            _ = try await store.save(
                candidate,
                at: url,
                condition: .replaceExact(expectedSnapshot: original)
            )
            Issue.record("Expected the exact-snapshot precondition to reject changed content.")
        } catch NotebookWorkspaceFileStoreError.staleRevision {
            #expect(try await store.load(at: url) == external)
        } catch {
            Issue.record("Unexpected exact-snapshot replacement error: \(error)")
        }
    }

    @Test func independentFileStoreActorsSerializeExactSnapshotCompareAndReplace() async throws {
        let page = try NotebookPage(title: "Base")
        let baseWorkspace = try NotebookWorkspace(title: "Conflict", pages: [page])
        let base = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: baseWorkspace)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("workspace.notebook")
        let firstStore = NotebookWorkspaceFileStore()
        let secondStore = NotebookWorkspaceFileStore()
        _ = try await firstStore.save(base, at: url, condition: .createOnly)

        let firstCandidate = DocumentSnapshot(
            documentID: base.documentID,
            revision: DocumentRevision(rawValue: 1),
            content: try baseWorkspace.renaming(to: "First writer")
        )
        let secondCandidate = DocumentSnapshot(
            documentID: base.documentID,
            revision: DocumentRevision(rawValue: 1),
            content: try baseWorkspace.renaming(to: "Second writer")
        )
        let firstTask = Task {
            do {
                _ = try await firstStore.save(firstCandidate, at: url, condition: .replaceExact(expectedSnapshot: base))
                return "saved"
            } catch NotebookWorkspaceFileStoreError.staleRevision {
                return "stale"
            } catch {
                return "unexpected: \(error)"
            }
        }
        let secondTask = Task {
            do {
                _ = try await secondStore.save(secondCandidate, at: url, condition: .replaceExact(expectedSnapshot: base))
                return "saved"
            } catch NotebookWorkspaceFileStoreError.staleRevision {
                return "stale"
            } catch {
                return "unexpected: \(error)"
            }
        }

        let outcomes = await [firstTask.value, secondTask.value]
        #expect(outcomes.sorted() == ["saved", "stale"])
        let finalSnapshot = try await firstStore.load(at: url)
        #expect(finalSnapshot == firstCandidate || finalSnapshot == secondCandidate)
    }

    #if os(macOS)
    @Test func workspaceSidecarLockBlocksASeparateProcessUntilReleased() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let lockURL = directory.appendingPathComponent(".workspace.notebook.notebook-lock")
        let result = lockURL.withUnsafeFileSystemRepresentation { path in
            notebook_test_flock_cross_process(path!)
        }
        #expect(result == 0)
    }
    #endif

    @Test func hostDocumentHistoryCommitsUndoRedoAndRejectsStaleRevision() throws {
        let (workspace, pageA, _, _, _) = try fixture()
        var history = DocumentHistory(content: workspace)
        let initial = history.current
        let changed = try workspace.renamingPage(id: pageA, to: "New")
        let committed = try history.commit(changed, basedOn: initial.revision)
        #expect(history.canUndo)
        #expect(throws: DocumentHistoryError.staleRevision(expected: initial.revision, actual: committed.revision)) {
            try history.commit(workspace, basedOn: initial.revision)
        }
        let undone = try history.undo(basedOn: committed.revision)
        #expect(undone.content == workspace)
        let redone = try history.redo(basedOn: undone.revision)
        #expect(redone.content == changed)
    }

    @Test func authorSessionPreviewsNotebookCandidateAndCommitsOnlyOnExplicitRequest() async throws {
        let (workspace, pageA, _, _, _) = try fixture()
        let runtime = DocumentAuthoringRuntime(content: workspace)
        let edit = try await runtime.beginEdit()
        let candidate = try workspace.renamingPage(id: pageA, to: "Draft title")
        let publication = try await runtime.preview(candidate, session: edit) { base, proposed in
            guard base.content.id == proposed.id,
                  proposed.page(id: pageA) != nil else {
                throw NotebookWorkspaceError.pageNotFound(pageA)
            }
        }
        guard case .accepted(let basis) = publication else {
            Issue.record("Expected a validated Notebook workspace candidate.")
            return
        }

        #expect(try await runtime.currentSnapshot().content == workspace)
        let preview = try await runtime.capturePreview(session: edit, candidate: basis)
        #expect(preview.content == candidate)
        let committed = try await runtime.commit(session: edit, candidate: basis)
        #expect(committed.content == candidate)
        #expect(committed.revision.rawValue == 1)
        #expect(try await runtime.undo().content == workspace)
        #expect(try await runtime.redo().content == candidate)
    }

    @Test func unregisteredModuleHasExplicitUnavailableState() async throws {
        let (workspace, _, _, first, _) = try fixture()
        let instance = try #require(workspace.moduleInstance(id: first))
        let catalog = try NotebookModuleCatalog(adapters: [])
        #expect(try catalog.validate(instance) == [
            NotebookModuleDiagnostic(code: "provider_not_registered", message: instance.moduleType.rawValue)
        ])
        let result = await catalog.load(instance, resolvedReferences: [])
        #expect(result == .unavailable(.providerNotRegistered))
        let events = catalog.observe(instanceID: first, moduleType: instance.moduleType)
        var received: [NotebookModuleStateEvent] = []
        for await event in events { received.append(event) }
        #expect(received.last?.state == .unavailable(.providerNotRegistered))
    }

    @Test func unsupportedModuleVersionRestoresAsUnavailableWithoutChangingSavedValue() async throws {
        let moduleType = NotebookModuleTypeID(rawValue: "fixture.versioned")
        let adapter = try FixtureModuleAdapter(typeID: moduleType)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let instance = try NotebookModuleInstance(
            id: NotebookModuleInstanceID(), moduleType: moduleType, moduleVersion: "future-2",
            configuration: .empty, displayConfiguration: .empty
        )

        #expect(await catalog.load(instance, resolvedReferences: []) ==
            .unavailable(.unsupportedModuleVersion("future-2")))
        #expect(instance.moduleVersion == "future-2")
    }

    @Test func registeredAdapterCreatesAndLoadsItsModuleType() async throws {
        let moduleType = NotebookModuleTypeID(rawValue: "fixture.module")
        let adapter = try FixtureModuleAdapter(typeID: moduleType)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        #expect(catalog.descriptor(for: moduleType)?.displayName == "Fixture")
        let instance = try catalog.makeInstance(of: moduleType)
        #expect(instance.moduleType == moduleType)
        #expect(await catalog.load(instance, resolvedReferences: []) == .loaded)
        var events: [NotebookModuleStateEvent] = []
        for await event in catalog.observe(instanceID: instance.id, moduleType: moduleType) {
            events.append(event)
        }
        #expect(events.map(\.instanceID) == [instance.id, instance.id])
        #expect(events.map(\.state) == [.loading, .loaded])
    }

    @Test func pageModuleLifecycleRestoresInPageOrderAndReportsUnavailableAndIgnoredRelease() async throws {
        let availableType = NotebookModuleTypeID(rawValue: "fixture.page-available")
        let unavailableType = NotebookModuleTypeID(rawValue: "fixture.page-unavailable")
        let available = try NotebookModuleInstance(moduleType: availableType, moduleVersion: "1")
        let unavailable = try NotebookModuleInstance(moduleType: unavailableType, moduleVersion: "1")
        let page = try NotebookPage(
            title: "Modules",
            moduleInstanceIDs: [available.id, unavailable.id]
        )
        let workspace = try NotebookWorkspace(
            title: "Page lifecycle",
            pages: [page],
            moduleInstances: [available, unavailable]
        )
        let catalog = try NotebookModuleCatalog(adapters: [FixtureModuleAdapter(typeID: availableType)])

        let loaded = try await catalog.loadModules(onPage: page.id, in: workspace) { _ in
            NotebookModuleReferenceResolutionSet()
        }
        #expect(loaded.outcomes == [
            NotebookModulePageLoadOutcome(instanceID: available.id, result: .loaded),
            NotebookModulePageLoadOutcome(
                instanceID: unavailable.id,
                result: .unavailable(.providerNotRegistered)
            ),
        ])

        let released = try await catalog.releaseModules(onPage: page.id, in: workspace)
        #expect(released.outcomes == [
            NotebookModulePageReleaseOutcome(instanceID: available.id, disposition: .delegated),
            NotebookModulePageReleaseOutcome(
                instanceID: unavailable.id,
                disposition: .ignored(.providerNotRegistered)
            ),
        ])

        let missingPage = NotebookPageID()
        do {
            _ = try await catalog.loadModules(onPage: missingPage, in: workspace) { _ in
                NotebookModuleReferenceResolutionSet()
            }
            Issue.record("Expected loading a missing page to fail.")
        } catch let error as NotebookWorkspaceError {
            #expect(error == .pageNotFound(missingPage))
        } catch {
            Issue.record("Unexpected missing-page error: \(error)")
        }
    }

    @Test func pageTransitionUsesExplicitRetentionPolicyAndPreservesPreviousSessionsOnCancellation() async throws {
        let previousType = NotebookModuleTypeID(rawValue: "fixture.transition-previous")
        let targetType = NotebookModuleTypeID(rawValue: "fixture.transition-unregistered")
        let previousProbe = FixtureLoadProbe()
        let previousAdapter = try FixtureModuleAdapter(typeID: previousType, loadProbe: previousProbe)
        let previousInstance = try NotebookModuleInstance(moduleType: previousType, moduleVersion: "1")
        let targetInstance = try NotebookModuleInstance(moduleType: targetType, moduleVersion: "1")
        let previousPage = try NotebookPage(title: "Previous", moduleInstanceIDs: [previousInstance.id])
        let targetPage = try NotebookPage(title: "Target", moduleInstanceIDs: [targetInstance.id])
        let workspace = try NotebookWorkspace(
            title: "Transition",
            pages: [previousPage, targetPage],
            moduleInstances: [previousInstance, targetInstance]
        )
        let catalog = try NotebookModuleCatalog(adapters: [previousAdapter])

        let retained = try await catalog.transitionPage(
            from: previousPage.id,
            to: targetPage.id,
            in: workspace,
            retention: .keepPreviousLoaded
        ) { _ in
            NotebookModuleReferenceResolutionSet()
        }
        #expect(retained.targetPageLoad.outcomes == [
            NotebookModulePageLoadOutcome(
                instanceID: targetInstance.id,
                result: .unavailable(.providerNotRegistered)
            ),
        ])
        #expect(retained.previousPageRelease == nil)
        #expect(await previousProbe.wasReleased == false)

        let releasedAfterAttempt = try await catalog.transitionPage(
            from: previousPage.id,
            to: targetPage.id,
            in: workspace,
            retention: .releasePreviousAfterLoadAttempt
        ) { _ in
            NotebookModuleReferenceResolutionSet()
        }
        #expect(releasedAfterAttempt.previousPageRelease?.outcomes == [
            NotebookModulePageReleaseOutcome(instanceID: previousInstance.id, disposition: .delegated),
        ])
        #expect(await previousProbe.wasReleased)

        let cancellationProbe = FixtureLoadProbe()
        let cancellationCatalog = try NotebookModuleCatalog(adapters: [
            FixtureModuleAdapter(typeID: previousType, loadProbe: cancellationProbe),
        ])
        let gate = FixtureResolutionGate()
        let cancelledTask = Task {
            try await cancellationCatalog.transitionPage(
                from: previousPage.id,
                to: targetPage.id,
                in: workspace,
                retention: .releasePreviousAfterLoadAttempt,
                resolving: { _ in await gate.resolve() }
            )
        }
        await gate.waitUntilStarted()
        cancelledTask.cancel()
        await gate.resume(with: NotebookModuleReferenceResolutionSet())
        let cancelled = try await cancelledTask.value
        #expect(cancelled.targetPageLoad.outcomes == [
            NotebookModulePageLoadOutcome(instanceID: targetInstance.id, result: .cancelled),
        ])
        #expect(cancelled.previousPageRelease == nil)
        #expect(await cancellationProbe.wasReleased == false)
    }

    @Test(arguments: [0, 1, 2])
    func cancelledPageTransitionRollsBackOnlyExclusiveTargetLoads(mode: Int) async throws {
        let previousType = NotebookModuleTypeID(rawValue: "fixture.rollback.previous")
        let availableType = NotebookModuleTypeID(rawValue: "fixture.rollback.available")
        let retainedType = NotebookModuleTypeID(rawValue: "fixture.rollback.no-release")
        let waitingType = NotebookModuleTypeID(rawValue: "fixture.rollback.waiting")
        let previous = try NotebookModuleInstance(moduleType: previousType, moduleVersion: "1")
        let available = try NotebookModuleInstance(moduleType: availableType, moduleVersion: "1")
        let retained = try NotebookModuleInstance(moduleType: retainedType, moduleVersion: "1")
        let waiting = try NotebookModuleInstance(moduleType: waitingType, moduleVersion: "1")
        let source = try NotebookPage(title: "Source", moduleInstanceIDs: [previous.id])
        let target = try NotebookPage(title: "Target", moduleInstanceIDs: [available.id, retained.id, waiting.id])
        let workspace = try NotebookWorkspace(title: "Transition", pages: [source, target],
                                             moduleInstances: [previous, available, retained, waiting])
        let recorder = FixtureTransitionReleaseRecorder()
        let track: @Sendable (NotebookModuleInstanceID) async -> Void = { id in
            await recorder.record(id, inCancelledTask: Task.isCancelled)
        }
        let catalog = try NotebookModuleCatalog(adapters: [
            FixtureModuleAdapter(typeID: previousType, onRelease: track),
            FixtureModuleAdapter(typeID: availableType, onRelease: track),
            FixtureModuleAdapter(typeID: retainedType, supportsOnDemandRelease: false, onRelease: track),
            FixtureModuleAdapter(typeID: waitingType, onRelease: track),
        ])
        let gate = FixtureResolutionGate()
        let task = Task {
            try await catalog.transitionPage(
                from: mode == 2 ? target.id : source.id, to: target.id, in: workspace,
                retention: .releasePreviousAfterLoadAttempt,
                targetCancellation: mode == 0 ? .keepTargetSessions : .releaseLoadedTargetIfCancelled
            ) { instance in
                if instance.id == waiting.id { return await gate.resolve() }
                return NotebookModuleReferenceResolutionSet()
            }
        }
        await gate.waitUntilStarted()
        task.cancel()
        await gate.resume(with: NotebookModuleReferenceResolutionSet())
        let result = try await task.value
        #expect(result.targetPageLoad.outcomes.map(\.result) == [.loaded, .loaded, .cancelled])
        #expect(result.previousPageRelease == nil)
        let releases = await recorder.records
        if mode == 1 {
            #expect(result.cancelledTargetCleanup?.pageID == target.id)
            #expect(result.cancelledTargetCleanup?.outcomes == [
                .init(instanceID: available.id, disposition: .delegated),
                .init(instanceID: retained.id, disposition: .ignored(.capabilityNotSupported)),
            ])
            #expect(releases.map(\.id) == [available.id])
            #expect(releases.allSatisfy { !$0.inCancelledTask })
        } else {
            #expect(result.cancelledTargetCleanup == nil)
            #expect(releases.isEmpty)
        }
    }

    @Test func cancelledLoadReleasesLateAdapterResult() async throws {
        let moduleType = NotebookModuleTypeID(rawValue: "fixture.cancellable")
        let probe = FixtureLoadProbe()
        let recorder = FixtureTransitionReleaseRecorder()
        let adapter = try FixtureModuleAdapter(typeID: moduleType, loadProbe: probe, onRelease: { id in
            await recorder.record(id, inCancelledTask: Task.isCancelled)
        })
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let instance = try catalog.makeInstance(of: moduleType)

        let loadTask = Task { await catalog.load(instance, resolvedReferences: []) }
        await probe.waitUntilLoadStarts()
        loadTask.cancel()

        #expect(await loadTask.value == .cancelled)
        #expect(await probe.wasReleased)
        let releases = await recorder.records
        #expect(releases.map(\.id) == [instance.id])
        #expect(releases.allSatisfy { !$0.inCancelledTask })
    }

    @Test func independentCopyMustBeProducedByOwningAdapter() throws {
        let moduleType = NotebookModuleTypeID(rawValue: "fixture.copyable")
        let adapter = try FixtureModuleAdapter(
            typeID: moduleType,
            supportsIndependentCopy: true,
            producesFreshIndependentCopyReferences: true
        )
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let sourceID = EntityID()
        let sourceReference = try NotebookObjectReference(entityID: sourceID, role: "function")
        let sourceResource = try NotebookResourceReference(provider: "fixture", key: "independent", version: "1")
        let original = try NotebookModuleInstance(
            moduleType: moduleType,
            moduleVersion: "1",
            objectReferences: [sourceReference],
            resources: [sourceResource]
        )
        let copyID = NotebookModuleInstanceID()
        let candidate = try catalog.prepareIndependentCopy(of: original, as: copyID)
        #expect(candidate.instance.id == copyID)
        #expect(candidate.instance.moduleType == original.moduleType)
        #expect(candidate.instance.objectReferences.count == 1)
        #expect(candidate.objectReferenceMap[sourceID] == candidate.instance.objectReferences[0].entityID)
        #expect(candidate.objectReferenceMap[sourceID] != sourceID)
        #expect(candidate.instance.resources.count == 1)
        #expect(candidate.resourceReferenceMap[sourceResource] == candidate.instance.resources[0])
        #expect(candidate.resourceReferenceMap[sourceResource] != sourceResource)
        #expect(throws: NotebookModuleCatalogError.invalidIndependentCopy) {
            try catalog.prepareIndependentCopy(of: original, as: original.id)
        }

        let aliasingAdapter = try FixtureModuleAdapter(
            typeID: moduleType,
            supportsIndependentCopy: true,
            aliasesIndependentCopyReferences: true
        )
        let aliasingCatalog = try NotebookModuleCatalog(adapters: [aliasingAdapter])
        #expect(throws: NotebookModuleCatalogError.invalidIndependentCopy) {
            try aliasingCatalog.prepareIndependentCopy(of: original, as: NotebookModuleInstanceID())
        }
    }

    @Test func sharedReferenceCopyRequiresCapabilityAndPreservesReferenceIdentity() throws {
        let moduleType = NotebookModuleTypeID(rawValue: "fixture.shared-copy")
        let adapter = try FixtureModuleAdapter(typeID: moduleType, supportsSharedReferenceCopy: true)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let objectID = EntityID()
        let objectReference = try NotebookObjectReference(entityID: objectID, role: "function")
        let resource = try NotebookResourceReference(provider: "fixture", key: "shared", version: "v1")
        let configuration = try NotebookModuleConfiguration(schemaVersion: 1, jsonPayload: Data(#"{"mode":"wave"}"#.utf8))
        let displayConfiguration = try NotebookModuleConfiguration(schemaVersion: 1, jsonPayload: Data(#"{"height":240}"#.utf8))
        let layout = try NotebookLayoutMetadata(x: 1, y: 2, width: 320, height: 240, zIndex: 3)
        let original = try NotebookModuleInstance(
            moduleType: moduleType,
            moduleVersion: "1",
            configuration: configuration,
            displayConfiguration: displayConfiguration,
            objectReferences: [objectReference],
            resources: [resource],
            layout: layout
        )
        let copyID = NotebookModuleInstanceID()

        let sharedCopy = try catalog.prepareSharedReferenceCopy(of: original, as: copyID)

        #expect(sharedCopy.id == copyID)
        #expect(sharedCopy.id != original.id)
        #expect(sharedCopy.moduleType == original.moduleType)
        #expect(sharedCopy.moduleVersion == original.moduleVersion)
        #expect(sharedCopy.configuration == original.configuration)
        #expect(sharedCopy.displayConfiguration == original.displayConfiguration)
        #expect(sharedCopy.objectReferences == original.objectReferences)
        #expect(sharedCopy.resources == original.resources)
        #expect(sharedCopy.layout == original.layout)
        #expect(throws: NotebookModuleCatalogError.invalidSharedReferenceCopy) {
            try catalog.prepareSharedReferenceCopy(of: original, as: original.id)
        }

        let unsupportedType = NotebookModuleTypeID(rawValue: "fixture.no-shared-copy")
        let unsupportedCatalog = try NotebookModuleCatalog(adapters: [FixtureModuleAdapter(typeID: unsupportedType)])
        let unsupportedInstance = try unsupportedCatalog.makeInstance(of: unsupportedType)
        #expect(throws: NotebookModuleCatalogError.sharedReferenceCopyUnsupported(unsupportedType)) {
            try unsupportedCatalog.prepareSharedReferenceCopy(of: unsupportedInstance)
        }

        let invalidAdapter = try FixtureModuleAdapter(
            typeID: moduleType,
            supportsSharedReferenceCopy: true,
            validationDiagnostics: [NotebookModuleDiagnostic(code: "invalid", message: "fixture")]
        )
        let invalidCatalog = try NotebookModuleCatalog(adapters: [invalidAdapter])
        #expect(throws: NotebookModuleCatalogError.invalidSharedReferenceCopy) {
            try invalidCatalog.prepareSharedReferenceCopy(of: original)
        }

        let staleVersionInstance = try NotebookModuleInstance(
            id: original.id,
            moduleType: moduleType,
            moduleVersion: "0",
            configuration: original.configuration,
            displayConfiguration: original.displayConfiguration,
            objectReferences: original.objectReferences,
            resources: original.resources,
            layout: original.layout
        )
        #expect(throws: NotebookModuleCatalogError.invalidSharedReferenceCopy) {
            try catalog.prepareSharedReferenceCopy(of: staleVersionInstance)
        }
    }

    @Test func adapterWithoutRestoreCapabilityCannotLoadSavedInstance() async throws {
        let moduleType = NotebookModuleTypeID(rawValue: "fixture.create-only")
        let adapter = try FixtureModuleAdapter(typeID: moduleType, supportsRestore: false)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let instance = try catalog.makeInstance(of: moduleType)
        #expect(await catalog.load(instance, resolvedReferences: []) == .unavailable(.capabilityNotSupported(.restore)))
    }

    @Test func moduleLoadRequiresCompleteResourceResolutionBeforeAdapterLoad() async throws {
        let moduleType = NotebookModuleTypeID(rawValue: "fixture.resources")
        let adapter = try FixtureModuleAdapter(typeID: moduleType)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let resource = try NotebookResourceReference(provider: "fixture", key: "sample-1", version: "1")
        let resolvedResource = NotebookResolvedResourceReference(reference: resource, resolution: .resolved)
        let instance = try NotebookModuleInstance(
            moduleType: moduleType, moduleVersion: "1", resources: [resource]
        )

        #expect(await catalog.load(instance, resolvedReferences: []) == .unavailable(.resourceResolutionSetMismatch))
        #expect(await catalog.load(
            instance,
            resolvedReferences: [],
            resolvedResources: [resolvedResource, resolvedResource]
        ) == .unavailable(.resourceResolutionSetMismatch))
        let extraResource = try NotebookResourceReference(provider: "fixture", key: "extra")
        #expect(await catalog.load(
            instance,
            resolvedReferences: [],
            resolvedResources: [
                resolvedResource,
                NotebookResolvedResourceReference(reference: extraResource, resolution: .resolved)
            ]
        ) == .unavailable(.resourceResolutionSetMismatch))
        #expect(await catalog.load(
            instance,
            resolvedReferences: [],
            resolvedResources: [NotebookResolvedResourceReference(reference: resource, resolution: .missing)]
        ) == .unavailable(.requiredResourceMissing(resource)))
        #expect(await catalog.load(
            instance,
            resolvedReferences: [],
            resolvedResources: [NotebookResolvedResourceReference(reference: resource, resolution: .unknown)]
        ) == .unavailable(.requiredResourceResolutionUnknown(resource)))
        #expect(await catalog.load(
            instance,
            resolvedReferences: [],
            resolvedResources: [resolvedResource]
        ) == .loaded)
    }

    @Test func moduleLoadMakesObjectReferenceResolutionOutcomesExplicit() async throws {
        let moduleType = NotebookModuleTypeID(rawValue: "fixture.objects")
        let catalog = try NotebookModuleCatalog(adapters: [FixtureModuleAdapter(typeID: moduleType)])
        let objectID = EntityID()
        let reference = try NotebookObjectReference(entityID: objectID, role: "function")
        let instance = try NotebookModuleInstance(
            moduleType: moduleType,
            moduleVersion: "1",
            objectReferences: [reference]
        )

        #expect(await catalog.load(instance, resolvedReferences: []) == .unavailable(.resolutionSetMismatch))
        let resolvedObject = NotebookResolvedObjectReference(
            reference: reference, resolution: .resolved(actualRole: "function")
        )
        #expect(await catalog.load(
            instance,
            resolvedReferences: [resolvedObject, resolvedObject]
        ) == .unavailable(.resolutionSetMismatch))
        let extraReference = try NotebookObjectReference(entityID: EntityID(), role: "function")
        #expect(await catalog.load(
            instance,
            resolvedReferences: [
                resolvedObject,
                NotebookResolvedObjectReference(reference: extraReference, resolution: .resolved(actualRole: "function"))
            ]
        ) == .unavailable(.resolutionSetMismatch))
        #expect(await catalog.load(
            instance,
            resolvedReferences: [
                NotebookResolvedObjectReference(reference: reference, resolution: .missing)
            ]
        ) == .unavailable(.requiredObjectMissing(objectID)))
        #expect(await catalog.load(
            instance,
            resolvedReferences: [
                NotebookResolvedObjectReference(reference: reference, resolution: .roleMismatch(actualRole: "curve"))
            ]
        ) == .unavailable(.requiredObjectRoleMismatch(objectID, actualRole: "curve")))
        #expect(await catalog.load(
            instance,
            resolvedReferences: [
                NotebookResolvedObjectReference(reference: reference, resolution: .unknown)
            ]
        ) == .unavailable(.requiredObjectResolutionUnknown(objectID)))
        #expect(await catalog.load(
            instance,
            resolvedReferences: [
                NotebookResolvedObjectReference(reference: reference, resolution: .resolved(actualRole: "function"))
            ]
        ) == .loaded)
        #expect(await catalog.load(
            instance,
            resolvedReferences: [
                NotebookResolvedObjectReference(reference: reference, resolution: .resolved(actualRole: "region"))
            ]
        ) == .unavailable(.requiredObjectRoleMismatch(objectID, actualRole: "region")))
    }
}

private struct FixtureModuleAdapter: NotebookModuleAdapter {
    let descriptor: NotebookModuleDescriptor
    let loadProbe: FixtureLoadProbe?
    let onRelease: (@Sendable (NotebookModuleInstanceID) async -> Void)?
    let validationDiagnostics: [NotebookModuleDiagnostic]
    let aliasesIndependentCopyReferences: Bool
    let producesFreshIndependentCopyReferences: Bool

    init(
        typeID: NotebookModuleTypeID,
        supportsIndependentCopy: Bool = false,
        supportsSharedReferenceCopy: Bool = false,
        supportsDependencies: Bool = false,
        supportsRestore: Bool = true,
        supportsOnDemandRelease: Bool = true,
        loadProbe: FixtureLoadProbe? = nil,
        onRelease: (@Sendable (NotebookModuleInstanceID) async -> Void)? = nil,
        validationDiagnostics: [NotebookModuleDiagnostic] = [],
        aliasesIndependentCopyReferences: Bool = false,
        producesFreshIndependentCopyReferences: Bool = false
    ) throws {
        self.loadProbe = loadProbe
        self.onRelease = onRelease
        self.validationDiagnostics = validationDiagnostics
        self.aliasesIndependentCopyReferences = aliasesIndependentCopyReferences
        self.producesFreshIndependentCopyReferences = producesFreshIndependentCopyReferences
        descriptor = try NotebookModuleDescriptor(
            typeID: typeID,
            displayName: "Fixture",
            currentVersion: "1",
            supportedModuleVersions: ["1"],
            currentConfigurationSchemaVersion: 1,
            supportedConfigurationSchemaVersions: [1],
            capabilities: Self.capabilities(
                supportsIndependentCopy: supportsIndependentCopy,
                supportsSharedReferenceCopy: supportsSharedReferenceCopy,
                supportsDependencies: supportsDependencies,
                supportsRestore: supportsRestore,
                supportsOnDemandRelease: supportsOnDemandRelease
            )
        )
    }

    private static func capabilities(
        supportsIndependentCopy: Bool,
        supportsSharedReferenceCopy: Bool,
        supportsDependencies: Bool,
        supportsRestore: Bool,
        supportsOnDemandRelease: Bool
    ) -> Set<NotebookModuleCapability> {
        var result: Set<NotebookModuleCapability> = [.create, .stateEvents]
        if supportsOnDemandRelease { result.insert(.onDemandRelease) }
        if supportsRestore { result.insert(.restore) }
        if supportsIndependentCopy { result.insert(.independentCopy) }
        if supportsSharedReferenceCopy { result.insert(.sharedReferenceCopy) }
        if supportsDependencies { result.insert(.dependencies) }
        return result
    }

    func makeInstance(
        id: NotebookModuleInstanceID,
        configuration: NotebookModuleConfiguration,
        displayConfiguration: NotebookModuleConfiguration
    ) throws -> NotebookModuleInstance {
        try NotebookModuleInstance(
            id: id,
            moduleType: descriptor.typeID,
            moduleVersion: descriptor.currentVersion,
            configuration: configuration,
            displayConfiguration: displayConfiguration
        )
    }

    func validate(_ instance: NotebookModuleInstance) -> [NotebookModuleDiagnostic] { validationDiagnostics }

    func load(
        _ instance: NotebookModuleInstance,
        resolvedReferences: [NotebookResolvedObjectReference],
        resolvedResources: [NotebookResolvedResourceReference]
    ) async -> NotebookModuleLoadResult {
        guard let loadProbe else { return .loaded }
        return await loadProbe.loadIgnoringCancellation()
    }

    func release(instanceID: NotebookModuleInstanceID) async {
        await loadProbe?.markReleased()
        await onRelease?(instanceID)
    }

    func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: NotebookModuleStateEvent.self)
        continuation.yield(NotebookModuleStateEvent(instanceID: instanceID, state: .loading))
        continuation.yield(NotebookModuleStateEvent(instanceID: instanceID, state: .loaded))
        continuation.finish()
        return stream
    }

    func prepareIndependentCopy(
        _ instance: NotebookModuleInstance,
        as newID: NotebookModuleInstanceID
    ) throws -> NotebookIndependentCopyCandidate {
        let objectMap: [EntityID: EntityID]
        let copiedObjectReferences: [NotebookObjectReference]
        let resourceMap: [NotebookResourceReference: NotebookResourceReference]
        let copiedResources: [NotebookResourceReference]
        if aliasesIndependentCopyReferences {
            objectMap = Dictionary(uniqueKeysWithValues: instance.objectReferences.map { ($0.entityID, $0.entityID) })
            copiedObjectReferences = instance.objectReferences
            resourceMap = Dictionary(uniqueKeysWithValues: instance.resources.map { ($0, $0) })
            copiedResources = instance.resources
        } else if producesFreshIndependentCopyReferences {
            let objectPairs = try instance.objectReferences.map { reference in
                let newEntityID = EntityID()
                return (
                    reference.entityID,
                    newEntityID,
                    try NotebookObjectReference(entityID: newEntityID, role: reference.role)
                )
            }
            objectMap = Dictionary(uniqueKeysWithValues: objectPairs.map { ($0.0, $0.1) })
            copiedObjectReferences = objectPairs.map { $0.2 }
            let resourcePairs = try instance.resources.map { reference in
                let newReference = try NotebookResourceReference(
                    provider: reference.provider,
                    key: "\(reference.key).copy.\(UUID().uuidString)",
                    version: reference.version
                )
                return (reference, newReference)
            }
            resourceMap = Dictionary(uniqueKeysWithValues: resourcePairs)
            copiedResources = resourcePairs.map { $0.1 }
        } else {
            objectMap = [:]
            copiedObjectReferences = instance.objectReferences
            resourceMap = [:]
            copiedResources = instance.resources
        }
        let copy = try NotebookModuleInstance(
            id: newID,
            moduleType: instance.moduleType,
            moduleVersion: instance.moduleVersion,
            configuration: instance.configuration,
            displayConfiguration: instance.displayConfiguration,
            objectReferences: copiedObjectReferences,
            resources: copiedResources,
            layout: instance.layout
        )
        return NotebookIndependentCopyCandidate(
            instance: copy,
            objectReferenceMap: objectMap,
            resourceReferenceMap: resourceMap
        )
    }
}

private actor FixtureTransitionReleaseRecorder {
    private(set) var records: [(id: NotebookModuleInstanceID, inCancelledTask: Bool)] = []
    func record(_ id: NotebookModuleInstanceID, inCancelledTask: Bool) {
        records.append((id, inCancelledTask))
    }
}

private actor FixtureLoadProbe {
    private var loadStarted = false
    private var releaseOccurred = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    var wasReleased: Bool { releaseOccurred }

    func loadIgnoringCancellation() async -> NotebookModuleLoadResult {
        loadStarted = true
        for waiter in startWaiters { waiter.resume() }
        startWaiters.removeAll()
        do {
            try await Task.sleep(nanoseconds: 60_000_000_000)
        } catch {
            // Simulate a provider that finishes its load result while ignoring cancellation.
        }
        return .loaded
    }

    func waitUntilLoadStarts() async {
        guard !loadStarted else { return }
        await withCheckedContinuation { continuation in
            startWaiters.append(continuation)
        }
    }

    func markReleased() {
        releaseOccurred = true
    }
}

private actor FixtureResolutionGate {
    private var continuation: CheckedContinuation<NotebookModuleReferenceResolutionSet, Never>?
    private var started = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func resolve() async -> NotebookModuleReferenceResolutionSet {
        started = true
        for waiter in startWaiters { waiter.resume() }
        startWaiters.removeAll()
        return await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilStarted() async {
        guard !started else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func resume(with result: NotebookModuleReferenceResolutionSet) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}

@Suite("Notebook handwriting boundary")
struct NotebookHandwritingTests {
    @Test func rawStrokesRemainAvailableWhenRecognitionProviderIsUnavailable() async throws {
        let points = [
            try NotebookStrokePoint(x: 0, y: 1, timestamp: 0),
            try NotebookStrokePoint(x: 1, y: 2, timestamp: 0.1, pressure: 0.5),
        ]
        let sample = try NotebookHandwritingSample(
            strokes: [NotebookStroke(points: points)], coordinateSpace: "canvas"
        )
        let request = NotebookRecognitionRequest(sample: sample, languageHint: "zh-Hans")
        let provider = NotebookUnavailableRecognitionProvider()
        #expect(await provider.recognize(request) == .unavailable("No recognition model is installed."))
        #expect(sample.strokes.count == 1)
        #expect(sample.strokes[0].points == points)
        let archive = try NotebookHandwritingArchive.encode(sample)
        #expect(try NotebookHandwritingArchive.decode(archive) == sample)
    }

    @Test func unavailableRecognitionProviderStreamsTerminalUnavailableAndHasNoWorkToCancel() async throws {
        let sample = try NotebookHandwritingSample(strokes: [], coordinateSpace: "page")
        let request = NotebookRecognitionRequest(sample: sample)
        let provider = NotebookUnavailableRecognitionProvider(reason: "Model unavailable in this build.")
        let returnedState = await provider.recognize(request)
        var events: [NotebookRecognitionEvent] = []
        for await event in provider.events(for: request.id) {
            events.append(event)
        }
        await provider.cancel(requestID: request.id)

        #expect(returnedState == .unavailable("Model unavailable in this build."))
        #expect(events == [NotebookRecognitionEvent(
            requestID: request.id,
            state: .unavailable("Model unavailable in this build.")
        )])
    }

    @Test func strokeAndCandidateRejectInvalidNumericValues() {
        #expect(throws: NotebookHandwritingError.invalidPoint) {
            try NotebookStrokePoint(x: .infinity, y: 0, timestamp: 0)
        }
        #expect(throws: NotebookHandwritingError.invalidRequest) {
            try NotebookRecognitionCandidate(expressionSource: "x", confidence: 1.2)
        }
    }

    @Test func expressionSourceRequiresConfirmationForTheSameCandidate() throws {
        let candidate = try NotebookRecognitionCandidate(expressionSource: "x + 1")
        let confirmed = try NotebookConfirmedExpressionSource(
            candidate: candidate,
            confirmation: NotebookRecognitionConfirmation(candidateID: candidate.id, confirmedAt: Date(timeIntervalSince1970: 1))
        )
        #expect(confirmed.expressionSource == "x + 1")
        #expect(confirmed.candidateID == candidate.id)
        #expect(throws: NotebookHandwritingError.confirmationCandidateMismatch) {
            try NotebookConfirmedExpressionSource(
                candidate: candidate,
                confirmation: NotebookRecognitionConfirmation(candidateID: UUID())
            )
        }
        #expect(throws: NotebookHandwritingError.invalidConfirmation) {
            try NotebookConfirmedExpressionSource(
                candidate: candidate,
                confirmation: NotebookRecognitionConfirmation(
                    candidateID: candidate.id,
                    confirmedAt: Date(timeIntervalSinceReferenceDate: .infinity)
                )
            )
        }
    }

    @Test func confirmedStructuredCandidateCanEnterFormulaInterpretation() throws {
        let formula = try Formula(content: [
            .number("1"), .typedOperation(.add), .number("2"),
        ])
        let candidate = try NotebookRecognitionCandidate(
            expressionSource: "1 + 2",
            formula: formula
        )
        let confirmed = try NotebookConfirmedExpressionSource(
            candidate: candidate,
            confirmation: NotebookRecognitionConfirmation(candidateID: candidate.id)
        )
        let handedOffFormula = try #require(confirmed.formula)
        guard case .expression = handedOffFormula.interpret(as: .expression, in: .init()) else {
            Issue.record("The confirmed structured candidate should be accepted by Formula's expression interpreter.")
            return
        }

        let decoded = try JSONDecoder().decode(
            NotebookRecognitionCandidate.self,
            from: JSONEncoder().encode(candidate)
        )
        #expect(decoded.formula?.content == formula.content)
        #expect(decoded.expressionSource == candidate.expressionSource)
    }

    @Test func directCodableDecodingCannotBypassHandwritingValidation() {
        let invalidPoint = Data(#"{"x":0,"y":0,"timestamp":-1,"pressure":null}"#.utf8)
        #expect(throws: NotebookHandwritingError.invalidPoint) {
            try JSONDecoder().decode(NotebookStrokePoint.self, from: invalidPoint)
        }
        let invalidStroke = Data(#"{"id":"00000000-0000-0000-0000-000000000001","points":[]}"#.utf8)
        #expect(throws: NotebookHandwritingError.invalidStroke) {
            try JSONDecoder().decode(NotebookStroke.self, from: invalidStroke)
        }
        let invalidCandidate = Data(#"{"id":"00000000-0000-0000-0000-000000000001","expressionSource":" ","confidence":null,"metadata":{}}"#.utf8)
        #expect(throws: NotebookHandwritingError.invalidRequest) {
            try JSONDecoder().decode(NotebookRecognitionCandidate.self, from: invalidCandidate)
        }
    }
}
