import DocumentModel
import Persistence
import Testing

@Suite("Partition compatibility admission")
struct PartitionCompatibilityTests {
    private let capabilities = [PartitionCodecCapability(
        identifier: "geometry",
        contentType: "org.emathica.geometry.points-circles",
        readableVersions: 1...1,
        writableVersion: 1
    )]

    @Test func optionalUnknownIsOpaqueWhileKnownTypedEditAndFullResaveRemainSeparate() {
        let geometry = PartitionPayload(identifier: "geometry", contentType: "org.emathica.geometry.points-circles", version: 1, bytes: [1])
        let opaque = PartitionPayload(identifier: "future.partition", contentType: "org.future.payload", version: 2, bytes: [0, 255])
        let resource = PartitionPayload(identifier: "future.resource", contentType: "application/octet-stream", version: 3, bytes: [9])
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [geometry, opaque, resource])
        let evidence = ArchiveAdmissionEvidence(
            impact: .completeKnownIndependent,
            requiredResourceIdentifiers: ["future.resource"],
            resourceManifestComplete: true
        )

        let result = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: evidence,
            editTargetIdentifier: "geometry",
            modifiedPartitionIdentifiers: ["geometry"]
        )
        #expect(result.partitions.first { $0.identifier == "geometry" }?.kind == .typedKnown)
        #expect(result.partitions.first { $0.identifier == "future.partition" }?.kind == .opaquePreserved)
        #expect(result.decodeEligibility == .eligible)
        #expect(result.preserveEligibility == .eligible)
        #expect(result.editEligibility == .eligible)
        #expect(result.fullResaveEligibility == .eligible)
    }

    @Test func unknownImpactAndMissingResourceDenyEditOrWholeArchiveResaveSeparately() {
        let geometry = PartitionPayload(identifier: "geometry", contentType: "org.emathica.geometry.points-circles", version: 1, bytes: [1])
        let opaque = PartitionPayload(identifier: "future.partition", contentType: "org.future.payload", version: 2, bytes: [0, 255])
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [geometry, opaque])
        let evidence = ArchiveAdmissionEvidence(
            impact: .impactUnknown,
            requiredResourceIdentifiers: ["future.resource"],
            resourceManifestComplete: true
        )
        let result = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: evidence,
            editTargetIdentifier: "geometry",
            modifiedPartitionIdentifiers: ["geometry"]
        )
        #expect(result.canReadKnownContent)
        #expect(result.decodeEligibility == .eligible)
        #expect(result.editEligibility == .denied(.impactUnknown))
        #expect(result.fullResaveEligibility == .denied(.requiredResourceMissing("future.resource")))

        let affected = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: ArchiveAdmissionEvidence(impact: .knownAffected, resourceManifestComplete: true),
            editTargetIdentifier: "geometry",
            modifiedPartitionIdentifiers: ["geometry"]
        )
        #expect(affected.editEligibility == .denied(.knownAffectedWithoutRewrite))
        #expect(affected.fullResaveEligibility == .denied(.knownAffectedWithoutRewrite))
    }

    @Test func requiredUnknownCannotBeInstalledAndAdmissionIsSnapshotBound() {
        let geometry = PartitionPayload(identifier: "geometry", contentType: "org.emathica.geometry.points-circles", version: 1, bytes: [1])
        let future = PartitionPayload(identifier: "future.partition", contentType: "org.future.payload", version: 2, bytes: [7])
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [geometry, future])
        let evidence = ArchiveAdmissionEvidence(
            requiredPartitionIdentifiers: ["future.partition"],
            impact: .completeKnownIndependent,
            resourceManifestComplete: true
        )
        let result = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: evidence,
            editTargetIdentifier: "geometry"
        )
        #expect(result.partitions.first { $0.identifier == "future.partition" }?.kind == .unsupportedRequired)
        #expect(result.editableInstallEligibility == .denied(.requiredPartitionUnsupported))
        #expect(result.fullResaveEligibility == .denied(.requiredPartitionUnsupported))
        #expect(result.validateFreshness(for: snapshot, evidence: evidence) == .eligible)
        let changed = DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision,
                                       content: [geometry, PartitionPayload(identifier: "future.partition", contentType: "org.future.payload", version: 3, bytes: [7])])
        #expect(result.validateFreshness(for: changed, evidence: evidence) == .denied(.staleAdmission))
    }

    @Test func unknownFieldFallbackCanBeReportedAsOpaqueWithoutDroppingBytes() {
        let geometry = PartitionPayload(identifier: "geometry", contentType: "org.emathica.geometry.points-circles", version: 1, bytes: [1, 0xFE])
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [geometry])
        let result = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: ArchiveAdmissionEvidence(impact: .completeKnownIndependent, resourceManifestComplete: true),
            editTargetIdentifier: "geometry",
            forceOpaquePartitionIdentifiers: ["geometry"]
        )
        #expect(result.partitions.first?.kind == .opaquePreserved)
        #expect(result.partitions.first?.preserveEligibility == .eligible)
        #expect(result.editEligibility == .denied(.partitionNotEditable))
        #expect(snapshot.content.first?.bytes == [1, 0xFE])
    }

    @Test func invalidKnownPayloadIsClassifiedIncompatibleAndBlocksInstall() {
        let geometry = PartitionPayload(
            identifier: "geometry",
            contentType: "org.emathica.geometry.points-circles",
            version: 1,
            bytes: [0xFF]
        )
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [geometry])
        let result = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: ArchiveAdmissionEvidence(impact: .completeKnownIndependent, resourceManifestComplete: true),
            editTargetIdentifier: "geometry",
            incompatiblePartitionIdentifiers: ["geometry"]
        )

        #expect(result.partitions.first?.kind == .incompatible)
        #expect(result.partitions.first?.decodeEligibility == .denied(.invalidDomainPayload))
        #expect(result.editableInstallEligibility == .denied(.invalidDomainPayload))
        #expect(result.fullResaveEligibility == .denied(.invalidDomainPayload))
    }

    @Test func knownAffectedPartitionsAreEditableOnlyAsACompleteTypedWriteSet() {
        let geometry = PartitionPayload(
            identifier: "geometry",
            contentType: "org.emathica.geometry.points-circles",
            version: 1,
            bytes: [1]
        )
        let views = PartitionPayload(
            identifier: "plane.geometry-views",
            contentType: "org.emathica.plane.geometry-views",
            version: 1,
            bytes: [2]
        )
        let manifest = PartitionPayload(
            identifier: "compatibility.admission",
            contentType: "org.emathica.compatibility.admission-record",
            version: 1,
            bytes: [3]
        )
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial,
                                        content: [geometry, views, manifest])
        let capabilities = [
            PartitionCodecCapability(identifier: "geometry", contentType: geometry.contentType,
                                     readableVersions: 1...1, writableVersion: 1),
            PartitionCodecCapability(identifier: "plane.geometry-views", contentType: views.contentType,
                                     readableVersions: 1...1, writableVersion: 1),
            PartitionCodecCapability(identifier: "compatibility.admission", contentType: manifest.contentType,
                                     readableVersions: 1...1, writableVersion: 1),
        ]
        let evidence = ArchiveAdmissionEvidence(
            requiredPartitionIdentifiers: ["geometry", "plane.geometry-views"],
            impact: .knownAffected,
            resourceManifestComplete: true
        )
        let completeTargets: Set<String> = ["geometry", "plane.geometry-views", "compatibility.admission"]

        let complete = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: evidence,
            editTargetIdentifiers: completeTargets,
            modifiedPartitionIdentifiers: completeTargets
        )
        #expect(complete.editEligibility == .eligible)
        #expect(complete.fullResaveEligibility == .eligible)

        let incomplete = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: evidence,
            editTargetIdentifiers: ["geometry", "compatibility.admission"],
            modifiedPartitionIdentifiers: ["geometry", "compatibility.admission"]
        )
        #expect(incomplete.editEligibility == .denied(.knownAffectedWithoutRewrite))
        #expect(incomplete.fullResaveEligibility == .denied(.knownAffectedWithoutRewrite))
    }

    @Test func multiPartitionWriteSetDoesNotConvertUnknownImpactToKnown() {
        let geometry = PartitionPayload(identifier: "geometry", contentType: "org.emathica.geometry.points-circles", version: 1, bytes: [1])
        let views = PartitionPayload(identifier: "plane.geometry-views", contentType: "org.emathica.plane.geometry-views", version: 1, bytes: [2])
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [geometry, views])
        let targets: Set<String> = ["geometry", "plane.geometry-views"]
        let evidence = ArchiveAdmissionEvidence(
            requiredPartitionIdentifiers: targets,
            impact: .impactUnknown,
            resourceManifestComplete: true
        )
        let result = CompatibilityAdmissionEvaluator.evaluate(
            snapshot: snapshot,
            capabilities: [
                PartitionCodecCapability(identifier: "geometry", contentType: geometry.contentType,
                                         readableVersions: 1...1, writableVersion: 1),
                PartitionCodecCapability(identifier: "plane.geometry-views", contentType: views.contentType,
                                         readableVersions: 1...1, writableVersion: 1),
            ],
            evidence: evidence,
            editTargetIdentifiers: targets,
            modifiedPartitionIdentifiers: targets
        )

        #expect(result.editEligibility == .denied(.impactUnknown))
        #expect(result.fullResaveEligibility == .denied(.impactUnknown))
    }
}
