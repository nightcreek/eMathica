import DocumentModel

/// Admission outcome for one archive partition. This describes behavior, not wire/API stability.
public enum PartitionAdmissionKind: String, Equatable, Sendable {
    case typedKnown
    case opaquePreserved
    case unsupportedRequired
    case incompatible
}

public enum AdmissionDenial: Equatable, Sendable {
    case noReadableCodec
    case unsupportedVersion
    case requiredPartitionUnsupported
    case invalidDomainPayload
    case noTypedContent
    case partitionNotEditable
    case knownAffectedWithoutRewrite
    case impactUnknown
    case resourceManifestIncomplete
    case requiredResourceMissing(String)
    case opaquePreservationUnavailable
    case codecCannotEncode(String)
    case staleAdmission
}

public enum AdmissionEligibility: Equatable, Sendable {
    case eligible
    case denied(AdmissionDenial)
}

/// A fixed, operation-local description of a typed codec. Persistence does not own schema meaning.
public struct PartitionCodecCapability: Equatable, Sendable {
    public let identifier: String
    public let contentType: String
    public let readableVersions: ClosedRange<UInt32>
    public let writableVersion: UInt32?

    public init(
        identifier: String,
        contentType: String,
        readableVersions: ClosedRange<UInt32>,
        writableVersion: UInt32?
    ) {
        self.identifier = identifier
        self.contentType = contentType
        self.readableVersions = readableVersions
        self.writableVersion = writableVersion
    }
}

/// Evidence supplied by the archive/domain integration for this exact admitted snapshot.
/// Resource identifiers refer to payloads carried by this bounded single-file archive slice.
public struct ArchiveAdmissionEvidence: Equatable, Sendable {
    public enum Impact: String, Equatable, Sendable {
        case completeKnownIndependent
        case knownAffected
        case impactUnknown
    }

    public let requiredPartitionIdentifiers: Set<String>
    public let impact: Impact
    public let requiredResourceIdentifiers: Set<String>
    public let resourceManifestComplete: Bool
    public let opaquePreservationAvailable: Bool

    public init(
        requiredPartitionIdentifiers: Set<String> = [],
        impact: Impact,
        requiredResourceIdentifiers: Set<String> = [],
        resourceManifestComplete: Bool,
        opaquePreservationAvailable: Bool = true
    ) {
        self.requiredPartitionIdentifiers = requiredPartitionIdentifiers
        self.impact = impact
        self.requiredResourceIdentifiers = requiredResourceIdentifiers
        self.resourceManifestComplete = resourceManifestComplete
        self.opaquePreservationAvailable = opaquePreservationAvailable
    }
}

public struct PartitionAdmissionRecord: Equatable, Sendable {
    public let identifier: String
    public let contentType: String?
    public let version: UInt32?
    public let kind: PartitionAdmissionKind
    public let decodeEligibility: AdmissionEligibility
    public let preserveEligibility: AdmissionEligibility
    public let editEligibility: AdmissionEligibility
}

/// Snapshot-bound result. It must be recomputed if payload, descriptor, resource or impact evidence changes.
public struct CompatibilityAdmission: Equatable, Sendable {
    public let partitions: [PartitionAdmissionRecord]
    public let editableInstallEligibility: AdmissionEligibility
    public let decodeEligibility: AdmissionEligibility
    public let preserveEligibility: AdmissionEligibility
    public let editEligibility: AdmissionEligibility
    public let fullResaveEligibility: AdmissionEligibility
    public let canReadKnownContent: Bool

    private let sourceSnapshot: DocumentSnapshot<[PartitionPayload]>
    private let sourceEvidence: ArchiveAdmissionEvidence

    fileprivate init(
        partitions: [PartitionAdmissionRecord],
        editableInstallEligibility: AdmissionEligibility,
        decodeEligibility: AdmissionEligibility,
        preserveEligibility: AdmissionEligibility,
        editEligibility: AdmissionEligibility,
        fullResaveEligibility: AdmissionEligibility,
        canReadKnownContent: Bool,
        sourceSnapshot: DocumentSnapshot<[PartitionPayload]>,
        sourceEvidence: ArchiveAdmissionEvidence
    ) {
        self.partitions = partitions
        self.editableInstallEligibility = editableInstallEligibility
        self.decodeEligibility = decodeEligibility
        self.preserveEligibility = preserveEligibility
        self.editEligibility = editEligibility
        self.fullResaveEligibility = fullResaveEligibility
        self.canReadKnownContent = canReadKnownContent
        self.sourceSnapshot = sourceSnapshot
        self.sourceEvidence = sourceEvidence
    }

    public func validateFreshness(
        for snapshot: DocumentSnapshot<[PartitionPayload]>,
        evidence: ArchiveAdmissionEvidence
    ) -> AdmissionEligibility {
        guard snapshot == sourceSnapshot, evidence == sourceEvidence else {
            return .denied(.staleAdmission)
        }
        return .eligible
    }
}

