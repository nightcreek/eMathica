import Foundation
import MathSemantics

/// Package-internal adaptive implementation behind `SamplingEngine`.
struct HistoricalAdaptiveCurveSampler: Sendable {
    init() {}

    /// Samples every piecewise branch within one aggregate evaluation/subdivision budget.
    /// Each branch is evaluated independently, so branch boundaries never acquire an implicit edge.
    func sample(
        _ request: PiecewiseCurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation()
    ) -> PiecewiseCurveSamplingResult {
        let basis = request.basis(evaluatorRevision: capability.revision)
        if cancellation.isCancelled {
            return PiecewiseCurveSamplingResult(basis: basis, status: .cancelled,
                branchResults: [], diagnostics: [], evaluationCount: 0, refinementCount: 0)
        }
        // Match request admission: exact duplicate semantic tasks share execution.
        var seen: Set<PiecewiseCurveBranch> = []
        let jobs = request.branches.filter { seen.insert($0).inserted }
        let initialCosts = jobs.map {
            request.quality.initialSampleCount * ($0.definition.uniqueExpressionCount + ($0.domainCondition == nil ? 0 : 1))
        }
        var initialTotal = 0
        for cost in initialCosts {
            let (next, overflow) = initialTotal.addingReportingOverflow(cost)
            if overflow || next > request.budget.maximumEvaluations {
                return PiecewiseCurveSamplingResult(basis: basis,
                    status: .unsupported("historical initial coverage exceeds aggregate budget"),
                    branchResults: [], diagnostics: [], evaluationCount: 0, refinementCount: 0)
            }
            initialTotal = next
        }
        let remainingEvaluations = request.budget.maximumEvaluations - initialTotal
        let evaluationShares = distribute(remainingEvaluations, across: jobs.count)
        let subdivisionShares = distribute(request.budget.maximumSubdivisions, across: jobs.count)
        var executed: [PiecewiseCurveBranch: CurveSamplingResult] = [:]
        var schedulerFailure: CurveSamplingStatus?

        for (index, branch) in jobs.enumerated() {
            if cancellation.isCancelled { break }
            let branchBudget = SamplingBudget(
                maximumInitialSamples: request.budget.maximumInitialSamples,
                maximumSubdivisions: subdivisionShares[index],
                maximumEvaluations: initialCosts[index] + evaluationShares[index],
                maximumSubdivisionDepth: request.budget.maximumSubdivisionDepth
            )
            guard let branchRequest = try? CurveSamplingRequest(
                sourceBasis: request.sourceBasis,
                definition: branch.definition,
                independentVariable: branch.independentVariable,
                domain: branch.domain,
                domainCondition: branch.domainCondition,
                quality: request.quality,
                budget: branchBudget,
                viewport: request.viewport
            ) else {
                schedulerFailure = .unsupported("piecewise branch request exceeded its allocated budget")
                break
            }
            executed[branch] = sample(branchRequest, using: capability, cancellation: cancellation)
        }

        // Preserve each caller's branch position, charging work only to its first
        // occurrence. A stop cannot shift a later result into a missing branch ID.
        var charged: Set<PiecewiseCurveBranch> = []
        var results: [CurveSamplingResult] = []
        for branch in request.branches {
            guard let result = executed[branch] else { break }
            if charged.insert(branch).inserted { results.append(result) }
            else {
                results.append(CurveSamplingResult(basis: result.basis, status: result.status, segments: result.segments,
                    diagnostics: result.diagnostics, evaluationCount: 0, refinementCount: 0,
                    maximumObservedMidpointDeviation: result.maximumObservedMidpointDeviation,
                    provenance: result.provenance, effectiveBudget: result.effectiveBudget))
            }
        }
        let totalEvaluations = results.reduce(0) { $0 + $1.evaluationCount }
        let totalRefinements = results.reduce(0) { $0 + $1.refinementCount }
        let diagnostics = results.flatMap(\.diagnostics)
        let status = cancellation.isCancelled ? .cancelled
            : schedulerFailure ?? aggregateStatus(results.map(\.status), cancelled: false)
        return PiecewiseCurveSamplingResult(
            basis: basis,
            status: status,
            branchResults: results,
            diagnostics: diagnostics,
            evaluationCount: totalEvaluations,
            refinementCount: totalRefinements
        )
    }

