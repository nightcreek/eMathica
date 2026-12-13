/// A host-owned session for one immutable workspace and one exclusively owned adapter
/// namespace. The host must not load/release these module IDs through another session or
/// through the underlying catalog while this owner is alive.
public actor NotebookPageModuleSession {
    public enum SessionError: Error, Equatable, Sendable {
        case operationInProgress
        case moduleCannotBeReleased(NotebookModuleInstanceID)
    }

    public enum Activation: Hashable, Sendable {
        case unchanged(activePageID: NotebookPageID)
        case activated(target: NotebookModulePageLoadReport, previousRelease: NotebookModulePageReleaseReport?)
        case cancelled(target: NotebookModulePageLoadReport, cleanup: NotebookModulePageReleaseReport)
    }

    public private(set) var activePageID: NotebookPageID?
    private let workspace: NotebookWorkspace
    private let catalog: NotebookModuleCatalog
    private let resolver: NotebookModuleReferenceResolver
    private var operationInProgress = false

    /// Starts with no loaded pages. Use a separate exclusively owned catalog/adapter scope
    /// for each live owner, and call deactivate before replacing this immutable workspace.
    public init(
        workspace: NotebookWorkspace, catalog: NotebookModuleCatalog,
        resolving resolver: @escaping NotebookModuleReferenceResolver
    ) throws {
        try workspace.validating()
        self.workspace = workspace
        self.catalog = catalog
        self.resolver = resolver
    }

    /// Loads a cold target, then adopts it and releases the previous page. A cancelled
    /// restoration leaves the current page intact; once adopted, old-page release finishes
    /// even if the caller cancels. Modules with non-cancellation failures remain diagnostic
    /// outcomes, not blockers to navigating to the page.
    @discardableResult
    public func activate(_ pageID: NotebookPageID) async throws -> Activation {
        try begin()
        defer { operationInProgress = false }
        let previous = activePageID
        guard previous != pageID else { return .unchanged(activePageID: pageID) }
        try validateReleaseCapabilities(on: pageID)
        let transition = try await catalog.transitionPage(
            from: previous, to: pageID, in: workspace, retention: .keepPreviousLoaded,
            targetCancellation: .releaseLoadedTargetIfCancelled, resolving: resolver
        )
        if let cleanup = transition.cancelledTargetCleanup {
            return .cancelled(target: transition.targetPageLoad, cleanup: cleanup)
        }
        activePageID = pageID
        let previousRelease: NotebookModulePageReleaseReport?
        if let previous { previousRelease = try await release(previous) }
        else { previousRelease = nil }
        return .activated(target: transition.targetPageLoad, previousRelease: previousRelease)
    }

    /// Leaves the session open but unloaded. A repeat does not issue another release.
    @discardableResult
    public func deactivate() async throws -> NotebookModulePageReleaseReport? {
        try begin()
        defer { operationInProgress = false }
        guard let pageID = activePageID else { return nil }
        activePageID = nil
        return try await release(pageID)
    }

    private func begin() throws {
        guard !operationInProgress else { throw SessionError.operationInProgress }
        try Task.checkCancellation()
        operationInProgress = true
    }

    private func validateReleaseCapabilities(on pageID: NotebookPageID) throws {
        guard let page = workspace.page(id: pageID) else { throw NotebookWorkspaceError.pageNotFound(pageID) }
        for id in page.moduleInstanceIDs {
            guard let instance = workspace.moduleInstance(id: id) else { throw NotebookWorkspaceError.moduleNotFound(id) }
            guard let descriptor = catalog.descriptor(for: instance.moduleType),
                  descriptor.capabilities.contains(.restore) else { continue }
            // Unregistered and non-restorable modules cannot acquire a session. A provider
            // that may acquire without release is not suitable for this bounded owner.
            guard descriptor.capabilities.contains(.onDemandRelease) else {
                throw SessionError.moduleCannotBeReleased(id)
            }
        }
    }

    private func release(_ pageID: NotebookPageID) async throws -> NotebookModulePageReleaseReport {
        let cleanup = Task { try await catalog.releaseModules(onPage: pageID, in: workspace) }
        return try await cleanup.value
    }
}
