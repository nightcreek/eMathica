import Foundation
import CanvasCore
import FunctionDefinitions
import Sampling

public enum PlaneSamplingInspectionNotStartedReason: Hashable, Sendable {
    case formulaNotSubmitted
    case noCurrentFunction
}

public enum PlaneSamplingInspectionStart: Sendable {
    case sampled(PlaneFunctionSamplingTicket)
    case notStarted(PlaneSamplingInspectionNotStartedReason)
}

/// Same-generation Plane evidence passed to a sampling inspection capability.
public struct PlaneSamplingInspectionSnapshot: Sendable {
    public let start: PlaneSamplingInspectionStart
    public let samplingState: PlaneFunctionSamplingState
    public let displayedSourceBasis: CanvasCurveBasis?
    public let displayedStatus: CanvasCurvePresentationStatus
    public let viewConfigurationBasis: ViewConfigurationBasis

    public init(
        start: PlaneSamplingInspectionStart,
        samplingState: PlaneFunctionSamplingState,
        displayedSourceBasis: CanvasCurveBasis?,
        displayedStatus: CanvasCurvePresentationStatus,
        viewConfigurationBasis: ViewConfigurationBasis
    ) {
        self.start = start
        self.samplingState = samplingState
        self.displayedSourceBasis = displayedSourceBasis
        self.displayedStatus = displayedStatus
        self.viewConfigurationBasis = viewConfigurationBasis
    }
}

public enum PlaneSamplingInspectionMarkerLocation: Hashable, Sendable {
    case point(parameter: Double)
    case interval(lower: Double, upper: Double)
}

public struct PlaneSamplingInspectionMarker: Hashable, Sendable {
    public let label: String
    public let location: PlaneSamplingInspectionMarkerLocation

    public init(label: String, location: PlaneSamplingInspectionMarkerLocation) {
        self.label = label
        self.location = location
    }
}

public struct PlaneSamplingInspectionMarkerSet: Hashable, Sendable {
    public let functionDefinitionBasis: FunctionDefinitionBasis
    public let samplingGenerationIdentity: UUID
    public let viewConfigurationBasis: ViewConfigurationBasis
    public let markers: [PlaneSamplingInspectionMarker]

    public init(
        functionDefinitionBasis: FunctionDefinitionBasis,
        samplingGenerationIdentity: UUID,
        viewConfigurationBasis: ViewConfigurationBasis,
        markers: [PlaneSamplingInspectionMarker]
    ) {
        self.functionDefinitionBasis = functionDefinitionBasis
        self.samplingGenerationIdentity = samplingGenerationIdentity
        self.viewConfigurationBasis = viewConfigurationBasis
        self.markers = markers
    }
}

