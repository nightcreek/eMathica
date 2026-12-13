import Notebook
import Testing

struct NotebookPageModuleSessionTests {
    @Test func activationRetainsOnlyOnePageAndRepeatingItDoesNotReload() async throws {
        let fixture = try Self.fixture()
        let session = try NotebookPageModuleSession(workspace: fixture.workspace, catalog: fixture.catalog) { _ in
            NotebookModuleReferenceResolutionSet()
        }
        #expect(try await session.activate(fixture.firstPage.id) == .activated(
            target: .init(pageID: fixture.firstPage.id, outcomes: [.init(instanceID: fixture.first.id, result: .loaded)]),
            previousRelease: nil
        ))
        #expect(try await session.activate(fixture.firstPage.id) == .unchanged(activePageID: fixture.firstPage.id))
        let outcome = try await session.activate(fixture.secondPage.id)
        guard case .activated(let target, let release) = outcome else {
            Issue.record("Expected activation of the second page"); return
        }
        #expect(target.outcomes.map(\.instanceID) == [fixture.second.id, fixture.third.id])
        #expect(release?.outcomes == [.init(instanceID: fixture.first.id, disposition: .delegated)])
        #expect(await session.activePageID == fixture.secondPage.id)
        let deactivated = try await session.deactivate()
        #expect(deactivated?.outcomes.map(\.instanceID) == [fixture.second.id, fixture.third.id])
        #expect(try await session.deactivate() == nil)
        #expect(await session.activePageID == nil)
        #expect(await fixture.recorder.events == [
            .load(fixture.first.id), .load(fixture.second.id), .load(fixture.third.id),
            .release(fixture.first.id), .release(fixture.second.id), .release(fixture.third.id),
        ])
    }

    @Test func cancelledActivationRetainsOldPageAndRejectsOverlappingMutation() async throws {
        let fixture = try Self.fixture()
        let gate = PageSessionGate()
        let session = try NotebookPageModuleSession(workspace: fixture.workspace, catalog: fixture.catalog) { instance in
            if instance.id == fixture.third.id { await gate.hold() }
            return NotebookModuleReferenceResolutionSet()
        }
        try await session.activate(fixture.firstPage.id)
        let pending = Task { try await session.activate(fixture.secondPage.id) }
        await gate.waitUntilHeld()
        await #expect(throws: NotebookPageModuleSession.SessionError.operationInProgress) {
            try await session.deactivate()
        }
        pending.cancel()
        await gate.open()
        guard case .cancelled(let target, let cleanup) = try await pending.value else {
            Issue.record("Expected cancelled activation"); return
        }
        #expect(target.outcomes.map(\.result) == [.loaded, .cancelled])
        #expect(cleanup.outcomes == [.init(instanceID: fixture.second.id, disposition: .delegated)])
        #expect(await session.activePageID == fixture.firstPage.id)
        #expect(await fixture.recorder.events == [.load(fixture.first.id), .load(fixture.second.id), .release(fixture.second.id)])
        try await session.deactivate()
    }

    @Test func nonReleasableAdapterIsRefusedBeforeItsLoadRuns() async throws {
        let fixture = try Self.fixture(supportsRelease: false)
        let session = try NotebookPageModuleSession(workspace: fixture.workspace, catalog: fixture.catalog) { _ in
            NotebookModuleReferenceResolutionSet()
        }
        await #expect(throws: NotebookPageModuleSession.SessionError.moduleCannotBeReleased(fixture.first.id)) {
            try await session.activate(fixture.firstPage.id)
        }
        #expect(await session.activePageID == nil)
        #expect(await fixture.recorder.events.isEmpty)
    }

    private struct Fixture: Sendable {
        let workspace: NotebookWorkspace
        let catalog: NotebookModuleCatalog
        let first: NotebookModuleInstance
        let second: NotebookModuleInstance
        let third: NotebookModuleInstance
        let firstPage: NotebookPage
        let secondPage: NotebookPage
        let recorder: PageSessionRecorder
    }

    private static func fixture(supportsRelease: Bool = true) throws -> Fixture {
        let type = NotebookModuleTypeID(rawValue: "fixture.page-session")
        let first = try NotebookModuleInstance(moduleType: type, moduleVersion: "1")
        let second = try NotebookModuleInstance(moduleType: type, moduleVersion: "1")
        let third = try NotebookModuleInstance(moduleType: type, moduleVersion: "1")
        let firstPage = try NotebookPage(title: "One", moduleInstanceIDs: [first.id])
        let secondPage = try NotebookPage(title: "Two", moduleInstanceIDs: [second.id, third.id])
        let workspace = try NotebookWorkspace(title: "Page session", pages: [firstPage, secondPage],
                                             moduleInstances: [first, second, third])
        let recorder = PageSessionRecorder()
        let adapter = try PageSessionAdapter(type: type, recorder: recorder, supportsRelease: supportsRelease)
        return Fixture(workspace: workspace, catalog: try NotebookModuleCatalog(adapters: [adapter]),
                       first: first, second: second, third: third, firstPage: firstPage, secondPage: secondPage,
                       recorder: recorder)
    }
}

private actor PageSessionRecorder {
    enum Event: Equatable { case load(NotebookModuleInstanceID), release(NotebookModuleInstanceID) }
    private(set) var events: [Event] = []
    func append(_ event: Event) { events.append(event) }
}

private struct PageSessionAdapter: NotebookModuleAdapter {
    let descriptor: NotebookModuleDescriptor
    let recorder: PageSessionRecorder

    init(type: NotebookModuleTypeID, recorder: PageSessionRecorder, supportsRelease: Bool) throws {
        self.recorder = recorder
        descriptor = try .init(typeID: type, displayName: "Fixture", currentVersion: "1",
                               supportedModuleVersions: ["1"], currentConfigurationSchemaVersion: 1,
                               supportedConfigurationSchemaVersions: [1],
                               capabilities: supportsRelease ? [.restore, .onDemandRelease] : [.restore])
    }

    func makeInstance(id: NotebookModuleInstanceID, configuration: NotebookModuleConfiguration,
                      displayConfiguration: NotebookModuleConfiguration) throws -> NotebookModuleInstance {
        throw NotebookModuleCatalogError.creationCapabilityNotSupported(descriptor.typeID)
    }
    func validate(_ instance: NotebookModuleInstance) -> [NotebookModuleDiagnostic] { [] }
    func load(_ instance: NotebookModuleInstance, resolvedReferences: [NotebookResolvedObjectReference],
              resolvedResources: [NotebookResolvedResourceReference]) async -> NotebookModuleLoadResult {
        await recorder.append(.load(instance.id))
        return .loaded
    }
    func release(instanceID: NotebookModuleInstanceID) async { await recorder.append(.release(instanceID)) }
    func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent> {
        AsyncStream { $0.finish() }
    }
    func prepareIndependentCopy(_ instance: NotebookModuleInstance,
                                as newID: NotebookModuleInstanceID) throws -> NotebookIndependentCopyCandidate {
        throw NotebookModuleCatalogError.independentCopyUnsupported(descriptor.typeID)
    }
}

private actor PageSessionGate {
    private var opening: CheckedContinuation<Void, Never>?
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func hold() async {
        await withCheckedContinuation { continuation in
            opening = continuation
            waiters.forEach { $0.resume() }
            waiters.removeAll()
        }
    }
    func waitUntilHeld() async {
        guard opening == nil else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        opening?.resume()
        opening = nil
    }
}
