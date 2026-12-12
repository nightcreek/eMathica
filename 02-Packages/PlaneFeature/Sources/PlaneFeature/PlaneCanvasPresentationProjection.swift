import Foundation
import CanvasCore
import FunctionDefinitions
import Sampling

/// Projects Plane-accepted Producer-native candidates into read-only Canvas values.
public enum PlaneCanvasPresentationProjection {
    public static func makePresentation(from state: PlaneFunctionSamplingState,
                                        viewport: CanvasCartesianViewport) throws -> CanvasCurvePresentation {
        switch state {
        case .noDefinition:
            return CanvasCurvePresentation(sourceBasis: nil, status: .noGraph, segments: [], diagnostics: [], provenance: [], viewport: viewport)
        case .samplingCurrentDefinition(let ticket, let fallback):
            let target = try canvasBasis(ticket)
            guard let fallback else {
                return CanvasCurvePresentation(sourceBasis: nil, status: .samplingWithoutFallback(target: target), segments: [], diagnostics: [], viewport: viewport)
            }
            let basis = try canvasBasis(fallback.ticket)
            return CanvasCurvePresentation(sourceBasis: basis, status: .samplingWithFallback(target: target, fallback: basis),
                segments: segments(fallback.result), diagnostics: diagnostics(fallback.result, basis: basis),
                provenance: [provenance(fallback.result, basis: basis, role: .displayedGeometry)],
                coverage: coverage(fallback.result.coverage), qualityAssessments: qualityAssessments(fallback.result.contractRequest.targets, fallback.result.assessments), viewport: viewport)
        case .acceptedCurrentResult(let ticket, let result):
            let basis = try canvasBasis(ticket)
            return CanvasCurvePresentation(sourceBasis: basis, status: .current, segments: segments(result),
                diagnostics: diagnostics(result, basis: basis), provenance: [provenance(result, basis: basis, role: .displayedGeometry)],
                coverage: coverage(result.coverage), qualityAssessments: qualityAssessments(result.contractRequest.targets, result.assessments), viewport: viewport)
        case .acceptedCurrentPartialResult(let ticket, let result):
            let basis = try canvasBasis(ticket)
            return CanvasCurvePresentation(sourceBasis: basis, status: .currentPartial(terminalState(result.status)), segments: segments(result),
                diagnostics: diagnostics(result, basis: basis), provenance: [provenance(result, basis: basis, role: .displayedGeometry)],
                coverage: coverage(result.coverage), qualityAssessments: qualityAssessments(result.contractRequest.targets, result.assessments), viewport: viewport)
        case .currentDefinitionSamplingFailure(let functionBasis, let ticket, let status, let failureResult, let fallback):
            let target = try ticket.map(canvasBasis) ?? CanvasCurveBasis(sourceIdentity: functionBasis.identity.rawValue, sourceRevision: functionBasis.revision.rawValue)
            let failure = terminalState(status)
            guard let fallback else {
                return CanvasCurvePresentation(sourceBasis: nil, status: .failureWithoutFallback(target: target, failure: failure),
                    segments: [], diagnostics: failureResult.map { diagnostics($0, basis: target) } ?? [],
                    provenance: failureResult.map { [provenance($0, basis: target, role: .currentAttempt)] } ?? [],
                    coverage: failureResult.map { coverage($0.coverage) } ?? [],
                    qualityAssessments: failureResult.map { qualityAssessments($0.contractRequest.targets, $0.assessments) } ?? [], viewport: viewport)
            }
            let basis = try canvasBasis(fallback.ticket)
            return CanvasCurvePresentation(sourceBasis: basis, status: .failureWithFallback(target: target, failure: failure, fallback: basis),
                segments: segments(fallback.result), diagnostics: failureResult.map { diagnostics($0, basis: target) } ?? [],
                provenance: [provenance(fallback.result, basis: basis, role: .displayedGeometry)]
                    + (failureResult.map { [provenance($0, basis: target, role: .currentAttempt)] } ?? []),
                coverage: coverage(fallback.result.coverage), qualityAssessments: qualityAssessments(fallback.result.contractRequest.targets, fallback.result.assessments), viewport: viewport)
        }
    }