/// Descriptor and evidence assessment only. Domain codecs perform decoding and report opaque/incompatible
/// payload identifiers back through the explicit sets; no global codec registry or domain semantics exist here.
public enum CompatibilityAdmissionEvaluator {
    public static func evaluate(
        snapshot: DocumentSnapshot<[PartitionPayload]>,
        capabilities: [PartitionCodecCapability],
        evidence: ArchiveAdmissionEvidence,
        editTargetIdentifier: String?,
        modifiedPartitionIdentifiers: Set<String> = [],
        forceOpaquePartitionIdentifiers: Set<String> = [],
        incompatiblePartitionIdentifiers: Set<String> = []
    ) -> CompatibilityAdmission {
        evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: evidence,
            editTargetIdentifiers: editTargetIdentifier.map { [$0] } ?? [],
            modifiedPartitionIdentifiers: modifiedPartitionIdentifiers,
            forceOpaquePartitionIdentifiers: forceOpaquePartitionIdentifiers,
            incompatiblePartitionIdentifiers: incompatiblePartitionIdentifiers,
            requiresAllModifiedPartitionsToBeTargets: false
        )
    }

    /// Evaluates an authoring transaction that rewrites a complete set of typed partitions together.
    /// For known cross-partition impact, every required partition must be in the write set. Unknown
    /// impact remains denied even when the caller lists multiple targets.
    public static func evaluate(
        snapshot: DocumentSnapshot<[PartitionPayload]>,
        capabilities: [PartitionCodecCapability],
        evidence: ArchiveAdmissionEvidence,
        editTargetIdentifiers: Set<String>,
        modifiedPartitionIdentifiers: Set<String> = [],
        forceOpaquePartitionIdentifiers: Set<String> = [],
        incompatiblePartitionIdentifiers: Set<String> = []
    ) -> CompatibilityAdmission {
        evaluate(
            snapshot: snapshot,
            capabilities: capabilities,
            evidence: evidence,
            editTargetIdentifiers: editTargetIdentifiers,
            modifiedPartitionIdentifiers: modifiedPartitionIdentifiers,
            forceOpaquePartitionIdentifiers: forceOpaquePartitionIdentifiers,
            incompatiblePartitionIdentifiers: incompatiblePartitionIdentifiers,
            requiresAllModifiedPartitionsToBeTargets: true
        )
    }

    private static func evaluate(
        snapshot: DocumentSnapshot<[PartitionPayload]>,
        capabilities: [PartitionCodecCapability],
        evidence: ArchiveAdmissionEvidence,
        editTargetIdentifiers: Set<String>,
        modifiedPartitionIdentifiers: Set<String>,
        forceOpaquePartitionIdentifiers: Set<String>,
        incompatiblePartitionIdentifiers: Set<String>,
        requiresAllModifiedPartitionsToBeTargets: Bool
    ) -> CompatibilityAdmission {
        let capabilityByID = Dictionary(capabilities.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        let payloadByID = Dictionary(snapshot.content.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        let presentIDs = Set(payloadByID.keys)
        let completeKnownRewrite = editTargetIdentifiers.count > 1
            && !evidence.requiredPartitionIdentifiers.isEmpty
            && evidence.requiredPartitionIdentifiers.isSubset(of: editTargetIdentifiers)

        var records: [PartitionAdmissionRecord] = []
        for payload in snapshot.content {
            let capability = capabilityByID[payload.identifier]
            let descriptorMatches = capability.map {
                $0.contentType == payload.contentType && $0.readableVersions.contains(payload.version)
            } ?? false
            let kind: PartitionAdmissionKind
            if incompatiblePartitionIdentifiers.contains(payload.identifier) {
                kind = .incompatible
            } else if forceOpaquePartitionIdentifiers.contains(payload.identifier) {
                kind = evidence.requiredPartitionIdentifiers.contains(payload.identifier) ? .unsupportedRequired : .opaquePreserved
            } else if descriptorMatches {
                kind = .typedKnown
            } else {
                kind = evidence.requiredPartitionIdentifiers.contains(payload.identifier) ? .unsupportedRequired : .opaquePreserved
            }

            let decode: AdmissionEligibility
            let preserve: AdmissionEligibility = evidence.opaquePreservationAvailable
                ? .eligible : .denied(.opaquePreservationUnavailable)
            let edit: AdmissionEligibility
            switch kind {
            case .typedKnown:
                decode = .eligible
                if !editTargetIdentifiers.contains(payload.identifier) {
                    edit = .denied(.partitionNotEditable)
                } else {
                    switch evidence.impact {
                    case .completeKnownIndependent: edit = .eligible
                    case .knownAffected:
                        edit = completeKnownRewrite ? .eligible : .denied(.knownAffectedWithoutRewrite)
                    case .impactUnknown: edit = .denied(.impactUnknown)
                    }
                }
            case .opaquePreserved:
                decode = .denied(.noReadableCodec)
                edit = .denied(.partitionNotEditable)
            case .unsupportedRequired:
                decode = .denied(.requiredPartitionUnsupported)
                edit = .denied(.requiredPartitionUnsupported)
            case .incompatible:
                decode = .denied(.invalidDomainPayload)
                edit = .denied(.invalidDomainPayload)
            }
            records.append(PartitionAdmissionRecord(
                identifier: payload.identifier,
                contentType: payload.contentType,
                version: payload.version,
                kind: kind,
                decodeEligibility: decode,
                preserveEligibility: preserve,
                editEligibility: edit
            ))
        }

        for missingID in evidence.requiredPartitionIdentifiers.subtracting(presentIDs).sorted() {
            records.append(PartitionAdmissionRecord(
                identifier: missingID,
                contentType: nil,
                version: nil,
                kind: .unsupportedRequired,
                decodeEligibility: .denied(.requiredPartitionUnsupported),
                preserveEligibility: .denied(.requiredPartitionUnsupported),
                editEligibility: .denied(.requiredPartitionUnsupported)
            ))
        }
        records.sort { $0.identifier < $1.identifier }

        let hasTypedContent = records.contains { $0.kind == .typedKnown }
        let hasBlockingPartition = records.contains { $0.kind == .unsupportedRequired || $0.kind == .incompatible }
        let blockingDenial: AdmissionDenial = records.contains(where: { $0.kind == .incompatible })
            ? .invalidDomainPayload
            : .requiredPartitionUnsupported
        let install: AdmissionEligibility = hasBlockingPartition
            ? .denied(blockingDenial)
            : (!hasTypedContent ? .denied(.noTypedContent) : .eligible)
        let decode: AdmissionEligibility = hasTypedContent && !hasBlockingPartition
            ? .eligible : .denied(hasBlockingPartition ? blockingDenial : .noTypedContent)
        let preserve: AdmissionEligibility = evidence.opaquePreservationAvailable
            ? .eligible : .denied(.opaquePreservationUnavailable)

        let edit: AdmissionEligibility
        if editTargetIdentifiers.isEmpty {
            edit = .denied(.partitionNotEditable)
        } else {
            let targets = records.filter { editTargetIdentifiers.contains($0.identifier) }
            if targets.count != editTargetIdentifiers.count {
                edit = .denied(.partitionNotEditable)
            } else if requiresAllModifiedPartitionsToBeTargets,
                      !modifiedPartitionIdentifiers.isSubset(of: editTargetIdentifiers) {
                edit = .denied(.partitionNotEditable)
            } else if let denial = targets.compactMap({ record -> AdmissionDenial? in
                guard case let .denied(reason) = record.editEligibility else { return nil }
                return reason
            }).first {
                edit = .denied(denial)
            } else {
                edit = .eligible
            }
        }

        let fullResave: AdmissionEligibility
        if hasBlockingPartition {
            fullResave = .denied(blockingDenial)
        } else if !evidence.opaquePreservationAvailable {
            fullResave = .denied(.opaquePreservationUnavailable)
        } else if !evidence.resourceManifestComplete {
            fullResave = .denied(.resourceManifestIncomplete)
        } else if let missing = evidence.requiredResourceIdentifiers.subtracting(presentIDs).sorted().first {
            fullResave = .denied(.requiredResourceMissing(missing))
        } else {
            switch evidence.impact {
            case .completeKnownIndependent:
                if let unwritable = modifiedPartitionIdentifiers.first(where: { capabilityByID[$0]?.writableVersion == nil }) {
                    fullResave = .denied(.codecCannotEncode(unwritable))
                } else {
                    fullResave = .eligible
                }
            case .knownAffected:
                if completeKnownRewrite,
                   modifiedPartitionIdentifiers.isSubset(of: editTargetIdentifiers),
                   let unwritable = modifiedPartitionIdentifiers.first(where: { capabilityByID[$0]?.writableVersion == nil }) {
                    fullResave = .denied(.codecCannotEncode(unwritable))
                } else if completeKnownRewrite,
                          modifiedPartitionIdentifiers.isSubset(of: editTargetIdentifiers) {
                    fullResave = .eligible
                } else {
                    fullResave = .denied(.knownAffectedWithoutRewrite)
                }
            case .impactUnknown: fullResave = .denied(.impactUnknown)
            }
        }

        return CompatibilityAdmission(
            partitions: records,
            editableInstallEligibility: install,
            decodeEligibility: decode,
            preserveEligibility: preserve,
            editEligibility: edit,
            fullResaveEligibility: fullResave,
            canReadKnownContent: hasTypedContent,
            sourceSnapshot: snapshot,
            sourceEvidence: evidence
        )
    }
}
