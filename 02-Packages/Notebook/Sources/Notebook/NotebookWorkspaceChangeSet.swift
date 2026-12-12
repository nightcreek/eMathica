import DocumentModel
import Foundation

/// Stable identities affected by one immutable workspace candidate transition.
/// IDs are ordered using their appearance in the before/after workspace values.
public struct NotebookWorkspaceChangeSet: Codable, Equatable, Sendable {
    public let workspaceID: NotebookID
    public let titleChanged: Bool
    public let insertedPageIDs: [NotebookPageID]
    public let removedPageIDs: [NotebookPageID]
    public let updatedPageIDs: [NotebookPageID]
    public let insertedModuleInstanceIDs: [NotebookModuleInstanceID]
    public let removedModuleInstanceIDs: [NotebookModuleInstanceID]
    public let movedModuleInstanceIDs: [NotebookModuleInstanceID]
    public let updatedModuleInstanceIDs: [NotebookModuleInstanceID]
    public let insertedDependencyIDs: [NotebookDependencyID]
    public let removedDependencyIDs: [NotebookDependencyID]
    public let updatedDependencyIDs: [NotebookDependencyID]

    public var isEmpty: Bool {
        !titleChanged && insertedPageIDs.isEmpty && removedPageIDs.isEmpty && updatedPageIDs.isEmpty
            && insertedModuleInstanceIDs.isEmpty && removedModuleInstanceIDs.isEmpty
            && movedModuleInstanceIDs.isEmpty && updatedModuleInstanceIDs.isEmpty
            && insertedDependencyIDs.isEmpty && removedDependencyIDs.isEmpty && updatedDependencyIDs.isEmpty
    }

    public init(from before: NotebookWorkspace, to after: NotebookWorkspace) throws {
        guard before.id == after.id else {
            throw NotebookWorkspaceError.changeSetAcrossDifferentWorkspaces
        }
        try before.validating()
        try after.validating()

        workspaceID = before.id
        titleChanged = before.title != after.title

        let oldPages = Dictionary(uniqueKeysWithValues: before.pages.map { ($0.id, $0) })
        let newPages = Dictionary(uniqueKeysWithValues: after.pages.map { ($0.id, $0) })
        insertedPageIDs = after.pages.map(\.id).filter { oldPages[$0] == nil }
        removedPageIDs = before.pages.map(\.id).filter { newPages[$0] == nil }
        updatedPageIDs = after.pages.compactMap { page in
            guard let old = oldPages[page.id], old != page else { return nil }
            return page.id
        }

        let oldInstances = Dictionary(uniqueKeysWithValues: before.moduleInstances.map { ($0.id, $0) })
        let newInstances = Dictionary(uniqueKeysWithValues: after.moduleInstances.map { ($0.id, $0) })
        insertedModuleInstanceIDs = after.moduleInstances.map(\.id).filter { oldInstances[$0] == nil }
        removedModuleInstanceIDs = before.moduleInstances.map(\.id).filter { newInstances[$0] == nil }
        updatedModuleInstanceIDs = after.moduleInstances.compactMap { instance in
            guard let old = oldInstances[instance.id], old != instance else { return nil }
            return instance.id
        }

        let oldPlacement = Self.placements(in: before)
        let newPlacement = Self.placements(in: after)
        movedModuleInstanceIDs = after.moduleInstances.compactMap { instance in
            guard let old = oldPlacement[instance.id], let new = newPlacement[instance.id],
                  old.pageID != new.pageID || old.index != new.index else { return nil }
            return instance.id
        }

        let oldDependencies = Dictionary(uniqueKeysWithValues: before.dependencies.map { ($0.id, $0) })
        let newDependencies = Dictionary(uniqueKeysWithValues: after.dependencies.map { ($0.id, $0) })
        insertedDependencyIDs = after.dependencies.map(\.id).filter { oldDependencies[$0] == nil }
        removedDependencyIDs = before.dependencies.map(\.id).filter { newDependencies[$0] == nil }
        updatedDependencyIDs = after.dependencies.compactMap { dependency in
            guard let old = oldDependencies[dependency.id], old != dependency else { return nil }
            return dependency.id
        }
    }

    private struct Placement {
        let pageID: NotebookPageID
        let index: Int
    }