    /// Caller must obtain the candidate through Plane acceptance before projecting it.
    public static func makePresentation(from result: CurveSamplingContractResult,
                                        viewport: CanvasCartesianViewport) throws -> CanvasCurvePresentation {
        let r = result.contractRequest
        let basis = CanvasCurveBasis(sourceIdentity: r.sourceBasis.sourceIdentity, sourceRevision: r.sourceBasis.revision,
            evaluatorRevision: r.evaluator.revision,
            samplingDomain: try CanvasRange(lowerBound: r.domain.lowerBound, upperBound: r.domain.upperBound),
            quality: r.quality.rawValue, maximumEvaluations: r.budget.maximumEvaluations,
            maximumSubdivisions: r.budget.maximumSubdivisions, maximumSubdivisionDepth: r.budget.maximumSubdivisionDepth)
        switch result.status {
        case .completed:
            return CanvasCurvePresentation(sourceBasis: basis, status: .current, segments: segments(result),
                diagnostics: diagnostics(result, basis: basis), provenance: [provenance(result, basis: basis, role: .displayedGeometry)],
                coverage: coverage(result.coverage), qualityAssessments: qualityAssessments(result.contractRequest.targets, result.assessments), viewport: viewport)
        case .partial:
            return CanvasCurvePresentation(sourceBasis: basis, status: .currentPartial(terminalState(result.status)), segments: segments(result),
                diagnostics: diagnostics(result, basis: basis), provenance: [provenance(result, basis: basis, role: .displayedGeometry)],
                coverage: coverage(result.coverage), qualityAssessments: qualityAssessments(result.contractRequest.targets, result.assessments), viewport: viewport)
        case .budgetExceeded, .cancelled, .unsupported, .evaluationFailure:
            return CanvasCurvePresentation(sourceBasis: basis, status: .failureWithoutFallback(target: basis, failure: terminalState(result.status)),
                segments: [], diagnostics: diagnostics(result, basis: basis), provenance: [provenance(result, basis: basis, role: .currentAttempt)],
                coverage: coverage(result.coverage), qualityAssessments: qualityAssessments(result.contractRequest.targets, result.assessments), viewport: viewport)
        }
    }

    /// Caller must obtain the piecewise candidate through Plane acceptance before projecting it.
    public static func makePresentation(from result: PiecewiseCurveSamplingContractResult,
                                        viewport: CanvasCartesianViewport) throws -> CanvasCurvePresentation {
        let r = result.contractRequest
        let lower = r.branches.map(\.domain.lowerBound).min() ?? 0
        let upper = r.branches.map(\.domain.upperBound).max() ?? 1
        let basis = CanvasCurveBasis(sourceIdentity: r.sourceBasis.sourceIdentity, sourceRevision: r.sourceBasis.revision,
            evaluatorRevision: r.evaluator.revision, samplingDomain: try CanvasRange(lowerBound: lower, upperBound: upper),
            quality: r.quality.rawValue, maximumEvaluations: r.budget.maximumEvaluations,
            maximumSubdivisions: r.budget.maximumSubdivisions, maximumSubdivisionDepth: r.budget.maximumSubdivisionDepth)
        let geometry = result.branchResults.flatMap { branch in
            branch.segments.map { segment in
                CanvasCurveSegment(points: segment.vertices.map { CanvasPoint(x: $0.x, y: $0.y) }, branchIdentity: branch.id.rawValue)
            }
        }
        let diagnostics = result.diagnostics.map { CanvasCurveDiagnostic(code: diagnosticCode($0.kind), message: diagnosticMessage($0.kind), parameter: $0.parameter, basis: basis) }
        let provenance = result.branchResults.compactMap { branch -> CanvasCurveProvenance? in
            guard let p = branch.provenance else { return nil }
            return CanvasCurveProvenance(basis: basis, role: .displayedGeometry, evaluatorMethod: p.evaluator.method,
                connectionEvidence: p.connectionMethod, evaluationCount: branch.evaluationCount,
                refinementCount: branch.refinementCount, maximumObservedMidpointDeviation: branch.maximumObservedMidpointDeviation)
        }
        switch result.status {
        case .completed:
            return CanvasCurvePresentation(sourceBasis: basis, status: .current, segments: geometry, diagnostics: diagnostics, provenance: provenance, coverage: coverage(result.coverage),
                qualityAssessments: qualityAssessments(result.contractRequest.targets, result.assessments), viewport: viewport)
        case .partial:
            return CanvasCurvePresentation(sourceBasis: basis, status: .currentPartial(terminalState(result.status)), segments: geometry, diagnostics: diagnostics, provenance: provenance, coverage: coverage(result.coverage),
                qualityAssessments: qualityAssessments(result.contractRequest.targets, result.assessments), viewport: viewport)
        case .budgetExceeded, .cancelled, .unsupported, .evaluationFailure:
            return CanvasCurvePresentation(sourceBasis: basis, status: .failureWithoutFallback(target: basis, failure: terminalState(result.status)), segments: [], diagnostics: diagnostics, provenance: provenance, coverage: coverage(result.coverage),
                qualityAssessments: qualityAssessments(result.contractRequest.targets, result.assessments), viewport: viewport)
        }
    }

    private static func canvasBasis(_ ticket: PlaneFunctionSamplingTicket) throws -> CanvasCurveBasis {
        let r = ticket.request
        return CanvasCurveBasis(sourceIdentity: r.sourceBasis.sourceIdentity, sourceRevision: r.sourceBasis.revision,
            requestIdentity: ticket.generationIdentity, evaluatorRevision: r.evaluator.revision,
            samplingDomain: try CanvasRange(lowerBound: r.domain.lowerBound, upperBound: r.domain.upperBound),
            quality: r.quality.rawValue, maximumEvaluations: r.budget.maximumEvaluations,
            maximumSubdivisions: r.budget.maximumSubdivisions, maximumSubdivisionDepth: r.budget.maximumSubdivisionDepth)
    }

