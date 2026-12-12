import Foundation
import MathSemantics

/// Adds conditional real-function evidence to a fully observed historical
/// parametric polyline. It never adds an edge or evaluates a new point.
enum HistoricalParametricCertificate {
    static func certify(
        _ result: CurveSamplingResult,
        for request: CurveSamplingContractRequest,
        branchID: CurveSamplingBranchID,
        cancellation: SamplingCancellation
    ) -> CurveSamplingResult? {
        guard !cancellation.isCancelled, !request.targets.isEmpty,
              result.status == .completed, result.diagnostics.isEmpty,
              request.domainCondition == nil, result.segments.count == 1,
              result.recoverySegments.isEmpty,
              case .parametric(let x, let y) = request.definition,
              let samples = result.segments.first?.samples, (2...1025).contains(samples.count),
              samples.first?.parameter == request.domain.lowerBound,
              samples.last?.parameter == request.domain.upperBound else { return nil }
        let xScale: Double, yScale: Double
        if let viewport = request.viewport {
            let xSpan = (viewport.xRange.upperBound - viewport.xRange.lowerBound).nextDown
            let ySpan = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
            guard xSpan.isFinite, ySpan.isFinite, xSpan > 0, ySpan > 0 else { return nil }
            xScale = (viewport.pixelWidth / xSpan).nextUp
            yScale = (viewport.pixelHeight / ySpan).nextUp
        } else {
            xScale = 1; yScale = 1
        }
        guard xScale.isFinite, yScale.isFinite else { return nil }
        var trace = CurveSamplingProducerTrace(branchID: branchID)
        for (left, right) in zip(samples, samples.dropFirst()) {
            guard !cancellation.isCancelled, let a = left.parameter, let b = right.parameter,
                  a.isFinite, b.isFinite, a < b,
                  left.x.isFinite, left.y.isFinite, right.x.isFinite, right.y.isFinite,
                  let dx = IntervalSecondDerivativeBound.maximumMagnitude(of: x, variable: request.independentVariable, over: a...b),
                  let dy = IntervalSecondDerivativeBound.maximumMagnitude(of: y, variable: request.independentVariable, over: a...b),
                  dx.isFinite, dy.isFinite, dx >= 0, dy >= 0 else { return nil }
            // Componentwise linear interpolation error <= sup|f''| h^2 / 8.
            // Pad positive operations outwards, then combine in viewport/world units.
            let h = (b - a).nextUp
            let h2 = (h * h).nextUp
            let ex = (((dx * h2).nextUp / 8).nextUp * xScale).nextUp
            let ey = (((dy * h2).nextUp / 8).nextUp * yScale).nextUp
            let squared = ((ex * ex).nextUp + (ey * ey).nextUp).nextUp
            let bound = sqrt(squared).nextUp
            guard bound.isFinite else { return nil }
            trace.points[a] = .value
            trace.points[b] = .value
            trace.emittedPointParameters.insert(a)
            trace.emittedPointParameters.insert(b)
            trace.spans.append(CurveProducerOpenSpan(lower: a, upper: b,
                disposition: .covered(bound: bound, observedDeviation: nil)))
        }
        guard !cancellation.isCancelled else { return nil }
        return CurveSamplingResult(basis: result.basis, status: result.status, segments: result.segments,
            diagnostics: result.diagnostics, evaluationCount: result.evaluationCount,
            refinementCount: result.refinementCount, maximumObservedMidpointDeviation: result.maximumObservedMidpointDeviation,
            provenance: result.provenance, nativeProducerTrace: trace, effectiveBudget: result.effectiveBudget)
    }
}