/// A domain-owned snapshot sent to an external Plane sampling operation.
/// Formula contents are intentionally omitted; the plugin receives bounded observations
/// and the source/view generations needed to associate its findings with the right graph.
public struct PlaneSamplingInspectionWireRequest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2
    public static let maximumObservationCount = 512

    public let schemaVersion: Int
    public let generationIdentity: UUID
    public let functionIdentity: UUID
    public let functionRevision: UInt64
    public let viewIdentity: UUID
    public let viewRevision: UInt64
    public let parameterLowerBound: Double
    public let parameterUpperBound: Double
    public let samplingStatus: String
    public let algorithmIdentifier: String
    public let algorithmVersion: UInt
    public let evaluatorMethod: String
    public let quality: String
    public let evaluationCount: Int
    public let refinementCount: Int
    public let omittedObservationCount: Int
    public let observations: [PlaneSamplingInspectionWireObservation]
    public let assessments: [PlaneSamplingInspectionWireAssessment]

    public init(snapshot: PlaneSamplingInspectionSnapshot, maximumObservations: Int = Self.maximumObservationCount) throws {
        guard (0...Self.maximumObservationCount).contains(maximumObservations),
              case .sampled(let startedTicket) = snapshot.start,
              let (currentTicket, result) = Self.currentResult(in: snapshot.samplingState),
              currentTicket.generationIdentity == startedTicket.generationIdentity,
              currentTicket.functionDefinitionBasis == startedTicket.functionDefinitionBasis,
              currentTicket.viewConfigurationBasis == snapshot.viewConfigurationBasis,
              let requestViewBasis = currentTicket.viewConfigurationBasis,
              requestViewBasis == snapshot.viewConfigurationBasis else {
            throw PlaneSamplingInspectionWireContractError.noCurrentSample
        }

        let facts = Self.wireObservations(from: result)
        let selected = facts.prefix(maximumObservations)
        let dropped = facts.count - selected.count
        let wireObservations = Array(selected)
        guard wireObservations.allSatisfy(\.containsOnlyFiniteNumbers) else {
            throw PlaneSamplingInspectionWireContractError.invalidSamplingEvidence
        }
        schemaVersion = Self.currentSchemaVersion
        generationIdentity = currentTicket.generationIdentity
        functionIdentity = currentTicket.functionDefinitionBasis.identity.rawValue
        functionRevision = currentTicket.functionDefinitionBasis.revision.rawValue
        viewIdentity = snapshot.viewConfigurationBasis.viewIdentity.rawValue
        viewRevision = snapshot.viewConfigurationBasis.revision
        parameterLowerBound = currentTicket.request.domain.lowerBound
        parameterUpperBound = currentTicket.request.domain.upperBound
        samplingStatus = Self.statusName(result.status)
        algorithmIdentifier = result.provenance.algorithmIdentifier
        algorithmVersion = result.provenance.algorithmVersion
        evaluatorMethod = result.provenance.evaluator.method
        quality = result.provenance.quality.rawValue
        evaluationCount = result.evaluationCount
        refinementCount = result.refinementCount
        omittedObservationCount = dropped
        observations = wireObservations
        assessments = result.assessments.map {
            PlaneSamplingInspectionWireAssessment(
                state: Self.assessmentName($0.state),
                reasons: $0.reasons.map(Self.assessmentReason).sorted()
            )
        }
    }

    private static func currentResult(
        in state: PlaneFunctionSamplingState
    ) -> (PlaneFunctionSamplingTicket, CurveSamplingContractResult)? {
        switch state {
        case .acceptedCurrentResult(let ticket, let result),
             .acceptedCurrentPartialResult(let ticket, let result):
            return (ticket, result)
        case .currentDefinitionSamplingFailure(_, let ticket, _, let result, _):
            guard let ticket, let result else { return nil }
            return (ticket, result)
        case .noDefinition, .samplingCurrentDefinition:
            return nil
        }
    }

    private static func statusName(_ status: CurveSamplingContractExecutionStatus) -> String {
        switch status {
        case .completed: "completed"
        case .partial(let reason): "partial.\(bounded(reason))"
        case .budgetExceeded(let limit): "budgetExceeded.\(bounded(limit))"
        case .cancelled: "cancelled"
        case .unsupported(let reason): "unsupported.\(bounded(reason))"
        case .evaluationFailure(let reason): "evaluationFailure.\(bounded(reason))"
        }
    }

    private static func wireObservations(from result: CurveSamplingContractResult) -> [PlaneSamplingInspectionWireObservation] {
        var records: [PlaneSamplingInspectionWireObservation] = []
        for branch in result.coverage.branches {
            let cuts = branch.partition.cuts
            for (index, disposition) in branch.dispositions.enumerated() {
                let label: String
                let detail: String?
                switch disposition {
                case .covered(let evidence): label = "covered"; detail = evidence.map { $0.uuidString }.joined(separator: ",")
                case .excluded(let evidence): label = "excluded"; detail = evidence.map { $0.uuidString }.joined(separator: ",")
                case .knownUndefined(let evidence): label = "knownUndefined"; detail = evidence.map { $0.uuidString }.joined(separator: ",")
                case .unknown(let reason): label = "unknown.\(String(describing: reason))"; detail = nil
                case .unexecuted(let reason): label = "unexecuted.\(String(describing: reason))"; detail = nil
                }
                if index.isMultiple(of: 2) {
                    let parameter = cuts[index / 2]
                    records.append(.init(kind: .point, parameter: parameter, outcome: label, detail: detail))
                } else {
                    let lower = cuts[index / 2]
                    let upper = cuts[index / 2 + 1]
                    records.append(.init(kind: .interval, detail: detail, lower: lower, upper: upper, decision: label))
                }
            }
        }
        records += result.evidence.map { evidence in
            .init(kind: .evidence, outcome: String(describing: evidence.strength), detail: "\(evidence.method); metric=\(String(describing: evidence.metric)); provider=\(evidence.provider.method)",
                  observedDeviation: evidence.observedValue,
                  tolerance: nil)
        }
        records += result.diagnostics.map { diagnostic in
            .init(kind: .diagnostic, parameter: diagnostic.parameter,
                  outcome: String(describing: diagnostic.kind))
        }
        return records
    }

    private static func assessmentName(_ state: CurveQualityAssessmentState) -> String {
        switch state { case .meets: "meets"; case .doesNotMeet: "doesNotMeet"; case .unknown: "unknown" }
    }

    private static func assessmentReason(_ reason: CurveQualityAssessmentReason) -> String {
        switch reason {
        case .noAcceptedBound: "noAcceptedBound"
        case .observationAboveTarget: "observationAboveTarget"
        case .missingCoverage: "missingCoverage"
        case .targetNotProduced: "targetNotProduced"
        }
    }

    private static func bounded(_ value: String) -> String {
        String(value.prefix(512))
    }
}

public struct PlaneSamplingInspectionWireAssessment: Codable, Equatable, Sendable {
    public let state: String
    public let reasons: [String]
    public init(state: String, reasons: [String]) { self.state = state; self.reasons = reasons }
}

