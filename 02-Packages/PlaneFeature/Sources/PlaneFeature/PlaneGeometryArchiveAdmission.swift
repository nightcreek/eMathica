import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import GeometryPersistence
import Persistence
import MathSemantics

public enum PlaneGeometryArchiveAdmissionError: Error, Equatable, Sendable {
    case duplicatePartition(String)
    case missingPartition(String)
    case geometryNotReadable
    case viewContentNotReadable
    case admissionDenied(AdmissionDenial)
    case staleAdmission
    case geometryNotEditable
    case unsafeToResave(AdmissionDenial)
    case identityWouldRebind(EntityID)
}

/// A validated candidate for opening Plane Geometry author content from archive partitions.
public struct PlaneGeometryDocumentArchiveCandidate: Sendable {
    public let content: DocumentSnapshot<PlaneGeometryDocumentContent>
    public let admission: CompatibilityAdmission
    private let archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>
    private let manifest: GeometryAdmissionRecord
    private let evidence: ArchiveAdmissionEvidence
    private let hasWritableManifest: Bool

    fileprivate init(
        content: DocumentSnapshot<PlaneGeometryDocumentContent>,
        archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>,
        manifest: GeometryAdmissionRecord,
        evidence: ArchiveAdmissionEvidence,
        admission: CompatibilityAdmission,
        hasWritableManifest: Bool
    ) {
        self.content = content
        self.archiveSnapshot = archiveSnapshot
        self.manifest = manifest
        self.evidence = evidence
        self.admission = admission
        self.hasWritableManifest = hasWritableManifest
    }

    public func installEditable() throws -> PlaneGeometryDocumentArchiveSession {
        guard admission.editableInstallEligibility == .eligible else {
            if admission.partitions.contains(where: { $0.kind == .unsupportedRequired }) {
                throw PlaneGeometryArchiveAdmissionError.admissionDenied(.requiredPartitionUnsupported)
            }
            if admission.partitions.contains(where: { $0.kind == .incompatible }) {
                throw PlaneGeometryArchiveAdmissionError.admissionDenied(.invalidDomainPayload)
            }
            throw PlaneGeometryArchiveAdmissionError.admissionDenied(.noTypedContent)
        }
        return PlaneGeometryDocumentArchiveSession(
            documentSession: PlaneGeometryDocumentSession(restoring: content),
            archiveSnapshot: archiveSnapshot,
            manifest: manifest,
            evidence: evidence,
            admission: admission,
            hasWritableManifest: hasWritableManifest
        )
    }
}

/// Composes Geometry and Plane view partitions under one Document history and one admission decision.
public enum PlaneGeometryDocumentArchiveAdmission {
    fileprivate static let capabilities = [
        GeometryPartitionCodec.capability,
        PlaneGeometryDocumentArchiveCodec.viewsCapability,
        GeometryArchiveAdmission.manifestCapability,
    ]