    private static func placements(in workspace: NotebookWorkspace) -> [NotebookModuleInstanceID: Placement] {
        var result: [NotebookModuleInstanceID: Placement] = [:]
        for page in workspace.pages {
            for (index, instanceID) in page.moduleInstanceIDs.enumerated() {
                result[instanceID] = Placement(pageID: page.id, index: index)
            }
        }
        return result
    }
}

/// Why a committed workspace revision transition was produced.
public enum NotebookWorkspaceChangeCause: String, Codable, Sendable {
    case edit
    case undo
    case redo
    case reload
}

/// A serializable trace record for one committed Notebook snapshot transition.
/// Hosts create this only after the `DocumentHistory` commit/save succeeds and persist it in
/// their chosen change-log store; it does not itself commit or save workspace content.
public struct NotebookWorkspaceChangeRecord: Codable, Equatable, Sendable {
    public let id: UUID
    public let documentID: DocumentID
    public let workspaceID: NotebookID
    public let baseRevision: DocumentRevision
    public let revision: DocumentRevision
    public let recordedAt: Date
    public let cause: NotebookWorkspaceChangeCause
    public let changes: NotebookWorkspaceChangeSet

    public init(
        id: UUID = UUID(),
        from before: NotebookWorkspaceSnapshot,
        to after: NotebookWorkspaceSnapshot,
        cause: NotebookWorkspaceChangeCause,
        recordedAt: Date = Date()
    ) throws {
        guard before.documentID == after.documentID else {
            throw NotebookWorkspaceError.changeRecordAcrossDocuments
        }
        guard before.content.id == after.content.id else {
            throw NotebookWorkspaceError.changeRecordAcrossWorkspaces
        }
        guard after.revision > before.revision else {
            throw NotebookWorkspaceError.changeRecordDidNotAdvanceRevision
        }
        guard recordedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw NotebookWorkspaceError.invalidChangeRecordDate
        }
        self.id = id
        documentID = before.documentID
        workspaceID = before.content.id
        baseRevision = before.revision
        revision = after.revision
        self.recordedAt = recordedAt
        self.cause = cause
        changes = try NotebookWorkspaceChangeSet(from: before.content, to: after.content)
    }

    private enum CodingKeys: String, CodingKey {
        case id, documentIDRawValue, workspaceID, baseRevisionRawValue, revisionRawValue
        case recordedAt, cause, changes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decode(UUID.self, forKey: .id)
        let decodedDocumentID = DocumentID(rawValue: try container.decode(UUID.self, forKey: .documentIDRawValue))
        let decodedWorkspaceID = try container.decode(NotebookID.self, forKey: .workspaceID)
        let decodedBaseRevision = DocumentRevision(rawValue: try container.decode(UInt64.self, forKey: .baseRevisionRawValue))
        let decodedRevision = DocumentRevision(rawValue: try container.decode(UInt64.self, forKey: .revisionRawValue))
        let decodedDate = try container.decode(Date.self, forKey: .recordedAt)
        let decodedCause = try container.decode(NotebookWorkspaceChangeCause.self, forKey: .cause)
        let decodedChanges = try container.decode(NotebookWorkspaceChangeSet.self, forKey: .changes)
        guard decodedRevision > decodedBaseRevision,
              decodedDate.timeIntervalSinceReferenceDate.isFinite,
              decodedChanges.workspaceID == decodedWorkspaceID else {
            throw NotebookWorkspaceError.invalidChangeRecord
        }
        id = decodedID
        documentID = decodedDocumentID
        workspaceID = decodedWorkspaceID
        baseRevision = decodedBaseRevision
        revision = decodedRevision
        recordedAt = decodedDate
        cause = decodedCause
        changes = decodedChanges
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(documentID.rawValue, forKey: .documentIDRawValue)
        try container.encode(workspaceID, forKey: .workspaceID)
        try container.encode(baseRevision.rawValue, forKey: .baseRevisionRawValue)
        try container.encode(revision.rawValue, forKey: .revisionRawValue)
        try container.encode(recordedAt, forKey: .recordedAt)
        try container.encode(cause, forKey: .cause)
        try container.encode(changes, forKey: .changes)
    }
}
