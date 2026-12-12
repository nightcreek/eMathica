import DocumentModel
import DocumentRuntime
import Geometry
import Foundation

public enum GeometryCrossDocumentCopyRejection: Equatable, Sendable {
    case staleSource
    case sourceOwnerMismatch
    case destinationDocumentMustDiffer
    case destinationOwnerMustDiffer
    case externalReferences([EntityID])
    case missingReference(EntityID)
    case missingCopySource(EntityID)
    case generatedIdentityCollision(EntityID)
    case invalidSource
}

public enum GeometryCrossDocumentCopyOutcome: Equatable, Sendable {
    case copied(
        content: GeometryContent<EntityID>,
        mapping: [EntityID: EntityID],
        sourceOwner: PersistedGeometryOwnerReference,
        destinationOwner: PersistedGeometryOwnerReference
    )
    case rejected(GeometryCrossDocumentCopyRejection)
}

/// Host-side owner adapter. Geometry sees local typed IDs; this layer verifies
/// source freshness/owners, allocates destination IDs, and installs the copy value.
public enum GeometryCrossDocumentCopier {
    public static func copy(
        sourceHistory: DocumentHistory<GeometryContent<EntityID>>,
        basedOn sourceBasis: DocumentCallbackBasis,
        sourceOwner: PersistedGeometryOwnerReference,
        destinationOwner: PersistedGeometryOwnerReference,
        destination: GeometryContent<EntityID>,
        selection: Set<EntityID>,
        assigning makeID: (EntityID) -> EntityID
    ) -> GeometryCrossDocumentCopyOutcome {
        do {
            try sourceHistory.validateCallback(sourceBasis)
        } catch {
            return .rejected(.staleSource)
        }
        guard sourceOwner.documentID == sourceHistory.current.documentID.rawValue else {
            return .rejected(.sourceOwnerMismatch)
        }
        guard sourceOwner != destinationOwner else {
            return .rejected(.destinationOwnerMustDiffer)
        }
        guard sourceOwner.documentID != destinationOwner.documentID else {
            return .rejected(.destinationDocumentMustDiffer)
        }

        let occupied = Set(destination.points.map(\.id) + destination.circles.map(\.id))
        do {
            let copied = try sourceHistory.current.content.copyingClosedSubgraph(
                selection,
                avoiding: occupied,
                assigning: makeID
            )
            let combined = try GeometryContent(
                points: destination.points + copied.content.points,
                circles: destination.circles + copied.content.circles
            )
            return .copied(
                content: combined,
                mapping: copied.mapping,
                sourceOwner: sourceOwner,
                destinationOwner: destinationOwner
            )
        } catch GeometryContentError<EntityID>.externalReferences(let references) {
            return .rejected(.externalReferences(references.map(\.key)))
        } catch GeometryContentError<EntityID>.missingReference(let reference) {
            return .rejected(.missingReference(reference.key))
        } catch GeometryContentError<EntityID>.missingCopySource(let id) {
            return .rejected(.missingCopySource(id))
        } catch GeometryContentError<EntityID>.generatedIdentityCollision(let id) {
            return .rejected(.generatedIdentityCollision(id))
        } catch {
            return .rejected(.invalidSource)
        }
    }
}