    public static func open(
        _ archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>
    ) throws -> PlaneGeometryDocumentArchiveCandidate {
        var seen = Set<String>()
        for partition in archiveSnapshot.content where !seen.insert(partition.identifier).inserted {
            throw PlaneGeometryArchiveAdmissionError.duplicatePartition(partition.identifier)
        }
        guard archiveSnapshot.content.contains(where: { $0.identifier == GeometryPartitionCodec.identifier }) else {
            throw PlaneGeometryArchiveAdmissionError.missingPartition(GeometryPartitionCodec.identifier)
        }
        guard archiveSnapshot.content.contains(where: { $0.identifier == PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier }) else {
            throw PlaneGeometryArchiveAdmissionError.missingPartition(PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier)
        }
        guard archiveSnapshot.content.contains(where: { $0.identifier == GeometryArchiveAdmission.manifestIdentifier }) else {
            throw PlaneGeometryArchiveAdmissionError.missingPartition(GeometryArchiveAdmission.manifestIdentifier)
        }

        let geometryCandidate = try GeometryArchiveAdmission.open(archiveSnapshot)
        guard geometryCandidate.geometry != nil else {
            throw PlaneGeometryArchiveAdmissionError.geometryNotReadable
        }
        let typedPartitions = archiveSnapshot.content.filter {
            $0.identifier == GeometryPartitionCodec.identifier
                || $0.identifier == PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier
        }
        let content: DocumentSnapshot<PlaneGeometryDocumentContent>
        do {
            content = try PlaneGeometryDocumentArchiveCodec.decode(
                typedPartitions,
                documentID: archiveSnapshot.documentID,
                revision: archiveSnapshot.revision
            )
        } catch {
            throw PlaneGeometryArchiveAdmissionError.viewContentNotReadable
        }

        let manifest = geometryCandidate.manifest
        let required = Set(manifest.requiredPartitionIdentifiers).union([
            GeometryPartitionCodec.identifier,
            PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier,
        ])
        let evidence = makeEvidence(from: manifest, requiredPartitions: required)
        let manifestKind = geometryCandidate.admission.partitions.first {
            $0.identifier == GeometryArchiveAdmission.manifestIdentifier
        }?.kind
        let hasWritableManifest = manifestKind == .typedKnown
        let forceOpaque = manifestKind == .opaquePreserved ? [GeometryArchiveAdmission.manifestIdentifier] : []
        let incompatible = manifestKind == .incompatible ? [GeometryArchiveAdmission.manifestIdentifier] : []
        let admission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: persistenceSnapshot(archiveSnapshot),
            capabilities: capabilities,
            evidence: evidence,
            editTargetIdentifier: GeometryPartitionCodec.identifier,
            forceOpaquePartitionIdentifiers: Set(forceOpaque),
            incompatiblePartitionIdentifiers: Set(incompatible)
        )
        return PlaneGeometryDocumentArchiveCandidate(
            content: content,
            archiveSnapshot: archiveSnapshot,
            manifest: manifest,
            evidence: evidence,
            admission: admission,
            hasWritableManifest: hasWritableManifest
        )
    }

    /// Creates an admitted empty Geometry document for a new Plane workspace.
    public static func makeEmptySession(
        documentID: DocumentID = DocumentID(),
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest
    ) throws -> PlaneGeometryDocumentArchiveSession {
        let geometry = try GeometryContent<EntityID>(points: [], circles: [])
        let content = try PlaneGeometryDocumentContent(geometry: geometry, views: [firstView, secondView])
        let snapshot = DocumentSnapshot(documentID: documentID, revision: .initial, content: content)
        let partitions = try PlaneGeometryDocumentArchiveCodec.encode(snapshot)
        let manifest = try GeometryArchiveAdmission.makeManifestPayload(GeometryAdmissionRecord(
            requiredPartitionIdentifiers: [
                GeometryPartitionCodec.identifier,
                PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier,
            ],
            relationship: .completeIndependent,
            requiredResourceIdentifiers: [],
            resourceManifestComplete: true
        ))
        let archive = DocumentSnapshot(documentID: documentID, revision: .initial,
                                       content: partitions + [manifest])
        return try open(archive).installEditable()
    }

    fileprivate static func makeEvidence(
        from manifest: GeometryAdmissionRecord,
        requiredPartitions: Set<String>,
        editedEntityIDs: Set<UUID> = []
    ) -> ArchiveAdmissionEvidence {
        let impact: ArchiveAdmissionEvidence.Impact
        switch manifest.relationship {
        case .completeIndependent:
            impact = .completeKnownIndependent
        case let .referencesGeometryEntities(references):
            impact = editedEntityIDs.isEmpty || !editedEntityIDs.isDisjoint(with: references)
                ? .knownAffected : .completeKnownIndependent
        case .unknown:
            impact = .impactUnknown
        }
        return ArchiveAdmissionEvidence(
            requiredPartitionIdentifiers: requiredPartitions,
            impact: impact,
            requiredResourceIdentifiers: Set(manifest.requiredResourceIdentifiers),
            resourceManifestComplete: manifest.resourceManifestComplete
        )
    }

    fileprivate static func persistenceSnapshot(
        _ snapshot: DocumentSnapshot<[DocumentPartitionPayload]>
    ) -> DocumentSnapshot<[PartitionPayload]> {
        DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision, content: snapshot.content.map {
            PartitionPayload(identifier: $0.identifier, contentType: $0.contentType,
                             version: $0.version, bytes: $0.bytes)
        })
    }
}

