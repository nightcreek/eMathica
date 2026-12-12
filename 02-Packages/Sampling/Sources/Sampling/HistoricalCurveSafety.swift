import Foundation
import MathSemantics

/// Filters only producer-recorded midpoint-accepted leaves; never infers edges.
/// Finite observations are not a continuity or global error certificate.
enum HistoricalCurveSafety {
    static func filter(_ result: CurveSamplingResult, discardAll: Bool = false) -> CurveSamplingResult {
        let request = result.basis.request
        let terminal: Bool
        switch result.status {
        case .cancelled, .unsupported, .evaluationFailure: terminal = true
        case .completed, .partial, .budgetExceeded: terminal = false
        }
        let risky = request.definition.expressions.contains(where: requiresDomainCheck)
        var omitted = discardAll || terminal
        var output: [CurveSegment] = []
        if !discardAll && !terminal {
            for leaf in result.segments {
                // A longer run would create an adjacency that this boundary
                // cannot independently attribute to a producer leaf.
                guard leaf.samples.count == 2,
                      let left = leaf.samples.first, let right = leaf.samples.last,
                      let a = left.parameter, let b = right.parameter,
                      a.isFinite, b.isFinite, a < b,
                      left.x.isFinite, left.y.isFinite, right.x.isFinite, right.y.isFinite else {
                    omitted = true; continue
                }
                guard AdaptiveCurveSampler.isGuaranteedSatisfied(request.domainCondition,
                    variable: request.independentVariable, over: a...b) else {
                    omitted = true; continue
                }
                if risky && request.definition.expressions.contains(where: {
                    IntervalSecondDerivativeBound.mayContainUndefinedValues(of: $0,
                        variable: request.independentVariable, over: a...b)
                }) {
                    omitted = true; continue
                }
                output.append(leaf)
            }
        }
        if result.status == .completed && output.isEmpty { omitted = true }
        let status: CurveSamplingStatus = omitted && result.status == .completed
            ? .partial(request.domainCondition == nil ? .unresolvedPointEvaluation : .unresolvedCondition)
            : result.status
        var diagnostics = result.diagnostics
        if omitted && result.status == .completed {
            let kind: SamplingDiagnostic.Kind = request.domainCondition == nil
                ? .pointEvaluationIndeterminate("historical connection or coverage was not established")
                : .conditionUnknown("historical point observations do not establish the condition over a span")
            diagnostics.append(SamplingDiagnostic(parameterValue: nil, kind: kind))
        }
        return CurveSamplingResult(basis: result.basis, status: status, segments: coalescedObservedLeaves(output),
            diagnostics: diagnostics, evaluationCount: result.evaluationCount,
            refinementCount: result.refinementCount,
            maximumObservedMidpointDeviation: result.maximumObservedMidpointDeviation,
            provenance: result.provenance, effectiveBudget: request.budget)
    }

    /// Pack consecutive accepted edges without introducing or moving an edge.
    /// Do not sort, bridge a gap, or match by view coordinates.
    static func coalescedObservedLeaves(_ leaves: [CurveSegment]) -> [CurveSegment] {
        var segments: [CurveSegment] = []
        var current: [CurveSample] = []
        for leaf in leaves {
            guard leaf.samples.count == 2,
                  let first = leaf.samples.first, let last = leaf.samples.last,
                  let a = first.parameter, let b = last.parameter,
                  a.isFinite, b.isFinite, a < b,
                  first.x.isFinite, first.y.isFinite, last.x.isFinite, last.y.isFinite else {
                if !current.isEmpty { segments.append(CurveSegment(samples: current)) }
                current = []
                continue
            }
            if let end = current.last, end.parameter?.bitPattern == a.bitPattern,
               end.x.bitPattern == first.x.bitPattern, end.y.bitPattern == first.y.bitPattern {
                current.append(last)
            } else {
                if !current.isEmpty { segments.append(CurveSegment(samples: current)) }
                current = [first, last]
            }
        }
        if !current.isEmpty { segments.append(CurveSegment(samples: current)) }
        return segments
    }

    private static func requiresDomainCheck(_ expression: Expr) -> Bool {
        switch expression {
        case .number, .pi, .symbol: return false
        case .unary(.squareRoot, _): return true
        case .unary(_, let x), .sine(let x), .cosine(let x), .exponential(let x),
             .arctangent(let x), .absoluteValue(let x), .hyperbolicSine(let x),
             .hyperbolicCosine(let x), .hyperbolicTangent(let x): return requiresDomainCheck(x)
        case .binary(.divide, _, _), .tangent, .naturalLogarithm, .logarithm,
             .floor, .ceiling, .sign: return true
        case .binary(.power, let x, let exponent):
            guard case .number(let value) = exponent, value.denominator == 1, value.numerator >= 0 else { return true }
            return requiresDomainCheck(x)
        case .binary(_, let a, let b), .minimum(let a, let b), .maximum(let a, let b):
            return requiresDomainCheck(a) || requiresDomainCheck(b)
        }
    }
}
