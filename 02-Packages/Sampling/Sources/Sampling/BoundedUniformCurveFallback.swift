import Foundation
import MathSemantics

/// A deliberately simple, evaluation-budgeted recovery pass for a scalar curve request.
/// It is diagnostic/preview geometry only: the returned status remains budget-exceeded.
struct BoundedUniformCurveFallback {
    static func sample(
        _ request: CurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation,
        exhaustedLimit: SamplingBudgetLimit,
        maximumEvaluations: Int,
        existingEvaluations: Int,
        existingRefinements: Int,
        diagnostics existingDiagnostics: [SamplingDiagnostic],
        nativeProducerTrace: CurveSamplingProducerTrace? = nil,
        effectiveBudget: SamplingBudget? = nil,
        existingSegments: [CurveSegment] = []
    ) -> CurveSamplingResult? {
        guard !cancellation.isCancelled, maximumEvaluations > 0 else { return nil }
        let expressionCost = request.definition.uniqueExpressionCount
        let conditionCost = request.domainCondition == nil ? 0 : 1
        let guardExpressions = singularityGuardExpressions(in: request.definition.expressions)
        let costPerParameter = expressionCost + conditionCost + guardExpressions.count
        guard costPerParameter > 0 else { return nil }
        let probeBudget = max(costPerParameter * 2, maximumEvaluations / 2)
        let count = min(32_769, probeBudget / costPerParameter)
        guard count >= 2 else { return nil }

        var samples: [CurveSample] = []
        var diagnostics = existingDiagnostics
        var fallbackEvaluations = 0
        var conditionEvidence: [SamplingConditionEvidence] = []
        var guardValuesByParameter: [Double: [Double]] = [:]
        samples.reserveCapacity(count)
        let lower = request.domain.lowerBound
        let upper = request.domain.upperBound
        let interiorCount = max(1, (count - 1) / 3)
        var parameters: [Double] = []
        parameters.reserveCapacity(interiorCount * 3 + 2)
        parameters.append(lower)
        for phase in 0..<3 {
            let phaseOffset = (Double(phase) + 0.5) / 3
            for index in 0..<interiorCount {
                let fraction = (Double(index) + phaseOffset) / Double(interiorCount)
                let parameter = lower + (upper - lower) * fraction
                if parameter > lower, parameter < upper { parameters.append(parameter) }
            }
        }
        parameters.append(upper)
        parameters.sort()
        deduplicateSorted(&parameters)

        for parameter in parameters {
            if cancellation.isCancelled { break }
            guard fallbackEvaluations + costPerParameter <= probeBudget else { break }
            if let condition = request.domainCondition {
                fallbackEvaluations += 1
                switch capability.evaluate(condition, binding: request.independentVariable, value: parameter) {
                case .satisfied(let evidence):
                    if !conditionEvidence.contains(evidence) { conditionEvidence.append(evidence) }
                case .rejected:
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionNotSatisfied))
                    continue
                case .undefined(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionUndefined(reason)))
                    continue
                case .unknown(let reason), .unsupported(let reason), .failure(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionUnknown(reason)))
                    continue
                case .budgetExceeded:
                    return nil
                }
            }

            let evalResult = evaluatePoint(
                definition: request.definition,
                variable: request.independentVariable,
                parameter: parameter,
                using: capability,
                evaluations: &fallbackEvaluations,
                diagnostics: &diagnostics
            )
            if evalResult.budgetExceeded { return nil }
            guard let point = evalResult.sample else { continue }

            if !guardExpressions.isEmpty {
                var guardValues: [Double] = []
                guardValues.reserveCapacity(guardExpressions.count)
                var guardInvalid = false
                for expression in guardExpressions {
                    fallbackEvaluations += 1
                    switch capability.evaluate(expression, binding: request.independentVariable, value: parameter) {
                    case .value(let value) where value.isFinite:
                        guardValues.append(value)
                    case .value:
                        guardInvalid = true
                        diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .nonFiniteValue))
                    case .undefined(let reason):
                        guardInvalid = true
                        diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .undefined(reason)))
                    case .indeterminate(let reason):
                        guardInvalid = true
                        diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .pointEvaluationIndeterminate(reason)))
                    case .unsupported(let reason):
                        guardInvalid = true
                        diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .unsupported(reason)))
                    case .failure(let reason):
                        guardInvalid = true
                        diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .evaluationFailure(reason)))
                    case .budgetExceeded:
                        return nil
                    }
                }
                guard !guardInvalid else { continue }
                guardValuesByParameter[parameter] = guardValues
            }
            samples.append(point)
        }

        guard cancellation.isCancelled || !samples.isEmpty else { return nil }
        // Do not connect across rejected/undefined points. Uniform finite probes cannot prove
        // continuity, so every emitted fallback run is explicitly a partial candidate.
        let probedSegments = splitAtParameterGaps(
            samples, lower: lower, upper: upper, expectedCount: count,
            viewport: request.viewport, quality: request.quality
        )
        let coveredRanges = mergedCoveredRanges(from: existingSegments)
        let breakParameters = singularityBreakParameters(parameters: parameters,
            guardValuesByParameter: guardValuesByParameter, guardCount: guardExpressions.count)
        var recoverySegments: [CurveSegment] = []
        for segment in probedSegments {
            let uncovered: [CurveSample]
            if coveredRanges.isEmpty {
                uncovered = segment.samples
            } else {
                uncovered = filterUncoveredSamples(segment.samples, coveredRanges: coveredRanges)
            }
            recoverySegments.append(contentsOf: splitAtParameterGaps(
                uncovered, lower: lower, upper: upper, expectedCount: count,
                viewport: request.viewport, quality: request.quality, breakParameters: breakParameters
            ))
        }
        let localRecovery = locallyRefine(
            recoverySegments, request: request, using: capability,
            cancellation: cancellation,
            maximumEvaluations: maximumEvaluations - fallbackEvaluations,
            guardExpressions: guardExpressions, diagnostics: &diagnostics
        )
        recoverySegments = localRecovery.segments
        fallbackEvaluations += localRecovery.evaluations
        recoverySegments.sort {
            ($0.samples.compactMap(\.parameter).min() ?? .infinity)
                < ($1.samples.compactMap(\.parameter).min() ?? .infinity)
        }
        return CurveSamplingResult(
            basis: request.basis(evaluatorRevision: capability.revision),
            status: cancellation.isCancelled ? .cancelled : .budgetExceeded(exhaustedLimit),
            segments: existingSegments,
            recoverySegments: recoverySegments,
            diagnostics: diagnostics,
            evaluationCount: existingEvaluations + fallbackEvaluations,
            refinementCount: existingRefinements,
            maximumObservedMidpointDeviation: nil,
            provenance: SamplingProvenance(
                algorithmIdentifier: "adaptive-curve+bounded-uniform-fallback",
                algorithmVersion: 54,
                evaluatorRevision: capability.revision,
                evaluatorMethod: capability.method,
                quality: request.quality,
                connectionEvidence: request.viewport == nil
                    ? .parameterMidpointDeviationEstimate
                    : .viewportPixelMidpointDeviationEstimate,
                conditionEvidence: conditionEvidence
            ),
            nativeProducerTrace: nativeProducerTrace,
            effectiveBudget: effectiveBudget ?? request.budget
        )
    }

    private static func splitAtParameterGaps(
        _ samples: [CurveSample],
        lower: Double,
        upper: Double,
        expectedCount: Int,
        viewport: SamplingViewport?,
        quality: SamplingQuality,
        breakParameters: Set<Double> = []
    ) -> [CurveSegment] {
        guard samples.count > 1 else { return [CurveSegment(samples: samples)] }
        let maximumGap = (upper - lower) / Double(expectedCount - 1) * 1.5
        let jumpThreshold = viewport == nil
            ? max(quality.maximumMidpointDeviation * 8, 0.25)
            : 8.0
        let xScale = viewport.map { $0.pixelWidth / ($0.xRange.upperBound - $0.xRange.lowerBound) } ?? 1
        let yScale = viewport.map { $0.pixelHeight / ($0.yRange.upperBound - $0.yRange.lowerBound) } ?? 1
        var segments: [CurveSegment] = []
        var current: [CurveSample] = [samples[0]]
        for sample in samples.dropFirst() {
            let previous = current[current.count - 1]
            let previousParameter = previous.parameter ?? previous.x
            let parameter = sample.parameter ?? sample.x
            let dx = (sample.x - previous.x) * xScale
            let dy = (sample.y - previous.y) * yScale
            let screenOrWorldJump = hypot(dx, dy)
            if (!breakParameters.isEmpty && breakParameters.contains(parameter))
                || parameter - previousParameter > maximumGap || screenOrWorldJump > jumpThreshold {
                segments.append(CurveSegment(samples: current))
                current = []
            }
            current.append(sample)
        }
        if !current.isEmpty { segments.append(CurveSegment(samples: current)) }
        return segments
    }

    private static func deduplicateSorted(_ values: inout [Double]) {
        guard values.count > 1 else { return }
        var writeIndex = 1
        for readIndex in 1..<values.count {
            if values[readIndex] != values[writeIndex - 1] {
                values[writeIndex] = values[readIndex]
                writeIndex += 1
            }
        }
        if writeIndex < values.count {
            values.removeLast(values.count - writeIndex)
        }
    }

    private static func mergedCoveredRanges(from segments: [CurveSegment]) -> [ClosedRange<Double>] {
        var ranges: [ClosedRange<Double>] = []
        ranges.reserveCapacity(segments.count)
        for segment in segments {
            var minimum = Double.infinity
            var maximum = -Double.infinity
            for sample in segment.samples {
                guard let parameter = sample.parameter else { continue }
                if parameter < minimum { minimum = parameter }
                if parameter > maximum { maximum = parameter }
            }
            if minimum <= maximum { ranges.append(minimum...maximum) }
        }
        guard ranges.count > 1 else { return ranges }
        ranges.sort { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = [ranges[0]]
        for range in ranges.dropFirst() {
            let last = merged[merged.count - 1]
            if range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    private static func filterUncoveredSamples(
        _ samples: [CurveSample],
        coveredRanges: [ClosedRange<Double>]
    ) -> [CurveSample] {
        var result: [CurveSample] = []
        result.reserveCapacity(samples.count)
        var rangeIndex = 0
        for sample in samples {
            guard let parameter = sample.parameter else {
                result.append(sample)
                continue
            }
            while rangeIndex < coveredRanges.count && coveredRanges[rangeIndex].upperBound < parameter {
                rangeIndex += 1
            }
            if rangeIndex < coveredRanges.count && coveredRanges[rangeIndex].contains(parameter) {
                continue
            }
            result.append(sample)
        }
        return result
    }

    private static func singularityGuardExpressions(in expressions: [Expr]) -> [Expr] {
        var guards: Set<Expr> = []
        func visit(_ expression: Expr) {
            switch expression {
            case .naturalLogarithm(.absoluteValue(let operand)):
                guards.insert(operand)
                visit(operand)
            case .number, .pi, .symbol:
                break
            case .unary(_, let operand), .sine(let operand), .cosine(let operand),
                 .tangent(let operand), .hyperbolicSine(let operand), .hyperbolicCosine(let operand),
                 .hyperbolicTangent(let operand), .arctangent(let operand), .exponential(let operand),
                 .naturalLogarithm(let operand), .absoluteValue(let operand), .floor(let operand),
                 .ceiling(let operand), .sign(let operand):
                visit(operand)
            case .binary(_, let left, let right), .logarithm(base: let left, argument: let right),
                 .minimum(let left, let right), .maximum(let left, let right):
                visit(left)
                visit(right)
            }
        }
        expressions.forEach(visit)
        return guards.sorted { String(describing: $0) < String(describing: $1) }
    }

    private static func singularityBreakParameters(
        parameters: [Double], guardValuesByParameter: [Double: [Double]], guardCount: Int
    ) -> Set<Double> {
        guard guardCount > 0 else { return [] }
        var breaks: Set<Double> = []
        for (left, right) in zip(parameters, parameters.dropFirst()) {
            guard let lhs = guardValuesByParameter[left], let rhs = guardValuesByParameter[right],
                  lhs.count == guardCount, rhs.count == guardCount else { continue }
            for index in 0..<guardCount {
                let a = lhs[index], b = rhs[index]
                if (a < 0 && b > 0) || (a > 0 && b < 0) || a == 0 || b == 0 {
                    breaks.insert(right)
                    break
                }
            }
        }
        return breaks
    }

    private static func locallyRefine(
        _ segments: [CurveSegment],
        request: CurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation,
        maximumEvaluations: Int,
        guardExpressions: [Expr],
        diagnostics: inout [SamplingDiagnostic]
    ) -> (segments: [CurveSegment], evaluations: Int) {
        let expressionCost = request.definition.uniqueExpressionCount
        let conditionCost = request.domainCondition == nil ? 0 : 1
        let cost = expressionCost + conditionCost + guardExpressions.count
        guard !cancellation.isCancelled, maximumEvaluations >= cost else { return (segments, 0) }

        let tolerance = request.viewport == nil
            ? request.quality.maximumMidpointDeviation
            : request.quality.maximumPixelDeviation
        let xScale = request.viewport.map { $0.pixelWidth / ($0.xRange.upperBound - $0.xRange.lowerBound) } ?? 1
        let yScale = request.viewport.map { $0.pixelHeight / ($0.yRange.upperBound - $0.yRange.lowerBound) } ?? 1

        var used = 0
        var currentSegments: [(samples: [CurveSample], edgeNeedsRefinement: [Bool])] = segments.map { segment in
            (segment.samples, Array(repeating: true, count: max(0, segment.samples.count - 1)))
        }
        let maxPasses = 6
        for _ in 0..<maxPasses {
            guard !cancellation.isCancelled, used + cost <= maximumEvaluations else { break }
            var didRefineAny = false
            var nextSegments: [(samples: [CurveSample], edgeNeedsRefinement: [Bool])] = []
            nextSegments.reserveCapacity(currentSegments.count)

            for entry in currentSegments {
                let samples = entry.samples
                guard samples.count > 1 else {
                    nextSegments.append(entry)
                    continue
                }
                var refined: [CurveSample] = [samples[0]]
                var nextFlags: [Bool] = []
                refined.reserveCapacity(samples.count)
                nextFlags.reserveCapacity(samples.count)

                for edgeIndex in 0..<(samples.count - 1) {
                    let left = refined[refined.count - 1]
                    let right = samples[edgeIndex + 1]
                    guard entry.edgeNeedsRefinement[edgeIndex],
                          !cancellation.isCancelled,
                          used + cost <= maximumEvaluations,
                          let a = left.parameter, let b = right.parameter, b > a else {
                        refined.append(right)
                        nextFlags.append(false)
                        continue
                    }
                    let parameter = a + (b - a) * 0.5
                    guard parameter > a, parameter < b else {
                        refined.append(right)
                        nextFlags.append(false)
                        continue
                    }
                    if let condition = request.domainCondition {
                        used += 1
                        switch capability.evaluate(condition, binding: request.independentVariable, value: parameter) {
                        case .satisfied: break
                        case .rejected:
                            nextSegments.append((refined, nextFlags))
                            refined = [right]; nextFlags = []
                            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionNotSatisfied))
                            continue
                        case .undefined(let reason):
                            nextSegments.append((refined, nextFlags))
                            refined = [right]; nextFlags = []
                            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionUndefined(reason)))
                            continue
                        case .unknown(let reason), .unsupported(let reason), .failure(let reason):
                            nextSegments.append((refined, nextFlags))
                            refined = [right]; nextFlags = []
                            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionUnknown(reason)))
                            continue
                        case .budgetExceeded:
                            refined.append(right)
                            nextFlags.append(false)
                            continue
                        }
                    }
                    let evalResult = evaluatePoint(
                        definition: request.definition,
                        variable: request.independentVariable,
                        parameter: parameter,
                        using: capability,
                        evaluations: &used,
                        diagnostics: &diagnostics
                    )
                    if evalResult.budgetExceeded {
                        refined.append(right)
                        nextFlags.append(false)
                        continue
                    }
                    var invalid = evalResult.sample == nil
                    if !invalid && !guardExpressions.isEmpty {
                        for expression in guardExpressions {
                            used += 1
                            switch capability.evaluate(expression, binding: request.independentVariable, value: parameter) {
                            case .value(let value) where value.isFinite:
                                if value == 0 {
                                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .undefined("singularity guard zero")))
                                    invalid = true
                                }
                            case .value:
                                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .nonFiniteValue))
                                invalid = true
                            case .undefined(let reason):
                                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .undefined(reason)))
                                invalid = true
                            case .indeterminate(let reason):
                                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .pointEvaluationIndeterminate(reason)))
                                invalid = true
                            case .unsupported(let reason):
                                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .unsupported(reason)))
                                invalid = true
                            case .failure(let reason):
                                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .evaluationFailure(reason)))
                                invalid = true
                            case .budgetExceeded:
                                invalid = true
                            }
                        }
                    }
                    guard !invalid, let midpoint = evalResult.sample else {
                        nextSegments.append((refined, nextFlags))
                        refined = [right]; nextFlags = []
                        continue
                    }
                    let chordX = (left.x + right.x) * 0.5
                    let chordY = (left.y + right.y) * 0.5
                    let dx = (midpoint.x - chordX) * xScale
                    let dy = (midpoint.y - chordY) * yScale
                    let deviation = hypot(dx, dy)
                    if deviation > tolerance {
                        refined.append(midpoint)
                        nextFlags.append(true)
                        refined.append(right)
                        nextFlags.append(true)
                        didRefineAny = true
                    } else {
                        refined.append(right)
                        nextFlags.append(false)
                    }
                }
                if !refined.isEmpty {
                    nextSegments.append((refined, nextFlags))
                }
            }
            currentSegments = nextSegments
            if !didRefineAny { break }
        }
        return (currentSegments.map { CurveSegment(samples: $0.samples) }, used)
    }

    private static func evaluateScalar(
        _ expression: Expr,
        variable: Symbol,
        parameter: Double,
        using capability: SamplingEvaluationCapability,
        evaluations: inout Int,
        diagnostics: inout [SamplingDiagnostic]
    ) -> (value: Double?, budgetExceeded: Bool) {
        evaluations += 1
        switch capability.evaluate(expression, binding: variable, value: parameter) {
        case .value(let value) where value.isFinite:
            return (value, false)
        case .value:
            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .nonFiniteValue))
            return (nil, false)
        case .undefined(let reason):
            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .undefined(reason)))
            return (nil, false)
        case .indeterminate(let reason):
            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .pointEvaluationIndeterminate(reason)))
            return (nil, false)
        case .unsupported(let reason):
            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .unsupported(reason)))
            return (nil, false)
        case .failure(let reason):
            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .evaluationFailure(reason)))
            return (nil, false)
        case .budgetExceeded:
            return (nil, true)
        }
    }

    private static func evaluatePoint(
        definition: CurveSamplingDefinition,
        variable: Symbol,
        parameter: Double,
        using capability: SamplingEvaluationCapability,
        evaluations: inout Int,
        diagnostics: inout [SamplingDiagnostic]
    ) -> (sample: CurveSample?, budgetExceeded: Bool) {
        let point: (x: Double, y: Double)
        switch definition {
        case .explicit(let expression):
            let res = evaluateScalar(expression, variable: variable, parameter: parameter,
                                     using: capability, evaluations: &evaluations, diagnostics: &diagnostics)
            if res.budgetExceeded { return (nil, true) }
            guard let y = res.value else { return (nil, false) }
            point = (parameter, y)
        case .parametric(let xExpression, let yExpression):
            let xRes = evaluateScalar(xExpression, variable: variable, parameter: parameter,
                                      using: capability, evaluations: &evaluations, diagnostics: &diagnostics)
            if xRes.budgetExceeded { return (nil, true) }
            if xExpression == yExpression {
                guard let v = xRes.value else { return (nil, false) }
                point = (v, v)
            } else {
                let yRes = evaluateScalar(yExpression, variable: variable, parameter: parameter,
                                          using: capability, evaluations: &evaluations, diagnostics: &diagnostics)
                if yRes.budgetExceeded { return (nil, true) }
                guard let x = xRes.value, let y = yRes.value else { return (nil, false) }
                point = (x, y)
            }
        case .polar(let expression):
            let rRes = evaluateScalar(expression, variable: variable, parameter: parameter,
                                      using: capability, evaluations: &evaluations, diagnostics: &diagnostics)
            if rRes.budgetExceeded { return (nil, true) }
            guard let radius = rRes.value else { return (nil, false) }
            point = (radius * cos(parameter), radius * sin(parameter))
        case .implicit:
            return (nil, false)
        }
        guard point.x.isFinite, point.y.isFinite else {
            diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .nonFiniteValue))
            return (nil, false)
        }
        return (CurveSample(x: point.x, y: point.y, parameter: parameter), false)
    }
}