public struct PlaneGeometryDocumentArchiveSession: Sendable {
    public private(set) var documentSession: PlaneGeometryDocumentSession
    public private(set) var archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>
    public private(set) var manifest: GeometryAdmissionRecord
    public private(set) var admission: CompatibilityAdmission

    private var evidence: ArchiveAdmissionEvidence
    private let hasWritableManifest: Bool

    public var current: DocumentSnapshot<PlaneGeometryDocumentContent> { documentSession.current }
    public var canUndo: Bool { documentSession.canUndo }
    public var canRedo: Bool { documentSession.canRedo }

    fileprivate init(
        documentSession: PlaneGeometryDocumentSession,
        archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>,
        manifest: GeometryAdmissionRecord,
        evidence: ArchiveAdmissionEvidence,
        admission: CompatibilityAdmission,
        hasWritableManifest: Bool
    ) {
        self.documentSession = documentSession
        self.archiveSnapshot = archiveSnapshot
        self.manifest = manifest
        self.evidence = evidence
        self.admission = admission
        self.hasWritableManifest = hasWritableManifest
    }

    @discardableResult
    public mutating func createCenterThroughCircle(
        _ request: PlaneCenterThroughCircleRequest,
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        guard hasWritableManifest else {
            throw PlaneGeometryArchiveAdmissionError.admissionDenied(.impactUnknown)
        }
        guard admission.validateFreshness(
            for: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(archiveSnapshot),
            evidence: evidence
        ) == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.staleAdmission
        }
        guard admission.editableInstallEligibility == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.geometryNotEditable
        }

        let currentGeometryIDs = Set(
            documentSession.current.content.geometry.points.map(\.id.rawValue)
                + documentSession.current.content.geometry.circles.map(\.id.rawValue)
        )
        let requestedIDs: Set<UUID> = [request.centerPointID.rawValue, request.throughPointID.rawValue, request.circleID.rawValue]
        if case let .referencesGeometryEntities(references) = manifest.relationship {
            let missingReferenceIDs = Set(references).subtracting(currentGeometryIDs)
            if let rebinding = requestedIDs.intersection(missingReferenceIDs).first {
                throw PlaneGeometryArchiveAdmissionError.identityWouldRebind(EntityID(rawValue: rebinding))
            }
        }

        var nextDocumentSession = documentSession
        let committed = try nextDocumentSession.createCenterThroughCircle(
            request,
            firstView: firstView,
            secondView: secondView,
            basedOn: expectedRevision
        )
        let nextManifest = try Self.manifestByUpdatingPlaneViewReferences(
            manifest, previousContent: documentSession.current.content, content: committed.content
        )
        let nextEvidence = PlaneGeometryDocumentArchiveAdmission.makeEvidence(
            from: nextManifest,
            requiredPartitions: Set(nextManifest.requiredPartitionIdentifiers).union([
                GeometryPartitionCodec.identifier,
                PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier,
            ]),
            editedEntityIDs: requestedIDs
        )
        let domainPartitions = try PlaneGeometryDocumentArchiveCodec.encode(committed)
        let manifestPayload = try GeometryArchiveAdmission.makeManifestPayload(nextManifest)
        let replacedIDs: Set<String> = [
            GeometryPartitionCodec.identifier,
            PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier,
            GeometryArchiveAdmission.manifestIdentifier,
        ]
        let nextArchiveSnapshot = DocumentSnapshot(
            documentID: committed.documentID,
            revision: committed.revision,
            content: archiveSnapshot.content.filter { !replacedIDs.contains($0.identifier) }
                + domainPartitions + [manifestPayload]
        )
        let writeTargets = replacedIDs
        let nextAdmission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(nextArchiveSnapshot),
            capabilities: PlaneGeometryDocumentArchiveAdmission.capabilities,
            evidence: nextEvidence,
            editTargetIdentifiers: writeTargets,
            modifiedPartitionIdentifiers: writeTargets
        )
        guard nextAdmission.editableInstallEligibility == .eligible,
              nextAdmission.editEligibility == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.admissionDenied(Self.denial(from: nextAdmission))
        }

        documentSession = nextDocumentSession
        archiveSnapshot = nextArchiveSnapshot
        manifest = nextManifest
        evidence = nextEvidence
        admission = nextAdmission
        return committed
    }

    @discardableResult
    public mutating func updateViews(
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        guard admission.validateFreshness(
            for: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(archiveSnapshot),
            evidence: evidence
        ) == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.staleAdmission
        }
        guard admission.editableInstallEligibility == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.geometryNotEditable
        }
        var nextDocumentSession = documentSession
        let committed = try nextDocumentSession.updateViews(
            firstView: firstView,
            secondView: secondView,
            basedOn: expectedRevision
        )
        guard committed.revision != documentSession.current.revision else { return committed }
        let state = try makeArchiveState(
            for: nextDocumentSession,
            replacing: documentSession.current.content,
            with: committed.content
        )
        documentSession = nextDocumentSession
        archiveSnapshot = state.archive
        manifest = state.manifest
        evidence = state.evidence
        admission = state.admission
        return committed
    }

    /// Commits and admits an exact point edit across Geometry, its references, and both view partitions.
    @discardableResult
    public mutating func updatePoint(
        _ id: EntityID,
        definition: FreePointDefinition,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        try updatePoint(id, definition: .exact(definition), basedOn: expectedRevision)
    }

    @discardableResult
    public mutating func updatePoint(
        _ id: EntityID,
        definition: ApproximateFreePointDefinition,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        try updatePoint(id, definition: .approximate(definition), basedOn: expectedRevision)
    }

    @discardableResult
    public mutating func updatePoint(
        _ id: EntityID,
        definition: GeometryPointDefinition,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        guard hasWritableManifest else {
            throw PlaneGeometryArchiveAdmissionError.admissionDenied(.impactUnknown)
        }
        guard admission.validateFreshness(
            for: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(archiveSnapshot),
            evidence: evidence
        ) == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.staleAdmission
        }
        guard admission.editableInstallEligibility == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.geometryNotEditable
        }
        var nextDocumentSession = documentSession
        let committed = try nextDocumentSession.updatePoint(
            id, definition: definition, basedOn: expectedRevision
        )
        guard committed.revision != documentSession.current.revision else { return committed }
        let state = try makeArchiveState(
            for: nextDocumentSession,
            replacing: documentSession.current.content,
            with: committed.content
        )
        documentSession = nextDocumentSession
        archiveSnapshot = state.archive
        manifest = state.manifest
        evidence = state.evidence
        admission = state.admission
        return committed
    }

    /// Deletes a point while preserving dependent definitions and their identity references.
    @discardableResult
    public mutating func removePoint(
        _ id: EntityID,
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        guard hasWritableManifest else {
            throw PlaneGeometryArchiveAdmissionError.admissionDenied(.impactUnknown)
        }
        guard admission.validateFreshness(
            for: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(archiveSnapshot),
            evidence: evidence
        ) == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.staleAdmission
        }
        guard admission.editableInstallEligibility == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.geometryNotEditable
        }
        var nextDocumentSession = documentSession
        let committed = try nextDocumentSession.removePoint(
            id,
            firstView: firstView,
            secondView: secondView,
            basedOn: expectedRevision
        )
        let state = try makeArchiveState(
            for: nextDocumentSession,
            replacing: documentSession.current.content,
            with: committed.content
        )
        documentSession = nextDocumentSession
        archiveSnapshot = state.archive
        manifest = state.manifest
        evidence = state.evidence
        admission = state.admission
        return committed
    }

    /// Removes one circle definition while preserving all referenced point objects.
    @discardableResult
    public mutating func removeCircle(
        _ id: EntityID,
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        guard hasWritableManifest else {
            throw PlaneGeometryArchiveAdmissionError.admissionDenied(.impactUnknown)
        }
        guard admission.validateFreshness(
            for: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(archiveSnapshot),
            evidence: evidence
        ) == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.staleAdmission
        }
        guard admission.editableInstallEligibility == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.geometryNotEditable
        }
        var nextDocumentSession = documentSession
        let committed = try nextDocumentSession.removeCircle(
            id,
            firstView: firstView,
            secondView: secondView,
            basedOn: expectedRevision
        )
        let state = try makeArchiveState(
            for: nextDocumentSession,
            replacing: documentSession.current.content,
            with: committed.content
        )
        documentSession = nextDocumentSession
        archiveSnapshot = state.archive
        manifest = state.manifest
        evidence = state.evidence
        admission = state.admission
        return committed
    }

    /// Removes one circle and only its existing point objects that no remaining circle references.
    @discardableResult
    public mutating func removeCircleAndUnsharedPoints(
        _ id: EntityID,
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        guard hasWritableManifest else {
            throw PlaneGeometryArchiveAdmissionError.admissionDenied(.impactUnknown)
        }
        guard admission.validateFreshness(
            for: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(archiveSnapshot),
            evidence: evidence
        ) == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.staleAdmission
        }
        guard admission.editableInstallEligibility == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.geometryNotEditable
        }
        var nextDocumentSession = documentSession
        let committed = try nextDocumentSession.removeCircleAndUnsharedPoints(
            id,
            firstView: firstView,
            secondView: secondView,
            basedOn: expectedRevision
        )
        let state = try makeArchiveState(
            for: nextDocumentSession,
            replacing: documentSession.current.content,
            with: committed.content
        )
        documentSession = nextDocumentSession
        archiveSnapshot = state.archive
        manifest = state.manifest
        evidence = state.evidence
        admission = state.admission
        return committed
    }

    @discardableResult
    public mutating func undo(basedOn expectedRevision: DocumentRevision) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        var nextDocumentSession = documentSession
        let committed = try nextDocumentSession.undo(basedOn: expectedRevision)
        let state = try makeArchiveState(
            for: nextDocumentSession,
            replacing: documentSession.current.content,
            with: committed.content
        )
        documentSession = nextDocumentSession
        archiveSnapshot = state.archive
        manifest = state.manifest
        evidence = state.evidence
        admission = state.admission
        return committed
    }

    @discardableResult
    public mutating func redo(basedOn expectedRevision: DocumentRevision) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        var nextDocumentSession = documentSession
        let committed = try nextDocumentSession.redo(basedOn: expectedRevision)
        let state = try makeArchiveState(
            for: nextDocumentSession,
            replacing: documentSession.current.content,
            with: committed.content
        )
        documentSession = nextDocumentSession
        archiveSnapshot = state.archive
        manifest = state.manifest
        evidence = state.evidence
        admission = state.admission
        return committed
    }

    public func validateArchiveSnapshotForPublication() throws -> DocumentSnapshot<[DocumentPartitionPayload]> {
        guard archiveSnapshot.documentID == current.documentID,
              archiveSnapshot.revision == current.revision,
              admission.validateFreshness(
                for: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(archiveSnapshot),
                evidence: evidence
              ) == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.staleAdmission
        }
        guard admission.fullResaveEligibility == .eligible else {
            if case let .denied(reason) = admission.fullResaveEligibility {
                throw PlaneGeometryArchiveAdmissionError.unsafeToResave(reason)
            }
            throw PlaneGeometryArchiveAdmissionError.geometryNotEditable
        }
        return archiveSnapshot
    }

    public func captureForPublication(
        to destination: SaveDestinationIdentity
    ) throws -> DocumentSaveCapture<PlaneGeometryDocumentContent> {
        _ = try validateArchiveSnapshotForPublication()
        return documentSession.captureForPublication(to: destination)
    }

    @discardableResult
    public mutating func acknowledgePublication(
        _ capture: DocumentSaveCapture<PlaneGeometryDocumentContent>,
        receipt: DocumentSavePublicationReceipt
    ) throws -> SaveAcknowledgement {
        try documentSession.acknowledgePublication(capture, receipt: receipt)
    }

    private func makeArchiveState(
        for nextSession: PlaneGeometryDocumentSession,
        replacing previousContent: PlaneGeometryDocumentContent,
        with content: PlaneGeometryDocumentContent
    ) throws -> (archive: DocumentSnapshot<[DocumentPartitionPayload]>, manifest: GeometryAdmissionRecord,
                 evidence: ArchiveAdmissionEvidence, admission: CompatibilityAdmission) {
        let nextManifest = try Self.manifestByUpdatingPlaneViewReferences(
            manifest, previousContent: previousContent, content: content
        )
        let entityIDs = Set(content.views.flatMap { view in
            Array(view.pointDisplayInstances.keys) + Array(view.circleDisplayInstances.keys)
        }.map(\.rawValue))
        let nextEvidence = PlaneGeometryDocumentArchiveAdmission.makeEvidence(
            from: nextManifest,
            requiredPartitions: Set(nextManifest.requiredPartitionIdentifiers),
            editedEntityIDs: entityIDs
        )
        let domainPartitions = try PlaneGeometryDocumentArchiveCodec.encode(nextSession.current)
        let manifestPayload = try GeometryArchiveAdmission.makeManifestPayload(nextManifest)
        let replacedIDs: Set<String> = [
            GeometryPartitionCodec.identifier,
            PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier,
            GeometryArchiveAdmission.manifestIdentifier,
        ]
        let archive = DocumentSnapshot(
            documentID: nextSession.current.documentID,
            revision: nextSession.current.revision,
            content: archiveSnapshot.content.filter { !replacedIDs.contains($0.identifier) }
                + domainPartitions + [manifestPayload]
        )
        let nextAdmission = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: PlaneGeometryDocumentArchiveAdmission.persistenceSnapshot(archive),
            capabilities: PlaneGeometryDocumentArchiveAdmission.capabilities,
            evidence: nextEvidence,
            editTargetIdentifiers: replacedIDs,
            modifiedPartitionIdentifiers: replacedIDs
        )
        guard nextAdmission.editableInstallEligibility == .eligible,
              nextAdmission.editEligibility == .eligible,
              nextAdmission.fullResaveEligibility == .eligible else {
            throw PlaneGeometryArchiveAdmissionError.admissionDenied(Self.denial(from: nextAdmission))
        }
        return (archive, nextManifest, nextEvidence, nextAdmission)
    }

    private static func manifestByUpdatingPlaneViewReferences(
        _ current: GeometryAdmissionRecord,
        previousContent: PlaneGeometryDocumentContent,
        content: PlaneGeometryDocumentContent
    ) throws -> GeometryAdmissionRecord {
        let previousIDs = Set(previousContent.views.flatMap { view in
            Array(view.pointDisplayInstances.keys) + Array(view.circleDisplayInstances.keys)
        }.map(\.rawValue))
        let displayedIDs = Set(content.views.flatMap { view in
            Array(view.pointDisplayInstances.keys) + Array(view.circleDisplayInstances.keys)
        }.map(\.rawValue))
        let referencedPointIDs = Set(content.geometry.circles.flatMap { circle in
            [circle.definition.center.key.rawValue, circle.definition.through.key.rawValue]
        })
        let geometryIDs = displayedIDs.union(referencedPointIDs)
        let relationship: GeometryAdmissionRecord.Relationship
        switch current.relationship {
        case .completeIndependent where geometryIDs.isEmpty:
            relationship = .completeIndependent
        case .completeIndependent:
            relationship = .referencesGeometryEntities(geometryIDs.sorted { $0.uuidString < $1.uuidString })
        case let .referencesGeometryEntities(existing):
            let updated = Set(existing).subtracting(previousIDs).union(geometryIDs)
            relationship = updated.isEmpty ? .completeIndependent
                : .referencesGeometryEntities(updated.sorted { $0.uuidString < $1.uuidString })
        case .unknown:
            relationship = .unknown
        }
        let required = Set(current.requiredPartitionIdentifiers).union([
            GeometryPartitionCodec.identifier,
            PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier,
        ])
        return GeometryAdmissionRecord(
            requiredPartitionIdentifiers: required.sorted(),
            relationship: relationship,
            requiredResourceIdentifiers: current.requiredResourceIdentifiers,
            resourceManifestComplete: current.resourceManifestComplete
        )
    }

    private static func denial(from admission: CompatibilityAdmission) -> AdmissionDenial {
        if let denied = admission.partitions.first(where: {
            if case .denied = $0.editEligibility { return true }
            return false
        }), case let .denied(reason) = denied.editEligibility {
            return reason
        }
        if admission.partitions.contains(where: { $0.kind == .unsupportedRequired }) {
            return .requiredPartitionUnsupported
        }
        return .partitionNotEditable
    }
}