    private static func segments(_ result: CurveSamplingContractResult) -> [CanvasCurveSegment] {
        let source = (result.outcome == .budgetExceeded && result.segments.isEmpty && !result.recoverySegments.isEmpty)
            ? result.recoverySegments
            : result.segments
        return source.map { CanvasCurveSegment(points: $0.vertices.map { CanvasPoint(x: $0.x, y: $0.y) }) }
    }
    private static func diagnostics(_ result: CurveSamplingContractResult, basis: CanvasCurveBasis) -> [CanvasCurveDiagnostic] {
        result.diagnostics.map { CanvasCurveDiagnostic(code: diagnosticCode($0.kind), message: diagnosticMessage($0.kind), parameter: $0.parameter, basis: basis) }
    }
    private static func provenance(_ result: CurveSamplingContractResult, basis: CanvasCurveBasis,
                                   role: CanvasCurveProvenance.Role) -> CanvasCurveProvenance {
        CanvasCurveProvenance(basis: basis, role: role, evaluatorMethod: result.provenance.evaluator.method,
            connectionEvidence: result.provenance.connectionMethod, evaluationCount: result.evaluationCount,
            refinementCount: result.refinementCount, maximumObservedMidpointDeviation: result.maximumObservedMidpointDeviation)
    }
    private static func coverage(_ ledger: CurveCoverageLedger) -> [CanvasCurveCoverageAtom] {
        ledger.branches.flatMap { branch in
            branch.dispositions.enumerated().map { index, disposition in
                let lower: Double
                let upper: Double
                let point: Bool
                if index.isMultiple(of: 2) {
                    lower = branch.partition.cuts[index / 2]
                    upper = lower
                    point = true
                } else {
                    lower = branch.partition.cuts[index / 2]
                    upper = branch.partition.cuts[index / 2 + 1]
                    point = false
                }
                return CanvasCurveCoverageAtom(branchIdentity: branch.id.rawValue, atomIndex: index,
                    lowerBound: lower, upperBound: upper, isPoint: point, disposition: String(describing: disposition))
            }
        }
    }
    private static func qualityAssessments(_ targets: [CurveSamplingQualityTarget],
                                          _ assessments: [CurveQualityAssessment]) -> [CanvasCurveQualityAssessment] {
        targets.compactMap { target in
            guard let assessment = assessments.first(where: { $0.targetID == target.id }) else { return nil }
            let metric: String
            switch target.metric {
            case .worldDistance: metric = "worldDistance"
            case .screenPixels: metric = "screenPixels"
            }
            return CanvasCurveQualityAssessment(targetIdentity: target.id, targetMetric: metric,
                maximumError: target.maximumError, state: String(describing: assessment.state),
                reasons: assessment.reasons.map(String.init(describing:)).sorted())
        }
    }

    private static func diagnosticCode(_ kind: CurveSamplingContractDiagnostic.Kind) -> String {
        switch kind {
        case .undefined: "undefined"
        case .pointEvaluationIndeterminate: "pointEvaluationIndeterminate"
        case .unsupported: "unsupported"
        case .evaluationFailure: "evaluationFailure"
        case .conditionNotSatisfied: "conditionNotSatisfied"
        case .conditionUndefined: "conditionUndefined"
        case .conditionUnknown: "conditionUnknown"
        case .nonFiniteValue: "nonFiniteValue"
        case .connectionOmittedAtMaximumDepth: "connectionOmittedAtMaximumDepth"
        }
    }
    private static func diagnosticMessage(_ kind: CurveSamplingContractDiagnostic.Kind) -> String {
        switch kind {
        case .undefined(let reason), .pointEvaluationIndeterminate(let reason), .unsupported(let reason), .evaluationFailure(let reason),
             .conditionUndefined(let reason), .conditionUnknown(let reason): reason
        case .conditionNotSatisfied: "The function-domain condition was observed false at this parameter value."
        case .nonFiniteValue: "The sampler omitted a non-finite point."
        case .connectionOmittedAtMaximumDepth: "The sampler omitted an unresolved connection at the subdivision-depth limit."
        }
    }

    private static func terminalState(_ status: CurveSamplingContractExecutionStatus) -> CanvasCurveTerminalState {
        switch status {
        case .completed: .partial("completed")
        case .partial(let reason): .partial(reason)
        case .budgetExceeded(let reason): .budgetExceeded(reason)
        case .cancelled: .cancelled
        case .unsupported(let reason): .unsupported(reason)
        case .evaluationFailure(let reason): .evaluationFailure(reason)
        }
    }
}