public struct PlaneSamplingInspectionWireObservation: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case point
        case interval
        case evidence
        case diagnostic
    }

    public let kind: Kind
    public let parameter: Double?
    public let outcome: String?
    public let sampleX: Double?
    public let sampleY: Double?
    public let detail: String?
    public let lower: Double?
    public let midpoint: Double?
    public let upper: Double?
    public let observedDeviation: Double?
    public let tolerance: Double?
    public let decision: String?

    public init(
        kind: Kind,
        parameter: Double? = nil,
        outcome: String? = nil,
        sampleX: Double? = nil,
        sampleY: Double? = nil,
        detail: String? = nil,
        lower: Double? = nil,
        midpoint: Double? = nil,
        upper: Double? = nil,
        observedDeviation: Double? = nil,
        tolerance: Double? = nil,
        decision: String? = nil
    ) {
        self.kind = kind
        self.parameter = parameter
        self.outcome = outcome
        self.sampleX = sampleX
        self.sampleY = sampleY
        self.detail = detail
        self.lower = lower
        self.midpoint = midpoint
        self.upper = upper
        self.observedDeviation = observedDeviation
        self.tolerance = tolerance
        self.decision = decision
    }

    fileprivate var containsOnlyFiniteNumbers: Bool {
        let numbers = [parameter, sampleX, sampleY, lower, midpoint, upper, observedDeviation, tolerance].compactMap { $0 }
        return numbers.allSatisfy(\.isFinite)
    }
}

/// A remote plugin's proposed Plane annotations. The host revalidates every field before use.
public struct PlaneSamplingInspectionWireResponse: Codable, Equatable, Sendable {
    public static let maximumFindingCount = 256

    public let schemaVersion: Int
    public let generationIdentity: UUID
    public let findings: [Finding]

    public init(schemaVersion: Int = PlaneSamplingInspectionWireRequest.currentSchemaVersion, generationIdentity: UUID, findings: [Finding]) {
        self.schemaVersion = schemaVersion
        self.generationIdentity = generationIdentity
        self.findings = findings
    }

    public struct Finding: Codable, Equatable, Sendable {
        public enum LocationKind: String, Codable, Sendable {
            case point
            case interval
        }

        public let label: String
        public let locationKind: LocationKind
        public let parameter: Double?
        public let lower: Double?
        public let upper: Double?

        public init(label: String, parameter: Double) {
            self.label = label
            locationKind = .point
            self.parameter = parameter
            lower = nil
            upper = nil
        }

        public init(label: String, lower: Double, upper: Double) {
            self.label = label
            locationKind = .interval
            parameter = nil
            self.lower = lower
            self.upper = upper
        }
    }

    public func markerSet(
        matching request: PlaneSamplingInspectionWireRequest,
        snapshot: PlaneSamplingInspectionSnapshot
    ) throws -> PlaneSamplingInspectionMarkerSet {
        guard schemaVersion == PlaneSamplingInspectionWireRequest.currentSchemaVersion,
              generationIdentity == request.generationIdentity,
              case .sampled(let ticket) = snapshot.start,
              ticket.generationIdentity == request.generationIdentity,
              ticket.functionDefinitionBasis.identity.rawValue == request.functionIdentity,
              ticket.functionDefinitionBasis.revision.rawValue == request.functionRevision,
              snapshot.viewConfigurationBasis.viewIdentity.rawValue == request.viewIdentity,
              snapshot.viewConfigurationBasis.revision == request.viewRevision,
              ticket.request.domain.lowerBound == request.parameterLowerBound,
              ticket.request.domain.upperBound == request.parameterUpperBound,
              findings.count <= Self.maximumFindingCount else {
            throw PlaneSamplingInspectionWireContractError.responseDoesNotMatchSnapshot
        }

        let markers = try findings.map { finding -> PlaneSamplingInspectionMarker in
            let label = String(finding.label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(256))
            guard !label.isEmpty else { throw PlaneSamplingInspectionWireContractError.invalidFinding }
            let location: PlaneSamplingInspectionMarkerLocation
            switch finding.locationKind {
            case .point:
                guard let parameter = finding.parameter, parameter.isFinite,
                      finding.lower == nil, finding.upper == nil,
                      (request.parameterLowerBound...request.parameterUpperBound).contains(parameter) else {
                    throw PlaneSamplingInspectionWireContractError.invalidFinding
                }
                location = .point(parameter: parameter)
            case .interval:
                guard let lower = finding.lower, let upper = finding.upper,
                      finding.parameter == nil,
                      lower.isFinite, upper.isFinite, lower <= upper,
                      lower >= request.parameterLowerBound, upper <= request.parameterUpperBound else {
                    throw PlaneSamplingInspectionWireContractError.invalidFinding
                }
                location = .interval(lower: lower, upper: upper)
            }
            return PlaneSamplingInspectionMarker(label: label, location: location)
        }

        return PlaneSamplingInspectionMarkerSet(
            functionDefinitionBasis: ticket.functionDefinitionBasis,
            samplingGenerationIdentity: ticket.generationIdentity,
            viewConfigurationBasis: snapshot.viewConfigurationBasis,
            markers: markers
        )
    }
}

public enum PlaneSamplingInspectionWireContractError: Error, Equatable, Sendable {
    case noCurrentSample
    case invalidSamplingEvidence
    case responseDoesNotMatchSnapshot
    case invalidFinding
}
