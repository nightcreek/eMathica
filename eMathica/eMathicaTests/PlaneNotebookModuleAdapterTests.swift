import CanvasCore
import AudioCreation
import DocumentModel
import DocumentRuntime
import Foundation
import FunctionDefinitions
import MathSemantics
import Notebook
import PlaneFeature
import Sampling
import Testing
@testable import eMathica

private actor OrderedPlaneFunctionResolver {
    private let firstResult: PlaneNotebookResolvedFunction
    private let secondResult: PlaneNotebookResolvedFunction
    private var callCount = 0
    private var firstCallStarted = false
    private var firstCallWaiter: CheckedContinuation<Void, Never>?
    private var firstResultWaiter: CheckedContinuation<PlaneNotebookResolvedFunction?, Never>?

    init(firstResult: PlaneNotebookResolvedFunction, secondResult: PlaneNotebookResolvedFunction) {
        self.firstResult = firstResult
        self.secondResult = secondResult
    }

    func resolve(_ entityID: EntityID) async -> PlaneNotebookResolvedFunction? {
        callCount += 1
        if callCount == 1 {
            return await withCheckedContinuation { continuation in
                firstResultWaiter = continuation
                firstCallStarted = true
                firstCallWaiter?.resume()
                firstCallWaiter = nil
            }
        }
        return secondResult
    }

    func waitForFirstCall() async {
        guard !firstCallStarted else { return }
        await withCheckedContinuation { firstCallWaiter = $0 }
    }

    func completeFirstCall() {
        firstResultWaiter?.resume(returning: firstResult)
        firstResultWaiter = nil
    }
}

struct PlaneNotebookModuleAdapterTests {
    private func remappingParameter(in expression: Expr, to parameter: Symbol) -> Expr {
        switch expression {
        case .number, .pi: return expression
        case .symbol: return .symbol(parameter)
        case .unary(let operation, let value): return .unary(operation, remappingParameter(in: value, to: parameter))
        case .binary(let operation, let lhs, let rhs):
            return .binary(operation, remappingParameter(in: lhs, to: parameter), remappingParameter(in: rhs, to: parameter))
        case .sine(let value): return .sine(remappingParameter(in: value, to: parameter))
        case .cosine(let value): return .cosine(remappingParameter(in: value, to: parameter))
        case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .arctangent,
             .exponential, .naturalLogarithm, .absoluteValue, .logarithm, .floor, .ceiling,
             .sign, .minimum, .maximum:
            // This comparison helper is only for fixtures that round-trip through archive v1.
            Issue.record("Expression outside the Plane archive v1 fixture subset")
            return expression
        }
    }

    private func remappingParameter(in condition: Condition, to parameter: Symbol) -> Condition {
        switch condition {
        case .comparison(let relation, let lhs, let rhs):
            .comparison(relation, remappingParameter(in: lhs, to: parameter), remappingParameter(in: rhs, to: parameter))
        case .allOf(let conditions): .allOf(conditions.map { remappingParameter(in: $0, to: parameter) })
        case .isDefined(let expression): .isDefined(remappingParameter(in: expression, to: parameter))
        }
    }

    private func remappingParameter(in definition: CurveSamplingDefinition, to parameter: Symbol) -> CurveSamplingDefinition {
        switch definition {
        case .explicit(let expression):
            .explicit(remappingParameter(in: expression, to: parameter))
        case .parametric(let x, let y):
            .parametric(
                x: remappingParameter(in: x, to: parameter),
                y: remappingParameter(in: y, to: parameter)
            )
        case .polar(let radius):
            .polar(radius: remappingParameter(in: radius, to: parameter))
        case .implicit(let expression, let secondaryVariable):
            .implicit(remappingParameter(in: expression, to: parameter), secondaryVariable: secondaryVariable)
        }
    }

    private static func resolvedFunction(for entityID: EntityID) throws -> PlaneNotebookResolvedFunction {
        let scope = SymbolScope()
        let (declaredScope, _) = try scope.addingDeclaration(named: "x")
        guard case .unique(let parameter) = declaredScope.lookup(named: "x") else {
            throw PlaneNotebookModuleAdapterError.invalidConfiguration
        }
        let input = PlaneFunctionDownstreamInput(
            functionIdentity: .init(rawValue: UUID()),
            definition: .explicit(.symbol(parameter)),
            parameter: parameter,
            domainCondition: nil,
            sourceRevision: .initial
        )
        return PlaneNotebookResolvedFunction(entityID: entityID, input: input)
    }

