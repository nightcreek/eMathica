import DocumentModel

/// Identity of a dependency source without a resource's version pin.
public enum NotebookDependencySourceIdentity: Hashable, Sendable {
    case moduleInstance(NotebookModuleInstanceID)
    case documentObject(EntityID)
    case resource(provider: String, key: String)

    fileprivate init(_ source: NotebookDataSource) {
        switch source {
        case .moduleInstance(let id): self = .moduleInstance(id)
        case .documentObject(let reference): self = .documentObject(reference.entityID)
        case .resource(let reference): self = .resource(provider: reference.provider, key: reference.key)
        }
    }
}

public enum NotebookDependencyRouterError: Error, Equatable, Sendable {
    case emptySourceRevision
}

/// Host-authored notification that one source published a new revision.
public struct NotebookDependencySourceChange: Hashable, Sendable {
    public let source: NotebookDependencySourceIdentity
    public let revision: String

    public init(source: NotebookDependencySourceIdentity, revision: String) throws {
        guard !revision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NotebookDependencyRouterError.emptySourceRevision
        }
        self.source = source
        self.revision = revision
    }
}

/// A follow-source edge that should be re-resolved or recomputed by its owning module/host.
public struct NotebookDependencyRefresh: Hashable, Sendable {
    public let dependencyID: NotebookDependencyID
    public let consumerInstanceID: NotebookModuleInstanceID
    public let source: NotebookDependencySourceIdentity
    public let revision: String
    public let role: String

    public init(
        dependencyID: NotebookDependencyID,
        consumerInstanceID: NotebookModuleInstanceID,
        source: NotebookDependencySourceIdentity,
        revision: String,
        role: String
    ) {
        self.dependencyID = dependencyID
        self.consumerInstanceID = consumerInstanceID
        self.source = source
        self.revision = revision
        self.role = role
    }
}

/// Routes explicit host source changes through the saved workspace dependency graph.
/// It identifies affected consumers but never performs their calculation or mutation.
public enum NotebookDependencyRouter {
    public static func route(
        _ change: NotebookDependencySourceChange,
        in workspace: NotebookWorkspace
    ) throws -> [NotebookDependencyRefresh] {
        try workspace.validating()
        return workspace.dependencies.compactMap { dependency in
            guard dependency.updatePolicy == .followSource,
                  NotebookDependencySourceIdentity(dependency.source) == change.source else {
                return nil
            }
            return NotebookDependencyRefresh(
                dependencyID: dependency.id,
                consumerInstanceID: dependency.consumerInstanceID,
                source: change.source,
                revision: change.revision,
                role: dependency.role
            )
        }
    }
}