    /// Evaluates one immutable curve request using only the explicitly supplied capability.
    func sample(
        _ request: CurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation()
    ) -> CurveSamplingResult {
        let basis = request.basis(evaluatorRevision: capability.revision)
        var points: [Double: PointState] = [:]
        var outputParameters: Set<Double> = []
        var discontinuityBreaks: Set<Double> = []
        var diagnostics: [SamplingDiagnostic] = []
        var evaluationCount = 0
        var refinementCount = 0
        var maximumDeviation: Double?
        var status: CurveSamplingStatus = .completed
        var conditionEvidence: [SamplingConditionEvidence] = []
        // Every entry is one actually visited, midpoint-accepted leaf. Never infer
        // edges from the initial grid or from unvisited pending intervals.
        var acceptedLeaves: [CurveSegment] = []
        func buildResult(_ finalStatus: CurveSamplingStatus) -> CurveSamplingResult {
            let effectiveStatus: CurveSamplingStatus = cancellation.isCancelled ? .cancelled : finalStatus
            let providerFailed = points.values.contains { point in
                switch point { case .unsupported, .failure: true; default: false }
            }
            let permitsLeaves: Bool
            switch effectiveStatus {
            case .cancelled, .unsupported, .evaluationFailure: permitsLeaves = false
            case .completed, .partial, .budgetExceeded: permitsLeaves = !providerFailed
            }
            return CurveSamplingResult(
                basis: basis,
                status: effectiveStatus,
                segments: permitsLeaves ? acceptedLeaves : [],
                diagnostics: diagnostics,
                evaluationCount: evaluationCount,
                refinementCount: refinementCount,
                maximumObservedMidpointDeviation: maximumDeviation,
                provenance: SamplingProvenance(
                    algorithmIdentifier: "adaptive-curve-historical-3797e27d",
                    algorithmVersion: 1,
                    evaluatorRevision: capability.revision,
                    evaluatorMethod: capability.method,
                    quality: request.quality,
                    connectionEvidence: request.viewport == nil
                        ? .parameterMidpointDeviationEstimate
                        : .viewportPixelMidpointDeviationEstimate,
                    conditionEvidence: conditionEvidence
                )
            )
        }

        func evaluateScalar(_ expression: Expr, at parameter: Double) -> (value: Double?, terminal: PointState?) {
            guard !cancellation.isCancelled else { return (nil, .notEvaluated) }
            guard evaluationCount < request.budget.maximumEvaluations else {
                return (nil, .budgetExceeded)
            }
            evaluationCount += 1
            switch capability.evaluate(expression, binding: request.independentVariable, value: parameter) {
            case .value(let value) where value.isFinite:
                return (value, nil)
            case .value:
                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .nonFiniteValue))
                return (nil, .failure("provider returned a non-finite value"))
            case .indeterminate(let reason):
                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .pointEvaluationIndeterminate(reason)))
                return (nil, .indeterminate)
            case .undefined(let reason):
                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .undefined(reason)))
                return (nil, .undefined(reason))
            case .unsupported(let reason):
                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .unsupported(reason)))
                return (nil, .unsupported(reason))
            case .failure(let reason):
                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .evaluationFailure(reason)))
                return (nil, .failure(reason))
            case .budgetExceeded:
                return (nil, .budgetExceeded)
            }
        }

        func evaluate(_ parameter: Double) -> PointState? {
            if let cached = points[parameter] { return cached }
            if cancellation.isCancelled {
                points[parameter] = .notEvaluated
                return .notEvaluated
            }

            if let condition = request.domainCondition {
                guard evaluationCount < request.budget.maximumEvaluations else {
                    points[parameter] = .budgetExceeded
                    return .budgetExceeded
                }
                evaluationCount += 1
                switch capability.evaluate(condition, binding: request.independentVariable, value: parameter) {
                case .satisfied(let evidence):
                    if !conditionEvidence.contains(evidence) { conditionEvidence.append(evidence) }
                case .rejected(let evidence):
                    if !conditionEvidence.contains(evidence) { conditionEvidence.append(evidence) }
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionNotSatisfied))
                    points[parameter] = .conditionRejected
                    return .conditionRejected
                case .undefined(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionUndefined(reason)))
                    if status == .completed { status = .partial(.unresolvedCondition) }
                    let point = PointState.undefined("function-domain condition: \(reason)")
                    points[parameter] = point
                    return point
                case .unknown(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionUnknown(reason)))
                    if status == .completed { status = .partial(.unresolvedCondition) }
                    points[parameter] = .conditionUnknown(reason)
                    return .conditionUnknown(reason)
                case .unsupported(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .unsupported(reason)))
                    points[parameter] = .unsupported(reason)
                    return .unsupported(reason)
                case .failure(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .evaluationFailure(reason)))
                    points[parameter] = .failure(reason)
                    return .failure(reason)
                case .budgetExceeded:
                    points[parameter] = .budgetExceeded
                    return .budgetExceeded
                }
            }

            let coordinates: CurveSample
            switch request.definition {
            case .explicit(let expression):
                let result = evaluateScalar(expression, at: parameter)
                if let terminal = result.terminal { points[parameter] = terminal; return terminal }
                guard let y = result.value else { return nil }
                coordinates = CurveSample(x: parameter, y: y, parameter: parameter)
            case .parametric(let xExpression, let yExpression):
                let xResult = evaluateScalar(xExpression, at: parameter)
                if let terminal = xResult.terminal { points[parameter] = terminal; return terminal }
                guard let x = xResult.value else { return nil }
                let yResult = xExpression == yExpression ? xResult : evaluateScalar(yExpression, at: parameter)
                if let terminal = yResult.terminal { points[parameter] = terminal; return terminal }
                guard let y = yResult.value else { return nil }
                coordinates = CurveSample(x: x, y: y, parameter: parameter)
            case .implicit:
                points[parameter] = .unsupported("historical sampler does not support implicit curves")
                return .unsupported("historical sampler does not support implicit curves")
            case .polar(let radiusExpression):
                let radiusResult = evaluateScalar(radiusExpression, at: parameter)
                if let terminal = radiusResult.terminal { points[parameter] = terminal; return terminal }
                guard let radius = radiusResult.value else { return nil }
                let x = radius * cos(parameter)
                let y = radius * sin(parameter)
                guard x.isFinite, y.isFinite else {
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .nonFiniteValue))
                    let failure = PointState.failure("polar coordinate overflow")
                    points[parameter] = failure
                    return failure
                }
                coordinates = CurveSample(x: x, y: y, parameter: parameter)
            }
            let point = PointState.value(coordinates)
            points[parameter] = point
            return point
        }

        let initialCount = request.quality.initialSampleCount
        let lower = request.domain.lowerBound
        let upper = request.domain.upperBound
        for index in 0..<initialCount {
            if cancellation.isCancelled { return buildResult(.cancelled) }
            let fraction = Double(index) / Double(initialCount - 1)
            let parameter = index == initialCount - 1
                ? upper
                : lower + (upper - lower) * fraction
            guard let point = evaluate(parameter) else {

                status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                return buildResult(status)
            }
            outputParameters.insert(parameter)
            switch point {
            case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
            case .notEvaluated: return buildResult(.cancelled)
            case .indeterminate, .unsupported, .failure:
                if status == .completed { status = .partial(.unresolvedPointEvaluation) }
            case .value, .undefined, .conditionRejected, .conditionUnknown: break
            }
        }

        var intervals: [(left: Double, right: Double, depth: Int)] = []
        let initialParameters = points.keys.sorted()
        for pair in zip(initialParameters, initialParameters.dropFirst()).reversed() {
            intervals.append((pair.0, pair.1, 0))
        }

        while let interval = intervals.popLast() {
            let midpoint = interval.left / 2 + interval.right / 2
            if cancellation.isCancelled {
                points[midpoint] = .notEvaluated

                outputParameters.insert(midpoint)
                status = .cancelled
                break
            }
            guard midpoint > interval.left, midpoint < interval.right else {

                if status == .completed { status = .partial(.floatingPointResolution) }
                continue
            }
            guard let leftState = points[interval.left],
                  let midpointState = evaluate(midpoint),
                  let rightState = points[interval.right] else {

                status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                break
            }
            let terminalStatus: CurveSamplingStatus?
            switch midpointState {
            case .indeterminate, .unsupported, .failure:
                outputParameters.insert(midpoint)
                if status == .completed { status = .partial(.unresolvedPointEvaluation) }
                terminalStatus = nil
            case .budgetExceeded:
                outputParameters.insert(midpoint)
                terminalStatus = .budgetExceeded(.maximumEvaluations)
            case .notEvaluated:
                outputParameters.insert(midpoint)
                terminalStatus = .cancelled
            case .undefined, .conditionRejected, .conditionUnknown, .value:
                terminalStatus = nil
            }
            if let terminalStatus { status = terminalStatus; break }

            if case .conditionUnknown = leftState,
               case .conditionUnknown = midpointState,
               case .conditionUnknown = rightState {

                continue
            }

            let probeStates = [leftState, midpointState, rightState]
            if !probeStates.contains(where: { if case .value = $0 { return true }; return false }) {

                continue
            }

            let deviation = midpointDeviation(
                left: leftState,
                midpoint: midpointState,
                right: rightState,
                request: request
            )
            if let deviation {
                maximumDeviation = max(maximumDeviation ?? 0, deviation)
            }
            let tolerance = request.viewport == nil
                ? request.quality.maximumMidpointDeviation
                : request.quality.maximumPixelDeviation
            let shouldSplit = deviation.map { $0 > tolerance } ?? true
            guard shouldSplit else {
                // Midpoint must be a genuine finite observation even though the
                // historic chord is between its two endpoints.
                if case .value(let left) = leftState,
                   case .value = midpointState,
                   case .value(let right) = rightState {
                    acceptedLeaves.append(CurveSegment(samples: [left, right]))
                }
                continue
            }

            switch midpointState {
            case .undefined, .indeterminate, .conditionRejected, .conditionUnknown:

                outputParameters.insert(midpoint)
            case .value, .unsupported, .failure, .budgetExceeded, .notEvaluated:
                break
            }
            if interval.depth >= request.budget.maximumSubdivisionDepth {

                if case .value = leftState, case .value = midpointState, case .value = rightState {
                    if status == .completed { status = .partial(.maximumSubdivisionDepth) }
                    diagnostics.append(SamplingDiagnostic(parameterValue: midpoint, kind: .connectionOmittedAtMaximumDepth))
                    outputParameters.remove(midpoint)
                    discontinuityBreaks.insert(midpoint)
                } else if status == .completed {
                    status = .partial(.maximumSubdivisionDepth)
                }
                continue
            }
            guard refinementCount < request.budget.maximumSubdivisions else {

                status = .budgetExceeded(.maximumSubdivisions)
                break
            }

            outputParameters.insert(midpoint)
            refinementCount += 1
            intervals.append((midpoint, interval.right, interval.depth + 1))
            intervals.append((interval.left, midpoint, interval.depth + 1))
        }
        if !points.values.contains(where: { if case .value = $0 { return true }; return false }) {
            let failure = points.values.compactMap { point -> String? in
                if case .failure(let reason) = point { return reason }
                return nil
            }.first
            let unsupported = points.values.compactMap { point -> String? in
                if case .unsupported(let reason) = point { return reason }
                return nil
            }.first
            if let failure { status = .evaluationFailure(failure) }
            else if let unsupported { status = .unsupported(unsupported) }
        }
        return buildResult(status)
    }

    private enum PointState {
        case value(CurveSample)
        case undefined(String)
        // A local lack of a numeric answer is not a terminal provider failure.
        case indeterminate
        case conditionRejected
        case conditionUnknown(String)
        case unsupported(String)
        case failure(String)
        case budgetExceeded
        case notEvaluated
    }

    private func distribute(_ amount: Int, across count: Int) -> [Int] {
        let base = amount / count
        let remainder = amount % count
        return (0..<count).map { base + ($0 < remainder ? 1 : 0) }
    }

    private func aggregateStatus(_ statuses: [CurveSamplingStatus], cancelled: Bool) -> CurveSamplingStatus {
        if cancelled { return .cancelled }
        for status in statuses {
            switch status {
            case .unsupported, .evaluationFailure, .budgetExceeded, .partial:
                return status
            case .completed, .cancelled:
                continue
            }
        }
        return .completed
    }

    private func midpointDeviation(
        left: PointState,
        midpoint: PointState,
        right: PointState,
        request: CurveSamplingRequest
    ) -> Double? {
        guard case .value(let a) = left,
              case .value(let m) = midpoint,
              case .value(let b) = right else { return nil }
        if let viewport = request.viewport {
            return viewport.midpointDeviation(from: a, through: m, to: b)
        }
        if case .explicit = request.definition {
            let deviation = abs(m.y - (a.y / 2 + b.y / 2))
            return deviation.isFinite ? deviation : nil
        }
        let dx = m.x - (a.x / 2 + b.x / 2)
        let dy = m.y - (a.y / 2 + b.y / 2)
        let deviation = hypot(dx, dy)
        return deviation.isFinite ? deviation : nil
    }

    private static func segments(
        from points: [Double: PointState],
        selectedParameters: Set<Double>,
        breakParameters: Set<Double>
    ) -> [CurveSegment] {
        let sortedParameters = selectedParameters.sorted()
        let sortedBreaks = breakParameters.sorted()
        var breakIndex = 0
        var result: [CurveSegment] = []
        var current: [CurveSample] = []

        for parameter in sortedParameters {
            while breakIndex < sortedBreaks.count, sortedBreaks[breakIndex] <= parameter {
                if current.count >= 2 { result.append(CurveSegment(samples: current)) }
                current.removeAll(keepingCapacity: true)
                breakIndex += 1
            }
            guard let state = points[parameter] else { continue }
            if case .value(let sample) = state {
                current.append(sample)
            } else {
                if current.count >= 2 { result.append(CurveSegment(samples: current)) }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= 2 { result.append(CurveSegment(samples: current)) }
        return result
    }
}

// The archived algorithm clamps coordinates to the view before measuring.
// Keep this historical metric separate from the current unclipped chord metric.
private extension SamplingViewport {
    func midpointDeviation(from left: CurveSample, through midpoint: CurveSample, to right: CurveSample) -> Double? {
        func project(_ value: Double, in range: SamplingDomain, pixelLength: Double) -> Double {
            let clipped = min(max(value, range.lowerBound), range.upperBound)
            return (clipped - range.lowerBound) / (range.upperBound - range.lowerBound) * pixelLength
        }
        let leftPoint = (
            x: project(left.x, in: xRange, pixelLength: pixelWidth),
            y: project(left.y, in: yRange, pixelLength: pixelHeight)
        )
        let middlePoint = (
            x: project(midpoint.x, in: xRange, pixelLength: pixelWidth),
            y: project(midpoint.y, in: yRange, pixelLength: pixelHeight)
        )
        let rightPoint = (
            x: project(right.x, in: xRange, pixelLength: pixelWidth),
            y: project(right.y, in: yRange, pixelLength: pixelHeight)
        )
        let dx = middlePoint.x - (leftPoint.x / 2 + rightPoint.x / 2)
        let dy = middlePoint.y - (leftPoint.y / 2 + rightPoint.y / 2)
        let deviation = hypot(dx, dy)
        return deviation.isFinite ? deviation : nil
    }
}