    private func functionResolver() -> PlaneNotebookFunctionResolver {
        { entityID in try? Self.resolvedFunction(for: entityID) }
    }

    @Test @MainActor func planeFunctionFileStorePreservesTypedDefinitionAndImmutableVersions() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PlaneNotebookFunctionFileStore(rootURL: root)
        let documentID = DocumentID()
        let entityID = EntityID()
        let scope = SymbolScope()
        let (parameterScope, _) = try scope.addingDeclaration(named: "u")
        guard case .unique(let parameter) = parameterScope.lookup(named: "u") else {
            Issue.record("Expected the declared Plane parameter.")
            return
        }
        let x = Expr.symbol(parameter)
        let expression = Expr.binary(
            .divide,
            .binary(.subtract, .binary(.multiply, .unary(.positive, x), .unary(.squareRoot, .number(try ExactNumber(numerator: 2)))), .pi),
            .cosine(.sine(.binary(.power, x, .number(try ExactNumber(numerator: 2)))))
        )
        let condition = Condition.allOf([
            .comparison(.greaterThan, x, .number(try ExactNumber(numerator: 0))),
            .isDefined(.binary(.divide, .number(try ExactNumber(numerator: 1)), x)),
        ])
        let identity = FunctionDefinitionIdentity(rawValue: UUID())
        let firstInput = PlaneFunctionDownstreamInput(
            functionIdentity: identity,
            definition: .explicit(expression),
            parameter: parameter,
            domainCondition: condition,
            sourceRevision: 4
        )
        let first = try await store.create(documentID: documentID, entityID: entityID, input: firstInput)
        let changedInput = PlaneFunctionDownstreamInput(
            functionIdentity: identity,
            definition: .explicit(.binary(.add, x, .number(try ExactNumber(numerator: 1)))),
            parameter: parameter,
            domainCondition: nil,
            sourceRevision: 5
        )
        let second = try await store.publish(changedInput, updating: first)
        #expect(first.provider == PlaneNotebookFunctionFileStore.providerID)
        #expect(first.key == second.key)
        #expect(first.version != second.version)
        await #expect(throws: PlaneNotebookFunctionFileStoreError.staleDefinitionRevision) {
            try await store.publish(firstInput, updating: second)
        }

        guard case .found(let restoredFirst) = await store.resolve(first, for: entityID),
              case .found(let restoredSecond) = await store.resolve(second, for: entityID) else {
            Issue.record("Expected both immutable Plane function versions to remain readable.")
            return
        }
        #expect(restoredFirst.entityID == entityID)
        #expect(restoredFirst.input.functionIdentity == identity)
        #expect(restoredFirst.input.sourceRevision.rawValue == 4)
        #expect(restoredFirst.input.parameter.name == "u")
        #expect(restoredFirst.input.definition == .explicit(remappingParameter(in: expression, to: restoredFirst.input.parameter)))
        #expect(restoredFirst.input.domainCondition == remappingParameter(in: condition, to: restoredFirst.input.parameter))
        #expect(restoredSecond.input.sourceRevision.rawValue == 5)
        guard case .explicit(let changedExpression) = changedInput.definition,
              case .explicit(let restoredExpression) = restoredSecond.input.definition else {
            Issue.record("Expected explicit function expressions in both immutable versions.")
            return
        }
        #expect(restoredExpression == remappingParameter(in: changedExpression, to: restoredSecond.input.parameter))
        #expect(restoredSecond.input.domainCondition == nil)
        if case .unknown = await store.resolve(second, for: EntityID()) {
            // A stable resource key must not resolve under another Document EntityID.
        } else {
            Issue.record("A Plane function resource resolved for the wrong EntityID.")
        }
    }

    @Test func planeFunctionFileStorePreservesParametricAndPolarDefinitions() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PlaneNotebookFunctionFileStore(rootURL: root)
        let documentID = DocumentID()
        let entityID = EntityID()
        let (parameterScope, _) = try SymbolScope().addingDeclaration(named: "t")
        guard case .unique(let parameter) = parameterScope.lookup(named: "t") else {
            Issue.record("Expected the declared parameter.")
            return
        }
        let t = Expr.symbol(parameter)
        let definitions: [CurveSamplingDefinition] = [
            .parametric(x: .cosine(t), y: .sine(t)),
            .polar(radius: .binary(.add, .number(try ExactNumber(numerator: 2)), t)),
        ]

        for (offset, definition) in definitions.enumerated() {
            let input = PlaneFunctionDownstreamInput(
                functionIdentity: FunctionDefinitionIdentity(rawValue: UUID()),
                definition: definition,
                parameter: parameter,
                domainCondition: nil,
                sourceRevision: UInt64(offset + 1)
            )
            let resource = try await store.create(documentID: documentID, entityID: entityID, input: input)
            guard case .found(let restored) = await store.resolve(resource, for: entityID) else {
                Issue.record("Expected the stored Plane curve definition to restore.")
                continue
            }
            #expect(restored.input.definition == remappingParameter(in: definition, to: restored.input.parameter))
        }
    }

    @Test @MainActor func appCompositionRegistersPlaneBesideAudio() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let composition = try AudioNotebookBackendComposition(libraryRootURL: directory)
        #expect(composition.moduleCatalog.descriptors.map(\.typeID).contains(PlaneNotebookModuleAdapter.moduleTypeID))
        #expect(composition.moduleCatalog.descriptors.map(\.typeID).contains(AudioNotebookModuleAdapter.moduleTypeID))
    }

    @Test @MainActor func planePersistenceCoordinatorCommitsVersionsAndUndoRedoBySnapshotReference() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let workspaceURL = root.appendingPathComponent("notebook.json")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let composition = try AudioNotebookBackendComposition(libraryRootURL: root.appendingPathComponent("app-data"))
        let documentID = DocumentID()
        let entityID = EntityID()
        let moduleID = NotebookModuleInstanceID()
        let consumerID = NotebookModuleInstanceID()
        let reference = try NotebookObjectReference(entityID: entityID, role: "function-definition")
        let consumer = try NotebookModuleInstance(
            id: consumerID,
            moduleType: NotebookModuleTypeID(rawValue: "test.consumer"),
            moduleVersion: "1",
            configuration: .empty,
            displayConfiguration: .empty
        )
        let page = try NotebookPage(title: "Plane", moduleInstanceIDs: [consumerID])
        let dependency = try NotebookDataDependency(
            source: .documentObject(reference),
            consumerInstanceID: consumerID,
            role: "plane-function"
        )
        let workspace = try NotebookWorkspace(
            title: "Plane persistence",
            pages: [page],
            moduleInstances: [consumer],
            dependencies: [dependency]
        )
        let initial = NotebookWorkspaceSnapshot(documentID: documentID, revision: .initial, content: workspace)
        _ = try await composition.workspaceStore.save(initial, at: workspaceURL, condition: .createOnly)
        let coordinator = try composition.makePlanePersistenceCoordinator(
            snapshot: initial,
            planeInstanceID: moduleID,
            workspaceURL: workspaceURL
        )
        let dependencySubscription = await coordinator.subscribeToDependencyChanges(for: consumerID)
        var dependencyEvents = dependencySubscription.updates.makeAsyncIterator()

        let firstInput = try Self.resolvedFunction(for: entityID).input
        let firstCommit = try await coordinator.insertFunctionModule(
            firstInput,
            entityID: entityID,
            onPage: page.id,
            viewport: try PlaneNotebookViewportValue(xLower: -4, xUpper: 8, yLower: -2, yUpper: 6),
            windowTransform: try NotebookCanvasTransform(x: 12, y: 16, width: 360, height: 240),
            basedOn: initial.revision
        )
        #expect(firstCommit.snapshot.revision.rawValue == 1)
        #expect(firstCommit.moduleLoadResult == .loaded)
        #expect(await coordinator.canUndo())
        let firstPersisted = try #require(firstCommit.snapshot.content.moduleInstance(id: moduleID)?.resources.first)
        guard case .workspaceChanged = await dependencyEvents.next(),
              case .sourceChanged(_, let insertedRefresh) = await dependencyEvents.next() else {
            Issue.record("Expected workspace and Plane source events after the committed insertion.")
            return
        }
        #expect(insertedRefresh.consumerInstanceID == consumerID)
        #expect(insertedRefresh.source == .documentObject(entityID))
        #expect(insertedRefresh.revision == firstPersisted.version)

        let secondExpression = Expr.binary(.multiply, .number(try ExactNumber(numerator: 2)), .symbol(firstInput.parameter))
        let secondInput = PlaneFunctionDownstreamInput(
            functionIdentity: firstInput.functionIdentity,
            definition: .explicit(secondExpression),
            parameter: firstInput.parameter,
            domainCondition: firstInput.domainCondition,
            sourceRevision: firstInput.sourceRevision.rawValue + 1
        )
        let secondCommit = try await coordinator.replaceFunction(
            secondInput,
            for: entityID,
            basedOn: firstCommit.snapshot.revision
        )
        #expect(secondCommit.snapshot.revision.rawValue == 2)
        #expect(secondCommit.moduleLoadResult == .loaded)
        let secondPersisted = try #require(secondCommit.snapshot.content.moduleInstance(id: moduleID)?.resources.first)
        #expect(firstPersisted.version != secondPersisted.version)

        let undone = try await coordinator.undo()
        #expect(undone.snapshot.revision.rawValue == 3)
        #expect(undone.snapshot.content.moduleInstance(id: moduleID)?.resources.first == firstPersisted)
        #expect(undone.moduleLoadResult == .loaded)
        let redone = try await coordinator.redo()
        #expect(redone.snapshot.revision.rawValue == 4)
        #expect(redone.snapshot.content.moduleInstance(id: moduleID)?.resources.first == secondPersisted)
        #expect(redone.moduleLoadResult == .loaded)

        let reopened = try await composition.workspaceStore.load(at: workspaceURL)
        #expect(reopened == redone.snapshot)
        let restoredInput = try #require(await composition.planeAdapter.loadedFunctionInputs(for: moduleID)?.first)
        #expect(restoredInput.definition == .explicit(remappingParameter(in: secondExpression, to: restoredInput.parameter)))
        await #expect(throws: PlaneNotebookPersistenceCoordinatorError.staleRevision) {
            try await coordinator.replaceFunction(secondInput, for: entityID, basedOn: initial.revision)
        }
    }

    @Test @MainActor func planePersistenceCoordinatorRemovesUnreferencedVersionAfterSnapshotConflict() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let workspaceURL = root.appendingPathComponent("notebook.json")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let composition = try AudioNotebookBackendComposition(libraryRootURL: root.appendingPathComponent("app-data"))
        let documentID = DocumentID()
        let entityID = EntityID()
        let moduleID = NotebookModuleInstanceID()
        let page = try NotebookPage(title: "Plane")
        let initial = NotebookWorkspaceSnapshot(
            documentID: documentID,
            revision: .initial,
            content: try NotebookWorkspace(title: "Conflict", pages: [page])
        )
        _ = try await composition.workspaceStore.save(initial, at: workspaceURL, condition: .createOnly)
        let coordinator = try composition.makePlanePersistenceCoordinator(
            snapshot: initial,
            planeInstanceID: moduleID,
            workspaceURL: workspaceURL
        )
        var externalHistory = DocumentHistory(restoring: initial)
        let external = try externalHistory.commit(
            initial.content.renaming(to: "External edit"),
            basedOn: initial.revision
        )
        _ = try await composition.workspaceStore.save(
            external,
            at: workspaceURL,
            condition: .replaceExact(expectedSnapshot: initial)
        )

        let input = try Self.resolvedFunction(for: entityID).input
        await #expect(throws: NotebookWorkspaceFileStoreError.staleRevision) {
            try await coordinator.insertFunctionModule(
                input,
                entityID: entityID,
                onPage: page.id,
                viewport: try PlaneNotebookViewportValue(),
                windowTransform: try NotebookCanvasTransform(x: 0, y: 0, width: 300, height: 200),
                basedOn: initial.revision
            )
        }
        #expect(await coordinator.currentSnapshot() == initial)
        #expect(try await composition.workspaceStore.load(at: workspaceURL) == external)
        let resourceDirectory = root.appendingPathComponent("app-data/plane-functions", isDirectory: true)
            .appendingPathComponent(documentID.rawValue.uuidString.lowercased(), isDirectory: true)
            .appendingPathComponent(entityID.rawValue.uuidString.lowercased(), isDirectory: true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: resourceDirectory.path).isEmpty)
    }

    @Test func viewportPersistsMathRangesAndRebuildsForNewHostSize() throws {
        let adapter = try PlaneNotebookModuleAdapter()
        let viewportValue = try PlaneNotebookViewportValue(xLower: -8, xUpper: 12, yLower: -4, yUpper: 6)
        let instance = try adapter.makeInstance(id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(viewport: viewportValue),
            displayConfiguration: .empty)
        let original = try adapter.viewportConfiguration(for: instance, size: CanvasSize(width: 800, height: 600))
        let zoomed = try original.zoomed(by: 2, aroundScreenPoint: CanvasPoint(x: 400, y: 300))
        let editedInstance = try adapter.replacingViewport(zoomed, in: instance)
        let restored = try adapter.viewportConfiguration(for: editedInstance, size: CanvasSize(width: 300, height: 500))

        #expect(restored.visibleXRange == zoomed.visibleXRange)
        #expect(restored.visibleYRange == zoomed.visibleYRange)
        #expect(restored.viewport.size == (try CanvasSize(width: 300, height: 500)))
        #expect(restored.basis.viewIdentity != zoomed.basis.viewIdentity)
    }

    @Test func invalidPersistedViewportIsRejectedDuringAdapterValidation() throws {
        let adapter = try PlaneNotebookModuleAdapter()
        let configuration = try NotebookModuleConfiguration(schemaVersion: PlaneNotebookModuleAdapter.configurationSchemaVersion,
            jsonPayload: Data("{\"xLower\":5,\"xUpper\":1,\"yLower\":-1,\"yUpper\":1}".utf8))
        let instance = try NotebookModuleInstance(moduleType: PlaneNotebookModuleAdapter.moduleTypeID,
            moduleVersion: PlaneNotebookModuleAdapter.moduleVersion,
            configuration: configuration, displayConfiguration: .empty)
        #expect(!adapter.validate(instance).isEmpty)
    }

    @Test func functionReferenceMustResolveBeforePlaneInstanceIsLoaded() async throws {
        let adapter = try PlaneNotebookModuleAdapter(resolveFunction: functionResolver())
        let base = try adapter.makeInstance(id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(viewport: PlaneNotebookViewportValue()),
            displayConfiguration: .empty)
        let reference = try NotebookObjectReference(entityID: EntityID(), role: "function-definition")
        let instance = try adapter.addingObjectReferences([reference], to: base)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])

        let loaded = await catalog.load(instance, resolvedReferences: [
            NotebookResolvedObjectReference(reference: reference, resolution: .resolved(actualRole: "function-definition"))
        ], resolvedResources: [])
        #expect(loaded == .loaded)
        let loadedInputs = await adapter.loadedFunctionInputs(for: instance.id)
        #expect(loadedInputs?.count == 1)
        let input = try #require(loadedInputs?.first)
        var consumer = PlaneCurveSamplingConsumer(
            definition: input.definition,
            independentVariable: input.parameter,
            domain: try SamplingDomain(lowerBound: -2, upperBound: 2),
            domainCondition: input.domainCondition,
            quality: .interactivePreview,
            sourceIdentity: input.functionIdentity.rawValue,
            sourceRevision: input.sourceRevision,
            evaluatorRevision: 1
        )
        let candidate = try consumer.sample(using: PlaneScalarSamplingAdapter(revision: 1).capability)
        #expect(candidate.segments.first?.samples.contains(where: { abs($0.x - $0.y) < 1e-12 }) == true)
        #expect(try consumer.accept(candidate) == .accepted)

        let unresolvedAdapter = try PlaneNotebookModuleAdapter()
        let unresolvedCatalog = try NotebookModuleCatalog(adapters: [unresolvedAdapter])
        #expect(await unresolvedCatalog.load(instance, resolvedReferences: [
            NotebookResolvedObjectReference(reference: reference, resolution: .resolved(actualRole: "function-definition"))
        ], resolvedResources: []) == .unavailable(.requiredObjectValueUnavailable(reference.entityID)))

        let mismatchedAdapter = try PlaneNotebookModuleAdapter(resolveFunction: { _ in
            try? Self.resolvedFunction(for: EntityID())
        })
        let mismatchedCatalog = try NotebookModuleCatalog(adapters: [mismatchedAdapter])
        #expect(await mismatchedCatalog.load(instance, resolvedReferences: [
            NotebookResolvedObjectReference(reference: reference, resolution: .resolved(actualRole: "function-definition"))
        ], resolvedResources: []) == .failed([NotebookModuleDiagnostic(
            code: "plane_function_identity_mismatch",
            message: "The resolved Plane function value does not match its Document entity identity."
        )]))

        let missing = await catalog.load(instance, resolvedReferences: [
            NotebookResolvedObjectReference(reference: reference, resolution: .missing)
        ], resolvedResources: [])
        #expect(missing == .unavailable(.requiredObjectMissing(reference.entityID)))
    }

    @Test func olderOverlappingRestoreCannotReplaceTheLatestPlaneFunctionSession() async throws {
        let entityID = EntityID()
        let firstResult = try Self.resolvedFunction(for: entityID)
        let secondResult = try Self.resolvedFunction(for: entityID)
        let resolver = OrderedPlaneFunctionResolver(firstResult: firstResult, secondResult: secondResult)
        let adapter = try PlaneNotebookModuleAdapter(resolveFunction: { await resolver.resolve($0) })
        let base = try adapter.makeInstance(id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(viewport: PlaneNotebookViewportValue()),
            displayConfiguration: .empty)
        let reference = try NotebookObjectReference(entityID: entityID, role: "function-definition")
        let instance = try adapter.addingObjectReferences([reference], to: base)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let resolvedReferences = [NotebookResolvedObjectReference(
            reference: reference,
            resolution: .resolved(actualRole: "function-definition")
        )]

        let olderLoad = Task {
            await catalog.load(instance, resolvedReferences: resolvedReferences)
        }
        await resolver.waitForFirstCall()

        #expect(await catalog.load(instance, resolvedReferences: resolvedReferences) == .loaded)
        #expect(await adapter.loadedFunctionInputs(for: instance.id)?.first?.functionIdentity
            == secondResult.input.functionIdentity)

        await resolver.completeFirstCall()
        #expect(await olderLoad.value == .cancelled)
        #expect(await adapter.loadedFunctionInputs(for: instance.id)?.first?.functionIdentity
            == secondResult.input.functionIdentity)
    }

    @Test func releasedPlaneRestoreCannotReopenItsSessionWhenResolutionFinishes() async throws {
        let entityID = EntityID()
        let result = try Self.resolvedFunction(for: entityID)
        let resolver = OrderedPlaneFunctionResolver(firstResult: result, secondResult: result)
        let adapter = try PlaneNotebookModuleAdapter(resolveFunction: { await resolver.resolve($0) })
        let base = try adapter.makeInstance(id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(viewport: PlaneNotebookViewportValue()),
            displayConfiguration: .empty)
        let reference = try NotebookObjectReference(entityID: entityID, role: "function-definition")
        let instance = try adapter.addingObjectReferences([reference], to: base)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let resolvedReferences = [NotebookResolvedObjectReference(
            reference: reference,
            resolution: .resolved(actualRole: "function-definition")
        )]
        let pendingLoad = Task {
            await catalog.load(instance, resolvedReferences: resolvedReferences)
        }
        await resolver.waitForFirstCall()

        await adapter.release(instanceID: instance.id)
        await resolver.completeFirstCall()

        #expect(await pendingLoad.value == .cancelled)
        #expect(await adapter.loadedFunctionInputs(for: instance.id) == nil)
        var states = adapter.observe(instanceID: instance.id).makeAsyncIterator()
        #expect(await states.next()?.state == .released)
    }

    @Test func cancelledPlaneRestoreReportsCancelledAndPreservesSavedInstance() async throws {
        let adapter = try PlaneNotebookModuleAdapter()
        let instance = try adapter.makeInstance(id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(viewport: PlaneNotebookViewportValue()),
            displayConfiguration: .empty)
        let savedConfiguration = instance.configuration
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let restore = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await catalog.load(instance, resolvedReferences: [])
        }

        #expect(await restore.value == .cancelled)
        #expect(instance.configuration == savedConfiguration)
    }

    @Test func embeddedPlaneWindowRoundTripsRestoresAndSharesThroughItsAdapter() async throws {
        let adapter = try PlaneNotebookModuleAdapter(resolveFunction: functionResolver())
        let reference = try NotebookObjectReference(entityID: EntityID(), role: "function-definition")
        let created = try adapter.makeInstance(id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(viewport: PlaneNotebookViewportValue(xLower: -2, xUpper: 8, yLower: -3, yUpper: 7)),
            displayConfiguration: .empty)
        let instance = try adapter.addingObjectReferences([reference], to: created)
        let page = try NotebookPage(title: "Graph")
        let window = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 50, y: 40, width: 420, height: 280),
            content: .embeddedCalculator(instance.id)
        )
        let workspace = try NotebookWorkspace(title: "Study", pages: [page])
            .addingEmbeddedCalculator(instance, object: window, to: page.id)
        let snapshot = NotebookWorkspaceSnapshot(documentID: DocumentID(), revision: .initial, content: workspace)
        let restored = try NotebookWorkspaceArchive.decodeSnapshot(NotebookWorkspaceArchive.encode(snapshot))
        let restoredInstance = try #require(restored.content.moduleInstance(id: instance.id))
        #expect(restored.content.pages[0].canvas.objects[0].content == .embeddedCalculator(instance.id))

        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let loaded = await catalog.load(restoredInstance, resolvedReferences: [
            NotebookResolvedObjectReference(reference: reference, resolution: .resolved(actualRole: "function-definition"))
        ], resolvedResources: [])
        #expect(loaded == .loaded)
        let shared = try catalog.prepareSharedReferenceCopy(of: restoredInstance, as: NotebookModuleInstanceID())
        let copiedWorkspace = try restored.content.copyingPage(id: page.id,
            moduleCopies: [instance.id: shared])
        let copiedPage = try #require(copiedWorkspace.pages.first(where: { $0.id != page.id }))
        #expect(copiedPage.canvas.objects[0].id != window.id)
        #expect(copiedPage.canvas.objects[0].content == .embeddedCalculator(shared.id))
        #expect(shared.objectReferences == [reference])
    }

    @Test @MainActor func oneWorkspacePersistsAndRestoresPlaneAndAudioModulesTogether() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let workspaceURL = root.appendingPathComponent("study.json")
        defer { try? FileManager.default.removeItem(at: root) }
        let composition = try AudioNotebookBackendComposition(libraryRootURL: root.appendingPathComponent("audio"))
        let audioLibrary = try AudioLibrarySnapshot(timbres: [], songs: [])
        let audioResource = try await composition.libraryStore.create(audioLibrary)
        let audioID = NotebookModuleInstanceID()
        let audio = try composition.adapter.makeInstance(id: audioID,
            configuration: composition.adapter.moduleConfiguration(for: audioResource),
            displayConfiguration: .empty)

        let planeID = NotebookModuleInstanceID()
        let planeBase = try composition.planeAdapter.makeInstance(id: planeID,
            configuration: composition.planeAdapter.moduleConfiguration(viewport: PlaneNotebookViewportValue()),
            displayConfiguration: .empty)
        let documentID = DocumentID()
        let functionEntityID = EntityID()
        let functionInput = try Self.resolvedFunction(for: functionEntityID).input
        let functionResource = try await composition.planeFunctionStore.create(
            documentID: documentID,
            entityID: functionEntityID,
            input: functionInput
        )
        let functionReference = try NotebookObjectReference(entityID: functionEntityID, role: "function-definition")
        let planeWithReference = try composition.planeAdapter.addingObjectReferences([functionReference], to: planeBase)
        let plane = try composition.planeAdapter.addingFunctionResource(functionResource, to: planeWithReference)
        let page = try NotebookPage(title: "Workspace")
        let audioWindow = NotebookCanvasObject(transform: try NotebookCanvasTransform(x: 0, y: 0, width: 0.5, height: 1),
                                                content: .embeddedCalculator(audioID))
        let planeWindow = NotebookCanvasObject(transform: try NotebookCanvasTransform(x: 0.5, y: 0, width: 0.5, height: 1),
                                                content: .embeddedCalculator(planeID))
        var workspace = try NotebookWorkspace(title: "Math note", pages: [page])
            .addingEmbeddedCalculator(audio, object: audioWindow, to: page.id)
        workspace = try workspace.addingEmbeddedCalculator(plane, object: planeWindow, to: page.id)
        let snapshot = NotebookWorkspaceSnapshot(documentID: documentID, revision: .initial, content: workspace)
        _ = try await composition.workspaceStore.save(snapshot, at: workspaceURL, condition: .createOnly)
        let reopened = try await composition.workspaceStore.load(at: workspaceURL)

        let reopenedPlane = try #require(reopened.content.moduleInstance(id: planeID))
        let reopenedAudio = try #require(reopened.content.moduleInstance(id: audioID))
        let reopenedAudioResource = try #require(reopenedAudio.resources.first)
        let reopenedPlaneFunctionResource = try #require(reopenedPlane.resources.first)
        #expect(reopenedPlane.configuration == plane.configuration)
        #expect(reopenedAudio.configuration == audio.configuration)
        #expect(reopenedPlaneFunctionResource == functionResource)

        let planeResult = await composition.loadPlaneModule(reopenedPlane)
        let audioResult = await composition.moduleCatalog.load(reopenedAudio, resolvedReferences: [], resolvedResources: [
            NotebookResolvedResourceReference(reference: reopenedAudioResource, resolution: .resolved)
        ])
        #expect(reopened.content.pages[0].canvas.objects.map(\.id) == [audioWindow.id, planeWindow.id])
        #expect(reopened.content.pages[0].moduleInstanceIDs == [audioID, planeID])
        #expect(planeResult == .loaded)
        #expect(audioResult == .loaded)
        #expect(await composition.adapter.loadedLibrary(for: audioID)?.snapshot == audioLibrary)

        let samplingSessions = try #require(await composition.planeAdapter.embeddedSamplingSessions(for: planeID))
        let samplingSession = try #require(samplingSessions.first)
        #expect(samplingSession.entityID == functionEntityID)
        let ticket = try await samplingSession.start(
            domain: SamplingDomain(lowerBound: -2, upperBound: 2),
            quality: .interactivePreview,
            using: PlaneScalarSamplingAdapter(revision: 1).capability
        )
        let samplingState = await samplingSession.waitUntilSettled(for: ticket)
        guard case .acceptedCurrentResult(_, let candidate) = samplingState else {
            Issue.record("Expected the restored Notebook Plane input to produce a current Plane sampling result.")
            return
        }
        #expect(candidate.segments.first?.samples.contains(where: { abs($0.x - $0.y) < 1e-12 }) == true)

        await composition.moduleCatalog.release(
            instanceID: planeID,
            moduleType: PlaneNotebookModuleAdapter.moduleTypeID
        )
        #expect(await samplingSession.state() == .noDefinition)
        #expect(await composition.planeAdapter.embeddedSamplingSessions(for: planeID) == nil)
        do {
            _ = try await samplingSession.start(
                domain: SamplingDomain(lowerBound: -2, upperBound: 2),
                quality: .interactivePreview,
                using: PlaneScalarSamplingAdapter(revision: 1).capability
            )
            Issue.record("A released Plane sampling session must reject new work.")
        } catch let error as PlaneNotebookEmbeddedSamplingSessionError {
            #expect(error == .released)
        }

        let missingResource = try NotebookResourceReference(
            provider: PlaneNotebookFunctionFileStore.providerID,
            key: functionResource.key,
            version: UUID().uuidString.lowercased()
        )
        let missingValueInstance = try composition.planeAdapter.addingFunctionResource(missingResource, to: reopenedPlane)
        #expect(await composition.loadPlaneModule(missingValueInstance) == .unavailable(.requiredResourceMissing(missingResource)))
    }
}
