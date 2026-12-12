import Foundation
import MathSemantics

/// Package-internal adaptive implementation behind `SamplingEngine`.
struct AdaptiveCurveSampler: Sendable {
    init() {}

    /// Samples every piecewise branch within one aggregate evaluation/subdivision budget.
    /// Each branch is evaluated independently, so branch boundaries never acquire an implicit edge.
    func sample(
        _ request: PiecewiseCurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation(),
        producerBranchIDs: [CurveSamplingBranchID]? = nil
    ) -> PiecewiseCurveSamplingResult {
        let validProducerBranchIDs = producerBranchIDs?.count == request.branches.count
            ? producerBranchIDs : nil
        let basis = request.basis(evaluatorRevision: capability.revision)
        let initialCosts = request.branches.map {
            request.quality.initialSampleCount * ($0.definition.uniqueExpressionCount + ($0.domainCondition == nil ? 0 : 1))
        }
        let branchCosts = request.branches.map {
            Self.estimatedBranchResolutionCost($0, quality: request.quality, viewport: request.viewport)
        }
        var branchKeys = Array<String?>(repeating: nil, count: request.branches.count)
        for indices in Dictionary(grouping: request.branches.indices, by: { branchCosts[$0] }).values
        where indices.count > 1 {
            for index in indices { branchKeys[index] = Self.stableSchedulingKey(request.branches[index]) }
        }
        var resultsByBranch = Array<AdaptiveCurveSample?>(repeating: nil, count: request.branches.count)
        // Branches with exactly equal semantic inputs represent the same curve
        // task. Sample that task once and share its geometry across the duplicate
        // occurrences so aggregate budgets fund unique work instead of replays.
        var representativeIndices: [Int] = []
        var representativeForBranch: [Int: Int] = [:]
        var firstIndexByBranch: [PiecewiseCurveBranch: Int] = [:]
        for (index, branch) in request.branches.enumerated() {
            let representative: Int
            if let existing = firstIndexByBranch[branch] {
                representative = existing
            } else {
                representative = index
                firstIndexByBranch[branch] = index
                representativeIndices.append(index)
            }
            representativeForBranch[index] = representative
        }
        let branchOrder = representativeIndices.sorted { lhs, rhs in
            if branchCosts[lhs] != branchCosts[rhs] { return branchCosts[lhs] < branchCosts[rhs] }
            if branchKeys[lhs] != branchKeys[rhs] { return branchKeys[lhs]! < branchKeys[rhs]! }
            return lhs < rhs
        }

        func sharesSchedulingTie(_ lhs: Int, _ rhs: Int) -> Bool {
            guard branchCosts[lhs] == branchCosts[rhs],
                  let lhsKey = branchKeys[lhs], let rhsKey = branchKeys[rhs] else { return false }
            return lhsKey == rhsKey
        }

        func observedCoverage(_ index: Int) -> Double? {
            let branch = request.branches[index]
            // Use connected parameter span only as a work-ordering signal for
            // unconstrained domains; it is not a quality assessment or proof.
            guard branch.domainCondition == nil,
                  let result = resultsByBranch[index]?.result else { return nil }
            let span = result.segments.reduce(0.0) { total, segment in
                total + zip(segment.samples, segment.samples.dropFirst()).reduce(0.0) { subtotal, pair in
                    let left = pair.0.parameter ?? pair.0.x
                    let right = pair.1.parameter ?? pair.1.x
                    return subtotal + max(0, right - left)
                }
            }
            let domainWidth = branch.domain.upperBound - branch.domain.lowerBound
            guard domainWidth.isFinite, domainWidth > 0 else { return nil }
            return min(1, max(0, span / domainWidth))
        }

        func observedError(_ index: Int) -> Double {
            resultsByBranch[index]?.result.maximumObservedMidpointDeviation ?? -.infinity
        }

        func observedGeometryTieKey(_ index: Int) -> [UInt64] {
            guard let result = resultsByBranch[index]?.result else { return [] }
            var key = [UInt64(result.segments.count)]
            for segment in result.segments {
                key.append(UInt64(segment.samples.count))
                for sample in segment.samples {
                    key.append((sample.parameter ?? sample.x).bitPattern)
                    key.append(sample.x.bitPattern)
                    key.append(sample.y.bitPattern)
                }
            }
            return key
        }

        func outranks(_ lhs: Int, _ rhs: Int) -> Bool {
            let lhsCoverage = observedCoverage(lhs)
            let rhsCoverage = observedCoverage(rhs)
            if let lhsCoverage, let rhsCoverage, lhsCoverage != rhsCoverage {
                return lhsCoverage < rhsCoverage
            }
            let lhsError = observedError(lhs)
            let rhsError = observedError(rhs)
            if lhsError != rhsError { return lhsError > rhsError }
            // Same-named, identity-distinct symbols can collide in the stable
            // structural key. When sampled errors/coverage also tie, compare the
            // already observed geometry so a sub-branch-count budget remainder
            // is assigned reproducibly without depending on request array order.
            return observedGeometryTieKey(lhs).lexicographicallyPrecedes(observedGeometryTieKey(rhs))
        }

        func tiesPriority(_ lhs: Int, _ rhs: Int) -> Bool {
            observedCoverage(lhs) == observedCoverage(rhs)
                && observedError(lhs) == observedError(rhs)
                && observedGeometryTieKey(lhs) == observedGeometryTieKey(rhs)
        }

        func boundedCompletionLowerBound(_ index: Int, atMost limit: Int) -> Int? {
            guard let continuation = resultsByBranch[index]?.continuation,
                  continuation.schedulesByCurvaturePriority,
                  continuation.curvaturePriorityQueue.hasCompleteCurvatureBounds else { return nil }
            let tolerance = request.viewport == nil
                ? request.quality.maximumMidpointDeviation
                : request.quality.maximumPixelDeviation
            guard let count = continuation.curvaturePriorityQueue.count(exceeding: tolerance, cappedAt: limit),
                  count > 0 else { return nil }
            return count
        }

        func continuationShares(_ amount: Int, across indices: [Int]) -> [Int] {
            guard !indices.isEmpty else { return [] }
            // If a sound interval-curvature frontier shows that one branch has
            // only a small number of currently over-tolerance leaves, finish a
            // bounded quantum there before spreading the rest evenly. This is a
            // work-ordering hint, not a prediction that the branch will finish:
            // newly split children may still exceed tolerance.
            if let nearFinish = indices.enumerated()
                .compactMap({ position, index -> (position: Int, lowerBound: Int)? in
                    guard let lowerBound = boundedCompletionLowerBound(index, atMost: amount) else { return nil }
                    return (position, lowerBound)
                })
                .min(by: { $0.lowerBound < $1.lowerBound }) {
                var focused = Array(repeating: 0, count: indices.count)
                focused[nearFinish.position] = nearFinish.lowerBound
                return focused
            }
            let base = amount / indices.count
            var shares = Array(repeating: base, count: indices.count)
            var remainder = amount % indices.count
            var position = 0
            while position < indices.count, remainder > 0 {
                let firstIndex = indices[position]
                var end = position + 1
                while end < indices.count, sharesSchedulingTie(firstIndex, indices[end]) { end += 1 }
                let group = Array(position..<end)
                if group.count == 1 {
                    shares[position] += 1
                    remainder -= 1
                } else {
                    let ranked = group.sorted { lhsPosition, rhsPosition in
                        let lhsIndex = indices[lhsPosition]
                        let rhsIndex = indices[rhsPosition]
                        return outranks(lhsIndex, rhsIndex)
                    }
                    var rankPosition = 0
                    while rankPosition < ranked.count, remainder > 0 {
                        let firstRanked = ranked[rankPosition]
                        var tieEnd = rankPosition + 1
                        while tieEnd < ranked.count {
                            let firstIndex = indices[firstRanked]
                            let tiedIndex = indices[ranked[tieEnd]]
                            guard tiesPriority(firstIndex, tiedIndex) else { break }
                            tieEnd += 1
                        }
                        let priorityTie = Array(ranked[rankPosition..<tieEnd])
                        if priorityTie.count <= remainder {
                            for tiedPosition in priorityTie { shares[tiedPosition] += 1 }
                            remainder -= priorityTie.count
                        }
                        rankPosition = tieEnd
                    }
                }
                position = end
            }
            return shares
        }

        var totalEvaluations = 0
        var totalRefinements = 0
        var schedulerFailure: CurveSamplingStatus?
        var unstartedInitialCost = branchOrder.reduce(0) { $0 + initialCosts[$1] }
        var equalTieInitialShares: [Int: (evaluations: Int, subdivisions: Int)] = [:]

        for (position, index) in branchOrder.enumerated() {
            if cancellation.isCancelled { break }
            let branch = request.branches[index]
            let remainingCount = branchOrder.count - position
            let availableExtraEvaluations = request.budget.maximumEvaluations
                - totalEvaluations - unstartedInitialCost
            unstartedInitialCost -= initialCosts[index]
            let availableSubdivisions = request.budget.maximumSubdivisions - totalRefinements
            let initialShares: (evaluations: Int, subdivisions: Int)
            if let reserved = equalTieInitialShares.removeValue(forKey: index) {
                initialShares = reserved
            } else {
                let tiedIndices = branchOrder[position...].filter { sharesSchedulingTie(index, $0) }
                if tiedIndices.count > 1 {
                    // Equal estimated-cost branches with the same structural key
                    // must receive the same provisional share. Keep an indivisible
                    // remainder for the continuation scheduler, which can rank it
                    // using observed interval deviation after each branch has run.
                    initialShares = (
                        evaluations: availableExtraEvaluations / remainingCount,
                        subdivisions: availableSubdivisions / remainingCount
                    )
                    for tiedIndex in tiedIndices {
                        equalTieInitialShares[tiedIndex] = initialShares
                    }
                } else {
                    initialShares = (
                        evaluations: distribute(availableExtraEvaluations, across: remainingCount)[0],
                        subdivisions: distribute(availableSubdivisions, across: remainingCount)[0]
                    )
                }
            }
            let evaluationShare = initialShares.evaluations
            let subdivisionShare = initialShares.subdivisions
            let branchBudget = SamplingBudget(
                maximumInitialSamples: request.budget.maximumInitialSamples,
                maximumSubdivisions: subdivisionShare,
                maximumEvaluations: initialCosts[index] + evaluationShare,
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
            let branchResult = sample(
                branchRequest,
                using: capability,
                cancellation: cancellation,
                producerBranchID: validProducerBranchIDs?[index]
            )
            resultsByBranch[index] = branchResult
            totalEvaluations += branchResult.result.evaluationCount
            totalRefinements += branchResult.result.refinementCount
        }

        // A branch that exhausted its provisional share keeps its interval queue,
        // point cache and cumulative work counters. After every branch has had its
        // reserved initial coverage, recycle unused aggregate capacity into those
        // unfinished sessions without replaying prior evaluator calls.
        while !cancellation.isCancelled,
              totalEvaluations < request.budget.maximumEvaluations,
              totalRefinements < request.budget.maximumSubdivisions {
            let resumableIndices = branchOrder.filter { index in
                resultsByBranch[index]?.continuation != nil
            }
            guard !resumableIndices.isEmpty else { break }
            let additionalEvaluationShares = continuationShares(
                request.budget.maximumEvaluations - totalEvaluations,
                across: resumableIndices
            )
            let additionalSubdivisionShares = continuationShares(
                request.budget.maximumSubdivisions - totalRefinements,
                across: resumableIndices
            )
            var madeProgress = false
            for (position, index) in resumableIndices.enumerated() {
                guard let previous = resultsByBranch[index],
                      let continuation = previous.continuation else { continue }
                let evaluationShare = additionalEvaluationShares[position]
                let subdivisionShare = additionalSubdivisionShares[position]
                guard evaluationShare > 0, subdivisionShare > 0 else { continue }
                let branch = request.branches[index]
                guard let branchRequest = try? CurveSamplingRequest(
                    sourceBasis: request.sourceBasis,
                    definition: branch.definition,
                    independentVariable: branch.independentVariable,
                    domain: branch.domain,
                    domainCondition: branch.domainCondition,
                    quality: request.quality,
                    budget: SamplingBudget(
                        maximumInitialSamples: request.budget.maximumInitialSamples,
                        maximumSubdivisions: previous.result.refinementCount + subdivisionShare,
                        maximumEvaluations: previous.result.evaluationCount + evaluationShare,
                        maximumSubdivisionDepth: request.budget.maximumSubdivisionDepth
                    ),
                    viewport: request.viewport
                ) else {
                    schedulerFailure = .unsupported("piecewise continuation request exceeded its allocated budget")
                    break
                }
                let resumed = sample(
                    branchRequest,
                    using: capability,
                    cancellation: cancellation,
                    continuation: continuation,
                    producerBranchID: validProducerBranchIDs?[index]
                )
                let evaluationDelta = max(0, resumed.result.evaluationCount - previous.result.evaluationCount)
                let refinementDelta = max(0, resumed.result.refinementCount - previous.result.refinementCount)
                totalEvaluations += evaluationDelta
                totalRefinements += refinementDelta
                resultsByBranch[index] = resumed
                if evaluationDelta > 0 || refinementDelta > 0 { madeProgress = true }
            }
            if schedulerFailure != nil || !madeProgress { break }
        }

        func sharedResult(_ result: CurveSamplingResult, chargeWork: Bool, branchIndex: Int) -> CurveSamplingResult {
            // Shared execution is charged once to the first identical request;
            // aggregate counters remain the sum of branch-result counters.
            let producerTrace: CurveSamplingProducerTrace? = {
                guard let id = validProducerBranchIDs?[branchIndex], var trace = result.nativeProducerTrace else { return nil }
                trace = CurveSamplingProducerTrace(
                    branchID: id,
                    points: trace.points,
                    emittedPointParameters: trace.emittedPointParameters,
                    breakParameters: trace.breakParameters,
                    spans: trace.spans,
                    pendingSpans: trace.pendingSpans
                )
                return trace
            }()
            return CurveSamplingResult(
                basis: result.basis,
                status: result.status,
                segments: result.segments,
                diagnostics: result.diagnostics,
                evaluationCount: chargeWork ? result.evaluationCount : 0,
                refinementCount: chargeWork ? result.refinementCount : 0,
                maximumObservedMidpointDeviation: result.maximumObservedMidpointDeviation,
                provenance: result.provenance,
                nativeProducerTrace: producerTrace
            )
        }
        let indexedResults = request.branches.indices.map { index -> CurveSamplingResult? in
            guard let representative = representativeForBranch[index],
                  let sample = resultsByBranch[representative] else { return nil }
            return sharedResult(sample.result, chargeWork: index == representative, branchIndex: index)
        }
        let results = indexedResults.compactMap { $0 }
        let producerBranchResults = validProducerBranchIDs.map { ids in
            request.branches.indices.map { index in
                CurveSamplingProducerBranchResult(branchID: ids[index], result: indexedResults[index])
            }
        }
        let diagnostics = results.flatMap(\.diagnostics)
        let status = schedulerFailure ?? aggregateStatus(results.map(\.status), cancelled: cancellation.isCancelled)
        return PiecewiseCurveSamplingResult(
            basis: basis,
            status: status,
            branchResults: results,
            diagnostics: diagnostics,
            evaluationCount: totalEvaluations,
            refinementCount: totalRefinements,
            nativeProducerBranchResults: producerBranchResults
        )
    }

    /// Evaluates one immutable curve request using only the explicitly supplied capability.
    func sample(
        _ request: CurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation(),
        continuation: AdaptiveCurveContinuation? = nil,
        producerBranchID: CurveSamplingBranchID? = nil,
        workRecorder: AdaptiveCurveSamplingWorkRecorder? = nil,
        disableExplicitParentBoundReuseForBenchmark: Bool = false,
        looseExplicitParentBoundReuseMultiplierForBenchmark: Double? = nil,
        enableCoordinatePairDerivativeBoundReuseForBenchmark: Bool = false,
        reverseCoordinatePairDerivativeCacheLookupForBenchmark: Bool = false,
        disableCuspPrefixTemplateReuseForBenchmark: Bool = false,
        disableNestedTrigParentCurvatureBoundReuseForBenchmark: Bool = false,
        disableConditionConjunctionPruningForBenchmark: Bool = false,
        disableAffineTrigJetFastPathForBenchmark: Bool = false
    ) -> AdaptiveCurveSample {
        let traceAdaptiveIntervals = workRecorder?.captureAdaptiveIntervalTrace == true
        let useNestedTrigParentCurvatureBoundReuse = !disableNestedTrigParentCurvatureBoundReuseForBenchmark
            && (workRecorder?.reuseNestedTrigParentCurvatureBound ?? true)
        let basis = request.basis(evaluatorRevision: capability.revision)
        let rootPlanningStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let affineCuspRootPlan: (expression: Expr, enclosures: [ClosedRange<Double>], seedEnclosures: [ClosedRange<Double>])? = {
            let expression: Expr
            switch request.definition {
            case .explicit(let value), .polar(let value): expression = value
            case .parametric, .implicit: return nil
            }
            // For additive expressions, use a directly recognized cusp
            // summand as a source of candidate split locations even when no
            // caller condition is present. Whole-expression bounds still
            // prove the residual and any caller condition on every chord.
            let cuspExpression: Expr = {
                guard case .binary(.add, let lhs, let rhs) = expression else { return expression }
                let range = request.domain.lowerBound...request.domain.upperBound
                if AffineCuspRootIsolation.roots(
                    of: lhs, variable: request.independentVariable, over: range,
                    maximumRoots: request.budget.maximumEvaluations
                ) != nil { return lhs }
                if AffineCuspRootIsolation.roots(
                    of: rhs, variable: request.independentVariable, over: range,
                    maximumRoots: request.budget.maximumEvaluations
                ) != nil { return rhs }
                return expression
            }()
            let rootCapWithoutPrefix = min(request.budget.maximumEvaluations, request.budget.maximumSubdivisions)
            let canUseBudgetedPrefix: Bool = {
                guard case .explicit = request.definition else { return false }
                guard let viewport = request.viewport else { return true }
                let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
                guard yRange.isFinite, yRange > 0 else { return false }
                let scale = (viewport.pixelHeight / yRange).nextUp
                guard scale.isFinite, scale > 0 else { return false }
                let worldTolerance = (request.quality.maximumPixelDeviation / scale).nextDown
                return worldTolerance.isFinite && worldTolerance >= 0.025
            }()
            let rootCap: Int = {
                guard canUseBudgetedPrefix else { return rootCapWithoutPrefix }
                let (maximumPlanPoints, overflow) = request.budget.maximumSubdivisions
                    .addingReportingOverflow(request.quality.initialSampleCount)
                guard !overflow, maximumPlanPoints > 0 else { return rootCapWithoutPrefix }
                // The complete seven-edge template requires 7 cells + 1 point.
                // If even that minimum point count cannot fit, avoid spending
                // the budget materializing every root before trying a prefix.
                let minimumRootCountForTemplate = (maximumPlanPoints - 1) / 7 + 1
                // Root enumeration deliberately pads its integer-index range
                // on both ends; tolerate those at most four boundary candidates
                // so a nearly feasible in-cap whole-domain plan keeps its path.
                let (maximumRootCountForTemplate, rootPaddingOverflow) = minimumRootCountForTemplate
                    .addingReportingOverflow(4)
                return min(rootCapWithoutPrefix,
                           rootPaddingOverflow ? Int.max : maximumRootCountForTemplate)
            }()
            guard rootCap > 0,
                  let roots = AffineCuspRootIsolation.roots(
                of: cuspExpression,
                variable: request.independentVariable,
                over: request.domain.lowerBound...request.domain.upperBound,
                maximumRoots: rootCap
            ) else { return nil }
            let seedEnclosures = request.domainCondition == nil ? roots : roots.filter { root in
                Self.isGuaranteedSatisfied(
                    request.domainCondition, variable: request.independentVariable, over: root
                )
            }
            return (cuspExpression, roots, seedEnclosures)
        }()
        if let rootPlanningStartedAt, let workRecorder {
            workRecorder.affineCuspRootPlanningSeconds += elapsedSystemUptimeSeconds(since: rootPlanningStartedAt)
        }
        let affineCuspExpression = affineCuspRootPlan?.expression
        let affineCuspRootEnclosures = affineCuspRootPlan?.enclosures
        let affineCuspSeedEnclosures = affineCuspRootPlan?.seedEnclosures
        if traceAdaptiveIntervals {
            workRecorder?.recordAdaptiveIntervalTrace(
                "root-plan|cap=\(request.budget.maximumSubdivisions)|roots=\(affineCuspRootEnclosures?.count ?? -1)|seeds=\(affineCuspSeedEnclosures?.count ?? -1)"
            )
        }
        let knownTrigCurvatureBound = Self.knownExplicitTrigCurvatureBound(for: request)
        var shouldMeasureViewportFallbackEvaluatorCost: Bool = {
            guard request.viewport != nil,
                  request.domainCondition == nil,
                  knownTrigCurvatureBound == nil,
                  case .explicit(let expression) = request.definition else { return false }
            switch expression {
            case .sine, .cosine: return true
            default: return false
            }
        }()
        var viewportFallbackEvaluatorDurationNanoseconds: UInt64 = 0
        var viewportFallbackEvaluatorCallCount = 0
        let polePreflightStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let knownAffinePoleRanges = Self.knownAffinePoleRanges(for: request)
        let allPoleSensitiveExpressions = request.definition.expressions.flatMap(Self.poleSensitiveExpressions(in:))
        var poleSensitiveExpressionsExcludedByDomainBound = 0
        let poleSensitiveExpressions = allPoleSensitiveExpressions.filter { expression in
            guard let range = IntervalSecondDerivativeBound.definedValueRange(
                of: expression,
                variable: request.independentVariable,
                over: request.domain.lowerBound...request.domain.upperBound
            ) else { return true }
            guard range.lowerBound > 0 || range.upperBound < 0 else { return true }
            poleSensitiveExpressionsExcludedByDomainBound += 1
            return false
        }
        if let polePreflightStartedAt, let workRecorder {
            workRecorder.polePreflightSeconds += elapsedSystemUptimeSeconds(since: polePreflightStartedAt)
        }
        workRecorder?.poleRangeExpressionsExcludedByDomainBound += poleSensitiveExpressionsExcludedByDomainBound
        let precomputedXScale: Double
        let precomputedYScale: Double
        let precomputedDownwardXScale: Double
        let precomputedDownwardYScale: Double
        let precomputedValidDownwardYScale: Double?
        if let viewport = request.viewport {
            let xSpan = viewport.xRange.upperBound - viewport.xRange.lowerBound
            let ySpan = viewport.yRange.upperBound - viewport.yRange.lowerBound
            precomputedXScale = (viewport.pixelWidth / xSpan).nextUp
            precomputedYScale = (viewport.pixelHeight / ySpan).nextUp
            let xRange = xSpan.nextDown
            let yRange = ySpan.nextDown
            precomputedDownwardXScale = (viewport.pixelWidth / xRange).nextUp
            precomputedDownwardYScale = (viewport.pixelHeight / yRange).nextUp
            precomputedValidDownwardYScale = (yRange.isFinite && yRange > 0) ? precomputedDownwardYScale : nil
        } else {
            precomputedXScale = 1
            precomputedYScale = 1
            precomputedDownwardXScale = 1
            precomputedDownwardYScale = 1
            precomputedValidDownwardYScale = 1
        }
        let polarCoordinateExpressions: (x: Expr, y: Expr)? = {
            guard case .polar(let radius) = request.definition else { return nil }
            let angle = Expr.symbol(request.independentVariable)
            return (
                x: Expr.binary(.multiply, radius, .cosine(angle)),
                y: Expr.binary(.multiply, radius, .sine(angle))
            )
        }()
        var preparedIntervalExpressions: [Expr: IntervalSecondDerivativeBound.PreparedExpression] = [:]
        func preparedIntervalExpression(for expression: Expr) -> IntervalSecondDerivativeBound.PreparedExpression {
            if let existing = preparedIntervalExpressions[expression] { return existing }
            let prepared = IntervalSecondDerivativeBound.PreparedExpression(expression, variable: request.independentVariable)
            preparedIntervalExpressions[expression] = prepared
            return prepared
        }
        let restored = continuation.flatMap { $0.matches(request, capability: capability) ? $0 : nil }
        var producerTrace: CurveSamplingProducerTrace? = producerBranchID.map {
            restored?.producerTrace ?? CurveSamplingProducerTrace(branchID: $0)
        }
        func recordProducerCoveredSpans(_ parameters: [Double], bound: Double?) {
            guard producerTrace != nil else { return }
            for (lower, upper) in zip(parameters, parameters.dropFirst()) where lower < upper {
                producerTrace?.spans.append(CurveProducerOpenSpan(
                    lower: lower, upper: upper,
                    disposition: .covered(bound: bound, observedDeviation: nil)
                ))
            }
        }
        var points: [Double: PointState] = restored?.points ?? [:]
        var outputParameters: Set<Double> = restored?.outputParameters ?? []
        var existingRootSeedCandidates = outputParameters.sorted()
        var cuspRootRepresentativeCache: [ClosedRange<Double>: Double] = [:]
        func cuspRootRepresentative(_ root: ClosedRange<Double>) -> Double {
            if let cached = cuspRootRepresentativeCache[root] { return cached }
            let midpoint = root.lowerBound / 2 + root.upperBound / 2
            if let existing = existingRootSeedCandidates.first(where: { root.contains($0) }) {
                cuspRootRepresentativeCache[root] = existing
                return existing
            }
            let representative = min(request.domain.upperBound, max(request.domain.lowerBound, midpoint))
            cuspRootRepresentativeCache[root] = representative
            return representative
        }
        var discontinuityBreaks = restored?.discontinuityBreaks
            ?? Set(knownAffinePoleRanges.flatMap { [$0.lowerBound, $0.upperBound] })
        var diagnostics: [SamplingDiagnostic] = restored?.diagnostics ?? []
        var evaluationCount = restored?.evaluationCount ?? 0
        var refinementCount = restored?.refinementCount ?? 0
        var activeCuspTemplate = restored?.activeCuspTemplate
        var cuspPrefixPatchRange = restored?.cuspPrefixPatchRange
        var maximumDeviation: Double? = restored?.maximumDeviation
        var status: CurveSamplingStatus = .completed
        var conditionEvidence: [SamplingConditionEvidence] = restored?.conditionEvidence ?? []
        let schedulesByAnalyticTrigCurvatureBound = knownTrigCurvatureBound != nil
        let schedulesByConditionedCurvaturePriority = request.domainCondition != nil
            && Self.domainConditionGuaranteedSatisfied(for: request)
            && !schedulesByAnalyticTrigCurvatureBound
        var intervals: [(left: Double, right: Double, depth: Int)] = restored?.intervals ?? []
        var intervalHead = restored?.intervalHead ?? 0
        var offscreenIntervals: [(left: Double, right: Double, depth: Int)] = []
        var offscreenHead = 0
        var shouldCheckForAliasing = restored?.shouldCheckForAliasing
            // Alias checks are refinement triggers, not a coverage proof. A
            // partial domain condition must not suppress them for intervals
            // whose sampled endpoints and midpoint are all usable values; each
            // probe still goes through the condition evaluator before the curve
            // evaluator, and excluded/unknown points cannot become geometry.
            ?? (!Self.hasTrivialLinearImage(request)
                && knownTrigCurvatureBound == nil)
        var schedulesByCurvaturePriority = restored?.schedulesByCurvaturePriority ?? false
        var schedulesByAliasRisk = restored?.schedulesByAliasRisk ?? false
        var curvaturePriorityQueue = restored?.curvaturePriorityQueue ?? CurveIntervalPriorityQueue()
        var pendingInitialIntervalCount = restored?.pendingInitialIntervalCount ?? 0
        var affineProbeChecked = restored?.affineProbeChecked ?? false
        var aliasRiskActive = restored?.aliasRiskActive ?? false
        var aliasProbeBudgetUnavailable = false
        var unresolvedAliasProbeIntervals: [(left: Double, right: Double, depth: Int)] = []
        // Defer max-depth cells until this pass ends; requeue them only if a later
        // budget stop creates a continuation, so they cannot spin in the same pass.
        var depthLimitedIntervals: [PendingCurveInterval] = []
        var canCompleteAfterAffineProbe = restored?.canCompleteAfterAffineProbe ?? false
        var didInitializeQueue = restored != nil
        var activeInterval: PendingCurveInterval?
        var outputOnlyUnresolvedBreaks = Set<Double>()

        func unresolvedPoleRange(left: Double, right: Double) -> ClosedRange<Double>? {
            if let known = knownAffinePoleRanges.first(where: {
                $0.upperBound > left && $0.lowerBound < right
            }) { return known }
            guard Self.mayContainPole(
                in: poleSensitiveExpressions,
                variable: request.independentVariable,
                over: left...right
            ) else { return nil }
            return left...right
        }

        func omitUnresolvedPoleCells(_ cells: [(left: Double, right: Double)]) {
            for cell in cells {
                guard let uncertain = unresolvedPoleRange(left: cell.left, right: cell.right) else { continue }
                discontinuityBreaks.insert(uncertain.lowerBound)
                discontinuityBreaks.insert(uncertain.upperBound)
                outputParameters = Set(outputParameters.filter {
                    $0 < uncertain.lowerBound || $0 > uncertain.upperBound
                })
            }
        }

        func buildResult(_ finalStatus: CurveSamplingStatus) -> AdaptiveCurveSample {
            let resultAssemblyStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
            if finalStatus != .completed {
                let remainingCount = max(0, intervals.count - intervalHead)
                let remainingOffscreen = max(0, offscreenIntervals.count - offscreenHead)
                var unresolvedCells: [(left: Double, right: Double)] = []
                unresolvedCells.reserveCapacity(remainingCount + remainingOffscreen + (activeInterval == nil ? 0 : 1))
                for index in intervalHead..<intervals.count {
                    let item = intervals[index]
                    unresolvedCells.append((left: item.left, right: item.right))
                }
                for index in offscreenHead..<offscreenIntervals.count {
                    let item = offscreenIntervals[index]
                    unresolvedCells.append((left: item.left, right: item.right))
                }
                if let activeInterval {
                    unresolvedCells.append((left: activeInterval.left, right: activeInterval.right))
                }
                omitUnresolvedPoleCells(unresolvedCells)
                if producerTrace != nil {
                    producerTrace?.pendingSpans.removeAll(keepingCapacity: true)
                    let totalPending = remainingCount
                        + remainingOffscreen
                        + curvaturePriorityQueue.count
                        + depthLimitedIntervals.count
                        + unresolvedAliasProbeIntervals.count
                        + (activeInterval == nil ? 0 : 1)
                    producerTrace?.pendingSpans.reserveCapacity(totalPending)
                    for index in intervalHead..<intervals.count {
                        let item = intervals[index]
                        producerTrace?.pendingSpans.append(item.left...item.right)
                    }
                    for index in offscreenHead..<offscreenIntervals.count {
                        let item = offscreenIntervals[index]
                        producerTrace?.pendingSpans.append(item.left...item.right)
                    }
                    for item in curvaturePriorityQueue.allIntervals {
                        producerTrace?.pendingSpans.append(item.left...item.right)
                    }
                    for item in depthLimitedIntervals {
                        producerTrace?.pendingSpans.append(item.left...item.right)
                    }
                    for item in unresolvedAliasProbeIntervals {
                        producerTrace?.pendingSpans.append(item.left...item.right)
                    }
                    if let activeInterval {
                        producerTrace?.pendingSpans.append(activeInterval.left...activeInterval.right)
                    }
                }
            }
            producerTrace?.emittedPointParameters = outputParameters
            producerTrace?.breakParameters = discontinuityBreaks.union(outputOnlyUnresolvedBreaks)
            if workRecorder?.captureResultTopologyForBenchmark == true {
                workRecorder?.resultSelectedParameters = outputParameters.sorted()
                workRecorder?.resultBreakParameters = discontinuityBreaks.union(outputOnlyUnresolvedBreaks).sorted()
            }
            let result = CurveSamplingResult(
                basis: basis,
                status: finalStatus,
                segments: Self.segments(
                    from: points,
                    selectedParameters: outputParameters,
                    breakParameters: discontinuityBreaks.union(outputOnlyUnresolvedBreaks),
                    workRecorder: workRecorder
                ),
                diagnostics: diagnostics,
                evaluationCount: evaluationCount,
                refinementCount: refinementCount,
                maximumObservedMidpointDeviation: maximumDeviation,
                provenance: SamplingProvenance(
                    algorithmIdentifier: "adaptive-curve",
                    algorithmVersion: 53,
                    evaluatorRevision: capability.revision,
                    evaluatorMethod: capability.method,
                    quality: request.quality,
                    connectionEvidence: request.viewport == nil
                        ? .parameterMidpointDeviationEstimate
                        : .viewportPixelMidpointDeviationEstimate,
                    conditionEvidence: conditionEvidence
                ),
                nativeProducerTrace: producerTrace
            )
            var savedContinuation: AdaptiveCurveContinuation?
            if didInitializeQueue,
               case .budgetExceeded = finalStatus {
                var savedIntervals = intervals
                if offscreenHead < offscreenIntervals.count {
                    savedIntervals.append(contentsOf: offscreenIntervals.dropFirst(offscreenHead))
                }
                let savedHead = intervalHead
                var savedPriorityQueue = curvaturePriorityQueue
                var savedPendingInitialIntervalCount = pendingInitialIntervalCount
                if !depthLimitedIntervals.isEmpty {
                    if schedulesByCurvaturePriority {
                        for interval in depthLimitedIntervals {
                            savedPriorityQueue.insert(interval)
                        }
                    } else {
                        savedIntervals.insert(
                            contentsOf: depthLimitedIntervals.map { ($0.left, $0.right, $0.depth) },
                            at: min(savedHead, savedIntervals.count)
                        )
                    }
                    savedPendingInitialIntervalCount += depthLimitedIntervals.filter { $0.depth == 0 }.count
                }
                if !unresolvedAliasProbeIntervals.isEmpty {
                    savedIntervals.insert(
                        contentsOf: unresolvedAliasProbeIntervals,
                        at: min(savedHead, savedIntervals.count)
                    )
                    savedPendingInitialIntervalCount += unresolvedAliasProbeIntervals
                        .filter { $0.depth == 0 }
                        .count
                }
                if let activeInterval {
                    if schedulesByCurvaturePriority {
                        savedPriorityQueue.insert(activeInterval)
                    } else {
                        savedIntervals.insert(
                            (activeInterval.left, activeInterval.right, activeInterval.depth),
                            at: min(savedHead, savedIntervals.count)
                        )
                    }
                    if activeInterval.depth == 0 { savedPendingInitialIntervalCount += 1 }
                }
                if !savedPriorityQueue.isEmpty || savedHead < savedIntervals.count {
                    savedContinuation = AdaptiveCurveContinuation(
                        sourceBasis: request.sourceBasis,
                        definition: request.definition,
                        independentVariable: request.independentVariable,
                        domain: request.domain,
                        domainCondition: request.domainCondition,
                        quality: request.quality,
                        viewport: request.viewport,
                        evaluatorRevision: capability.revision,
                        evaluatorMethod: capability.method,
                        points: points,
                        outputParameters: outputParameters,
                        discontinuityBreaks: discontinuityBreaks,
                        diagnostics: diagnostics,
                        evaluationCount: evaluationCount,
                        refinementCount: refinementCount,
                        maximumDeviation: maximumDeviation,
                        conditionEvidence: conditionEvidence,
                        intervals: savedIntervals,
                        intervalHead: savedHead,
                        shouldCheckForAliasing: shouldCheckForAliasing,
                        pendingInitialIntervalCount: savedPendingInitialIntervalCount,
                        affineProbeChecked: affineProbeChecked,
                        aliasRiskActive: aliasRiskActive,
                        aliasProbeBudgetUnavailable: aliasProbeBudgetUnavailable,
                        schedulesByCurvaturePriority: schedulesByCurvaturePriority,
                        schedulesByAliasRisk: schedulesByAliasRisk,
                        curvaturePriorityQueue: savedPriorityQueue,
                        canCompleteAfterAffineProbe: canCompleteAfterAffineProbe,
                        activeCuspTemplate: activeCuspTemplate,
                        cuspPrefixPatchRange: cuspPrefixPatchRange,
                        producerTrace: producerTrace
                    )
                }
            }
            if let resultAssemblyStartedAt, let workRecorder {
                workRecorder.resultAssemblyCalls += 1
                workRecorder.resultAssemblySeconds += elapsedSystemUptimeSeconds(since: resultAssemblyStartedAt)
            }
            return AdaptiveCurveSample(result: result, continuation: savedContinuation)
        }

        func evaluateScalar(_ expression: Expr, at parameter: Double) -> (value: Double?, terminal: PointState?) {
            guard !cancellation.isCancelled else { return (nil, .notEvaluated) }
            guard evaluationCount < request.budget.maximumEvaluations else {
                return (nil, .budgetExceeded)
            }
            evaluationCount += 1
            let evaluatorStartedAt = (shouldMeasureViewportFallbackEvaluatorCost || workRecorder != nil)
                ? ProcessInfo.processInfo.systemUptime
                : nil
            let providerResult = capability.evaluate(
                expression,
                binding: request.independentVariable,
                value: parameter
            )
            if let evaluatorStartedAt {
                let elapsed = elapsedSystemUptimeSeconds(since: evaluatorStartedAt)
                if shouldMeasureViewportFallbackEvaluatorCost {
                    let elapsedNanoseconds = max(0, elapsed * 1_000_000_000)
                    if elapsedNanoseconds.isFinite, elapsedNanoseconds < Double(UInt64.max) {
                        let (total, overflow) = viewportFallbackEvaluatorDurationNanoseconds
                            .addingReportingOverflow(UInt64(elapsedNanoseconds))
                        viewportFallbackEvaluatorDurationNanoseconds = overflow ? .max : total
                    } else {
                        viewportFallbackEvaluatorDurationNanoseconds = .max
                    }
                    viewportFallbackEvaluatorCallCount += 1
                }
                if let workRecorder {
                    workRecorder.scalarEvaluatorCalls += 1
                    workRecorder.scalarEvaluatorSeconds += elapsed
                }
            }
            switch providerResult {
            case .value(let value) where value.isFinite:
                return (value, nil)
            case .value:
                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .nonFiniteValue))
                return (nil, .failure("provider returned a non-finite value"))
            case .undefined(let reason):
                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .undefined(reason)))
                return (nil, .undefined(reason))
            case .indeterminate(let reason):
                diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .pointEvaluationIndeterminate(reason)))
                if status == .completed { status = .partial(.unresolvedPointEvaluation) }
                return (nil, .indeterminate(reason))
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

        func evaluate(_ parameter: Double, cacheResult: Bool = true) -> PointState? {
            let pointEvaluationStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
            defer {
                if let pointEvaluationStartedAt, let workRecorder {
                    workRecorder.pointEvaluationCalls += 1
                    workRecorder.pointEvaluationSeconds += elapsedSystemUptimeSeconds(since: pointEvaluationStartedAt)
                }
            }
            if let cached = points[parameter] {
                if case .budgetExceeded = cached {
                    // A local budget stop is not a mathematical point value. A resumed
                    // request with a larger budget must retry this parameter.
                    points.removeValue(forKey: parameter)
                } else {
                    workRecorder?.pointEvaluationCacheHits += 1
                    return cached
                }
            }
            func finish(_ state: PointState) -> PointState {
                if cacheResult { points[parameter] = state }
                if producerTrace != nil {
                    let disposition: CurveProducerPointDisposition
                    switch state {
                    case .value: disposition = .value
                    case .conditionRejected: disposition = .excluded
                    case .undefined: disposition = .undefined
                    case .indeterminate: disposition = .unknown
                    case .notEvaluated, .budgetExceeded: disposition = .unexecuted
                    case .conditionUnknown, .unsupported, .failure: disposition = .unknown
                    }
                    producerTrace?.points[parameter] = disposition
                }
                return state
            }
            if cancellation.isCancelled {
                return finish(.notEvaluated)
            }

            if let condition = request.domainCondition {
                guard evaluationCount < request.budget.maximumEvaluations else {
                    return finish(.budgetExceeded)
                }
                evaluationCount += 1
                let conditionObservation: SamplingConditionEvaluation
                if let workRecorder {
                    let startedAt = ProcessInfo.processInfo.systemUptime
                    conditionObservation = capability.evaluate(
                        condition, binding: request.independentVariable, value: parameter
                    )
                    workRecorder.conditionEvaluatorCalls += 1
                    workRecorder.conditionEvaluatorSeconds += elapsedSystemUptimeSeconds(since: startedAt)
                } else {
                    conditionObservation = capability.evaluate(
                        condition, binding: request.independentVariable, value: parameter
                    )
                }
                switch conditionObservation {
                case .satisfied(let evidence):
                    if !conditionEvidence.contains(evidence) { conditionEvidence.append(evidence) }
                case .rejected(let evidence):
                    if !conditionEvidence.contains(evidence) { conditionEvidence.append(evidence) }
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionNotSatisfied))
                    return finish(.conditionRejected)
                case .undefined(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionUndefined(reason)))
                    if status == .completed { status = .partial(.unresolvedCondition) }
                    let point = PointState.undefined("function-domain condition: \(reason)")
                    return finish(point)
                case .unknown(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .conditionUnknown(reason)))
                    if status == .completed { status = .partial(.unresolvedCondition) }
                    return finish(.conditionUnknown(reason))
                case .unsupported(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .unsupported(reason)))
                    return finish(.unsupported(reason))
                case .failure(let reason):
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .evaluationFailure(reason)))
                    return finish(.failure(reason))
                case .budgetExceeded:
                    return finish(.budgetExceeded)
                }
            }

            let coordinates: CurveSample
            switch request.definition {
            case .explicit(let expression):
                let result = evaluateScalar(expression, at: parameter)
                if let terminal = result.terminal { return finish(terminal) }
                guard let y = result.value else { return nil }
                coordinates = CurveSample(x: parameter, y: y, parameter: parameter)
            case .parametric(let xExpression, let yExpression):
                let xResult = evaluateScalar(xExpression, at: parameter)
                if let terminal = xResult.terminal { return finish(terminal) }
                guard let x = xResult.value else { return nil }
                // A fixed mathematical capability must return the same value for the same
                // expression/binding/parameter tuple; reuse exact duplicate coordinates.
                let yResult = xExpression == yExpression ? xResult : evaluateScalar(yExpression, at: parameter)
                if let terminal = yResult.terminal { return finish(terminal) }
                guard let y = yResult.value else { return nil }
                coordinates = CurveSample(x: x, y: y, parameter: parameter)
            case .polar(let radiusExpression):
                let radiusResult = evaluateScalar(radiusExpression, at: parameter)
                if let terminal = radiusResult.terminal { return finish(terminal) }
                guard let radius = radiusResult.value else { return nil }
                let x = radius * cos(parameter)
                let y = radius * sin(parameter)
                guard x.isFinite, y.isFinite else {
                    diagnostics.append(SamplingDiagnostic(parameterValue: parameter, kind: .nonFiniteValue))
                    let failure = PointState.failure("polar coordinate overflow")
                    return finish(failure)
                }
                coordinates = CurveSample(x: x, y: y, parameter: parameter)
            case .implicit:
                return nil
            }
            let point = PointState.value(coordinates)
            return finish(point)
        }

        let initialCount = request.quality.initialSampleCount
        let lower = request.domain.lowerBound
        let upper = request.domain.upperBound
        // A syntactically proven active interval contains every point that can
        // satisfy the condition. Use it only to place initial seeds; the supplied
        // evaluator still decides the state of every seeded point.
        let seedRange = request.domainCondition.flatMap {
            Self.conditionActiveInterval(
                $0,
                variable: request.independentVariable,
                within: request.domain.lowerBound...request.domain.upperBound
            )
        } ?? (lower...upper)
        if request.domainCondition != nil {
            if lower < seedRange.lowerBound {
                producerTrace?.spans.append(CurveProducerOpenSpan(
                    lower: lower, upper: seedRange.lowerBound, disposition: .excluded
                ))
            }
            if seedRange.upperBound < upper {
                producerTrace?.spans.append(CurveProducerOpenSpan(
                    lower: seedRange.upperBound, upper: upper, disposition: .excluded
                ))
            }
        }
        if traceAdaptiveIntervals {
            workRecorder?.recordAdaptiveIntervalTrace(
                "seed-range|lower=\(seedRange.lowerBound)|upper=\(seedRange.upperBound)|count=\(initialCount)"
            )
        }
        // For x^p with integer p >= 3 on a nonnegative domain, |f''| is
        // monotone; interval bounds keep the curvature-weighted seed planner
        // restricted to this analytically validated family.
        func curvatureSeedParameters() -> [Double]? {
            guard restored == nil,
                  case .explicit(let expression) = request.definition,
                  case .binary(.power, .symbol(let base), .number(let exponent)) = expression,
                  base == request.independentVariable,
                  exponent.numerator >= 3, exponent.denominator == 1,
                  lower >= 0,
                  !schedulesByAnalyticTrigCurvatureBound,
                  Self.domainConditionGuaranteedSatisfied(for: request),
                  initialCount > 2,
                  !cancellation.isCancelled else { return nil }
            let yScale = request.viewport.map {
                ($0.pixelHeight / ($0.yRange.upperBound - $0.yRange.lowerBound).nextDown).nextUp
            } ?? 1
            func bound(_ left: Double, _ right: Double) -> Double? {
                guard let secondDerivative = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: expression, variable: request.independentVariable, over: left...right
                ) else { return nil }
                let width = (right - left).nextUp
                let widthSquared = (width * width).nextUp
                let error = (yScale * secondDerivative * widthSquared / 8).nextUp
                return error.isFinite ? error : nil
            }
            var cells: [(left: Double, right: Double, bound: Double)] = []
            guard lower < upper, let firstBound = bound(lower, upper) else { return nil }
            let tolerance = request.viewport == nil
                ? request.quality.maximumMidpointDeviation
                : request.quality.maximumPixelDeviation
            guard firstBound > tolerance else { return nil }
            cells.append((lower, upper, firstBound))
            while cells.count < initialCount - 1 {
                guard !cancellation.isCancelled else { return nil }
                guard let index = cells.indices.max(by: { cells[$0].bound < cells[$1].bound }) else { return nil }
                let cell = cells.remove(at: index)
                let middle = cell.left / 2 + cell.right / 2
                guard middle > cell.left, middle < cell.right,
                      let leftHalfBound = bound(cell.left, middle),
                      let rightHalfBound = bound(middle, cell.right) else { return nil }
                let leftWidth = middle - cell.left
                let rightWidth = cell.right - middle
                let leftCurvature = (leftHalfBound * 8 / (leftWidth * leftWidth)).nextUp
                let rightCurvature = (rightHalfBound * 8 / (rightWidth * rightWidth)).nextUp
                let leftRoot = sqrt(leftCurvature)
                let rightRoot = sqrt(rightCurvature)
                let denominator = leftRoot + rightRoot
                let fraction = denominator.isFinite && denominator > 0 ? rightRoot / denominator : 0.5
                let proposed = cell.left + (cell.right - cell.left) * fraction
                let split = proposed.isFinite && proposed > cell.left && proposed < cell.right ? proposed : middle
                guard let leftBound = bound(cell.left, split),
                      let rightBound = bound(split, cell.right) else { return nil }
                cells.append((cell.left, split, leftBound))
                cells.append((split, cell.right, rightBound))
            }
            let parameters = [lower] + cells.map(\.right).sorted()
            guard parameters.count == initialCount,
                  zip(parameters, parameters.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else { return nil }
            return parameters
        }
        let initialSeedParameters = curvatureSeedParameters()
        if restored == nil {
        var seedGridParameters: [Double] = []
        for index in 0..<initialCount {
            if cancellation.isCancelled { return buildResult(.cancelled) }
            let fraction = Double(index) / Double(initialCount - 1)
            let parameter = initialSeedParameters?[index] ?? (index == initialCount - 1
                ? seedRange.upperBound
                : seedRange.lowerBound + (seedRange.upperBound - seedRange.lowerBound) * fraction)
            guard let point = evaluate(parameter) else {
                status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                return buildResult(status)
            }
            if traceAdaptiveIntervals {
                workRecorder?.recordAdaptiveIntervalTrace("initial-seed|index=\(index)|parameter=\(parameter)")
            }
            seedGridParameters.append(parameter)
            outputParameters.insert(parameter)
            switch point {
            case .unsupported(let reason): return buildResult(.unsupported(reason))
            case .failure(let reason): return buildResult(.evaluationFailure(reason))
            case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
            case .notEvaluated: return buildResult(.cancelled)
            case .value, .undefined, .indeterminate, .conditionRejected, .conditionUnknown: break
            }
        }

        // Uniform seeds and their later midpoint checks can alias the same
        // oscillation. Use any explicitly remaining initial-sample and
        // evaluation budget for one asymmetric witness in each seed interval.
        // These finite observations improve detection but do not certify a
        // function's behavior between probes.
        let seedParameters = seedGridParameters
        let seedSamples = seedParameters.compactMap { parameter -> CurveSample? in
            guard case .value(let sample)? = points[parameter] else { return nil }
            return sample
        }
        let hasFlatSeedGrid = seedSamples.count == seedParameters.count
            && seedSamples.first.map { first in
                seedSamples.dropFirst().allSatisfy { $0.x == first.x && $0.y == first.y }
            } == true
        let hasDedicatedTrigonometricPlan: Bool = {
            guard case .explicit(let expression) = request.definition else { return false }
            switch expression {
            case .sine, .cosine,
                 .binary(.multiply, .number(_), .sine),
                 .binary(.multiply, .number(_), .cosine),
                 .binary(.multiply, .sine, .number(_)),
                 .binary(.multiply, .cosine, .number(_)):
                return true
            default:
                return false
            }
        }()
        let remainingInitialSamples = max(0, request.budget.maximumInitialSamples - seedParameters.count)
        let evaluationCost = Self.evaluationCost(for: request)
        let remainingEvaluations = max(0, request.budget.maximumEvaluations - evaluationCount)
        let witnessCount = min(seedParameters.count - 1, remainingInitialSamples, remainingEvaluations / evaluationCost)
        if hasFlatSeedGrid && !hasDedicatedTrigonometricPlan && witnessCount > 0 {
            for witnessIndex in 0..<witnessCount {
                let intervalIndex = witnessIndex * (seedParameters.count - 1) / witnessCount
                let left = seedParameters[intervalIndex]
                let right = seedParameters[intervalIndex + 1]
                let parameter = left + (right - left) / 3
                guard parameter > left, parameter < right else { continue }
                guard let point = evaluate(parameter) else {
                    status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                    return buildResult(status)
                }
                outputParameters.insert(parameter)
                switch point {
                case .unsupported(let reason): return buildResult(.unsupported(reason))
                case .failure(let reason): return buildResult(.evaluationFailure(reason))
                case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
                case .notEvaluated: return buildResult(.cancelled)
                case .indeterminate:
                    if status == .completed { status = .partial(.unresolvedPointEvaluation) }
                case .value, .undefined, .conditionRejected, .conditionUnknown: break
                }
            }
        }

        if restored == nil {
            existingRootSeedCandidates = outputParameters.sorted()
        }

        // If a complete cusp-root list exceeds this request's budget, spend
        // the available work on complete root-to-root lobes at the domain
        // prefix. This is a local certificate only; uncovered domain stays
        // queued and the result cannot claim full completion.
        if restored == nil, affineCuspRootEnclosures == nil,
           Self.domainConditionGuaranteedSatisfied(for: request),
           request.budget.maximumSubdivisions > refinementCount,
           request.budget.maximumEvaluations > evaluationCount,
           case .explicit(let expression) = request.definition {
            let worldTolerance: Double? = {
                guard let viewport = request.viewport else {
                    return request.quality.maximumMidpointDeviation
                }
                let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
                guard yRange.isFinite, yRange > 0 else { return nil }
                let scale = (viewport.pixelHeight / yRange).nextUp
                guard scale.isFinite, scale > 0 else { return nil }
                let value = (request.quality.maximumPixelDeviation / scale).nextDown
                return value.isFinite && value > 0 ? value : nil
            }()
            if let worldTolerance, worldTolerance >= 0.025 {
                let remainingRefinements = request.budget.maximumSubdivisions - refinementCount
                let remainingEvaluations = request.budget.maximumEvaluations - evaluationCount
                let maximumCells = min(max(0, remainingRefinements / 7),
                                       max(0, remainingEvaluations / 14))
                let (maximumPoints, pointOverflow) = request.budget.maximumSubdivisions
                    .addingReportingOverflow(points.count)
                if maximumCells > 0, !pointOverflow {
                    let templatePreparationStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                    let prefixTemplate = disableCuspPrefixTemplateReuseForBenchmark ? nil
                        : AffineCuspRootIsolation.prefixSevenEdgeTemplate(
                            of: expression, variable: request.independentVariable,
                            over: lower...upper, maximumRootCells: maximumCells,
                            maximumPoints: maximumPoints, workRecorder: workRecorder
                        )
                    if let templatePreparationStartedAt, let workRecorder {
                        workRecorder.cuspPrefixTemplatePreparationSeconds += elapsedSystemUptimeSeconds(since: templatePreparationStartedAt)
                    }
                    var low = 0
                    var high = maximumCells
                    var selected: AffineCuspRootIsolation.SevenEdgeCandidate?
                    var selectedParameters: [Double] = []
                    while low < high {
                        let middle = low + (high - low + 1) / 2
                        let candidateStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                        let candidate: AffineCuspRootIsolation.SevenEdgeCandidate?
                        if let prefixTemplate {
                            candidate = AffineCuspRootIsolation.prefixSevenEdgeCandidate(
                                from: prefixTemplate, maximumRootCells: middle,
                                maximumPoints: maximumPoints, tolerance: worldTolerance,
                                workRecorder: workRecorder
                            )
                        } else {
                            candidate = AffineCuspRootIsolation.prefixSevenEdgeRootCellCandidate(
                                of: expression, variable: request.independentVariable,
                                over: lower...upper, maximumRootCells: middle,
                                maximumPoints: maximumPoints, tolerance: worldTolerance,
                                workRecorder: workRecorder
                            )
                        }
                        if let candidateStartedAt, let workRecorder {
                            workRecorder.cuspPrefixCandidateCalls += 1
                            workRecorder.cuspPrefixCandidateSeconds += elapsedSystemUptimeSeconds(since: candidateStartedAt)
                        }
                        guard let candidate,
                              candidate.maximumInterpolationBound <= worldTolerance else {
                            high = middle - 1
                            continue
                        }
                        let newParameters = candidate.parameters.filter { points[$0] == nil }
                        let (mergedPointCount, pointOverflow) = points.count
                            .addingReportingOverflow(newParameters.count)
                        let midpointObligations = max(0, mergedPointCount - 1)
                        let (vertexEvaluations, firstEvaluationOverflow) = evaluationCount
                            .addingReportingOverflow(newParameters.count)
                        let (plannedEvaluations, secondEvaluationOverflow) = vertexEvaluations
                            .addingReportingOverflow(midpointObligations)
                        if !pointOverflow, !firstEvaluationOverflow, !secondEvaluationOverflow,
                           newParameters.count <= remainingRefinements,
                           plannedEvaluations <= request.budget.maximumEvaluations {
                            selected = candidate
                            selectedParameters = newParameters
                            low = middle
                        } else {
                            high = middle - 1
                        }
                    }
                    if let selected {
                        var allValues = true
                        for parameter in selectedParameters {
                            guard let point = evaluate(parameter) else {
                                status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                                return buildResult(status)
                            }
                            outputParameters.insert(parameter)
                            refinementCount += 1
                            switch point {
                            case .value: break
                            case .unsupported(let reason): return buildResult(.unsupported(reason))
                            case .failure(let reason): return buildResult(.evaluationFailure(reason))
                            case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
                            case .notEvaluated: return buildResult(.cancelled)
                            case .undefined, .indeterminate, .conditionRejected, .conditionUnknown: allValues = false
                            }
                        }
                        allValues = allValues && selected.parameters.allSatisfy { parameter in
                            if case .value? = points[parameter] { return true }
                            return false
                        }
                        if allValues {
                            activeCuspTemplate = selected.interpolationBoundTemplate
                            cuspPrefixPatchRange = selected.coveredParameterRange
                        }
                    }
                }
            }
        }

        // Seed supported affine cusp roots as charged refinements. The regular
        // interval scheduler still owns acceptance, error checks, and further work.
        if cuspPrefixPatchRange == nil,
           let roots = affineCuspSeedEnclosures, !roots.isEmpty,
           !cancellation.isCancelled {
            var rootParameters = roots.map(cuspRootRepresentative)
                .filter { $0 > lower && $0 < upper && points[$0] == nil }
            rootParameters.sort()
            var uniqueRootParameters: [Double] = []
            for parameter in rootParameters where uniqueRootParameters.last != parameter {
                uniqueRootParameters.append(parameter)
            }
            rootParameters = uniqueRootParameters
            let (nextRefinementCount, subdivisionOverflow) = refinementCount
                .addingReportingOverflow(rootParameters.count)
            let (nextEvaluationCount, evaluationOverflow) = evaluationCount
                .addingReportingOverflow(rootParameters.count)
            if !subdivisionOverflow, !evaluationOverflow,
               nextRefinementCount <= request.budget.maximumSubdivisions,
               nextEvaluationCount <= request.budget.maximumEvaluations {
                for parameter in rootParameters {
                    guard let point = evaluate(parameter) else {
                        status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                        return buildResult(status)
                    }
                    outputParameters.insert(parameter)
                    refinementCount += 1
                    switch point {
                    case .unsupported(let reason): return buildResult(.unsupported(reason))
                    case .failure(let reason): return buildResult(.evaluationFailure(reason))
                    case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
                    case .notEvaluated: return buildResult(.cancelled)
                    case .value, .undefined, .indeterminate, .conditionRejected, .conditionUnknown: break
                    }
                }

                // If the complete root-aligned mesh plus one midpoint check per
                // emitted edge fits both budgets, seed that non-dyadic partition.
                // The normal queue still probes every output chord and owns the
                // final status; otherwise retain the regular adaptive strategy.
                let rootSeedsInstalled = roots.allSatisfy { root in
                    let parameter = cuspRootRepresentative(root)
                    return parameter == lower || parameter == upper
                        || (points[parameter] != nil && outputParameters.contains(parameter))
                }
                let cuspPlanningWorldTolerance: Double? = {
                    guard let viewport = request.viewport else {
                        return request.quality.maximumMidpointDeviation
                    }
                    let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
                    guard yRange.isFinite, yRange > 0 else { return nil }
                    let yScale = (viewport.pixelHeight / yRange).nextUp
                    guard yScale.isFinite, yScale > 0 else { return nil }
                    let worldTolerance = (request.quality.maximumPixelDeviation / yScale).nextDown
                    return worldTolerance.isFinite && worldTolerance > 0 ? worldTolerance : nil
                }()
                let rootAlignedPlanningStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                var rootAlignedPlanningAttempted = false
                if rootSeedsInstalled,
                   let cuspPlanningWorldTolerance,
                   case .explicit(let expression) = request.definition {
                    rootAlignedPlanningAttempted = true
                    let (maximumMeshPoints, pointLimitOverflow) = request.budget.maximumSubdivisions
                        .addingReportingOverflow(request.quality.initialSampleCount)
                    // A complete seven-edge interior alone needs 14 calls per
                    // lobe plus one vertex; skip planning when that cannot fit.
                    let hybridCanFit = roots.count >= 2
                        && roots.count - 1 <= (request.budget.maximumEvaluations - 1)/14
                    let hybrid = !pointLimitOverflow && hybridCanFit ? AffineCuspRootIsolation.wholeDomainSevenEdgeCandidate(
                        of: expression, variable: request.independentVariable, over: lower...upper,
                        rootEnclosures: roots,
                        tolerance: cuspPlanningWorldTolerance,
                        maximumPoints: maximumMeshPoints) : nil
                    let residualAwareHybrid: AffineCuspRootIsolation.WholeDomainResidualCandidate? = {
                        guard !pointLimitOverflow, hybridCanFit else { return nil }
                        if case .some = hybrid { return nil }
                        let startedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                        let candidate = AffineCuspRootIsolation.wholeDomainSmoothResidualCandidate(
                            of: expression,
                            variable: request.independentVariable,
                            over: lower...upper,
                            rootEnclosures: roots,
                            tolerance: cuspPlanningWorldTolerance,
                            maximumPoints: maximumMeshPoints,
                            workRecorder: workRecorder
                        )
                        if let startedAt, let workRecorder {
                            workRecorder.wholeDomainResidualCandidateCalls += 1
                            workRecorder.wholeDomainResidualCandidateSeconds += elapsedSystemUptimeSeconds(since: startedAt)
                        }
                        return candidate
                    }()
                    if !pointLimitOverflow,
                       let meshParameters = hybrid?.parameters ?? residualAwareHybrid?.parameters ?? (request.viewport == nil
                           ? AffineCuspRootIsolation.uniformRootCellMeshParameters(
                           of: expression,
                           variable: request.independentVariable,
                           over: lower...upper,
                           rootEnclosures: roots,
                           tolerance: cuspPlanningWorldTolerance,
                           maximumPoints: maximumMeshPoints
                           )
                           : nil) {
                        let newParameters = meshParameters.filter { points[$0] == nil }
                        let (nextRefinementCount, refinementOverflow) = refinementCount
                            .addingReportingOverflow(newParameters.count)
                        let (plannedPointCount, pointCountOverflow) = points.count
                            .addingReportingOverflow(newParameters.count)
                        let midpointCount = max(0, plannedPointCount - 1)
                        let (plannedEvaluationCount, firstEvaluationOverflow) = evaluationCount
                            .addingReportingOverflow(newParameters.count)
                        let (requiredEvaluationCount, secondEvaluationOverflow) = plannedEvaluationCount
                            .addingReportingOverflow(midpointCount)
                        if !refinementOverflow, !pointCountOverflow,
                           !firstEvaluationOverflow, !secondEvaluationOverflow,
                           nextRefinementCount <= request.budget.maximumSubdivisions,
                           requiredEvaluationCount <= request.budget.maximumEvaluations {
                            activeCuspTemplate = hybrid?.template.interpolationBoundTemplate
                                ?? residualAwareHybrid?.interpolationBounds
                            for parameter in newParameters {
                                guard let point = evaluate(parameter) else {
                                    status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                                    return buildResult(status)
                                }
                                outputParameters.insert(parameter)
                                refinementCount += 1
                                switch point {
                                case .unsupported(let reason): return buildResult(.unsupported(reason))
                                case .failure(let reason): return buildResult(.evaluationFailure(reason))
                                case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
                                case .notEvaluated: return buildResult(.cancelled)
                                case .value, .undefined, .indeterminate, .conditionRejected, .conditionUnknown: break
                                }
                            }
                        }
                    }
                }
                if let rootAlignedPlanningStartedAt, let workRecorder {
                    workRecorder.rootAlignedCuspPlanningSeconds += elapsedSystemUptimeSeconds(since: rootAlignedPlanningStartedAt)
                    if rootAlignedPlanningAttempted { workRecorder.rootAlignedCuspPlanningCalls += 1 }
                }
            }
        }

        let viewportTrigCurvatureBound = knownTrigCurvatureBound ?? {
            guard case .explicit(let expression) = request.definition else { return nil }
            switch expression {
            case .sine, .cosine:
                return IntervalSecondDerivativeBound.maximumMagnitude(
                    of: expression,
                    variable: request.independentVariable,
                    over: request.domain.lowerBound...request.domain.upperBound
                )
            default:
                return nil
            }
        }()
        let averageViewportFallbackEvaluatorNanoseconds: Double = {
            guard viewportFallbackEvaluatorCallCount > 0 else { return .infinity }
            return Double(viewportFallbackEvaluatorDurationNanoseconds)
                / Double(viewportFallbackEvaluatorCallCount)
        }()
        // The estimate only participates in the viewport global-mesh decision
        // below. Stop charging two system-uptime reads to every later scalar
        // evaluation once that decision has consumed the estimate.
        shouldMeasureViewportFallbackEvaluatorCost = false
        // On the nested-cosine viewport crossover fixture, the global mesh used
        // 595 additional evaluator calls but saved about 2.0 ms of local interval
        // work with a near-zero-cost callback. A measured ~4 μs/call crossover is
        // fixture-derived and conservative; expensive callbacks keep the
        // lower-call adaptive path. This is a runtime cost heuristic, not a
        // geometric guarantee.
        let viewportFallbackEvaluatorCostThresholdNanoseconds = 4_000.0
        let evaluatorCostAllowsViewportGlobalMesh = knownTrigCurvatureBound != nil
            || averageViewportFallbackEvaluatorNanoseconds < viewportFallbackEvaluatorCostThresholdNanoseconds

        // For an explicit outer sine/cosine with a finite whole-domain
        // second-derivative bound, a uniform grid sized from that bound can be
        // cheaper than refining each initial cell through the local interval-jet
        // queue. This also covers nested phases; preserve each initial sample
        // and its midpoint inside the grid for the finite midpoint diagnostic.
        if restored == nil,
           request.viewport != nil,
           request.domainCondition == nil,
           evaluatorCostAllowsViewportGlobalMesh,
           let viewportTrigCurvatureBound,
           viewportTrigCurvatureBound.isFinite,
           case .explicit = request.definition,
           points.count >= initialCount,
           points.values.allSatisfy(isValue),
           let viewport = request.viewport {
            let initialParameters = points.keys.sorted()
            let initialCellCount = initialParameters.count - 1
            let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
            let pixelScale = (viewport.pixelHeight / yRange).nextUp
            let tolerance = request.quality.maximumPixelDeviation
            let span = (upper - lower).nextUp
            let scaledCurvature = (pixelScale * viewportTrigCurvatureBound).nextUp
            let denominator = (8 * tolerance).nextDown
            let requiredIntervalsValue = (span * sqrt((scaledCurvature / denominator).nextUp).nextUp).nextUp
            let requiredIntervals = requiredIntervalsValue.isFinite && requiredIntervalsValue < Double(Int.max)
                ? max(1, Int(ceil(requiredIntervalsValue))) : Int.max
            let intervalsPerCellQuotient = requiredIntervals / initialCellCount
            let intervalsPerCellRemainder = requiredIntervals % initialCellCount
            var intervalsPerInitialCell = max(2, intervalsPerCellQuotient + (intervalsPerCellRemainder == 0 ? 0 : 1))
            if !intervalsPerInitialCell.isMultiple(of: 2) { intervalsPerInitialCell += 1 }
            let (maximumMeshPoints, meshPointOverflow) = request.budget.maximumSubdivisions
                .addingReportingOverflow(initialCount)

            if !meshPointOverflow, initialCellCount > 0, yRange.isFinite, yRange > 0,
               pixelScale.isFinite, pixelScale > 0, tolerance.isFinite, tolerance > 0,
               span.isFinite, span > 0, scaledCurvature.isFinite,
               requiredIntervals < Int.max {
                while intervalsPerInitialCell < Int.max / max(1, initialCellCount) {
                    let subdivisionDepth: Int = {
                        var cellIntervals = 1
                        var depth = 0
                        while cellIntervals < intervalsPerInitialCell, depth < Int.bitWidth - 2 {
                            cellIntervals *= 2
                            depth += 1
                        }
                        return depth
                    }()
                    guard subdivisionDepth <= request.budget.maximumSubdivisionDepth else { break }
                    let intervalCount = initialCellCount * intervalsPerInitialCell
                    let pointCount = intervalCount + 1
                    guard pointCount <= maximumMeshPoints else { break }

                    var meshParameters: [Double] = []
                    meshParameters.reserveCapacity(pointCount)
                    meshParameters.append(initialParameters[0])
                    for cell in 0..<initialCellCount {
                        let left = initialParameters[cell]
                        let right = initialParameters[cell + 1]
                        for localIndex in 1...intervalsPerInitialCell {
                            let parameter: Double
                            if localIndex == intervalsPerInitialCell {
                                parameter = right
                            } else if localIndex * 2 == intervalsPerInitialCell {
                                parameter = left / 2 + right / 2
                            } else {
                                let fraction = Double(localIndex) / Double(intervalsPerInitialCell)
                                parameter = left + (right - left) * fraction
                            }
                            meshParameters.append(parameter)
                        }
                    }
                    meshParameters.append(contentsOf: points.keys)
                    meshParameters = Array(Set(meshParameters)).sorted()
                    let actualPointCount = meshParameters.count
                    guard actualPointCount <= maximumMeshPoints,
                          meshParameters.first == lower, meshParameters.last == upper,
                          zip(meshParameters, meshParameters.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else { break }

                    var maximumBound = 0.0
                    var edgeBounds: [Double] = []
                    edgeBounds.reserveCapacity(meshParameters.count - 1)
                    for (left, right) in zip(meshParameters, meshParameters.dropFirst()) {
                        let width = (right - left).nextUp
                        let widthSquared = (width * width).nextUp
                        let edgeBound = (((scaledCurvature * widthSquared).nextUp / 8).nextUp)
                        edgeBounds.append(edgeBound)
                        maximumBound = max(maximumBound, edgeBound)
                    }
                    guard maximumBound.isFinite else { break }
                    if maximumBound > tolerance {
                        guard intervalsPerInitialCell <= Int.max - 2 else { break }
                        intervalsPerInitialCell += 2
                        continue
                    }

                    let newParameters = meshParameters.filter { points[$0] == nil }
                    let (nextRefinementCount, refinementOverflow) = refinementCount
                        .addingReportingOverflow(newParameters.count)
                    let (nextEvaluationCount, evaluationOverflow) = evaluationCount
                        .addingReportingOverflow(newParameters.count)
                    guard !refinementOverflow, !evaluationOverflow,
                          nextRefinementCount <= request.budget.maximumSubdivisions,
                          nextEvaluationCount <= request.budget.maximumEvaluations else { break }

                    var allValues = true
                    for parameter in newParameters {
                        guard !cancellation.isCancelled else { return buildResult(.cancelled) }
                        guard let point = evaluate(parameter) else {
                            status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                            return buildResult(status)
                        }
                        outputParameters.insert(parameter)
                        refinementCount += 1
                        switch point {
                        case .unsupported(let reason): return buildResult(.unsupported(reason))
                        case .failure(let reason): return buildResult(.evaluationFailure(reason))
                        case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
                        case .notEvaluated: return buildResult(.cancelled)
                        case .value: break
                        case .undefined, .indeterminate, .conditionRejected, .conditionUnknown: allValues = false
                        }
                    }
                    guard allValues else { break }
                    guard !cancellation.isCancelled else { return buildResult(.cancelled) }

                    for ((left, right), edgeBound) in zip(zip(meshParameters, meshParameters.dropFirst()), edgeBounds) {
                        producerTrace?.spans.append(CurveProducerOpenSpan(
                            lower: left, upper: right,
                            disposition: .covered(bound: edgeBound, observedDeviation: nil)
                        ))
                    }

                    for cell in 0..<initialCellCount {
                        let middleParameter = initialParameters[cell] / 2 + initialParameters[cell + 1] / 2
                        guard let deviation = midpointDeviation(
                            left: points[initialParameters[cell]]!,
                            midpoint: points[middleParameter]!,
                            right: points[initialParameters[cell + 1]]!,
                            request: request
                        ) else { continue }
                        maximumDeviation = max(maximumDeviation ?? 0, deviation)
                    }
                    return buildResult(.completed)
                }
            }
        }

        canCompleteAfterAffineProbe = request.domainCondition == nil
            && Self.hasTrivialLinearImage(request)
            && Self.initialSamplesMatchLinearImage(request, points: points)
        didInitializeQueue = true
        }
        var upgradedCuspRootPlanParameters: [Double] = []
        // A larger resumed budget may make the complete cusp-root plan
        // enumerable. Alias-risk scheduling is an independent traversal mode;
        // it must not prevent retrofitting the newly available root partition.
        if traceAdaptiveIntervals {
            workRecorder?.recordAdaptiveIntervalTrace(
                "root-upgrade-state|restored=\(restored != nil)|alias=\(schedulesByAliasRisk)|priority=\(schedulesByCurvaturePriority)|analytic=\(schedulesByAnalyticTrigCurvatureBound)|conditioned=\(schedulesByConditionedCurvaturePriority)|patch=\(cuspPrefixPatchRange != nil)|seeds=\(affineCuspSeedEnclosures?.count ?? -1)"
            )
        }
        if restored != nil,
           !schedulesByCurvaturePriority,
           !schedulesByAnalyticTrigCurvatureBound,
           !schedulesByConditionedCurvaturePriority,
           cuspPrefixPatchRange == nil,
           let roots = affineCuspSeedEnclosures,
           !roots.isEmpty {
            let rootPlanParameters = roots.map(cuspRootRepresentative).filter {
                $0 > lower && $0 < upper
            }.sorted()
            let missingRootParameters = rootPlanParameters.filter {
                !outputParameters.contains($0)
            }
            if traceAdaptiveIntervals {
                workRecorder?.recordAdaptiveIntervalTrace(
                    "root-upgrade|roots=\(rootPlanParameters.count)|missing=\(missingRootParameters.count)|refinements=\(refinementCount)|cap=\(request.budget.maximumSubdivisions)"
                )
            }
            let evaluationCost = Self.evaluationCost(for: request)
            let (requiredRefinements, refinementOverflow) = refinementCount
                .addingReportingOverflow(missingRootParameters.count)
            let (requiredEvaluations, evaluationOverflow) = missingRootParameters.count
                .multipliedReportingOverflow(by: evaluationCost)
            let (totalEvaluations, totalEvaluationOverflow) = evaluationCount
                .addingReportingOverflow(requiredEvaluations)
            if !refinementOverflow, !evaluationOverflow, !totalEvaluationOverflow,
               requiredRefinements <= request.budget.maximumSubdivisions,
               totalEvaluations <= request.budget.maximumEvaluations,
               !missingRootParameters.isEmpty {
                for parameter in missingRootParameters {
                    guard let point = evaluate(parameter) else {
                        status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                        return buildResult(status)
                    }
                    outputParameters.insert(parameter)
                    refinementCount += 1
                    switch point {
                    case .unsupported(let reason): return buildResult(.unsupported(reason))
                    case .failure(let reason): return buildResult(.evaluationFailure(reason))
                    case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
                    case .notEvaluated: return buildResult(.cancelled)
                    case .value, .undefined, .indeterminate, .conditionRejected, .conditionUnknown: break
                    }
                }
                schedulesByAliasRisk = true
                aliasRiskActive = true
                if traceAdaptiveIntervals {
                    workRecorder?.recordAdaptiveIntervalTrace(
                        "root-upgrade-applied|added=\(missingRootParameters.count)|pending=\(rootPlanParameters.count)"
                    )
                }
                upgradedCuspRootPlanParameters = rootPlanParameters
            }
        }
        let affineCuspRootSeedsInstalled = affineCuspSeedEnclosures.map { roots in
            !roots.isEmpty && roots.allSatisfy { root in
                let parameter = cuspRootRepresentative(root)
                return parameter == lower || parameter == upper
                    || (points[parameter] != nil && outputParameters.contains(parameter))
            }
        } ?? false
        let initialParameters = points.keys.sorted()
        let initialIntervals = Array(zip(initialParameters, initialParameters.dropFirst())).sorted { lhs, rhs in
            guard let patch = cuspPrefixPatchRange else { return lhs.0 < rhs.0 }
            let lhsInPatch = lhs.0 >= patch.lowerBound && lhs.1 <= patch.upperBound
            let rhsInPatch = rhs.0 >= patch.lowerBound && rhs.1 <= patch.upperBound
            if lhsInPatch != rhsInPatch { return lhsInPatch }
            return lhs.0 < rhs.0
        }

        func polarCuspAlignedErrorBound(
            radius: Expr, left: Double, right: Double, xScale: Double, yScale: Double
        ) -> Double? {
            guard affineCuspRootSeedsInstalled,
                  let roots = affineCuspRootEnclosures,
                  left < right,
                  case .value(let leftPoint) = points[left],
                  case .value(let rightPoint) = points[right] else { return nil }
            let leftRoot = roots.first { cuspRootRepresentative($0) == left }
            let rightRoot = roots.first { cuspRootRepresentative($0) == right }
            guard !roots.contains(where: {
                let parameter = cuspRootRepresentative($0)
                let enclosureOverlaps = $0.upperBound > left && $0.lowerBound < right
                return (left < parameter && parameter < right)
                    || (enclosureOverlaps && parameter != left && parameter != right)
            }) else { return nil }

            guard let slope = AffineCuspRootIsolation.phaseSlopeMagnitudeUpperBound(
                of: radius, variable: request.independentVariable
            ) else { return nil }
            func rootRadiusUpper(_ root: ClosedRange<Double>) -> Double? {
                let width = (root.upperBound - root.lowerBound).nextUp
                let phaseRadius = (slope * width / 2).nextUp
                let upper = (sqrt(2.0) * phaseRadius).nextUp // |sin u| <= |u|
                return upper.isFinite ? upper : nil
            }
            let leftRadius = hypot(leftPoint.x, leftPoint.y)
            let rightRadius = hypot(rightPoint.x, rightPoint.y)
            guard leftRadius.isFinite, rightRadius.isFinite else { return nil }
            let intervalWidth = (right - left).nextDown
            guard intervalWidth.isFinite, intervalWidth > 0 else { return nil }

            let coreLeft = leftRoot?.upperBound ?? left
            let coreRight = rightRoot?.lowerBound ?? right
            guard coreLeft < coreRight else { return nil }
            let slopeSquared = (slope * slope).nextUp
            let curvatureTerm = (slopeSquared / 4).nextUp
            let withSlope = (curvatureTerm + slope).nextUp
            let radialAcceleration = (sqrt(2.0) * (withSlope + 1).nextUp).nextUp
            let accelerationBound = (max(xScale, yScale) * radialAcceleration).nextUp
            guard accelerationBound.isFinite else { return nil }
            let coreWidth = (coreRight - coreLeft).nextUp
            let coreWidthSquare = (coreWidth * coreWidth).nextUp
            let coreError = ((accelerationBound * coreWidthSquare).nextUp / 8).nextUp

            let scale = max(xScale, yScale)
            var endpointMismatch = 0.0
            var edgeTailError = 0.0
            if let leftRoot {
                guard let rootRadius = rootRadiusUpper(leftRoot) else { return nil }
                let tailWidth = (coreLeft - left).nextUp
                let tailFraction = (tailWidth / intervalWidth).nextUp
                guard tailFraction.isFinite, tailFraction >= 0 else { return nil }
                let rootAndEndpoint = (rootRadius + leftRadius).nextUp
                let chordTail = (tailFraction * rightRadius).nextUp
                let allowance = (rootAndEndpoint + chordTail).nextUp
                let scaledAllowance = (scale * allowance).nextUp
                endpointMismatch = max(endpointMismatch, scaledAllowance)
                edgeTailError = max(edgeTailError, scaledAllowance)
            }
            if let rightRoot {
                guard let rootRadius = rootRadiusUpper(rightRoot) else { return nil }
                let tailWidth = (right - coreRight).nextUp
                let tailFraction = (tailWidth / intervalWidth).nextUp
                guard tailFraction.isFinite, tailFraction >= 0 else { return nil }
                let rootAndEndpoint = (rootRadius + rightRadius).nextUp
                let chordTail = (tailFraction * leftRadius).nextUp
                let allowance = (rootAndEndpoint + chordTail).nextUp
                let scaledAllowance = (scale * allowance).nextUp
                endpointMismatch = max(endpointMismatch, scaledAllowance)
                edgeTailError = max(edgeTailError, scaledAllowance)
            }
            let coreTotal = (coreError + endpointMismatch).nextUp
            let result = max(coreTotal, edgeTailError)
            return result.isFinite ? result : nil
        }

        var cachedXExpression: Expr?
        var cachedXDerivativeBounds: [(range: ClosedRange<Double>, upperBound: Double)] = []
        var cachedYExpression: Expr?
        var cachedYDerivativeBounds: [(range: ClosedRange<Double>, upperBound: Double)] = []
        var secondDerivativeMagnitudeCache: [Expr: [(range: ClosedRange<Double>, upperBound: Double)]] = [:]
        func cachedSecondDerivativeMagnitude(_ expression: Expr, _ left: Double, _ right: Double) -> Double? {
            guard enableCoordinatePairDerivativeBoundReuseForBenchmark else { return nil }
            let entries: [(range: ClosedRange<Double>, upperBound: Double)]
            if expression == cachedXExpression {
                entries = cachedXDerivativeBounds
            } else if expression == cachedYExpression {
                entries = cachedYDerivativeBounds
            } else if let dictEntries = secondDerivativeMagnitudeCache[expression] {
                entries = dictEntries
            } else {
                return nil
            }
            if reverseCoordinatePairDerivativeCacheLookupForBenchmark {
                if let workRecorder { workRecorder.intervalSecondDerivativeCacheLookups += 1 }
                for entry in entries.reversed() {
                    if let workRecorder { workRecorder.intervalSecondDerivativeCacheEntriesExamined += 1 }
                    if entry.range.lowerBound <= left, right <= entry.range.upperBound {
                        return entry.upperBound
                    }
                }
                return nil
            }
            var bestUpperBound: Double?
            if let workRecorder {
                workRecorder.intervalSecondDerivativeCacheLookups += 1
                for entry in entries {
                    workRecorder.intervalSecondDerivativeCacheEntriesExamined += 1
                    guard entry.range.lowerBound <= left, right <= entry.range.upperBound else { continue }
                    if let currentUpperBound = bestUpperBound {
                        if entry.upperBound < currentUpperBound { bestUpperBound = entry.upperBound }
                    } else {
                        bestUpperBound = entry.upperBound
                    }
                }
            } else {
                for entry in entries where entry.range.lowerBound <= left && right <= entry.range.upperBound {
                    if let currentUpperBound = bestUpperBound {
                        if entry.upperBound < currentUpperBound { bestUpperBound = entry.upperBound }
                    } else {
                        bestUpperBound = entry.upperBound
                    }
                }
            }
            return bestUpperBound
        }
        func cachedCoordinatePairErrorBound(
            xExpression: Expr,
            yExpression: Expr,
            left: Double,
            right: Double,
            xScale: Double,
            yScale: Double,
            tolerance: Double
        ) -> Double? {
            guard let xMagnitude = cachedSecondDerivativeMagnitude(xExpression, left, right),
                  let yMagnitude = cachedSecondDerivativeMagnitude(yExpression, left, right) else { return nil }
            let width = (right - left).nextUp
            let widthSquared = (width * width).nextUp
            let xError = (((xMagnitude * widthSquared).nextUp / 8).nextUp * xScale).nextUp
            let yError = (((yMagnitude * widthSquared).nextUp / 8).nextUp * yScale).nextUp
            let squareSum = ((xError * xError).nextUp + (yError * yError).nextUp).nextUp
            guard squareSum.isFinite, squareSum >= 0 else { return nil }
            let combined = sqrt(squareSum).nextUp
            guard combined.isFinite, combined <= tolerance else { return nil }
            workRecorder?.intervalSecondDerivativeCacheReuses += 1
            return combined
        }
        func rememberCoordinatePairDerivativeBounds(
            xExpression: Expr,
            yExpression: Expr,
            left: Double,
            right: Double,
            xMagnitude: Double,
            yMagnitude: Double
        ) {
            guard enableCoordinatePairDerivativeBoundReuseForBenchmark else { return }
            func appendNonDominated(
                _ entry: (range: ClosedRange<Double>, upperBound: Double),
                to entries: inout [(range: ClosedRange<Double>, upperBound: Double)]
            ) {
                for existing in entries.reversed() {
                    if existing.range.lowerBound <= entry.range.lowerBound,
                       entry.range.upperBound <= existing.range.upperBound,
                       existing.upperBound <= entry.upperBound {
                        return
                    }
                }
                entries.append(entry)
            }
            if cachedXExpression == nil || cachedXExpression == xExpression {
                cachedXExpression = xExpression
                appendNonDominated((left...right, xMagnitude), to: &cachedXDerivativeBounds)
            } else {
                appendNonDominated((left...right, xMagnitude), to: &secondDerivativeMagnitudeCache[xExpression, default: []])
            }
            if cachedYExpression == nil || cachedYExpression == yExpression {
                cachedYExpression = yExpression
                appendNonDominated((left...right, yMagnitude), to: &cachedYDerivativeBounds)
            } else {
                appendNonDominated((left...right, yMagnitude), to: &secondDerivativeMagnitudeCache[yExpression, default: []])
            }
        }
        func measuredSecondDerivativeBound(_ expression: Expr, _ left: Double, _ right: Double) -> Double? {
            workRecorder?.intervalSecondDerivativeCalls += 1
            workRecorder?.intervalSecondDerivativeRanges.append(left...right)
            let startedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
            let bound = preparedIntervalExpression(for: expression).maximumMagnitude(
                over: left...right,
                disableAffineTrigJetFastPathForBenchmark: disableAffineTrigJetFastPathForBenchmark
            )
            if let startedAt, let workRecorder {
                workRecorder.intervalSecondDerivativeSeconds += elapsedSystemUptimeSeconds(since: startedAt)
            }
            return bound
        }
        let hasAffineFractionalEndpointSyntaxCandidate: Bool = {
            guard case .explicit(let expression) = request.definition else { return false }
            return Self.containsAffineFractionalEndpointSyntaxCandidate(in: expression)
        }()
        let hasDirectAffineSquareRoot: Bool = {
            guard case .explicit(let expression) = request.definition else { return false }
            guard case .unary(.squareRoot, let radicand) = expression,
                  let affine = Self.affineForm(of: radicand, variable: request.independentVariable)
            else { return false }
            return !affine.slope.isZero
        }()
        func curvatureErrorBound(_ left: Double, _ right: Double) -> Double? {
            workRecorder?.curvatureBoundRequests += 1
            workRecorder?.curvatureBoundRanges.append(left...right)
            let startedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
            defer {
                if let startedAt, let workRecorder {
                    workRecorder.curvatureErrorBoundSeconds += elapsedSystemUptimeSeconds(since: startedAt)
                }
            }
            guard Self.isGuaranteedSatisfied(
                request.domainCondition,
                variable: request.independentVariable,
                over: left...right
            ) else { return nil }
            if hasAffineFractionalEndpointSyntaxCandidate,
               case .explicit(let expression) = request.definition,
               let endpointBound = Self.affineFractionalEndpointChordErrorBound(
                of: expression, variable: request.independentVariable, over: left...right
               ) {
                guard let yScale = precomputedValidDownwardYScale else { return nil }
                let scaled = (endpointBound * yScale).nextUp
                return scaled.isFinite ? scaled : nil
            }
            let xScale = precomputedDownwardXScale
            let yScale = precomputedDownwardYScale
            let curvature: Double
            var coordinatePairDerivativeBounds: (x: Expr, y: Expr, xMagnitude: Double, yMagnitude: Double)?
            switch request.definition {
            case .explicit(let expression):
                guard let bound = measuredSecondDerivativeBound(expression, left, right) else { return nil }
                curvature = (yScale * bound).nextUp
            case .implicit:
                return nil
            case .parametric(let xExpression, let yExpression):
                let width = (right - left).nextUp
                let widthSquared = (width * width).nextUp
                let target = request.viewport == nil
                    ? request.quality.maximumMidpointDeviation
                    : request.quality.maximumPixelDeviation
                if let cachedError = cachedCoordinatePairErrorBound(
                    xExpression: xExpression,
                    yExpression: yExpression,
                    left: left,
                    right: right,
                    xScale: xScale,
                    yScale: yScale,
                    tolerance: target
                ) {
                    return cachedError
                }
                if let sharedCircularBound = Self.sharedAffineSineCosineCurvatureBound(
                    x: xExpression, y: yExpression, variable: request.independentVariable
                ) {
                    let worldError = ((sharedCircularBound * widthSquared).nextUp / 8).nextUp
                    let pixelError = (max(xScale, yScale) * worldError).nextUp
                    return pixelError.isFinite ? pixelError : nil
                } else {
                    let xMagnitude = measuredSecondDerivativeBound(xExpression, left, right)
                    let yMagnitude = measuredSecondDerivativeBound(yExpression, left, right)
                    let xError = xMagnitude.map { (($0 * widthSquared).nextUp / 8).nextUp }
                        ?? IntervalSecondDerivativeBound.additiveSquareRootOnePlusSineChordErrorBound(
                            of: xExpression, variable: request.independentVariable, over: left...right
                        )
                    let yError = yMagnitude.map { (($0 * widthSquared).nextUp / 8).nextUp }
                        ?? IntervalSecondDerivativeBound.additiveSquareRootOnePlusSineChordErrorBound(
                            of: yExpression, variable: request.independentVariable, over: left...right
                        )
                    guard let xError, let yError else { return nil }
                    let scaledX = (xScale * xError).nextUp
                    let scaledY = (yScale * yError).nextUp
                    let squareSum = ((scaledX * scaledX).nextUp + (scaledY * scaledY).nextUp).nextUp
                    guard squareSum.isFinite, squareSum >= 0 else { return nil }
                    let positionError = sqrt(squareSum).nextUp
                    if positionError.isFinite, positionError > target, let xMagnitude, let yMagnitude {
                        rememberCoordinatePairDerivativeBounds(
                            xExpression: xExpression,
                            yExpression: yExpression,
                            left: left,
                            right: right,
                            xMagnitude: xMagnitude,
                            yMagnitude: yMagnitude
                        )
                    }
                    return positionError.isFinite ? positionError : nil
                }
            case .polar(let radius):
                if let cuspBound = polarCuspAlignedErrorBound(
                    radius: radius, left: left, right: right, xScale: xScale, yScale: yScale
                ) {
                    return cuspBound
                }
                if case .number(let exactRadius) = radius {
                    curvature = (max(xScale, yScale) * Rational(value: exactRadius).magnitudeUpperBound).nextUp
                } else if case .sine(let argument) = radius,
                          let affine = Self.affineForm(of: argument, variable: request.independentVariable) {
                    // For r=sin(g(t)) or cos(g(t)), |r|<=1, |r'|<=|g'|,
                    // and |r''|<=|g'|². The polar coordinate acceleration norm
                    // is bounded by |r''-r| + 2|r'| <= (|g'|+1)².
                    let slopePlusOne = (affine.slope.magnitudeUpperBound + 1).nextUp
                    curvature = (max(xScale, yScale) * (slopePlusOne * slopePlusOne).nextUp).nextUp
                } else if case .cosine(let argument) = radius,
                          let affine = Self.affineForm(of: argument, variable: request.independentVariable) {
                    let slopePlusOne = (affine.slope.magnitudeUpperBound + 1).nextUp
                    curvature = (max(xScale, yScale) * (slopePlusOne * slopePlusOne).nextUp).nextUp
                } else {
                    guard let polarExpressions = polarCoordinateExpressions else { return nil }
                    let xExpression = polarExpressions.x
                    let yExpression = polarExpressions.y
                    let target = request.viewport == nil
                        ? request.quality.maximumMidpointDeviation
                        : request.quality.maximumPixelDeviation
                    if let cachedError = cachedCoordinatePairErrorBound(
                        xExpression: xExpression,
                        yExpression: yExpression,
                        left: left,
                        right: right,
                        xScale: xScale,
                        yScale: yScale,
                        tolerance: target
                    ) {
                        return cachedError
                    }
                    guard let xBound = measuredSecondDerivativeBound(xExpression, left, right),
                          let yBound = measuredSecondDerivativeBound(yExpression, left, right) else { return nil }
                    coordinatePairDerivativeBounds = (xExpression, yExpression, xBound, yBound)
                    let scaledX = (xScale * xBound).nextUp
                    let scaledY = (yScale * yBound).nextUp
                    let squareSum = ((scaledX * scaledX).nextUp + (scaledY * scaledY).nextUp).nextUp
                    guard squareSum.isFinite, squareSum >= 0 else { return nil }
                    curvature = sqrt(squareSum).nextUp
                }
            }
            guard curvature.isFinite else { return nil }
            let width = (right - left).nextUp
            let squaredWidth = (width * width).nextUp
            let error = (curvature * squaredWidth / 8).nextUp
            let tolerance = request.viewport == nil
                ? request.quality.maximumMidpointDeviation
                : request.quality.maximumPixelDeviation
            if error.isFinite, error > tolerance, let bounds = coordinatePairDerivativeBounds {
                rememberCoordinatePairDerivativeBounds(
                    xExpression: bounds.x,
                    yExpression: bounds.y,
                    left: left,
                    right: right,
                    xMagnitude: bounds.xMagnitude,
                    yMagnitude: bounds.yMagnitude
                )
            }
            return error.isFinite ? error : nil
        }
        func childCurvatureErrorBound(
            parentBound: Double?,
            parentLeft: Double,
            parentRight: Double,
            childLeft: Double,
            childRight: Double
        ) -> Double? {
            let inheritedBound: Double? = {
                // Parametric bounds may come from an additive cusp decomposition,
                // whose Lipschitz terms scale linearly with width. Do not reuse
                // such a parent bound with the quadratic h² ratio.
                if case .parametric = request.definition { return nil }
                guard let parentBound else { return nil }
                let parentWidth = parentRight - parentLeft
                let childWidth = childRight - childLeft
                guard parentWidth.isFinite, parentWidth > 0,
                      childWidth.isFinite, childWidth >= 0, childWidth <= parentWidth else { return nil }
                workRecorder?.parentBoundInheritanceCandidates += 1
                let ratio = (childWidth / parentWidth).nextUp
                let scaled = (parentBound * ratio * ratio).nextUp
                return scaled.isFinite ? scaled : nil
            }()
            let inheritedMeetsTarget = inheritedBound.map {
                $0 <= (request.viewport == nil
                    ? request.quality.maximumMidpointDeviation
                    : request.quality.maximumPixelDeviation)
            } ?? false
            let reuseLooseBound = inheritedBound.map { bound in
                let target = request.viewport == nil
                    ? request.quality.maximumMidpointDeviation
                    : request.quality.maximumPixelDeviation
                guard let multiplier = looseExplicitParentBoundReuseMultiplierForBenchmark,
                      multiplier.isFinite, multiplier > 1 else { return false }
                return (bound / target).nextUp <= multiplier
            } ?? false
            if !disableExplicitParentBoundReuseForBenchmark,
               case .explicit = request.definition,
               let inheritedBound,
               inheritedMeetsTarget || reuseLooseBound {
                // For explicit C² curves the parent interval's second-derivative
                // enclosure remains valid on every child. Normally reuse it only
                // once the h²-scaled remainder meets the target; the benchmark
                // benchmark multiplier also exercises conservative above-target
                // bounds through priority scheduling to measure its tradeoff.
                workRecorder?.parentBoundReuses += 1
                return inheritedBound
            }
            workRecorder?.parentBoundRecomputations += 1
            if let directBound = curvatureErrorBound(childLeft, childRight) { return directBound }
            if inheritedBound != nil { workRecorder?.parentBoundFallbackUses += 1 }
            return inheritedBound
        }
        let supportsCurvatureScheduling = true
        let curvaturePriorityEligible = !schedulesByAnalyticTrigCurvatureBound
            && Self.domainConditionGuaranteedSatisfied(for: request)
            && supportsCurvatureScheduling
            && !Self.hasTrivialLinearImage(request)
        if restored == nil, (affineCuspRootSeedsInstalled || cuspPrefixPatchRange != nil) {
            // Process certified cusp-prefix cells before spending the budget
            // on unbounded remainder intervals.
            schedulesByAliasRisk = true
        }
        if restored == nil {
        for pair in schedulesByAnalyticTrigCurvatureBound || schedulesByConditionedCurvaturePriority
            || schedulesByAliasRisk
            ? initialIntervals
            : initialIntervals.reversed() {
            intervals.append((pair.0, pair.1, 0))
        }
        pendingInitialIntervalCount = initialIntervals.count
        }
        if !upgradedCuspRootPlanParameters.isEmpty {
            // A larger resumed budget can make a complete cusp-root plan
            // available when the original request could not enumerate it.
            // Split only still-pending cells at the new roots and preserve each
            // cell's existing depth; restarting the whole domain here would
            // erase the depth work already charged to this continuation.
            let pendingIntervals = intervals.dropFirst(intervalHead).sorted { lhs, rhs in
                if lhs.left != rhs.left { return lhs.left < rhs.left }
                if lhs.right != rhs.right { return lhs.right < rhs.right }
                return lhs.depth < rhs.depth
            }
            var upgradedIntervals: [(left: Double, right: Double, depth: Int)] = []
            var rootIndex = 0
            for interval in pendingIntervals {
                while rootIndex < upgradedCuspRootPlanParameters.count,
                      upgradedCuspRootPlanParameters[rootIndex] <= interval.left {
                    rootIndex += 1
                }
                var left = interval.left
                while rootIndex < upgradedCuspRootPlanParameters.count,
                      upgradedCuspRootPlanParameters[rootIndex] < interval.right {
                    let cut = upgradedCuspRootPlanParameters[rootIndex]
                    upgradedIntervals.append((left, cut, interval.depth))
                    left = cut
                    rootIndex += 1
                }
                upgradedIntervals.append((left, interval.right, interval.depth))
            }
            intervals = upgradedIntervals
            intervalHead = 0
            pendingInitialIntervalCount = upgradedIntervals.filter { $0.depth == 0 }.count
        }
        func activateAliasRiskScheduling() {
            aliasRiskActive = true
            guard !schedulesByCurvaturePriority,
                  !schedulesByAnalyticTrigCurvatureBound,
                  !schedulesByConditionedCurvaturePriority,
                  !schedulesByAliasRisk else { return }
            let currentInterval = activeInterval.map {
                "\($0.left)...\($0.right)@\($0.depth)"
            } ?? "none"
            if traceAdaptiveIntervals {
                workRecorder?.recordAdaptiveIntervalTrace(
                    "alias-risk|interval=\(currentInterval)|pending=\(max(0, intervals.count - intervalHead))"
                )
            }
            // Switch the remaining depth-first stack to a stable breadth-first
            // queue so one risky region cannot consume the entire refinement cap
            // while leaving unrelated parts of the parameter domain untouched.
            intervals = Array(intervals.dropFirst(intervalHead).reversed())
            intervalHead = 0
            schedulesByAliasRisk = true
        }

        let tolerance = request.viewport == nil
            ? request.quality.maximumMidpointDeviation
            : request.quality.maximumPixelDeviation

        func conditionalPendingCellBound(_ left: Double, _ right: Double) -> Double? {
            let yScale: Double
            if let viewport = request.viewport {
                let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
                guard yRange.isFinite, yRange > 0 else { return nil }
                yScale = (viewport.pixelHeight / yRange).nextUp
            } else {
                yScale = 1
            }
            if let knownTrigCurvatureBound {
                let width = (right - left).nextUp
                let squaredWidth = (width * width).nextUp
                let bound = ((yScale * knownTrigCurvatureBound).nextUp * squaredWidth / 8).nextUp
                return bound.isFinite ? bound : nil
            }
            guard Self.isGuaranteedSatisfied(
                request.domainCondition,
                variable: request.independentVariable,
                over: left...right
            ),
                  case .explicit(let expression) = request.definition else { return nil }
            let cuspBound = activeCuspTemplate?.interpolationBound(over: left...right)
                ?? {
                    if let cusp = affineCuspExpression, let roots = affineCuspRootEnclosures {
                        return IntervalSecondDerivativeBound.additiveAlignedSquareRootOnePlusSineChordErrorBound(
                            of: expression,
                            cuspTerm: cusp,
                            variable: request.independentVariable,
                            over: left...right,
                            rootEnclosures: roots
                        )
                    }
                    return affineCuspRootSeedsInstalled
                    ? IntervalSecondDerivativeBound.squareRootOnePlusSineAlignedChordErrorBound(
                        of: expression, variable: request.independentVariable,
                        over: left...right, rootEnclosures: affineCuspRootEnclosures ?? []
                    )
                    : IntervalSecondDerivativeBound.squareRootOnePlusSineChordErrorBound(
                        of: expression, variable: request.independentVariable, over: left...right
                    )
                }()
            guard let cuspBound else { return nil }
            let scaled = (cuspBound * yScale).nextUp
            return scaled.isFinite ? scaled : nil
        }

        // When a nested sine/cosine has nearly uniform interval curvature across
        // the seed cells, a global-Hessian uniform partition can certify the
        // whole domain with fewer leaves than priority refinement. Keep the
        // existing adaptive path for affine trig, undefined-capable expressions,
        // conditioned requests, and strongly nonuniform curvature.
        let nestedTrigonometricExpression: Expr? = {
            guard case .explicit(let expression) = request.definition else { return nil }
            let argument: Expr
            switch expression {
            case .sine(let value), .cosine(let value): argument = value
            case .binary(.multiply, .number(_), .sine(let value)),
                 .binary(.multiply, .number(_), .cosine(let value)),
                 .binary(.multiply, .sine(let value), .number(_)),
                 .binary(.multiply, .cosine(let value), .number(_)):
                // A constant-scaled nested trig image has the same routing
                // structure; the interval jet already includes the scale.
                argument = value
            default: return nil
            }
            guard Self.affineForm(of: argument, variable: request.independentVariable) == nil else {
                return nil
            }
            return expression
        }()
        let nestedTrigPlanStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        var nestedTrigPlanAttempted = false
        if restored == nil,
           request.domainCondition == nil,
           nestedTrigonometricExpression != nil,
           !Self.hasTrivialLinearImage(request),
           let expression = nestedTrigonometricExpression,
           !IntervalSecondDerivativeBound.mayContainUndefinedValues(
                of: expression,
                variable: request.independentVariable,
                over: request.domain.lowerBound...request.domain.upperBound
           ),
           IntervalSecondDerivativeBound.definedValueRange(
                of: expression,
                variable: request.independentVariable,
                over: request.domain.lowerBound...request.domain.upperBound
           ) != nil,
           let globalCurvature = IntervalSecondDerivativeBound.maximumMagnitude(
                of: expression,
                variable: request.independentVariable,
                over: request.domain.lowerBound...request.domain.upperBound
           ),
           globalCurvature.isFinite, globalCurvature > 0,
           initialParameters.count == request.quality.initialSampleCount,
           zip(initialParameters, initialParameters.dropFirst()).allSatisfy({ $0.0 < $0.1 }),
           initialParameters.allSatisfy({
                if case .value = points[$0] { return true }
                return false
           }) {
            if let nestedTrigPlanStartedAt, let workRecorder {
                workRecorder.nestedTrigEligibilitySeconds += elapsedSystemUptimeSeconds(
                    since: nestedTrigPlanStartedAt
                )
            }
            nestedTrigPlanAttempted = true
            let yScale = request.viewport.map {
                ($0.pixelHeight / ($0.yRange.upperBound - $0.yRange.lowerBound).nextDown).nextUp
            } ?? 1
            let scaledCurvature = (yScale * globalCurvature).nextUp
            let requestedIntervals = ((upper - lower).nextUp
                * sqrt((scaledCurvature / (8 * tolerance)).nextUp)).nextUp
            var uniformityNumerator = 0.0
            var localCurvatures: [Double] = []
            let localCurvatureStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
            for (left, right) in zip(initialParameters, initialParameters.dropFirst()) {
                if let workRecorder {
                    workRecorder.nestedTrigSeedCurvatureBoundCalls += 1
                }
                guard let localCurvature = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: expression,
                    variable: request.independentVariable,
                    over: left...right
                ) else {
                    uniformityNumerator = .infinity
                    break
                }
                localCurvatures.append(localCurvature)
                let width = (right - left).nextUp
                uniformityNumerator = (uniformityNumerator
                    + (width * sqrt((yScale * localCurvature).nextUp)).nextUp).nextUp
            }
            if let localCurvatureStartedAt, let workRecorder {
                workRecorder.nestedTrigSeedCurvatureBoundSeconds += elapsedSystemUptimeSeconds(
                    since: localCurvatureStartedAt
                )
            }
            let globalCurvatureDensity = sqrt(scaledCurvature)
            let curvatureUniformity = globalCurvatureDensity > 0
                ? (uniformityNumerator / ((upper - lower).nextDown * globalCurvatureDensity)).nextUp
                : 0

            let candidateSelectionStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
            var candidateSelectionTimingRecorded = false
            func recordCandidateSelectionTime() {
                guard !candidateSelectionTimingRecorded,
                      let candidateSelectionStartedAt,
                      let workRecorder else { return }
                workRecorder.nestedTrigCandidateSelectionSeconds += elapsedSystemUptimeSeconds(
                    since: candidateSelectionStartedAt
                )
                candidateSelectionTimingRecorded = true
            }

            if requestedIntervals.isFinite,
               requestedIntervals < Double(Int.max - 1),
               curvatureUniformity < 0.9,
               localCurvatures.count == initialParameters.count - 1 {
                var selectedParameters: [Double]?
                var selectedNewPointCount = Int.max
                var selectedCandidate = 0
                var selectedBound = Double.infinity
                let (maximumSubdivisionVertices, subdivisionOverflow) = request.budget.maximumSubdivisions
                    .addingReportingOverflow(request.quality.initialSampleCount)
                let (maximumEvaluationVertices, evaluationOverflow) = request.budget.maximumEvaluations
                    .addingReportingOverflow(request.quality.initialSampleCount)
                let maximumPlanVertices = min(
                    subdivisionOverflow ? Int.max : maximumSubdivisionVertices,
                    evaluationOverflow ? Int.max : maximumEvaluationVertices
                )
                let maximumPlanIntervals = request.budget.maximumSubdivisions
                    .addingReportingOverflow(request.quality.initialSampleCount)
                let planIntervalLimit = maximumPlanIntervals.overflow ? Int.max : maximumPlanIntervals.partialValue
                let globalIntervalLimit = Int(ceil(requestedIntervals))

                func considerCertifiedPlan(
                    _ parameters: [Double], bound: Double, maximumDepth: Int, candidate: Int
                ) {
                    guard parameters.count < globalIntervalLimit + 1,
                          maximumDepth <= request.budget.maximumSubdivisionDepth,
                          bound <= tolerance,
                          parameters.count <= maximumPlanVertices else { return }
                    let newPointCount = parameters.reduce(0) {
                        $0 + (points[$1] == nil ? 1 : 0)
                    }
                    guard newPointCount <= request.budget.maximumSubdivisions - refinementCount,
                          newPointCount <= request.budget.maximumEvaluations - evaluationCount,
                          newPointCount < selectedNewPointCount else { return }
                    selectedParameters = parameters
                    selectedNewPointCount = newPointCount
                    selectedCandidate = candidate
                    selectedBound = bound
                }

                // Candidate A: one uniform spacing per initial cell, using that
                // cell's own curvature envelope. This was effective for broad
                // curvature distributions, but can over-sample narrow layers.
                var cellIntervalCounts: [Int] = []
                var totalIntervals = 0
                var maximumDepth = 0
                var localPlanIsRepresentable = true
            let candidateAStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                for index in localCurvatures.indices {
                    let left = initialParameters[index]
                    let right = initialParameters[index + 1]
                    let localScaledCurvature = (yScale * localCurvatures[index]).nextUp
                    let required = ((right - left).nextUp
                        * sqrt((localScaledCurvature / (8 * tolerance)).nextUp)).nextUp
                    guard required.isFinite, required < Double(Int.max - 1) else {
                        localPlanIsRepresentable = false
                        break
                    }
                    let count = max(1, Int(ceil(required)))
                    let (updatedTotal, overflow) = totalIntervals.addingReportingOverflow(count)
                    guard !overflow else {
                        localPlanIsRepresentable = false
                        break
                    }
                    totalIntervals = updatedTotal
                    cellIntervalCounts.append(count)
                    maximumDepth = max(maximumDepth, count > 1 ? Int(ceil(log2(Double(count)))) : 0)
                }
                if localPlanIsRepresentable,
                   totalIntervals < globalIntervalLimit,
                   totalIntervals <= planIntervalLimit,
                   totalIntervals < Int.max {
                    var localParameters: [Double] = []
                    localParameters.reserveCapacity(totalIntervals + 1)
                    localParameters.append(initialParameters[0])
                    var localPlanBound = 0.0
                    for index in cellIntervalCounts.indices {
                        let left = initialParameters[index]
                        let right = initialParameters[index + 1]
                        let count = cellIntervalCounts[index]
                        let localScaledCurvature = (yScale * localCurvatures[index]).nextUp
                        var previous = left
                        for child in 1...count {
                            let parameter = child == count
                                ? right
                                : left + (right - left) * Double(child) / Double(count)
                            let width = (parameter - previous).nextUp
                            let bound = (localScaledCurvature * (width * width).nextUp / 8).nextUp
                            localPlanBound = max(localPlanBound, bound)
                            localParameters.append(parameter)
                            previous = parameter
                        }
                    }
                    if let workRecorder {
                        workRecorder.nestedTrigCandidateAPointCount = localParameters.count
                    }
                    considerCertifiedPlan(
                        localParameters, bound: localPlanBound, maximumDepth: maximumDepth, candidate: 1
                    )
                }
                if let candidateAStartedAt, let workRecorder {
                    workRecorder.nestedTrigCandidateASeconds += elapsedSystemUptimeSeconds(
                        since: candidateAStartedAt
                    )
                }

                // A recursive plan can localize narrow curvature layers, but
                // repeating interval analysis for every child is costly. Run it
                // only when at least 50% of seed cells look flat at the requested
                // scale, a conservative alias-risk signal. Skipping this optional
                // comparison cannot weaken quality: Candidate A is independently
                // accepted only with its interval curvature error bound.
                let candidateBStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                let flatSeedCellCount = zip(initialParameters, initialParameters.dropFirst()).reduce(0) {
                    count, cell in
                    guard case .value(let left) = points[cell.0],
                          case .value(let right) = points[cell.1] else { return count }
                    return count + (abs(right.y - left.y) * yScale <= tolerance ? 1 : 0)
                }
                let seedCellCount = initialParameters.count - 1
                let recursivePlanIsWorthExploring = flatSeedCellCount * 2 >= seedCellCount
                if recursivePlanIsWorthExploring,
                   workRecorder?.compareNestedTrigRecursiveCandidate ?? true {
                    // Candidate B: recursively bisect only cells whose own interval
                    // curvature bound exceeds tolerance. This preserves the same
                    // conditional interpolation guarantee while localizing narrow
                    // endpoint or interior layers.
                    var recursiveParameters = [initialParameters[0]]
                    var recursiveBound = 0.0
                    var recursiveMaximumDepth = 0
                    var recursivePlanIsRepresentable = true
                    func appendBoundedLeaves(
                        _ left: Double,
                        _ right: Double,
                        _ depth: Int,
                        inheritedSecondDerivative: Double? = nil
                    ) -> Bool {
                        guard !cancellation.isCancelled,
                              recursiveParameters.count < maximumPlanVertices else { return false }
                        if let inheritedSecondDerivative,
                           useNestedTrigParentCurvatureBoundReuse {
                            let inheritedWidth = (right - left).nextUp
                            let inheritedBound = ((yScale * inheritedSecondDerivative).nextUp
                                * (inheritedWidth * inheritedWidth).nextUp / 8).nextUp
                            if inheritedBound <= tolerance {
                                if let workRecorder {
                                    workRecorder.nestedTrigParentCurvatureBoundReuseCalls += 1
                                }
                                recursiveBound = max(recursiveBound, inheritedBound)
                                recursiveParameters.append(right)
                                return recursiveParameters.count <= maximumPlanVertices
                            }
                        }
                        if let workRecorder {
                            workRecorder.nestedTrigRecursiveCurvatureBoundCalls += 1
                        }
                        guard let secondDerivative = IntervalSecondDerivativeBound.maximumMagnitude(
                            of: expression,
                            variable: request.independentVariable,
                            over: left...right
                        ) else { return false }
                        let width = (right - left).nextUp
                        let bound = ((yScale * secondDerivative).nextUp * (width * width).nextUp / 8).nextUp
                        if bound <= tolerance {
                            recursiveBound = max(recursiveBound, bound)
                            recursiveParameters.append(right)
                            return recursiveParameters.count <= maximumPlanVertices
                        }
                        guard depth < request.budget.maximumSubdivisionDepth else { return false }
                        let midpoint = left + (right - left) / 2
                        guard midpoint > left, midpoint < right else { return false }
                        recursiveMaximumDepth = max(recursiveMaximumDepth, depth + 1)
                        return appendBoundedLeaves(
                            left, midpoint, depth + 1, inheritedSecondDerivative: secondDerivative
                        ) && appendBoundedLeaves(
                            midpoint, right, depth + 1, inheritedSecondDerivative: secondDerivative
                        )
                    }
                    for index in initialParameters.indices.dropLast() {
                        guard appendBoundedLeaves(
                            initialParameters[index], initialParameters[index + 1], 0
                        ) else {
                            recursivePlanIsRepresentable = false
                            break
                        }
                    }
                    if recursivePlanIsRepresentable,
                       recursiveParameters.count < globalIntervalLimit + 1 {
                        if let workRecorder {
                            workRecorder.nestedTrigCandidateBPointCount = recursiveParameters.count
                        }
                        considerCertifiedPlan(
                            recursiveParameters,
                            bound: recursiveBound,
                            maximumDepth: recursiveMaximumDepth,
                            candidate: 2
                        )
                    }
                }
                if let candidateBStartedAt, let workRecorder {
                    workRecorder.nestedTrigCandidateBSeconds += elapsedSystemUptimeSeconds(
                        since: candidateBStartedAt
                    )
                }

                if let selectedParameters {
                    if let workRecorder {
                        workRecorder.nestedTrigSelectedCandidate = selectedCandidate
                    }
                    recordCandidateSelectionTime()
                    let pointApplicationStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                    for parameter in selectedParameters {
                        let wasCached = points[parameter] != nil
                        guard let point = evaluate(parameter) else {
                            return buildResult(cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations))
                        }
                        switch point {
                        case .value:
                            outputParameters.insert(parameter)
                            if !wasCached { refinementCount += 1 }
                        case .unsupported(let reason): return buildResult(.unsupported(reason))
                        case .failure(let reason): return buildResult(.evaluationFailure(reason))
                        case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
                        case .notEvaluated: return buildResult(.cancelled)
                        case .undefined(let reason):
                            return buildResult(.evaluationFailure("Expr curvature plan disagreed with evaluator: \(reason)"))
                        case .indeterminate:
                            return buildResult(.partial(.unresolvedPointEvaluation))
                        case .conditionRejected, .conditionUnknown:
                            return buildResult(.partial(.unresolvedCondition))
                        }
                    }
                    if let pointApplicationStartedAt, let workRecorder {
                        workRecorder.nestedTrigPointApplicationCalls += selectedParameters.count
                        workRecorder.nestedTrigPointApplicationSeconds += elapsedSystemUptimeSeconds(
                            since: pointApplicationStartedAt
                        )
                    }
                    if let nestedTrigPlanStartedAt, let workRecorder {
                        workRecorder.nestedTrigGlobalPlanCalls += 1
                        workRecorder.nestedTrigGlobalPlanSeconds += elapsedSystemUptimeSeconds(since: nestedTrigPlanStartedAt)
                    }
                    recordProducerCoveredSpans(selectedParameters, bound: selectedBound)
                    return buildResult(.completed)
                }
            }

            if requestedIntervals.isFinite,
               requestedIntervals < Double(Int.max - 1),
               curvatureUniformity >= 0.9 {
                var intervalCount = max(1, Int(ceil(requestedIntervals)))
                var plannedParameters: [Double] = []
                var plannedBound = Double.infinity
                var planFitsBudgets = false
                let (maximumPlanIntervals, planLimitOverflow) = request.budget.maximumSubdivisions
                    .addingReportingOverflow(request.quality.initialSampleCount)
                let planIntervalLimit = planLimitOverflow ? Int.max : maximumPlanIntervals
                while intervalCount <= planIntervalLimit {
                    let regularParameters = (0...intervalCount).map { index in
                        index == intervalCount
                            ? upper
                            : lower + (upper - lower) * Double(index) / Double(intervalCount)
                    }
                    plannedParameters = Array(Set(initialParameters + regularParameters)).sorted()
                    let newPointCount = plannedParameters.reduce(0) {
                        $0 + (points[$1] == nil ? 1 : 0)
                    }
                    let maximumLeavesPerSeedCell = zip(initialParameters, initialParameters.dropFirst())
                        .map { left, right in
                            max(1, plannedParameters.filter { $0 >= left && $0 <= right }.count - 1)
                        }
                        .max() ?? 1
                    let requiredDepth = maximumLeavesPerSeedCell > 1
                        ? Int(ceil(log2(Double(maximumLeavesPerSeedCell))))
                        : 0
                    let widths = zip(plannedParameters, plannedParameters.dropFirst()).map { $1 - $0 }
                    let maximumWidth = widths.max() ?? .infinity
                    let outwardWidth = maximumWidth.nextUp
                    let widthSquared = (outwardWidth * outwardWidth).nextUp
                    plannedBound = ((scaledCurvature * widthSquared / 8).nextUp)
                    planFitsBudgets = requiredDepth <= request.budget.maximumSubdivisionDepth
                        && newPointCount <= request.budget.maximumSubdivisions - refinementCount
                        && newPointCount <= request.budget.maximumEvaluations - evaluationCount
                        && plannedBound <= tolerance
                    if planFitsBudgets { break }
                    intervalCount += 1
                }

                if planFitsBudgets {
                    recordCandidateSelectionTime()
                    let pointApplicationStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                    for parameter in plannedParameters {
                        let wasCached = points[parameter] != nil
                        guard let point = evaluate(parameter) else {
                            return buildResult(cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations))
                        }
                        switch point {
                        case .value:
                            outputParameters.insert(parameter)
                            if !wasCached { refinementCount += 1 }
                        case .unsupported(let reason): return buildResult(.unsupported(reason))
                        case .failure(let reason): return buildResult(.evaluationFailure(reason))
                        case .budgetExceeded: return buildResult(.budgetExceeded(.maximumEvaluations))
                        case .notEvaluated: return buildResult(.cancelled)
                        case .undefined(let reason):
                            return buildResult(.evaluationFailure("Expr curvature plan disagreed with evaluator: \(reason)"))
                        case .indeterminate:
                            return buildResult(.partial(.unresolvedPointEvaluation))
                        case .conditionRejected, .conditionUnknown:
                            return buildResult(.partial(.unresolvedCondition))
                        }
                    }
                    if let pointApplicationStartedAt, let workRecorder {
                        workRecorder.nestedTrigPointApplicationCalls += plannedParameters.count
                        workRecorder.nestedTrigPointApplicationSeconds += elapsedSystemUptimeSeconds(
                            since: pointApplicationStartedAt
                        )
                    }
                    if let nestedTrigPlanStartedAt, let workRecorder {
                        workRecorder.nestedTrigGlobalPlanCalls += 1
                        workRecorder.nestedTrigGlobalPlanSeconds += elapsedSystemUptimeSeconds(since: nestedTrigPlanStartedAt)
                    }
                    recordProducerCoveredSpans(plannedParameters, bound: plannedBound)
                    return buildResult(.completed)
                }
            }
            recordCandidateSelectionTime()
        }
        if !nestedTrigPlanAttempted,
           let nestedTrigPlanStartedAt,
           let workRecorder {
            workRecorder.nestedTrigEligibilitySeconds += elapsedSystemUptimeSeconds(
                since: nestedTrigPlanStartedAt
            )
        }
        if nestedTrigPlanAttempted,
           let nestedTrigPlanStartedAt,
           let workRecorder {
            workRecorder.nestedTrigGlobalPlanCalls += 1
            workRecorder.nestedTrigGlobalPlanSeconds += elapsedSystemUptimeSeconds(since: nestedTrigPlanStartedAt)
        }

        // Certified whole-domain mesh planners above can finish without the
        // adaptive curvature queue. Build its seed bounds only after those
        // plans decline, avoiding interval-Jet work that would otherwise be
        // discarded on every accepted plan request.
        func certifiedExplicitCuspTemplateErrorBound(_ left: Double, _ right: Double) -> Double? {
            guard case .explicit = request.definition,
                  let worldBound = activeCuspTemplate?.interpolationBound(over: left...right) else {
                return nil
            }
            let yScale: Double
            if let viewport = request.viewport {
                let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
                guard yRange.isFinite, yRange > 0 else { return nil }
                yScale = (viewport.pixelHeight / yRange).nextUp
                guard yScale.isFinite, yScale > 0 else { return nil }
            } else {
                yScale = 1
            }
            let scaledBound = (worldBound * yScale).nextUp
            return scaledBound.isFinite ? scaledBound : nil
        }
        if restored == nil, curvaturePriorityEligible {
            let initialCurvatureBounds = initialIntervals.map { left, right in
                certifiedExplicitCuspTemplateErrorBound(left, right)
                    ?? curvatureErrorBound(left, right)
            }
            if initialCurvatureBounds.allSatisfy({ $0 != nil }) {
                for ((left, right), bound) in zip(initialIntervals, initialCurvatureBounds) {
                    curvaturePriorityQueue.insert(PendingCurveInterval(
                        left: left,
                        right: right,
                        depth: 0,
                        curvatureErrorBound: bound
                    ))
                }
                intervals.removeAll(keepingCapacity: true)
                schedulesByCurvaturePriority = true
                switch request.definition {
                case .parametric, .polar, .implicit:
                    shouldCheckForAliasing = false
                case .explicit:
                    break
                }
            }
        }

        func enqueueFIFOInterval(_ left: Double, _ right: Double, depth: Int) {
            if let viewport = request.viewport,
               depth > 0,
               !schedulesByAliasRisk,
               !schedulesByAnalyticTrigCurvatureBound,
               !schedulesByConditionedCurvaturePriority,
               case .value(let lSample) = points[left],
               case .value(let rSample) = points[right],
               (lSample.y > viewport.yRange.upperBound && rSample.y > viewport.yRange.upperBound)
                || (lSample.y < viewport.yRange.lowerBound && rSample.y < viewport.yRange.lowerBound) {
                offscreenIntervals.append((left, right, depth))
            } else {
                intervals.append((left, right, depth))
            }
        }

        while schedulesByCurvaturePriority
            ? !curvaturePriorityQueue.isEmpty
            : (intervalHead < intervals.count || offscreenHead < offscreenIntervals.count) {
            let intervalWorkStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
            defer {
                if let intervalWorkStartedAt, let workRecorder {
                    workRecorder.adaptiveIntervalWorkCalls += 1
                    workRecorder.adaptiveIntervalWorkSeconds += elapsedSystemUptimeSeconds(since: intervalWorkStartedAt)
                }
            }
            let interval: (left: Double, right: Double, depth: Int)
            let intervalCurvatureErrorBound: Double?
            if schedulesByCurvaturePriority {
                guard let next = curvaturePriorityQueue.removeHighestPriority() else { break }
                interval = (next.left, next.right, next.depth)
                intervalCurvatureErrorBound = next.curvatureErrorBound
            } else if intervalHead < intervals.count {
                interval = intervals[intervalHead]
                intervalCurvatureErrorBound = nil
                intervalHead += 1
                if intervalHead >= 64, intervalHead * 2 >= intervals.count {
                    intervals.removeFirst(intervalHead)
                    intervalHead = 0
                }
            } else {
                interval = offscreenIntervals[offscreenHead]
                intervalCurvatureErrorBound = nil
                offscreenHead += 1
                if offscreenHead >= 64, offscreenHead * 2 >= offscreenIntervals.count {
                    offscreenIntervals.removeFirst(offscreenHead)
                    offscreenHead = 0
                }
            }
            activeInterval = PendingCurveInterval(
                left: interval.left,
                right: interval.right,
                depth: interval.depth,
                curvatureErrorBound: intervalCurvatureErrorBound
            )
            let schedulerMode = schedulesByCurvaturePriority
                ? "priority"
                : (schedulesByAliasRisk ? "alias" : (schedulesByAnalyticTrigCurvatureBound
                    ? "analytic-trig" : (schedulesByConditionedCurvaturePriority ? "conditioned" : "stack")))
            if traceAdaptiveIntervals {
                workRecorder?.recordAdaptiveIntervalTrace(
                    "pop|\(interval.left)...\(interval.right)@\(interval.depth)|mode=\(schedulerMode)"
                )
            }
            let knownPotentialPole = knownAffinePoleRanges.first {
                $0.upperBound > interval.left && $0.lowerBound < interval.right
            }
            let nonlinearPotentialPole: Bool
            if knownPotentialPole == nil, !poleSensitiveExpressions.isEmpty {
                let poleRangeAnalysisStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
                nonlinearPotentialPole = Self.mayContainPole(
                    in: poleSensitiveExpressions,
                    variable: request.independentVariable,
                    over: interval.left...interval.right
                )
                if let poleRangeAnalysisStartedAt, let workRecorder {
                    workRecorder.poleRangeAnalysisCalls += 1
                    workRecorder.poleRangeAnalysisSeconds += elapsedSystemUptimeSeconds(since: poleRangeAnalysisStartedAt)
                }
            } else {
                nonlinearPotentialPole = false
            }
            let potentialPole = knownPotentialPole
                ?? (nonlinearPotentialPole ? interval.left...interval.right : nil)
            if nonlinearPotentialPole { activateAliasRiskScheduling() }
            if interval.depth == 0 { pendingInitialIntervalCount -= 1 }
            if cancellation.isCancelled { return buildResult(.cancelled) }
            if Self.isOutsideAffineSquareRootDomain(
                in: request.definition.expressions,
                variable: request.independentVariable,
                over: interval.left...interval.right
            ) {
                producerTrace?.spans.append(CurveProducerOpenSpan(
                    lower: interval.left, upper: interval.right, disposition: .knownUndefined
                ))
                if traceAdaptiveIntervals {
                    workRecorder?.recordAdaptiveIntervalTrace(
                        "sqrt-domain-pruned|(interval.left)...(interval.right)@(interval.depth)"
                    )
                }
                activeInterval = nil
                continue
            }
            if let condition = request.domainCondition,
               Self.isGuaranteedRejected(
                   condition, variable: request.independentVariable, over: interval.left...interval.right
               ) {
                producerTrace?.spans.append(CurveProducerOpenSpan(
                    lower: interval.left, upper: interval.right, disposition: .excluded
                ))
                if traceAdaptiveIntervals {
                    workRecorder?.recordAdaptiveIntervalTrace(
                        "condition-pruned-whole|\(interval.left)...\(interval.right)@\(interval.depth)"
                    )
                }
                activeInterval = nil
                continue
            }
            if let condition = request.domainCondition,
               Self.isGuaranteedRejectedOnOpenInterior(
                condition,
                variable: request.independentVariable,
                over: interval.left...interval.right,
                includeConjunctions: !disableConditionConjunctionPruningForBenchmark
               ) {
                producerTrace?.spans.append(CurveProducerOpenSpan(
                    lower: interval.left, upper: interval.right, disposition: .excluded
                ))
                if traceAdaptiveIntervals {
                    workRecorder?.recordAdaptiveIntervalTrace(
                        "condition-pruned-open|\(interval.left)...\(interval.right)@\(interval.depth)"
                    )
                }
                // A direct exact comparison can exclude the entire open cell while
                // retaining a satisfying boundary sample (for example x >= 0 on
                // [-0.125, 0]). Do not bisect an already classified excluded side
                // down to maximum depth; the endpoint remains available to the
                // adjacent admissible cell and no edge is created across this cell.
                activeInterval = nil
                continue
            }
            let affineSquareRootRoot = Self.affineSquareRootRootInside(
                in: request.definition.expressions,
                variable: request.independentVariable,
                over: interval.left...interval.right
            )
            if schedulesByCurvaturePriority,
               let intervalCurvatureErrorBound,
               intervalCurvatureErrorBound <= tolerance,
               potentialPole == nil,
               !hasDirectAffineSquareRoot,
               affineSquareRootRoot?.isolatesNonPointEnclosure != true {
                producerTrace?.spans.append(CurveProducerOpenSpan(
                    lower: interval.left, upper: interval.right,
                    disposition: .covered(bound: intervalCurvatureErrorBound, observedDeviation: nil)
                ))
                activeInterval = nil
                continue
            }
            let midpoint = affineSquareRootRoot?.parameter
                ?? (interval.left / 2 + interval.right / 2)
            if cancellation.isCancelled {
                points[midpoint] = .notEvaluated
                outputParameters.insert(midpoint)
                status = .cancelled
                break
            }
            guard midpoint > interval.left, midpoint < interval.right else {
                // A root-aligned affine-cusp plan can leave a one-ULP terminal
                // interval when independently rounded root/mesh parameters
                // become adjacent. If the existing whole-cell interpolation
                // theorem bounds that exact chord below the requested tolerance,
                // there is no unresolved geometric work to report. Keep the
                // fail-closed result for unrecognized or condition-uncertain input.
                let endpointsAreEvaluatedValues: Bool = {
                    guard let left = points[interval.left], let right = points[interval.right] else { return false }
                    if case .value = left, case .value = right { return true }
                    return false
                }()
                var terminalIntervalMeetsTolerance = false
                if endpointsAreEvaluatedValues,
                   Self.isGuaranteedSatisfied(
                    request.domainCondition,
                    variable: request.independentVariable,
                    over: interval.left...interval.right
                   ),
                   case .explicit(let expression) = request.definition,
                   case .value(let leftPoint)? = points[interval.left],
                   case .value(let rightPoint)? = points[interval.right],
                   let worldBound = Self.squareRootAffineChordErrorBound(
                    of: expression,
                    variable: request.independentVariable,
                    over: interval.left...interval.right,
                    endpointValues: (leftPoint.y, rightPoint.y)
                   ) {
                    let yScale: Double
                    if let viewport = request.viewport {
                        let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
                        yScale = yRange.isFinite && yRange > 0
                            ? (viewport.pixelHeight / yRange).nextUp
                            : .infinity
                    } else {
                        yScale = 1
                    }
                    terminalIntervalMeetsTolerance = (worldBound * yScale).nextUp <= tolerance
                }
                if endpointsAreEvaluatedValues,
                   !terminalIntervalMeetsTolerance,
                   (request.domainCondition == nil || Self.domainConditionGuaranteedSatisfied(for: request)),
                   case .explicit(let expression) = request.definition,
                   let roots = affineCuspRootEnclosures,
                   let worldBound = activeCuspTemplate?.interpolationBound(over: interval.left...interval.right)
                    ?? IntervalSecondDerivativeBound.squareRootOnePlusSineAlignedChordErrorBound(
                    of: expression,
                    variable: request.independentVariable,
                    over: interval.left...interval.right,
                    rootEnclosures: roots
                   ) {
                    let yScale: Double
                    if let viewport = request.viewport {
                        let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
                        yScale = yRange.isFinite && yRange > 0
                            ? (viewport.pixelHeight / yRange).nextUp
                            : .infinity
                    } else {
                        yScale = 1
                    }
                    terminalIntervalMeetsTolerance = (worldBound * yScale).nextUp <= tolerance
                }
                if terminalIntervalMeetsTolerance {
                    producerTrace?.spans.append(CurveProducerOpenSpan(
                        lower: interval.left, upper: interval.right,
                        disposition: .covered(bound: nil, observedDeviation: nil)
                    ))
                    activeInterval = nil
                    continue
                }
                // Do not draw a connection across a terminal interval that
                // cannot be refined or bounded. The partial status already
                // reports the precision limit; the segment break makes the
                // output geometry match that incomplete state.
                workRecorder?.floatingPointResolutionIntervals.append(interval.left...interval.right)
                discontinuityBreaks.insert(interval.right)
                if status == .completed { status = .partial(.floatingPointResolution) }
                activeInterval = nil
                continue
            }
            guard let leftState = points[interval.left],
                  let midpointState = evaluate(midpoint, cacheResult: false),
                  let rightState = points[interval.right] else {
                status = cancellation.isCancelled ? .cancelled : .budgetExceeded(.maximumEvaluations)
                break
            }
            let terminalStatus: CurveSamplingStatus?
            switch midpointState {
            case .unsupported(let reason):
                points[midpoint] = midpointState
                outputParameters.insert(midpoint)
                terminalStatus = .unsupported(reason)
            case .failure(let reason):
                points[midpoint] = midpointState
                outputParameters.insert(midpoint)
                terminalStatus = .evaluationFailure(reason)
            case .budgetExceeded:
                // If a whole-domain condition proof and a finite interval jet
                // establish smoothness on this parent, retain its endpoint chord as
                // an explicitly incomplete candidate. Do not fabricate a parameter
                // gap merely because the midpoint budget is exhausted; the global
                // status remains budgetExceeded and the interval was not certified
                // within tolerance. Unknown/singular intervals keep the conservative
                // break marker below.
                if !schedulesByCurvaturePriority || intervalCurvatureErrorBound == nil {
                    points[midpoint] = midpointState
                    outputParameters.insert(midpoint)
                }
                terminalStatus = .budgetExceeded(.maximumEvaluations)
            case .notEvaluated:
                points[midpoint] = midpointState
                outputParameters.insert(midpoint)
                terminalStatus = .cancelled
            case .undefined:
                // A caller condition can describe a larger parameter set than
                // the expression's actual domain. Once point evaluation exposes
                // a local undefined region inside that set, switch the remaining
                // DFS work to breadth-first scheduling so it cannot consume the
                // entire refinement budget before other valid regions are visited.
                if request.domainCondition != nil,
                   !Self.domainConditionGuaranteedSatisfied(for: request) {
                    activateAliasRiskScheduling()
                }
                terminalStatus = nil
            case .indeterminate:
                outputParameters.insert(midpoint)
                terminalStatus = nil
            case .conditionRejected, .conditionUnknown, .value:
                terminalStatus = nil
            }
            if let terminalStatus { status = terminalStatus; break }

            let deviation = affineSquareRootRoot == nil
                ? midpointDeviation(
                    left: leftState,
                    midpoint: midpointState,
                    right: rightState,
                    request: request
                )
                : nil
            if let deviation {
                maximumDeviation = max(maximumDeviation ?? 0, deviation)
            }
            if canCompleteAfterAffineProbe, !affineProbeChecked, interval.depth == 0 {
                affineProbeChecked = true
                if let deviation, deviation <= tolerance {
                    producerTrace?.spans.append(CurveProducerOpenSpan(
                        lower: request.domain.lowerBound,
                        upper: request.domain.upperBound,
                        disposition: .covered(bound: nil, observedDeviation: maximumDeviation)
                    ))
                    return buildResult(cancellation.isCancelled ? .cancelled : .completed)
                }
            }
            let squareRootAffineInterpolationErrorBound: Double? = {
                guard case .explicit(let expression) = request.definition,
                   case .value(let leftPoint) = leftState,
                   case .value(let rightPoint) = rightState,
                   let worldBound = Self.squareRootAffineChordErrorBound(
                    of: expression,
                    variable: request.independentVariable,
                    over: interval.left...interval.right,
                    endpointValues: (leftPoint.y, rightPoint.y)
                   ) else { return nil }
                let yScale = request.viewport.map {
                    ($0.pixelHeight / ($0.yRange.upperBound - $0.yRange.lowerBound).nextDown).nextUp
                } ?? 1
                let scaled = (worldBound * yScale).nextUp
                return scaled.isFinite ? scaled : nil
            }()
            let cuspInterpolationErrorBound: Double?
            if Self.isGuaranteedSatisfied(
                request.domainCondition,
                variable: request.independentVariable,
                over: interval.left...interval.right
            ), case .explicit(let expression) = request.definition,
               let worldBound = activeCuspTemplate?.interpolationBound(over: interval.left...interval.right)
                   ?? {
                       if let cusp = affineCuspExpression, let roots = affineCuspRootEnclosures {
                           return IntervalSecondDerivativeBound.additiveAlignedSquareRootOnePlusSineChordErrorBound(
                               of: expression,
                               cuspTerm: cusp,
                               variable: request.independentVariable,
                               over: interval.left...interval.right,
                               rootEnclosures: roots
                           )
                       }
                       return affineCuspRootSeedsInstalled
                           ? IntervalSecondDerivativeBound.squareRootOnePlusSineAlignedChordErrorBound(
                               of: expression,
                               variable: request.independentVariable,
                               over: interval.left...interval.right,
                               rootEnclosures: affineCuspRootEnclosures ?? []
                           )
                           : IntervalSecondDerivativeBound.squareRootOnePlusSineChordErrorBound(
                               of: expression,
                               variable: request.independentVariable,
                               over: interval.left...interval.right
                           )
                   }() {
                let yScale = precomputedDownwardYScale
                cuspInterpolationErrorBound = (worldBound * yScale).nextUp
            } else {
                cuspInterpolationErrorBound = nil
            }
            let affineFractionalEndpointInterpolationErrorBound: Double? = {
                guard hasAffineFractionalEndpointSyntaxCandidate,
                      Self.isGuaranteedSatisfied(
                    request.domainCondition,
                    variable: request.independentVariable,
                    over: interval.left...interval.right
                ), case .explicit(let expression) = request.definition,
                   let worldBound = Self.affineFractionalEndpointChordErrorBound(
                    of: expression,
                    variable: request.independentVariable,
                    over: interval.left...interval.right
                   ) else { return nil }
                let yScale = precomputedDownwardYScale
                let scaled = (worldBound * yScale).nextUp
                return scaled.isFinite ? scaled : nil
            }()
            let supportedAnalyticBoundMeetsTolerance = (cuspInterpolationErrorBound
                ?? affineFractionalEndpointInterpolationErrorBound
                ?? squareRootAffineInterpolationErrorBound).map {
                $0 <= tolerance
            } ?? false
            let isFlatUncertifiedCandidate = shouldCheckForAliasing
                && (interval.depth == 0 || aliasRiskActive)
                && deviation.map { $0 <= tolerance * 1e-9 } == true
                && isValue(leftState)
                && isValue(midpointState)
                && isValue(rightState)
            var intervalValueRangeExceedsEndpointHull = false
            var intervalRangeEnvelopeExceedsTolerance = false
            var intervalMayContainUndefinedValues = false
            var squaredCoordinateChordEnvelope = 0.0
            var hasCompleteCoordinateRangeEvidence = true
            let isNearFlatUncertifiedCandidate = shouldCheckForAliasing
                && deviation.map { $0 <= tolerance * 1e-6 } == true
                && isValue(leftState)
                && isValue(midpointState)
                && isValue(rightState)
            let shouldInspectValueRanges = shouldCheckForAliasing
                && (interval.depth == 0 || aliasRiskActive || isFlatUncertifiedCandidate || isNearFlatUncertifiedCandidate)
            if shouldCheckForAliasing,
               case .value(let leftSample) = leftState,
               case .value(let rightSample) = rightState,
               shouldInspectValueRanges {
                // The chord stays inside its endpoint hull. An interval image
                // escaping that hull by more than tolerance is a conservative
                // signal to refine. For parametric curves, combine the axis
                // excursions in world/pixel coordinates. This catches hidden
                // features when a smooth drift makes midpoint deviation nonzero
                // but still smaller than tolerance.
                // This defined-image range is never used to certify completion
                // or whole-interval domain coverage.
                var squaredExcursion = 0.0
                var hasRangeEvidence = false
                let isExplicitDefinition: Bool
                let hasCoordinatePairRangeRequirement: Bool
                switch request.definition {
                case .explicit:
                    isExplicitDefinition = true
                    hasCoordinatePairRangeRequirement = false
                case .parametric, .polar, .implicit:
                    isExplicitDefinition = false
                    hasCoordinatePairRangeRequirement = true
                }
                func inspectAxis(_ expression: Expr, start: Double, end: Double, scale: Double) {
                    let prepared = preparedIntervalExpression(for: expression)
                    if !supportedAnalyticBoundMeetsTolerance,
                       prepared.mayContainUndefinedValues(over: interval.left...interval.right) {
                        intervalMayContainUndefinedValues = true
                    }
                    guard let range = prepared.definedValueRange(over: interval.left...interval.right) else {
                        if hasCoordinatePairRangeRequirement {
                            hasCompleteCoordinateRangeEvidence = false
                        }
                        return
                    }
                    hasRangeEvidence = true
                    let endpointLower = min(start, end).nextDown
                    let endpointUpper = max(start, end).nextUp
                    let rangeExcursion = max(
                        0,
                        endpointLower - range.lowerBound,
                        range.upperBound - endpointUpper
                    )
                    let coordinateChordEnvelope = max(
                        0,
                        endpointUpper - range.lowerBound,
                        range.upperBound - endpointLower
                    )
                    let scaledCoordinateChordEnvelope = (coordinateChordEnvelope * scale).nextUp
                    squaredCoordinateChordEnvelope += scaledCoordinateChordEnvelope * scaledCoordinateChordEnvelope
                    if isExplicitDefinition,
                       intervalCurvatureErrorBound == nil {
                        // If the complete defined image is enclosed by [m, M],
                        // while the endpoint chord is enclosed by [a0, a1],
                        // then |f - chord| <= max(a1 - m, M - a0).
                        // This is only a refinement trigger: a range over a
                        // defined subset does not certify domain coverage.
                        intervalRangeEnvelopeExceedsTolerance = intervalRangeEnvelopeExceedsTolerance
                            || scaledCoordinateChordEnvelope > tolerance
                    }
                    let scaledExcursion = (rangeExcursion * scale).nextUp
                    squaredExcursion += scaledExcursion * scaledExcursion
                }
                switch request.definition {
                case .explicit(let expression):
                    inspectAxis(expression, start: leftSample.y, end: rightSample.y, scale: precomputedYScale)
                case .parametric(let xExpression, let yExpression):
                    inspectAxis(xExpression, start: leftSample.x, end: rightSample.x, scale: precomputedXScale)
                    inspectAxis(yExpression, start: leftSample.y, end: rightSample.y, scale: precomputedYScale)
                case .polar:
                    // A radial envelope can be identical to the endpoint range
                    // while the Cartesian curve still bows away from its chord.
                    // Analyze the actual coordinate expressions so angular
                    // motion participates in the conservative alias-risk trigger.
                    if let polarExpressions = polarCoordinateExpressions {
                        inspectAxis(polarExpressions.x, start: leftSample.x, end: rightSample.x, scale: precomputedXScale)
                        inspectAxis(polarExpressions.y, start: leftSample.y, end: rightSample.y, scale: precomputedYScale)
                    }
                case .implicit:
                    break
                }
                intervalValueRangeExceedsEndpointHull = hasRangeEvidence
                    && sqrt(squaredExcursion).nextUp > tolerance
                if case .parametric = request.definition {
                    // Each coordinate's complete interval image and its endpoint
                    // chord both lie in scalar ranges. Their maximum separation
                    // bounds that coordinate's chord residual; combine the axis
                    // bounds in the request's world/pixel metric. This is a risk
                    // trigger only: value ranges may be conservative and do not
                    // certify evaluator agreement or parameter-domain coverage.
                    // An unavailable coordinate range cannot support a bounded
                    // combined envelope, so treat it as unresolved risk.
                    intervalRangeEnvelopeExceedsTolerance = !hasCompleteCoordinateRangeEvidence
                        || sqrt(squaredCoordinateChordEnvelope).nextUp > tolerance
                } else if case .polar = request.definition {
                    // As for parametric curves, require both Cartesian ranges
                    // before treating the envelope as informative. Missing
                    // range evidence must retain alias-risk scheduling.
                    intervalRangeEnvelopeExceedsTolerance = !hasCompleteCoordinateRangeEvidence
                        || sqrt(squaredCoordinateChordEnvelope).nextUp > tolerance
                }
                if intervalValueRangeExceedsEndpointHull
                    || ((intervalRangeEnvelopeExceedsTolerance || intervalMayContainUndefinedValues)
                        && !supportedAnalyticBoundMeetsTolerance) {
                    activateAliasRiskScheduling()
                }
            }
            if isFlatUncertifiedCandidate {
                let probeCost = Self.evaluationCost(for: request) * 2 * (1 + pendingInitialIntervalCount)
                let canReserveAliasProbes = evaluationCount + probeCost <= request.budget.maximumEvaluations
                let availableCurvatureBound = intervalCurvatureErrorBound
                    ?? curvatureErrorBound(interval.left, interval.right)
                if !canReserveAliasProbes, availableCurvatureBound == nil {
                    // Flat endpoint/midpoint values are not enough to rule out a
                    // hidden oscillation when no interval bound is available. If
                    // the budget cannot fund the alias witnesses, finish the
                    // remaining initial coverage but do not report completion.
                    // Preserve this cell in a continuation so a larger subsequent
                    // budget can actually perform the witnesses before completion.
                    aliasProbeBudgetUnavailable = true
                    unresolvedAliasProbeIntervals.append((interval.left, interval.right, interval.depth))
                }
                if canReserveAliasProbes {
                    // A single fixed offset can itself alias a periodic function. Check
                    // two incommensurate interior fractions on every flat initial interval.
                    // This reduces phase/grid blind spots; finite probes still cannot
                    // certify arbitrary black-box functions.
                    var aliasWitness: (parameter: Double, state: PointState)?
                    for probeFraction in [0.381_966_011_250_105_1, 1.0 / 3.0] {
                        let probe = interval.left + (interval.right - interval.left) * probeFraction
                        guard probe > interval.left, probe < interval.right else { continue }
                        workRecorder?.aliasWitnessProbeAttempts += 1
                        guard let probeState = evaluate(probe, cacheResult: false) else { continue }
                        switch probeState {
                        case .unsupported(let reason):
                            points[probe] = probeState
                            outputParameters.insert(probe)
                            status = .unsupported(reason)
                            break
                        case .failure(let reason):
                            points[probe] = probeState
                            outputParameters.insert(probe)
                            status = .evaluationFailure(reason)
                            break
                        case .budgetExceeded:
                            status = .budgetExceeded(.maximumEvaluations)
                            break
                        case .notEvaluated:
                            status = .cancelled
                            break
                        case .value, .undefined, .indeterminate, .conditionRejected, .conditionUnknown:
                            let probeDeviation = curveDeviation(
                                left: leftState,
                                probe: probeState,
                                right: rightState,
                                fraction: probeFraction,
                                request: request
                            )
                            if probeDeviation.map({ $0 > tolerance }) ?? true {
                                aliasWitness = (probe, probeState)
                                activateAliasRiskScheduling()
                            }
                        }
                        if case .unsupported = probeState { return buildResult(status) }
                        if case .failure = probeState { return buildResult(status) }
                        if case .budgetExceeded = probeState { return buildResult(.budgetExceeded(.maximumEvaluations)) }
                        if case .notEvaluated = probeState { return buildResult(.cancelled) }
                        if case .budgetExceeded = status { return buildResult(status) }
                        if case .cancelled = status { return buildResult(status) }
                        if case .unsupported = status { return buildResult(status) }
                        if case .evaluationFailure = status { return buildResult(status) }
                        if aliasWitness != nil { break }
                    }
                    if let (probe, probeState) = aliasWitness {
                        if interval.depth >= request.budget.maximumSubdivisionDepth {
                            if case .value = probeState {
                                if status == .completed { status = .partial(.maximumSubdivisionDepth) }
                                diagnostics.append(SamplingDiagnostic(parameterValue: probe, kind: .connectionOmittedAtMaximumDepth))
                                discontinuityBreaks.insert(probe)
                            } else {
                                points[probe] = probeState
                                outputParameters.insert(probe)
                                if status == .completed { status = .partial(.maximumSubdivisionDepth) }
                            }
                            activeInterval = nil
                            continue
                        }
                        guard refinementCount < request.budget.maximumSubdivisions else {
                            status = .budgetExceeded(.maximumSubdivisions)
                            break
                        }
                        points[probe] = probeState
                        outputParameters.insert(probe)
                        refinementCount += 1
                        if schedulesByCurvaturePriority {
                            let parentBound = intervalCurvatureErrorBound
                            curvaturePriorityQueue.insert(PendingCurveInterval(
                                left: interval.left,
                                right: probe,
                                depth: interval.depth + 1,
                                curvatureErrorBound: childCurvatureErrorBound(
                                    parentBound: parentBound,
                                    parentLeft: interval.left,
                                    parentRight: interval.right,
                                    childLeft: interval.left,
                                    childRight: probe
                                )
                            ))
                            curvaturePriorityQueue.insert(PendingCurveInterval(
                                left: probe,
                                right: interval.right,
                                depth: interval.depth + 1,
                                curvatureErrorBound: childCurvatureErrorBound(
                                    parentBound: parentBound,
                                    parentLeft: interval.left,
                                    parentRight: interval.right,
                                    childLeft: probe,
                                    childRight: interval.right
                                )
                            ))
                        } else if schedulesByAnalyticTrigCurvatureBound || schedulesByConditionedCurvaturePriority || schedulesByAliasRisk {
                            intervals.append((interval.left, probe, interval.depth + 1))
                            intervals.append((probe, interval.right, interval.depth + 1))
                        } else {
                            let children = [
                                PendingCurveInterval(
                                    left: interval.left,
                                    right: probe,
                                    depth: interval.depth + 1,
                                    curvatureErrorBound: childCurvatureErrorBound(
                                        parentBound: curvatureErrorBound(interval.left, interval.right),
                                        parentLeft: interval.left,
                                        parentRight: interval.right,
                                        childLeft: interval.left,
                                        childRight: probe
                                    )
                                ),
                                PendingCurveInterval(
                                    left: probe,
                                    right: interval.right,
                                    depth: interval.depth + 1,
                                    curvatureErrorBound: childCurvatureErrorBound(
                                        parentBound: curvatureErrorBound(interval.left, interval.right),
                                        parentLeft: interval.left,
                                        parentRight: interval.right,
                                        childLeft: probe,
                                        childRight: interval.right
                                    )
                                ),
                            ]
                            let pending = intervals.map {
                                PendingCurveInterval(left: $0.left, right: $0.right, depth: $0.depth)
                            } + children
                            let bounds = curvaturePriorityEligible
                                ? pending.map { curvatureErrorBound($0.left, $0.right) }
                                : []
                            if curvaturePriorityEligible, bounds.allSatisfy({ $0 != nil }) {
                                // A confirmed off-center witness shows the current traversal
                                // encountered aliasing; only then pay for a domain-wide
                                // curvature-priority queue, and only with bounds everywhere.
                                for (work, bound) in zip(pending, bounds) {
                                    curvaturePriorityQueue.insert(PendingCurveInterval(
                                        left: work.left,
                                        right: work.right,
                                        depth: work.depth,
                                        curvatureErrorBound: bound
                                    ))
                                }
                                intervals.removeAll(keepingCapacity: true)
                                schedulesByCurvaturePriority = true
                            } else {
                                intervals.append((children[0].left, children[0].right, children[0].depth))
                                intervals.append((children[1].left, children[1].right, children[1].depth))
                            }
                        }
                        continue
                    }
                }
            }
            let rangeEnvelopeRequiresRefinement = (intervalRangeEnvelopeExceedsTolerance
                || intervalMayContainUndefinedValues)
                && !supportedAnalyticBoundMeetsTolerance
            var shouldSplit = potentialPole != nil
                || rangeEnvelopeRequiresRefinement
                || (intervalValueRangeExceedsEndpointHull && !supportedAnalyticBoundMeetsTolerance)
                || (deviation.map { $0 > tolerance } ?? true)
                || (cuspInterpolationErrorBound.map { $0 > tolerance } ?? false)
                || (affineFractionalEndpointInterpolationErrorBound.map { $0 > tolerance } ?? false)
                || (squareRootAffineInterpolationErrorBound.map { $0 > tolerance } ?? false)
            if schedulesByCurvaturePriority,
               activeCuspTemplate?.interpolationBound(over: interval.left...interval.right) == nil {
                if let bound = intervalCurvatureErrorBound {
                    if bound > tolerance { shouldSplit = true }
                } else {
                    // Unknown queue entries cannot be accepted by a finite
                    // midpoint observation alone.
                    shouldSplit = true
                }
            }
            let intervalErrorBound: Double?
            if let cuspInterpolationErrorBound {
                intervalErrorBound = cuspInterpolationErrorBound
            } else if let affineFractionalEndpointInterpolationErrorBound {
                intervalErrorBound = affineFractionalEndpointInterpolationErrorBound
            } else if let squareRootAffineInterpolationErrorBound {
                intervalErrorBound = squareRootAffineInterpolationErrorBound
            } else if let knownTrigCurvatureBound {
                let yScale = request.viewport.map {
                    let conservativeRange = ($0.yRange.upperBound - $0.yRange.lowerBound).nextDown
                    return ($0.pixelHeight / conservativeRange).nextUp
                } ?? 1
                let width = (interval.right - interval.left).nextUp
                let squaredWidth = (width * width).nextUp
                intervalErrorBound = ((yScale * knownTrigCurvatureBound).nextUp * squaredWidth / 8).nextUp
            } else if schedulesByCurvaturePriority {
                intervalErrorBound = nil
            } else if !shouldSplit {
                intervalErrorBound = curvatureErrorBound(interval.left, interval.right)
            } else {
                intervalErrorBound = nil
            }
            if let intervalErrorBound, intervalErrorBound > tolerance { shouldSplit = true }
            if traceAdaptiveIntervals {
                workRecorder?.recordAdaptiveIntervalTrace(
                    "decision|\(interval.left)...\(interval.right)@\(interval.depth)|mode=\(schedulerMode)|split=\(shouldSplit)|deviation=\(String(describing: deviation))|cuspBound=\(String(describing: cuspInterpolationErrorBound))|affineFractionalEndpointBound=\(String(describing: affineFractionalEndpointInterpolationErrorBound))|intervalBound=\(String(describing: intervalErrorBound))|range=\(intervalRangeEnvelopeExceedsTolerance)|undefined=\(intervalMayContainUndefinedValues)"
                )
            }
            guard shouldSplit else {
                if case .value = leftState, case .value = midpointState, case .value = rightState {
                    producerTrace?.spans.append(CurveProducerOpenSpan(
                        lower: interval.left, upper: interval.right,
                        disposition: .covered(bound: intervalErrorBound, observedDeviation: deviation)
                    ))
                }
                activeInterval = nil
                continue
            }

            if case .conditionUnknown = leftState,
               case .conditionUnknown = midpointState,
               case .conditionUnknown = rightState {
                activeInterval = nil
                continue
            }

            if case .indeterminate = leftState {
                outputParameters.insert(midpoint)
                activeInterval = nil
                continue
            }
            if case .indeterminate = rightState {
                outputParameters.insert(midpoint)
                activeInterval = nil
                continue
            }

            switch midpointState {
            case .undefined, .indeterminate, .conditionRejected, .conditionUnknown:
                points[midpoint] = midpointState
                outputParameters.insert(midpoint)
            case .value, .unsupported, .failure, .budgetExceeded, .notEvaluated:
                break
            }
            if interval.depth >= request.budget.maximumSubdivisionDepth {
                if traceAdaptiveIntervals {
                    workRecorder?.recordAdaptiveIntervalTrace(
                        "depth-stop|\(interval.left)...\(interval.right)@\(interval.depth)|left=\(String(describing: leftState))|mid=\(String(describing: midpointState))|right=\(String(describing: rightState))|bound=\(String(describing: intervalErrorBound))"
                    )
                }
                if let potentialPole {
                    let parameter = potentialPole.lowerBound / 2 + potentialPole.upperBound / 2
                    if status == .completed { status = .partial(.maximumSubdivisionDepth) }
                    diagnostics.append(SamplingDiagnostic(
                        parameterValue: parameter,
                        kind: .connectionOmittedAtMaximumDepth
                    ))
                    discontinuityBreaks.insert(potentialPole.lowerBound)
                    discontinuityBreaks.insert(potentialPole.upperBound)
                    activeInterval = nil
                    continue
                }
                depthLimitedIntervals.append(PendingCurveInterval(
                    left: interval.left,
                    right: interval.right,
                    depth: interval.depth,
                    curvatureErrorBound: intervalCurvatureErrorBound
                ))
                if case .value = leftState, case .value = midpointState, case .value = rightState {
                    if status == .completed { status = .partial(.maximumSubdivisionDepth) }
                    diagnostics.append(SamplingDiagnostic(parameterValue: midpoint, kind: .connectionOmittedAtMaximumDepth))
                    outputParameters.remove(midpoint)
                    discontinuityBreaks.insert(midpoint)
                } else if status == .completed {
                    points[midpoint] = midpointState
                    status = .partial(.maximumSubdivisionDepth)
                } else {
                    points[midpoint] = midpointState
                }
                activeInterval = nil
                continue
            }
            guard refinementCount < request.budget.maximumSubdivisions else {
                points[midpoint] = midpointState
                var pendingCells: [(left: Double, right: Double)]
                if schedulesByCurvaturePriority {
                    pendingCells = curvaturePriorityQueue.intervalsRequiringRefinement(over: tolerance).map {
                        (left: $0.left, right: $0.right)
                    }
                } else {
                    pendingCells = Array(intervals.dropFirst(intervalHead)).map {
                        (left: $0.left, right: $0.right)
                    }
                    if offscreenHead < offscreenIntervals.count {
                        pendingCells.append(contentsOf: offscreenIntervals.dropFirst(offscreenHead).map {
                            (left: $0.left, right: $0.right)
                        })
                    }
                }
                let allPendingCells = pendingCells
                if !schedulesByCurvaturePriority {
                    pendingCells = pendingCells.filter { cell in
                        guard let bound = conditionalPendingCellBound(cell.left, cell.right) else { return true }
                        return bound > tolerance
                    }
                }
                pendingCells.append((left: interval.left, right: interval.right))
                for cell in pendingCells where cell.left < cell.right {
                    outputOnlyUnresolvedBreaks.insert(cell.right)
                }
                omitUnresolvedPoleCells([(left: interval.left, right: interval.right)] + allPendingCells)
                status = .budgetExceeded(.maximumSubdivisions)
                break
            }
            if traceAdaptiveIntervals {
                workRecorder?.recordAdaptiveIntervalTrace(
                    "refine|\(interval.left)...\(interval.right)@\(interval.depth)|mid=\(midpoint)|mode=\(schedulerMode)"
                )
            }
            outputParameters.insert(midpoint)
            points[midpoint] = midpointState
            refinementCount += 1
            if schedulesByCurvaturePriority {
                curvaturePriorityQueue.insert(PendingCurveInterval(
                    left: interval.left,
                    right: midpoint,
                    depth: interval.depth + 1,
                    curvatureErrorBound: childCurvatureErrorBound(
                        parentBound: intervalCurvatureErrorBound,
                        parentLeft: interval.left,
                        parentRight: interval.right,
                        childLeft: interval.left,
                        childRight: midpoint
                    )
                ))
                curvaturePriorityQueue.insert(PendingCurveInterval(
                    left: midpoint,
                    right: interval.right,
                    depth: interval.depth + 1,
                    curvatureErrorBound: childCurvatureErrorBound(
                        parentBound: intervalCurvatureErrorBound,
                        parentLeft: interval.left,
                        parentRight: interval.right,
                        childLeft: midpoint,
                        childRight: interval.right
                    )
                ))
            } else {
                enqueueFIFOInterval(interval.left, midpoint, depth: interval.depth + 1)
                enqueueFIFOInterval(midpoint, interval.right, depth: interval.depth + 1)
            }
            activeInterval = nil
        }
        if !depthLimitedIntervals.isEmpty, status == .completed {
            status = .partial(.maximumSubdivisionDepth)
        }
        if aliasProbeBudgetUnavailable, status == .completed {
            status = .budgetExceeded(.maximumEvaluations)
        }
        return buildResult(status)
    }

    private typealias PointState = AdaptiveCurvePointState

    private func isValue(_ state: PointState) -> Bool {
        if case .value = state { return true }
        return false
    }

    private static func evaluationCost(for request: CurveSamplingRequest) -> Int {
        let scalarCost: Int
        switch request.definition {
        case .parametric(let x, let y) where x == y: scalarCost = 1
        case .explicit, .parametric, .polar, .implicit: scalarCost = request.definition.expressions.count
        }
        return scalarCost + (request.domainCondition == nil ? 0 : 1)
    }

    private static func hasTrivialLinearImage(_ request: CurveSamplingRequest) -> Bool {
        let variable = Expr.symbol(request.independentVariable)
        switch request.definition {
        case .explicit(let expression):
            return expression == variable || isNumber(expression)
        case .parametric(let x, let y):
            return (x == variable || isNumber(x)) && (y == variable || isNumber(y))
        case .polar, .implicit:
            return false
        }
    }

    /// For an explicit `sin(a*x+b)` or `cos(a*x+b)`, |f''| <= a². The resulting
    /// interpolation bound closes the grid-alias blind spot for this recognized
    /// family, conditional on the injected evaluator honoring the Expr semantics.
    private static func knownExplicitTrigCurvatureBound(for request: CurveSamplingRequest) -> Double? {
        guard request.domainCondition == nil,
              case .explicit(let expression) = request.definition else { return nil }
        let argument: Expr
        switch expression {
        case .sine(let value), .cosine(let value): argument = value
        default: return nil
        }
        guard let form = affineForm(of: argument, variable: request.independentVariable) else { return nil }
        let slopeUpperBound = form.slope.magnitudeUpperBound
        let bound = (slopeUpperBound * slopeUpperBound).nextUp
        return bound.isNaN ? .infinity : bound
    }

    /// For coordinates `(cos(g(t)), sin(g(t)))` or the swapped form with the exact
    /// same affine argument, `||r''(t)|| = |g'(t)|²`. This avoids the sqrt(2)
    /// overestimate from bounding the two coordinates independently.
    private static func sharedAffineSineCosineCurvatureBound(
        x: Expr, y: Expr, variable: Symbol
    ) -> Double? {
        let argument: Expr
        switch (x, y) {
        case (.cosine(let xArgument), .sine(let yArgument)) where xArgument == yArgument:
            argument = xArgument
        case (.sine(let xArgument), .cosine(let yArgument)) where xArgument == yArgument:
            argument = xArgument
        default:
            return nil
        }
        guard let affine = affineForm(of: argument, variable: variable) else { return nil }
        let slope = affine.slope.magnitudeUpperBound
        let bound = (slope * slope).nextUp
        return bound.isFinite ? bound : nil
    }

    private static func domainConditionGuaranteedSatisfied(for request: CurveSamplingRequest) -> Bool {
        isGuaranteedSatisfied(
            request.domainCondition,
            variable: request.independentVariable,
            over: request.domain.lowerBound...request.domain.upperBound
        )
    }

    /// Finds provable real poles caused by affine division denominators or negative
    /// integer powers. A simple threshold condition can exclude roots outside its
    /// conservative active interval; unknown/disconnected conditions retain all
    /// candidate breaks because exclusion has not been proved.
    private static func knownAffinePoleRanges(for request: CurveSamplingRequest) -> [ClosedRange<Double>] {
        let domain = request.domain.lowerBound...request.domain.upperBound
        let potentialRanges = request.definition.expressions
            .flatMap { affinePoleRanges(in: $0, variable: request.independentVariable) }
            .filter { $0.upperBound > domain.lowerBound && $0.lowerBound < domain.upperBound }
        guard let condition = request.domainCondition else { return potentialRanges }
        guard let activeInterval = conditionActiveInterval(
            condition, variable: request.independentVariable, within: domain
        ) else {
            // Unknown/disconnected conditions cannot prove a pole excluded. Keep the
            // conservative break until a richer active-set analyzer is available.
            return potentialRanges
        }
        return potentialRanges.filter {
            $0.upperBound > activeInterval.lowerBound && $0.lowerBound < activeInterval.upperBound
        }
    }

    /// Proves an interval's open interior lies outside the real domain of a
    /// mandatory affine square-root subexpression. A root at an interval edge
    /// is allowed: its endpoint can still be sampled and used by the adjacent
    /// defined-side cell. Intervals that straddle the root remain unresolved.
    private static func isOutsideAffineSquareRootDomain(
        in expressions: [Expr],
        variable: Symbol,
        over interval: ClosedRange<Double>
    ) -> Bool {
        func containsExcludedSquareRootSide(
            _ expression: Expr,
            allowNonPointBoundaryPruning: Bool
        ) -> Bool {
            switch expression {
            case .unary(.squareRoot, let radicand):
                if let affine = affineForm(of: radicand, variable: variable),
                   !affine.slope.isZero,
                   let root = affineSquareRootZeroRange(of: radicand, variable: variable) {
                    let boundaryIsRepresentable = root.lowerBound == root.upperBound
                    if (boundaryIsRepresentable || allowNonPointBoundaryPruning),
                       affine.slope.value.numerator > 0,
                       interval.lowerBound < root.lowerBound,
                       interval.upperBound <= root.lowerBound {
                        // With a non-point enclosure, even the cell endpoint
                        // is strictly below the exact root. For a point root,
                        // only the open interior is excluded; the root endpoint
                        // remains defined.
                        return true
                    }
                    if (boundaryIsRepresentable || allowNonPointBoundaryPruning),
                       affine.slope.value.numerator < 0,
                       interval.lowerBound >= root.upperBound,
                       interval.upperBound > root.upperBound {
                        return true
                    }
                }
                return containsExcludedSquareRootSide(
                    radicand,
                    allowNonPointBoundaryPruning: false
                )
            case .unary(_, let operand), .sine(let operand), .cosine(let operand),
                 .tangent(let operand), .hyperbolicSine(let operand), .hyperbolicCosine(let operand),
                 .hyperbolicTangent(let operand), .arctangent(let operand), .exponential(let operand),
                 .naturalLogarithm(let operand), .absoluteValue(let operand), .floor(let operand),
                 .ceiling(let operand), .sign(let operand):
                return containsExcludedSquareRootSide(
                    operand,
                    allowNonPointBoundaryPruning: false
                )
            case .binary(_, let lhs, let rhs), .logarithm(base: let lhs, argument: let rhs),
                 .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
                return containsExcludedSquareRootSide(
                    lhs,
                    allowNonPointBoundaryPruning: false
                ) || containsExcludedSquareRootSide(
                    rhs,
                    allowNonPointBoundaryPruning: false
                )
            case .number, .pi, .symbol:
                return false
            }
        }
        return expressions.contains { expression in
            let hasDirectAffineSquareRoot: Bool
            if case .unary(.squareRoot, let radicand) = expression {
                hasDirectAffineSquareRoot = affineForm(of: radicand, variable: variable) != nil
            } else {
                hasDirectAffineSquareRoot = false
            }
            // Recursive non-point pruning changed the pending-work ordering of
            // composed curves and broke their continuation contract. Keep that
            // case conservative until its resumable state can represent pruned
            // subexpression domains without losing queued work.
            return containsExcludedSquareRootSide(
                expression,
                allowNonPointBoundaryPruning: hasDirectAffineSquareRoot
            )
        }
    }

    /// Returns a representable split witness for an affine square-root
    /// boundary. Exact roots use the root itself; a non-point enclosure uses
    /// its two endpoints in consecutive splits to isolate the unresolved
    /// interval. Non-point splitting is enabled only for a direct coordinate
    /// expression, preserving continuation order for composed curves.
    private static func affineSquareRootRootInside(
        in expressions: [Expr],
        variable: Symbol,
        over interval: ClosedRange<Double>
    ) -> (parameter: Double, isolatesNonPointEnclosure: Bool)? {
        func rootInside(
            _ expression: Expr,
            allowNonPointBoundarySplit: Bool
        ) -> (parameter: Double, isolatesNonPointEnclosure: Bool)? {
            switch expression {
            case .unary(.squareRoot, let radicand):
                if let affine = affineForm(of: radicand, variable: variable),
                   !affine.slope.isZero,
                   let root = allowNonPointBoundarySplit
                    ? affineSquareRootZeroRange(of: radicand, variable: variable)
                    : affineZeroRange(of: radicand, variable: variable) {
                    if root.lowerBound == root.upperBound,
                       root.lowerBound > interval.lowerBound,
                       root.upperBound < interval.upperBound {
                        return (root.lowerBound, false)
                    }
                    if allowNonPointBoundarySplit, root.lowerBound < root.upperBound {
                        if root.lowerBound > interval.lowerBound,
                           root.lowerBound < interval.upperBound {
                            return (root.lowerBound, true)
                        }
                        if root.upperBound > interval.lowerBound,
                           root.upperBound < interval.upperBound {
                            return (root.upperBound, true)
                        }
                    }
                }
                return rootInside(radicand, allowNonPointBoundarySplit: false)
            case .unary(_, let operand), .sine(let operand), .cosine(let operand),
                 .tangent(let operand), .hyperbolicSine(let operand), .hyperbolicCosine(let operand),
                 .hyperbolicTangent(let operand), .arctangent(let operand), .exponential(let operand),
                 .naturalLogarithm(let operand), .absoluteValue(let operand), .floor(let operand),
                 .ceiling(let operand), .sign(let operand):
                return rootInside(operand, allowNonPointBoundarySplit: false)
            case .binary(_, let lhs, let rhs), .logarithm(base: let lhs, argument: let rhs),
                 .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
                return rootInside(lhs, allowNonPointBoundarySplit: false)
                    ?? rootInside(rhs, allowNonPointBoundarySplit: false)
            case .number, .pi, .symbol:
                return nil
            }
        }
        return expressions.lazy.compactMap { expression in
            let allowNonPointBoundarySplit: Bool
            if case .unary(.squareRoot, let radicand) = expression {
                allowNonPointBoundarySplit = affineForm(of: radicand, variable: variable) != nil
            } else {
                allowNonPointBoundarySplit = false
            }
            return rootInside(
                expression,
                allowNonPointBoundarySplit: allowNonPointBoundarySplit
            )
        }.first
    }

    private static func affinePoleRanges(in expression: Expr, variable: Symbol) -> [ClosedRange<Double>] {
        switch expression {
        case .unary(_, let operand), .sine(let operand), .cosine(let operand),
                 .tangent(let operand), .hyperbolicSine(let operand), .hyperbolicCosine(let operand),
                 .hyperbolicTangent(let operand), .arctangent(let operand), .exponential(let operand),
                 .naturalLogarithm(let operand), .absoluteValue(let operand), .floor(let operand),
                 .ceiling(let operand), .sign(let operand):
            return affinePoleRanges(in: operand, variable: variable)
        case .binary(.divide, let numerator, let denominator):
            var ranges = affinePoleRanges(in: numerator, variable: variable)
            ranges.append(contentsOf: affinePoleRanges(in: denominator, variable: variable))
            if let zero = affineZeroRange(of: denominator, variable: variable) {
                ranges.append(zero)
            }
            return ranges
        case .binary(.power, let base, let exponent):
            var ranges = affinePoleRanges(in: base, variable: variable)
            ranges.append(contentsOf: affinePoleRanges(in: exponent, variable: variable))
            if isNegativeIntegerExponent(exponent),
               let zero = affineZeroRange(of: base, variable: variable) {
                ranges.append(zero)
            }
            return ranges
        case .binary(_, let lhs, let rhs), .logarithm(base: let lhs, argument: let rhs),
                 .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
            return affinePoleRanges(in: lhs, variable: variable)
                + affinePoleRanges(in: rhs, variable: variable)
        case .number, .pi, .symbol:
            return []
        }
    }

    /// Extracts only the subexpressions whose zero sets can make a typed expression
    /// undefined. This request-level work is reused for every interval.
    private static func poleSensitiveExpressions(in expression: Expr) -> [Expr] {
        var result: [Expr] = []
        func visit(_ node: Expr) {
            switch node {
            case .unary(_, let operand), .sine(let operand), .cosine(let operand),
                 .tangent(let operand), .hyperbolicSine(let operand), .hyperbolicCosine(let operand),
                 .hyperbolicTangent(let operand), .arctangent(let operand), .exponential(let operand),
                 .naturalLogarithm(let operand), .absoluteValue(let operand), .floor(let operand),
                 .ceiling(let operand), .sign(let operand):
                visit(operand)
            case .binary(.divide, let numerator, let denominator):
                result.append(denominator)
                visit(numerator)
                visit(denominator)
            case .binary(.power, let base, let exponent):
                if isNegativeIntegerExponent(exponent) { result.append(base) }
                visit(base)
                visit(exponent)
            case .binary(_, let lhs, let rhs), .logarithm(base: let lhs, argument: let rhs),
                 .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
                visit(lhs)
                visit(rhs)
            case .number, .pi, .symbol:
                break
            }
        }
        visit(expression)
        return result
    }

    /// Conservatively detects a division/negative-power denominator whose outward
    /// interval image still contains zero on this cell. Unlike `affinePoleRanges`,
    /// this does not locate a root: the current cell remains unresolved and must be
    /// subdivided or omitted at a configured stopping limit.
    private static func mayContainPole(
        in expressions: [Expr],
        variable: Symbol,
        over interval: ClosedRange<Double>
    ) -> Bool {
        for expression in expressions {
            guard let range = IntervalSecondDerivativeBound.definedValueRange(
                of: expression, variable: variable, over: interval
            ) else { continue }
            if range.lowerBound <= 0 && range.upperBound >= 0 { return true }
        }
        return false
    }

    private static func affineZeroRange(of expression: Expr, variable: Symbol) -> ClosedRange<Double>? {
        guard let affine = affineForm(of: expression, variable: variable),
              !affine.slope.isZero,
              let negativeIntercept = Rational.negate(affine.intercept),
              let root = Rational.divide(negativeIntercept, affine.slope) else { return nil }
        return enclosingDoubleInterval(for: root.value)
    }

    /// Produces an adjacent-Double enclosure for a bounded exact affine root
    /// when both ratio operands convert exactly to Binary64. The fused residual
    /// gives the exact sign of numerator - roundedQuotient * denominator. For
    /// larger operands or a zero residual that is not already known exact, use
    /// the generic conservative interval conversion.
    private static func affineSquareRootZeroRange(
        of expression: Expr,
        variable: Symbol
    ) -> ClosedRange<Double>? {
        guard let affine = affineForm(of: expression, variable: variable),
              !affine.slope.isZero,
              let negativeIntercept = Rational.negate(affine.intercept),
              let root = Rational.divide(negativeIntercept, affine.slope) else { return nil }
        let exact = root.value
        if let exactValue = exactlyRepresentableDouble(for: exact) {
            return exactValue...exactValue
        }
        let exactIntegerLimit: UInt64 = 1 << 53
        guard exact.numerator.magnitude <= exactIntegerLimit,
              UInt64(exact.denominator) <= exactIntegerLimit else {
            return enclosingDoubleInterval(for: exact)
        }
        let numerator = Double(exact.numerator)
        let denominator = Double(exact.denominator)
        let quotient = numerator / denominator
        guard quotient.isFinite, quotient.isNormal else {
            return enclosingDoubleInterval(for: exact)
        }
        let residual = numerator.addingProduct(-quotient, denominator)
        guard residual != 0 else { return enclosingDoubleInterval(for: exact) }
        if residual > 0 {
            return quotient...quotient.nextUp
        }
        return quotient.nextDown...quotient
    }

    /// Exact real-arithmetic interpolation bound for `sqrt(affine(x))` on a
    /// cell whose radicand is nonnegative. A root enclosure establishes the
    /// defined side even when the exact root is not representable; the chord
    /// formula itself depends only on the exact endpoint function values.
    private static func squareRootAffineChordErrorBound(
        of expression: Expr,
        variable: Symbol,
        over interval: ClosedRange<Double>,
        endpointValues: (Double, Double)
    ) -> Double? {
        guard case .unary(.squareRoot, let radicand) = expression,
              let affine = affineForm(of: radicand, variable: variable),
              !affine.slope.isZero,
              let rootRange = affineSquareRootZeroRange(of: radicand, variable: variable),
              endpointValues.0.isFinite, endpointValues.1.isFinite,
              endpointValues.0 >= 0, endpointValues.1 >= 0 else { return nil }
        if affine.slope.value.numerator > 0 {
            guard interval.lowerBound >= rootRange.upperBound else { return nil }
        } else {
            guard interval.upperBound <= rootRange.lowerBound else { return nil }
        }

        let sum = (endpointValues.0 + endpointValues.1).nextDown
        guard sum > 0 else { return nil }
        let difference = abs(endpointValues.1 - endpointValues.0).nextUp
        let numerator = (difference * difference).nextUp
        let denominator = (4 * sum).nextDown
        guard denominator > 0 else { return nil }
        let bound = (numerator / denominator).nextUp
        return bound.isFinite ? bound : nil
    }

    /// Request-invariant syntax gate for avoiding per-interval endpoint work on
    /// expressions that contain neither square roots nor supported rational powers.
    private static func containsAffineFractionalEndpointSyntaxCandidate(in expression: Expr) -> Bool {
        switch expression {
        case .binary(.power, _, .number(let exponent))
            where (exponent.numerator == 3 && exponent.denominator == 2)
                || (exponent.numerator == 5 && exponent.denominator == 3):
            return true
        case .unary(.squareRoot, _):
            return true
        case .binary(_, let left, let right), .logarithm(base: let left, argument: let right),
             .minimum(let left, let right), .maximum(let left, let right):
            return containsAffineFractionalEndpointSyntaxCandidate(in: left)
                || containsAffineFractionalEndpointSyntaxCandidate(in: right)
        case .unary(_, let operand):
            return containsAffineFractionalEndpointSyntaxCandidate(in: operand)
        case .sine(let operand), .cosine(let operand), .tangent(let operand),
             .hyperbolicSine(let operand), .hyperbolicCosine(let operand), .hyperbolicTangent(let operand),
             .arctangent(let operand), .exponential(let operand), .naturalLogarithm(let operand),
             .absoluteValue(let operand), .floor(let operand), .ceiling(let operand), .sign(let operand):
            return containsAffineFractionalEndpointSyntaxCandidate(in: operand)
        case .number, .pi, .symbol:
            return false
        }
    }

    /// Conditional real-arithmetic chord bounds for recognized 3/2 and 5/3
    /// affine endpoint families, optionally combined with a C² additive
    /// residual whose interval second derivative is available.
    private static func affineFractionalEndpointChordErrorBound(
        of expression: Expr,
        variable: Symbol,
        over interval: ClosedRange<Double>
    ) -> Double? {
        if let direct = affineFractionalEndpointDirectChordErrorBound(
            of: expression, variable: variable, over: interval
        ) {
            return direct
        }

        var terms: [Expr] = []
        func flattenAdditions(_ term: Expr) {
            if case .binary(.add, let left, let right) = term {
                flattenAdditions(left)
                flattenAdditions(right)
            } else {
                terms.append(term)
            }
        }
        flattenAdditions(expression)
        guard terms.count > 1 else { return nil }

        for cuspIndex in terms.indices {
            guard let cuspBound = affineFractionalEndpointDirectChordErrorBound(
                of: terms[cuspIndex], variable: variable, over: interval
            ) else { continue }
            let residualTerms = terms.enumerated().filter { $0.offset != cuspIndex }.map(\.element)
            guard !residualTerms.isEmpty else { continue }
            let width = (interval.upperBound - interval.lowerBound).nextUp
            guard width.isFinite, width > 0 else { continue }
            let widthSquared = (width * width).nextUp
            var residualBound = 0.0
            var residualIsBounded = true
            for residualTerm in residualTerms {
                let termBound: Double?
                if let endpointCusp = affineFractionalEndpointDirectChordErrorBound(
                    of: residualTerm, variable: variable, over: interval
                ) {
                    termBound = endpointCusp
                } else if let endpointSquareRoot = squareRootAffineEndpointChordErrorBound(
                    of: residualTerm, variable: variable, over: interval
                ) {
                    termBound = endpointSquareRoot
                } else if let secondDerivative = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: residualTerm, variable: variable, over: interval
                ), secondDerivative.isFinite, secondDerivative >= 0 {
                    termBound = ((secondDerivative * widthSquared).nextUp / 8).nextUp
                } else {
                    termBound = nil
                }
                guard let termBound, termBound.isFinite, termBound >= 0 else {
                    residualIsBounded = false
                    break
                }
                residualBound = (residualBound + termBound).nextUp
            }
            guard residualIsBounded, residualBound.isFinite else { continue }
            let combined = (cuspBound + residualBound).nextUp
            if combined.isFinite { return combined }
        }
        return nil
    }

    /// Conditional real-arithmetic interpolation bound for `sqrt(q(x))` when
    /// q is affine, nonnegative on the cell, and its exactly representable root
    /// is one cell endpoint. On a root-touching interval of width h, the maximum
    /// deviation between sqrt(q) and its endpoint chord is sqrt(|q'| h) / 4.
    private static func squareRootAffineEndpointChordErrorBound(
        of expression: Expr,
        variable: Symbol,
        over interval: ClosedRange<Double>
    ) -> Double? {
        guard case .unary(.squareRoot, let radicand) = expression,
              let affine = affineForm(of: radicand, variable: variable),
              !affine.slope.isZero,
              let rootRange = affineZeroRange(of: radicand, variable: variable),
              rootRange.lowerBound == rootRange.upperBound else { return nil }
        let root = rootRange.lowerBound
        guard root == interval.lowerBound || root == interval.upperBound else { return nil }
        if affine.slope.value.numerator > 0 {
            guard interval.lowerBound >= root else { return nil }
        } else {
            guard interval.upperBound <= root else { return nil }
        }
        let slope = affine.slope.magnitudeUpperBound
        let width = (interval.upperBound - interval.lowerBound).nextUp
        guard slope.isFinite, slope > 0, width.isFinite, width > 0 else { return nil }
        let scaledWidth = (slope * width).nextUp
        let bound = (sqrt(scaledWidth).nextUp / 4).nextUp
        return bound.isFinite ? bound : nil
    }

    /// The 3/2 path also accepts `c * sqrt(affine(x)^3)` and the structurally
    /// repeated `c * q * sqrt(q)` tree. The 5/3 path accepts a direct exact
    /// rational power node and uses the looser sufficient coefficient 1/5.
    /// This direct-term path intentionally does not unwrap sums.
    private static func affineFractionalEndpointDirectChordErrorBound(
        of expression: Expr,
        variable: Symbol,
        over interval: ClosedRange<Double>
    ) -> Double? {
        enum PowerFamily {
            case threeHalves
            case fiveThirds
        }
        let coefficient: ExactNumber
        let affineBase: Expr
        let productFactors = Self.twoFactorProduct(of: expression)
        var recognized: (coefficient: ExactNumber, base: Expr, power: PowerFamily)?
        if let productFactors {
            for index in productFactors.indices {
                guard case .number(let value) = productFactors[index] else { continue }
                let factor = productFactors[index == 0 ? 1 : 0]
                switch factor {
                case .unary(.squareRoot, let radicand):
                    guard case .binary(.power, let base, .number(let exponent)) = radicand,
                          exponent.numerator == 3, exponent.denominator == 1 else { continue }
                    recognized = (value, base, .threeHalves)
                case .binary(.power, let base, .number(let exponent))
                    where exponent.numerator == 3 && exponent.denominator == 2:
                    recognized = (value, base, .threeHalves)
                case .binary(.power, let base, .number(let exponent))
                    where exponent.numerator == 5 && exponent.denominator == 3:
                    recognized = (value, base, .fiveThirds)
                default:
                    continue
                }
                break
            }
        }
        if case nil = recognized {
            for factors in Self.associatedThreeFactorProducts(of: expression) {
                for index in factors.indices {
                    guard case .number(let value) = factors[index] else { continue }
                    let remaining = factors.enumerated().filter { $0.offset != index }.map(\.element)
                    for factorIndex in remaining.indices {
                        guard case .unary(.squareRoot, let squareRootBase) = remaining[factorIndex] else {
                            continue
                        }
                        let other = remaining[factorIndex == 0 ? 1 : 0]
                        guard other == squareRootBase else { continue }
                        recognized = (value, squareRootBase, .threeHalves)
                        break
                    }
                    if case .some = recognized { break }
                }
                if case .some = recognized { break }
            }
        }
        guard let recognized else { return nil }
        coefficient = recognized.coefficient
        affineBase = recognized.base
        guard let affine = affineForm(of: affineBase, variable: variable),
        !affine.slope.isZero,
        let rootRange = affineZeroRange(of: affineBase, variable: variable),
        rootRange.lowerBound == rootRange.upperBound else { return nil }
        let root = rootRange.lowerBound
        let isOnDefinedRootSide = affine.slope.value.numerator > 0
            ? interval.lowerBound >= root
            : interval.upperBound <= root
        guard isOnDefinedRootSide else { return nil }

        let coefficientMagnitude = Rational(value: coefficient).magnitudeUpperBound
        let slopeMagnitude = affine.slope.magnitudeUpperBound
        let width = (interval.upperBound - interval.lowerBound).nextUp
        guard width.isFinite, width > 0 else { return nil }
        let bound: Double
        switch recognized.power {
        case .threeHalves:
            let slopeThreeHalves = (slopeMagnitude * sqrt(slopeMagnitude)).nextUp
            let amplitude = (coefficientMagnitude * slopeThreeHalves).nextUp
            guard amplitude.isFinite, amplitude > 0 else { return nil }
            let widthThreeHalves = (width * sqrt(width)).nextUp
            let numerator = ((4 * amplitude).nextUp * widthThreeHalves).nextUp
            bound = (numerator / 27).nextUp
        case .fiveThirds:
            // For A·|x-r|^(5/3), the root-adjacent chord error coefficient is
            // (2/5)(3/5)^(3/2) < 1/5. Every later cell has
            // |f''|h²/8 ≤ (5/36)A h^(5/3) < (1/5)A h^(5/3).
            // Bound |m|^(5/3) by max(1,|m|²), and h^(5/3) by h^(3/2)
            // when h≤1 or h² otherwise, avoiding fractional libm powers.
            let slopeSquared = (slopeMagnitude * slopeMagnitude).nextUp
            let amplitude = (coefficientMagnitude * max(1, slopeSquared)).nextUp
            guard amplitude.isFinite, amplitude > 0 else { return nil }
            let widthPowerUpper: Double
            if width <= 1 {
                widthPowerUpper = (width * sqrt(width)).nextUp
            } else {
                widthPowerUpper = (width * width).nextUp
            }
            bound = ((amplitude * widthPowerUpper).nextUp / 5).nextUp
        }
        return bound.isFinite ? bound : nil
    }

    private static func twoFactorProduct(of expression: Expr) -> [Expr]? {
        guard case .binary(.multiply, let left, let right) = expression else { return nil }
        return [left, right]
    }

    /// Exposes only one multiplication association level. This keeps an affine
    /// base such as `2 * (x-r)` intact while recognizing `c * base * sqrt(base)`.
    private static func associatedThreeFactorProducts(of expression: Expr) -> [[Expr]] {
        guard case .binary(.multiply, let left, let right) = expression else { return [] }
        var products: [[Expr]] = []
        if case .binary(.multiply, let first, let second) = left {
            products.append([first, second, right])
        }
        if case .binary(.multiply, let first, let second) = right {
            products.append([left, first, second])
        }
        return products
    }

    private static func isNegativeIntegerExponent(_ expression: Expr) -> Bool {
        switch expression {
        case .number(let value):
            return value.denominator == 1 && value.numerator < 0
        case .unary(.positive, let operand):
            return isNegativeIntegerExponent(operand)
        case .unary(.negate, .number(let value)):
            return value.denominator == 1 && value.numerator > 0
        default:
            return false
        }
    }

    private struct Rational: Sendable {
        let value: ExactNumber

        static let zero = Rational(value: try! ExactNumber(numerator: 0))
        static let one = Rational(value: try! ExactNumber(numerator: 1))

        var isZero: Bool { value.numerator == 0 }

        var magnitudeUpperBound: Double {
            guard value.numerator != 0 else { return 0 }
            let numeratorUpper = Double(value.numerator.magnitude).nextUp
            let denominatorLower = Double(value.denominator).nextDown
            return (numeratorUpper / denominatorLower).nextUp
        }

        static func add(_ lhs: Rational, _ rhs: Rational) -> Rational? {
            let lhsProduct = lhs.value.numerator.multipliedReportingOverflow(by: rhs.value.denominator)
            let rhsProduct = rhs.value.numerator.multipliedReportingOverflow(by: lhs.value.denominator)
            let numerator = lhsProduct.partialValue.addingReportingOverflow(rhsProduct.partialValue)
            let denominator = lhs.value.denominator.multipliedReportingOverflow(by: rhs.value.denominator)
            guard !lhsProduct.overflow, !rhsProduct.overflow, !numerator.overflow, !denominator.overflow,
                  let value = try? ExactNumber(numerator: numerator.partialValue, denominator: denominator.partialValue) else { return nil }
            return Rational(value: value)
        }

        static func subtract(_ lhs: Rational, _ rhs: Rational) -> Rational? {
            let negative = rhs.value.numerator.multipliedReportingOverflow(by: -1)
            guard !negative.overflow,
                  let negated = try? ExactNumber(numerator: negative.partialValue, denominator: rhs.value.denominator) else { return nil }
            return add(lhs, Rational(value: negated))
        }

        static func multiply(_ lhs: Rational, _ rhs: Rational) -> Rational? {
            let numerator = lhs.value.numerator.multipliedReportingOverflow(by: rhs.value.numerator)
            let denominator = lhs.value.denominator.multipliedReportingOverflow(by: rhs.value.denominator)
            guard !numerator.overflow, !denominator.overflow,
                  let value = try? ExactNumber(numerator: numerator.partialValue, denominator: denominator.partialValue) else { return nil }
            return Rational(value: value)
        }

        static func divide(_ lhs: Rational, _ rhs: Rational) -> Rational? {
            guard !rhs.isZero else { return nil }
            let numerator = lhs.value.numerator.multipliedReportingOverflow(by: rhs.value.denominator)
            let denominator = lhs.value.denominator.multipliedReportingOverflow(by: rhs.value.numerator)
            guard !numerator.overflow, !denominator.overflow,
                  let value = try? ExactNumber(numerator: numerator.partialValue, denominator: denominator.partialValue) else { return nil }
            return Rational(value: value)
        }

        static func negate(_ value: Rational) -> Rational? {
            let numerator = value.value.numerator.multipliedReportingOverflow(by: -1)
            guard !numerator.overflow,
                  let exact = try? ExactNumber(numerator: numerator.partialValue, denominator: value.value.denominator) else { return nil }
            return Rational(value: exact)
        }
    }

    private static func affineForm(of expression: Expr, variable: Symbol) -> (slope: Rational, intercept: Rational)? {
        switch expression {
        case .number(let number):
            let constant = Rational(value: number)
            return (Rational.zero, constant)
        case .symbol(let symbol):
            return symbol == variable ? (Rational.one, Rational.zero) : nil
        case .unary(.positive, let operand):
            return affineForm(of: operand, variable: variable)
        case .unary(.negate, let operand):
            guard let form = affineForm(of: operand, variable: variable) else { return nil }
            guard let slope = Rational.negate(form.slope),
                  let intercept = Rational.negate(form.intercept) else { return nil }
            return (slope, intercept)
        case .binary(.add, let lhs, let rhs), .binary(.subtract, let lhs, let rhs):
            guard let left = affineForm(of: lhs, variable: variable),
                  let right = affineForm(of: rhs, variable: variable) else { return nil }
            let isAddition = if case .binary(.add, _, _) = expression { true } else { false }
            let combine = isAddition ? Rational.add : Rational.subtract
            guard let slope = combine(left.slope, right.slope),
                  let intercept = combine(left.intercept, right.intercept) else { return nil }
            return (slope, intercept)
        case .binary(.multiply, let lhs, let rhs):
            guard let left = affineForm(of: lhs, variable: variable),
                  let right = affineForm(of: rhs, variable: variable) else { return nil }
            if left.slope.isZero {
                guard let slope = Rational.multiply(left.intercept, right.slope),
                      let intercept = Rational.multiply(left.intercept, right.intercept) else { return nil }
                return (slope, intercept)
            }
            if right.slope.isZero {
                guard let slope = Rational.multiply(right.intercept, left.slope),
                      let intercept = Rational.multiply(right.intercept, left.intercept) else { return nil }
                return (slope, intercept)
            }
            return nil
        case .binary(.divide, let lhs, let rhs):
            guard let left = affineForm(of: lhs, variable: variable),
                  let right = affineForm(of: rhs, variable: variable),
                  right.slope.isZero,
                  let slope = Rational.divide(left.slope, right.intercept),
                  let intercept = Rational.divide(left.intercept, right.intercept) else { return nil }
            return (slope, intercept)
        case .unary(.squareRoot, _), .binary(.power, _, _), .sine, .cosine, .tangent,
             .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .arctangent,
             .exponential, .naturalLogarithm, .absoluteValue, .logarithm, .floor,
             .ceiling, .sign, .minimum, .maximum:
            return nil
        case .pi:
            return nil
        }
    }

    /// Double-valued affine recognition is used only to admit constant `pi`
    /// factors that the exact Rational form cannot represent. The returned
    /// coefficients select a candidate family; the interval derivative
    /// evaluator still supplies the outward-rounded curvature upper bound.
    private static func affineDoubleForm(of expression: Expr, variable: Symbol) -> (slope: Double, intercept: Double)? {
        switch expression {
        case .number(let number):
            let value = Double(number.numerator) / Double(number.denominator)
            return value.isFinite ? (0, value) : nil
        case .pi:
            return (0, Double.pi)
        case .symbol(let symbol):
            return symbol == variable ? (1, 0) : nil
        case .unary(.positive, let operand):
            return affineDoubleForm(of: operand, variable: variable)
        case .unary(.negate, let operand):
            guard let form = affineDoubleForm(of: operand, variable: variable) else { return nil }
            return (-form.slope, -form.intercept)
        case .binary(.add, let lhs, let rhs), .binary(.subtract, let lhs, let rhs):
            guard let left = affineDoubleForm(of: lhs, variable: variable),
                  let right = affineDoubleForm(of: rhs, variable: variable) else { return nil }
            let subtracting: Bool
            if case .binary(.subtract, _, _) = expression { subtracting = true } else { subtracting = false }
            let sign = subtracting ? -1.0 : 1.0
            let slope = left.slope + sign * right.slope
            let intercept = left.intercept + sign * right.intercept
            return slope.isFinite && intercept.isFinite ? (slope, intercept) : nil
        case .binary(.multiply, let lhs, let rhs):
            guard let left = affineDoubleForm(of: lhs, variable: variable),
                  let right = affineDoubleForm(of: rhs, variable: variable) else { return nil }
            if left.slope == 0 {
                let slope = left.intercept * right.slope
                let intercept = left.intercept * right.intercept
                return slope.isFinite && intercept.isFinite ? (slope, intercept) : nil
            }
            if right.slope == 0 {
                let slope = right.intercept * left.slope
                let intercept = right.intercept * left.intercept
                return slope.isFinite && intercept.isFinite ? (slope, intercept) : nil
            }
            return nil
        case .binary(.divide, let lhs, let rhs):
            guard let left = affineDoubleForm(of: lhs, variable: variable),
                  let right = affineDoubleForm(of: rhs, variable: variable),
                  right.slope == 0, right.intercept != 0 else { return nil }
            let slope = left.slope / right.intercept
            let intercept = left.intercept / right.intercept
            return slope.isFinite && intercept.isFinite ? (slope, intercept) : nil
        case .unary(.squareRoot, _), .binary(.power, _, _), .sine, .cosine, .tangent,
             .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .arctangent,
             .exponential, .naturalLogarithm, .absoluteValue, .logarithm, .floor,
             .ceiling, .sign, .minimum, .maximum:
            return nil
        }
    }

    private static func hasTrivialLinearImage(_ branch: PiecewiseCurveBranch) -> Bool {
        guard branch.domainCondition == nil else { return false }
        let variable = Expr.symbol(branch.independentVariable)
        switch branch.definition {
        case .explicit(let expression):
            return expression == variable || isNumber(expression)
        case .parametric(let x, let y):
            return (x == variable || isNumber(x)) && (y == variable || isNumber(y))
        case .polar, .implicit:
            return false
        }
    }

    /// Deterministic tie-breaker for equal or unknown work estimates. This is
    /// intentionally a structural key, not `hashValue` (which is process-randomized).
    /// Symbol names are used because MathSemantics keeps declaration identities opaque.
    private static func stableSchedulingKey(_ branch: PiecewiseCurveBranch) -> String {
        func expressionKey(_ expression: Expr) -> String {
            switch expression {
            case .number(let value): return "n(\(value.numerator)/\(value.denominator))"
            case .pi: return "pi"
            case .symbol(let symbol):
                let encodedName = symbol.name.utf8.map { String($0, radix: 16) }.joined(separator: ".")
                return "s(\(encodedName))"
            case .unary(let operation, let value):
                let tag: String
                switch operation {
                case .positive: tag = "pos"
                case .negate: tag = "neg"
                case .squareRoot: tag = "sqrt"
                }
                return "u\(tag)(\(expressionKey(value)))"
            case .binary(let operation, let lhs, let rhs):
                let tag: String
                switch operation {
                case .add: tag = "add"
                case .subtract: tag = "sub"
                case .multiply: tag = "mul"
                case .divide: tag = "div"
                case .power: tag = "pow"
                }
                return "b\(tag)(\(expressionKey(lhs)),\(expressionKey(rhs)))"
            case .sine(let value): return "sin(\(expressionKey(value)))"
            case .cosine(let value): return "cos(\(expressionKey(value)))"
            case .tangent(let value): return "tan(\(expressionKey(value)))"
            case .hyperbolicSine(let value): return "sinh(\(expressionKey(value)))"
            case .hyperbolicCosine(let value): return "cosh(\(expressionKey(value)))"
            case .hyperbolicTangent(let value): return "tanh(\(expressionKey(value)))"
            case .arctangent(let value): return "atan(\(expressionKey(value)))"
            case .exponential(let value): return "exp(\(expressionKey(value)))"
            case .naturalLogarithm(let value): return "ln(\(expressionKey(value)))"
            case .absoluteValue(let value): return "abs(\(expressionKey(value)))"
            case .logarithm(let base, let argument): return "log(\(expressionKey(base)),\(expressionKey(argument)))"
            case .floor(let value): return "floor(\(expressionKey(value)))"
            case .ceiling(let value): return "ceil(\(expressionKey(value)))"
            case .sign(let value): return "sign(\(expressionKey(value)))"
            case .minimum(let lhs, let rhs): return "min(\(expressionKey(lhs)),\(expressionKey(rhs)))"
            case .maximum(let lhs, let rhs): return "max(\(expressionKey(lhs)),\(expressionKey(rhs)))"
            }
        }

        func conditionKey(_ condition: Condition?) -> String {
            guard let condition else { return "none" }
            switch condition {
            case .comparison(let relation, let lhs, let rhs):
                let tag: String
                switch relation {
                case .equal: tag = "0-eq"
                case .notEqual: tag = "1-ne"
                case .lessThan: tag = "2-lt"
                case .lessThanOrEqual: tag = "3-le"
                case .greaterThan: tag = "4-gt"
                case .greaterThanOrEqual: tag = "5-ge"
                }
                return "cmp\(tag)(\(expressionKey(lhs)),\(expressionKey(rhs)))"
            case .allOf(let conditions):
                return "all[\(conditions.map(conditionKey).joined(separator: ","))]"
            case .isDefined(let expression):
                return "defined(\(expressionKey(expression)))"
            }
        }

        let definitionKey: String
        switch branch.definition {
        case .explicit(let expression): definitionKey = "explicit:\(expressionKey(expression))"
        case .parametric(let x, let y): definitionKey = "parametric:\(expressionKey(x)):\(expressionKey(y))"
        case .polar(let radius): definitionKey = "polar:\(expressionKey(radius))"
        case .implicit(let expression, let y): definitionKey = "implicit:\(expressionKey(expression)):\(y.name)"
        }
        let domainKey = "\(branch.domain.lowerBound.bitPattern):\(branch.domain.upperBound.bitPattern)"
        let variableKey = branch.independentVariable.name.utf8.map { String($0, radix: 16) }.joined(separator: ".")
        return "\(definitionKey)|\(variableKey)|\(domainKey)|\(conditionKey(branch.domainCondition))"
    }

    /// Orders supported explicit branches by estimated uniform geometric work.
    /// The estimate covers the request's full domain even when its condition is
    /// unresolved; the condition remains pointwise-evaluated and charged at runtime.
    private static func estimatedBranchResolutionCost(
        _ branch: PiecewiseCurveBranch,
        quality: SamplingQuality,
        viewport: SamplingViewport?
    ) -> Double {
        let fullDomain = branch.domain.lowerBound...branch.domain.upperBound
        if let condition = branch.domainCondition,
           isGuaranteedRejected(condition, variable: branch.independentVariable, over: fullDomain) {
            // The branch still pays its reserved seed-condition evaluations, but
            // it has no active geometry to refine and should not strand work ahead
            // of branches whose conditions admit points on the requested domain.
            return 0
        }
        if hasTrivialLinearImage(branch) { return 0 }
        guard case .explicit(let expression) = branch.definition else { return .infinity }
        let analysisDomain = branch.domainCondition.flatMap {
            conditionActiveInterval($0, variable: branch.independentVariable, within: fullDomain)
        } ?? fullDomain
        let curvatureBound: Double?
        switch expression {
        case .sine(let argument), .cosine(let argument):
            if let form = affineForm(of: argument, variable: branch.independentVariable) {
                curvatureBound = (form.slope.magnitudeUpperBound * form.slope.magnitudeUpperBound).nextUp
            } else {
                curvatureBound = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: expression,
                    variable: branch.independentVariable,
                    over: analysisDomain
                )
            }
        case .binary(.power, .symbol(let symbol), .number(let exponent)) where symbol == branch.independentVariable:
            let power = Double(exponent.numerator) / Double(exponent.denominator)
            let magnitude = max(abs(analysisDomain.lowerBound), abs(analysisDomain.upperBound))
            guard power.isFinite, power >= 2, power.rounded(.towardZero) == power else { return .infinity }
            let bound = power * (power - 1) * pow(magnitude, power - 2)
            curvatureBound = bound.isFinite ? bound : nil
        default:
            // Reuse the curve sampler's conservative interval jet to rank supported
            // nested explicit expressions too. This is a work-ordering heuristic:
            // dependency overestimation may rank a branch poorly, and a nil bound
            // leaves the branch in the stable unknown-cost group. The work rank does
            // not imply that any domain condition was skipped during actual sampling.
            curvatureBound = IntervalSecondDerivativeBound.maximumMagnitude(
                of: expression,
                variable: branch.independentVariable,
                over: analysisDomain
            )
        }
        guard let curvatureBound, curvatureBound.isFinite, curvatureBound >= 0 else { return .infinity }
        let pixelScale = viewport.map { $0.pixelHeight / ($0.yRange.upperBound - $0.yRange.lowerBound) } ?? 1
        let tolerance = viewport == nil ? quality.maximumMidpointDeviation : quality.maximumPixelDeviation
        let intervalCount = (analysisDomain.upperBound - analysisDomain.lowerBound)
            * sqrt(curvatureBound * pixelScale / (8 * tolerance))
        let initialIntervals = Double(max(1, quality.initialSampleCount - 1))
        let evaluationsPerParameter = 1 + (branch.domainCondition == nil ? 0 : 1)
        return max(1, intervalCount / initialIntervals) * Double(evaluationsPerParameter)
    }

    /// Returns one conservative interval containing every point that can satisfy a
    /// conjunction of one-variable strict/nonstrict threshold comparisons. Other
    /// conditions stay on the previous conservative full-domain ranking path.
    private static func conditionActiveInterval(
        _ condition: Condition,
        variable: Symbol,
        within domain: ClosedRange<Double>
    ) -> ClosedRange<Double>? {
        var lower = domain.lowerBound
        var upper = domain.upperBound

        func apply(_ condition: Condition) -> Bool {
            switch condition {
            case .allOf(let conditions):
                return conditions.allSatisfy(apply)
            case .comparison(let relation, .symbol(let symbol), .number(let number))
                where symbol == variable:
                return applyThreshold(relation, number)
            case .comparison(let relation, .number(let number), .symbol(let symbol))
                where symbol == variable:
                return applyThreshold(reversed(relation), number)
            default:
                return false
            }
        }

        func applyThreshold(_ relation: ComparisonRelation, _ exact: ExactNumber) -> Bool {
            guard let threshold = enclosingDoubleInterval(for: exact) else { return false }
            switch relation {
            case .greaterThan, .greaterThanOrEqual:
                lower = max(lower, threshold.lowerBound)
            case .lessThan, .lessThanOrEqual:
                upper = min(upper, threshold.upperBound)
            case .equal, .notEqual:
                return false
            }
            return true
        }

        guard apply(condition), lower <= upper else { return nil }
        return lower...upper
    }

    /// Only waive the conditioned-branch fallback when syntax and the finite request
    /// domain prove the whole condition true. The sampler still evaluates it at every
    /// requested point; this proof affects work ranking only.
    static func isGuaranteedSatisfied(
        _ condition: Condition,
        variable: Symbol,
        over domain: SamplingDomain
    ) -> Bool {
        isGuaranteedSatisfied(
            condition, variable: variable, over: domain.lowerBound...domain.upperBound
        )
    }

    static func isGuaranteedSatisfied(
        _ condition: Condition?,
        variable: Symbol,
        over interval: ClosedRange<Double>
    ) -> Bool {
        guard let condition else { return true }
        switch condition {
        case .comparison(let relation, .symbol(let symbol), .number(let number))
            where symbol == variable:
            return relationHoldsThroughout(
                relation, lower: interval.lowerBound, upper: interval.upperBound, comparedTo: number
            )
        case .comparison(let relation, .number(let number), .symbol(let symbol))
            where symbol == variable:
            return relationHoldsThroughout(
                reversed(relation), lower: interval.lowerBound, upper: interval.upperBound, comparedTo: number
            )
        case .comparison(let relation, let lhs, let rhs):
            guard let lhsRange = IntervalSecondDerivativeBound.valueRange(
                    of: lhs, variable: variable, over: interval
                  ),
                  let rhsRange = IntervalSecondDerivativeBound.valueRange(
                    of: rhs, variable: variable, over: interval
                  ) else { return false }
            return relationHoldsThroughout(relation, lhs: lhsRange, rhs: rhsRange)
        case .allOf(let conditions):
            return conditions.allSatisfy { isGuaranteedSatisfied($0, variable: variable, over: interval) }
        case .isDefined:
            return false
        }
    }

    static func isGuaranteedRejected(
        _ condition: Condition,
        variable: Symbol,
        over interval: ClosedRange<Double>
    ) -> Bool {
        switch condition {
        case .comparison(let relation, .symbol(let symbol), .number(let number))
            where symbol == variable:
            guard let threshold = enclosingDoubleInterval(for: number) else { return false }
            return relationIsDefinitelyFalse(
                relation, lhs: interval, rhs: threshold
            )
        case .comparison(let relation, .number(let number), .symbol(let symbol))
            where symbol == variable:
            guard let threshold = enclosingDoubleInterval(for: number) else { return false }
            return relationIsDefinitelyFalse(
                reversed(relation), lhs: interval, rhs: threshold
            )
        case .comparison(let relation, let lhs, let rhs):
            guard let lhsRange = IntervalSecondDerivativeBound.valueRange(
                    of: lhs, variable: variable, over: interval
                  ),
                  let rhsRange = IntervalSecondDerivativeBound.valueRange(
                    of: rhs, variable: variable, over: interval
                  ) else { return false }
            return relationIsDefinitelyFalse(relation, lhs: lhsRange, rhs: rhsRange)
        case .allOf(let conditions):
            return conditions.contains { isGuaranteedRejected($0, variable: variable, over: interval) }
        case .isDefined:
            return false
        }
    }

    /// Returns true only when the condition is provably false throughout the
    /// non-threshold portion of an interval with an exactly representable threshold
    /// at one endpoint.
    /// The threshold point itself is deliberately excluded from this claim: it is
    /// already evaluated independently and may be the first point in the admissible
    /// connected segment. This narrow rule avoids repeatedly refining a known
    /// excluded side of a simple half-line condition.
    private static func isGuaranteedRejectedOnOpenInterior(
        _ condition: Condition,
        variable: Symbol,
        over interval: ClosedRange<Double>,
        includeConjunctions: Bool = true
    ) -> Bool {
        if includeConjunctions, case .allOf(let conditions) = condition {
            return conditions.contains {
                isGuaranteedRejectedOnOpenInterior(
                    $0, variable: variable, over: interval, includeConjunctions: true
                )
            }
        }

        let relationAndThreshold: (ComparisonRelation, ExactNumber)?
        switch condition {
        case .comparison(let relation, .symbol(let symbol), .number(let number))
            where symbol == variable:
            relationAndThreshold = (relation, number)
        case .comparison(let relation, .number(let number), .symbol(let symbol))
            where symbol == variable:
            relationAndThreshold = (reversed(relation), number)
        default:
            relationAndThreshold = nil
        }
        guard let (relation, exactThreshold) = relationAndThreshold,
              let threshold = exactlyRepresentableDouble(for: exactThreshold) else { return false }

        if interval.upperBound == threshold,
           interval.lowerBound < threshold,
           relation == .greaterThanOrEqual {
            return true
        }
        if interval.lowerBound == threshold,
           interval.upperBound > threshold,
           relation == .lessThanOrEqual {
            return true
        }
        return false
    }

    /// Identifies exactly representable bounded rationals without changing the
    /// conservative outward interval conversion used by other condition proofs.
    private static func exactlyRepresentableDouble(for exact: ExactNumber) -> Double? {
        guard exact.numerator != 0 else { return 0 }
        let denominator = UInt64(exact.denominator)
        guard denominator.nonzeroBitCount == 1 else { return nil }
        let magnitude = exact.numerator.magnitude
        let oddSignificand = magnitude >> magnitude.trailingZeroBitCount
        guard oddSignificand <= (1 << 53) else { return nil }
        let value = Double(exact.numerator) / Double(exact.denominator)
        return value.isFinite ? value : nil
    }

    private static func relationIsDefinitelyFalse(
        _ relation: ComparisonRelation,
        lhs: ClosedRange<Double>,
        rhs: ClosedRange<Double>
    ) -> Bool {
        switch relation {
        case .equal:
            return lhs.upperBound < rhs.lowerBound || rhs.upperBound < lhs.lowerBound
        case .notEqual:
            return lhs.lowerBound == lhs.upperBound
                && rhs.lowerBound == rhs.upperBound
                && lhs.lowerBound == rhs.lowerBound
        case .lessThan:
            return lhs.lowerBound >= rhs.upperBound
        case .lessThanOrEqual:
            return lhs.lowerBound > rhs.upperBound
        case .greaterThan:
            return lhs.upperBound <= rhs.lowerBound
        case .greaterThanOrEqual:
            return lhs.upperBound < rhs.lowerBound
        }
    }

    private static func relationHoldsThroughout(
        _ relation: ComparisonRelation,
        lhs: ClosedRange<Double>,
        rhs: ClosedRange<Double>
    ) -> Bool {
        switch relation {
        case .equal:
            return lhs.lowerBound == lhs.upperBound
                && rhs.lowerBound == rhs.upperBound
                && lhs.lowerBound == rhs.lowerBound
        case .notEqual:
            return lhs.upperBound < rhs.lowerBound || rhs.upperBound < lhs.lowerBound
        case .lessThan:
            return lhs.upperBound < rhs.lowerBound
        case .lessThanOrEqual:
            return lhs.upperBound <= rhs.lowerBound
        case .greaterThan:
            return lhs.lowerBound > rhs.upperBound
        case .greaterThanOrEqual:
            return lhs.lowerBound >= rhs.upperBound
        }
    }

    private static func relationHoldsThroughout(
        _ relation: ComparisonRelation,
        lower: Double,
        upper: Double,
        comparedTo exactValue: ExactNumber
    ) -> Bool {
        guard let constant = enclosingDoubleInterval(for: exactValue) else { return false }
        switch relation {
        case .equal: return false
        case .notEqual: return upper < constant.lowerBound || lower > constant.upperBound
        case .lessThan: return upper < constant.lowerBound
        case .lessThanOrEqual: return upper <= constant.lowerBound
        case .greaterThan: return lower > constant.upperBound
        case .greaterThanOrEqual: return lower >= constant.upperBound
        }
    }

    /// Encloses an exact rational condition threshold after conversion to Double.
    /// Exactly representable rationals stay point intervals; other thresholds use
    /// outward bounds so interval proofs never assume a rounded endpoint is exact.
    private static func enclosingDoubleInterval(for exact: ExactNumber) -> ClosedRange<Double>? {
        if let exactValue = exactlyRepresentableDouble(for: exact) {
            return exactValue...exactValue
        }
        let numerator = Double(exact.numerator)
        let denominator = Double(exact.denominator)
        let numeratorBounds = [numerator.nextDown, numerator.nextUp]
        let denominatorBounds = [denominator.nextDown, denominator.nextUp]
        let candidates = numeratorBounds.flatMap { n in denominatorBounds.map { n / $0 } }
        guard candidates.allSatisfy(\.isFinite),
              let minimum = candidates.min(), let maximum = candidates.max() else { return nil }
        return minimum.nextDown...maximum.nextUp
    }

    private static func reversed(_ relation: ComparisonRelation) -> ComparisonRelation {
        switch relation {
        case .equal: return .equal
        case .notEqual: return .notEqual
        case .lessThan: return .greaterThan
        case .lessThanOrEqual: return .greaterThanOrEqual
        case .greaterThan: return .lessThan
        case .greaterThanOrEqual: return .lessThanOrEqual
        }
    }

    private static func initialSamplesMatchLinearImage(
        _ request: CurveSamplingRequest,
        points: [Double: PointState]
    ) -> Bool {
        let samples = points.values.compactMap { state -> CurveSample? in
            guard case .value(let sample) = state else { return nil }
            return sample
        }
        guard samples.count == request.quality.initialSampleCount else { return false }

        func coordinateMatchesLinearForm(_ expression: Expr, coordinate: (CurveSample) -> Double) -> Bool {
            if expression == .symbol(request.independentVariable) {
                return samples.allSatisfy { sample in
                    guard let parameter = sample.parameter else { return false }
                    return coordinate(sample) == parameter
                }
            }
            guard isNumber(expression), let first = samples.first.map(coordinate) else { return false }
            return samples.allSatisfy { coordinate($0) == first }
        }

        switch request.definition {
        case .explicit(let expression):
            return coordinateMatchesLinearForm(expression) { $0.y }
        case .parametric(let x, let y):
            return coordinateMatchesLinearForm(x) { $0.x }
                && coordinateMatchesLinearForm(y) { $0.y }
        case .polar, .implicit:
            return false
        }
    }

    private static func isNumber(_ expression: Expr) -> Bool {
        if case .number = expression { return true }
        return false
    }

    private func distribute(_ amount: Int, across count: Int) -> [Int] {
        let base = amount / count
        let remainder = amount % count
        return (0..<count).map { base + ($0 < remainder ? 1 : 0) }
    }

    private func aggregateStatus(_ statuses: [CurveSamplingStatus], cancelled: Bool) -> CurveSamplingStatus {
        if cancelled { return .cancelled }
        let failures = statuses.compactMap { status -> (rank: Int, reason: String, value: CurveSamplingStatus)? in
            switch status {
            case .evaluationFailure(let reason): return (0, reason, status)
            case .unsupported(let reason): return (1, reason, status)
            default: return nil
            }
        }
        if let failure = failures.sorted(by: { ($0.rank, $0.reason) < ($1.rank, $1.reason) }).first {
            return failure.value
        }
        if statuses.contains(.budgetExceeded(.maximumEvaluations)) {
            return .budgetExceeded(.maximumEvaluations)
        }
        if statuses.contains(.budgetExceeded(.maximumSubdivisions)) {
            return .budgetExceeded(.maximumSubdivisions)
        }
        if statuses.contains(.partial(.unresolvedCondition)) { return .partial(.unresolvedCondition) }
        if statuses.contains(.partial(.unresolvedPointEvaluation)) { return .partial(.unresolvedPointEvaluation) }
        if statuses.contains(.partial(.floatingPointResolution)) { return .partial(.floatingPointResolution) }
        if statuses.contains(.partial(.maximumSubdivisionDepth)) { return .partial(.maximumSubdivisionDepth) }
        return .completed
    }

    private func midpointDeviation(
        left: PointState,
        midpoint: PointState,
        right: PointState,
        request: CurveSamplingRequest
    ) -> Double? {
        return curveDeviation(left: left, probe: midpoint, right: right, fraction: 0.5, request: request)
    }

    private func curveDeviation(
        left: PointState,
        probe: PointState,
        right: PointState,
        fraction: Double,
        request: CurveSamplingRequest
    ) -> Double? {
        guard case .value(let a) = left,
              case .value(let m) = probe,
              case .value(let b) = right else { return nil }
        if let viewport = request.viewport {
            return viewport.chordDeviation(from: a, through: m, to: b, fraction: fraction)
        }
        if case .explicit = request.definition {
            let chord = a.y * (1 - fraction) + b.y * fraction
            let deviation = abs(m.y - chord)
            return deviation.isFinite ? deviation : nil
        }
        let dx = m.x - (a.x * (1 - fraction) + b.x * fraction)
        let dy = m.y - (a.y * (1 - fraction) + b.y * fraction)
        let deviation = hypot(dx, dy)
        return deviation.isFinite ? deviation : nil
    }

    /// Finite IEEE-754 values have a sortable unsigned bit-key. A stable byte
    /// radix pass avoids the comparison-sort cost for large completed meshes;
    /// non-finite values retain Swift's existing ordering behavior.
    private static func sortedFiniteParameters(_ parameters: Set<Double>) -> [Double] {
        var values = Array(parameters)
        // Release measurements show the comparison sort is preferable below
        // this output size; reserve radix setup and scratch storage for larger sets.
        guard values.count > 1_024, values.allSatisfy(\.isFinite) else {
            return values.sorted()
        }
        var scratch = [Double](repeating: 0, count: values.count)
        for shift in stride(from: 0, to: 64, by: 8) {
            var offsets = [Int](repeating: 0, count: 256)
            for value in values {
                let bits = value.bitPattern
                let key = bits & (1 << 63) != 0 ? ~bits : bits ^ (1 << 63)
                offsets[Int((key >> shift) & 0xff)] += 1
            }
            var nextOffset = 0
            for bucket in offsets.indices {
                let count = offsets[bucket]
                offsets[bucket] = nextOffset
                nextOffset += count
            }
            for value in values {
                let bits = value.bitPattern
                let key = bits & (1 << 63) != 0 ? ~bits : bits ^ (1 << 63)
                let bucket = Int((key >> shift) & 0xff)
                scratch[offsets[bucket]] = value
                offsets[bucket] += 1
            }
            swap(&values, &scratch)
        }
        return values
    }

    private static func segments(
        from points: [Double: PointState],
        selectedParameters: Set<Double>,
        breakParameters: Set<Double>,
        workRecorder: AdaptiveCurveSamplingWorkRecorder?
    ) -> [CurveSegment] {
        let selectedSortStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let sortedParameters = sortedFiniteParameters(selectedParameters)
        if let selectedSortStartedAt, let workRecorder {
            workRecorder.resultParameterSortSeconds += elapsedSystemUptimeSeconds(since: selectedSortStartedAt)
        }
        let breakSortStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let sortedBreaks = breakParameters.sorted()
        if let breakSortStartedAt, let workRecorder {
            workRecorder.resultBreakSortSeconds += elapsedSystemUptimeSeconds(since: breakSortStartedAt)
        }
        var breakIndex = 0
        var result: [CurveSegment] = []
        var current: [CurveSample] = []

        let traversalStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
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
        if let traversalStartedAt, let workRecorder {
            workRecorder.resultSegmentTraversalSeconds += elapsedSystemUptimeSeconds(since: traversalStartedAt)
        }
        return result
    }
}

enum AdaptiveCurvePointState: Sendable {
    case value(CurveSample)
    case undefined(String)
    case indeterminate(String)
    case conditionRejected
    case conditionUnknown(String)
    case unsupported(String)
    case failure(String)
    case budgetExceeded
    case notEvaluated
}

/// Internal resumable state stays alongside, rather than inside, public result data.
struct AdaptiveCurveSample: Sendable {
    let result: CurveSamplingResult
    let continuation: AdaptiveCurveContinuation?
}

enum CurveProducerPointDisposition: Equatable, Sendable {
    case value
    case excluded
    case undefined
    case unknown
    case unexecuted
}

enum CurveProducerOpenDisposition: Equatable, Sendable {
    case covered(bound: Double?, observedDeviation: Double?)
    case excluded
    case knownUndefined
}

struct CurveProducerOpenSpan: Equatable, Sendable {
    let lower: Double
    let upper: Double
    let disposition: CurveProducerOpenDisposition
}

/// Decision events recorded while the adaptive producer owns the relevant facts.
/// The trace is absent on the legacy API path and survives cooperative continuation.
struct CurveSamplingProducerTrace: Equatable, Sendable {
    let branchID: CurveSamplingBranchID
    var points: [Double: CurveProducerPointDisposition] = [:]
    var emittedPointParameters: Set<Double> = []
    var breakParameters: Set<Double> = []
    var spans: [CurveProducerOpenSpan] = []
    var pendingSpans: [ClosedRange<Double>] = []
}

/// Optional test/benchmark-only counters for the internal adaptive curve path.
/// A nil recorder leaves the sampler's result and default execution path untouched.
private func elapsedSystemUptimeSeconds(since start: TimeInterval) -> TimeInterval {
    max(0, ProcessInfo.processInfo.systemUptime - start)
}

final class AdaptiveCurveSamplingWorkRecorder {
    var captureAdaptiveIntervalTrace = false
    var adaptiveIntervalTrace: [String] = []
    var captureResultTopologyForBenchmark = false
    var resultSelectedParameters: [Double] = []
    var resultBreakParameters: [Double] = []
    var floatingPointResolutionIntervals: [ClosedRange<Double>] = []
    var adaptiveIntervalWorkCalls = 0
    var adaptiveIntervalWorkSeconds = 0.0
    var poleRangeAnalysisCalls = 0
    var poleRangeAnalysisSeconds = 0.0
    var poleRangeExpressionsExcludedByDomainBound = 0
    var curvatureBoundRequests = 0
    var curvatureBoundRanges: [ClosedRange<Double>] = []
    var intervalSecondDerivativeCalls = 0
    var intervalSecondDerivativeRanges: [ClosedRange<Double>] = []
    var parentBoundInheritanceCandidates = 0
    var parentBoundReuses = 0
    var parentBoundRecomputations = 0
    var parentBoundFallbackUses = 0
    var scalarEvaluatorCalls = 0
    var scalarEvaluatorSeconds = 0.0
    var pointEvaluationCalls = 0
    var pointEvaluationSeconds = 0.0
    var pointEvaluationCacheHits = 0
    var aliasWitnessProbeAttempts = 0
    var conditionEvaluatorCalls = 0
    var conditionEvaluatorSeconds = 0.0
    var intervalSecondDerivativeSeconds = 0.0
    var intervalSecondDerivativeCacheReuses = 0
    var intervalSecondDerivativeCacheLookups = 0
    var intervalSecondDerivativeCacheEntriesExamined = 0
    var curvatureErrorBoundSeconds = 0.0
    var affineCuspRootPlanningSeconds = 0.0
    var polePreflightSeconds = 0.0
    var rootAlignedCuspPlanningCalls = 0
    var rootAlignedCuspPlanningSeconds = 0.0
    var nestedTrigGlobalPlanCalls = 0
    var nestedTrigGlobalPlanSeconds = 0.0
    var nestedTrigEligibilitySeconds = 0.0
    var nestedTrigSeedCurvatureBoundCalls = 0
    var nestedTrigSeedCurvatureBoundSeconds = 0.0
    var nestedTrigCandidateSelectionSeconds = 0.0
    var nestedTrigCandidateASeconds = 0.0
    var nestedTrigCandidateBSeconds = 0.0
    var nestedTrigCandidateAPointCount = 0
    var nestedTrigCandidateBPointCount = 0
    var nestedTrigSelectedCandidate = 0
    var nestedTrigRecursiveCurvatureBoundCalls = 0
    var nestedTrigParentCurvatureBoundReuseCalls = 0
    // Internal A/B harness control; ordinary sampling keeps both candidates enabled.
    var compareNestedTrigRecursiveCandidate = true
    // Test-only candidate that tries the parent curvature enclosure on child cells.
    var reuseNestedTrigParentCurvatureBound = true
    var nestedTrigPointApplicationCalls = 0
    var nestedTrigPointApplicationSeconds = 0.0
    var resultAssemblyCalls = 0
    var resultAssemblySeconds = 0.0
    var resultParameterSortSeconds = 0.0
    var resultBreakSortSeconds = 0.0
    var resultSegmentTraversalSeconds = 0.0
    var cuspPrefixCandidateCalls = 0
    var cuspPrefixCandidateSeconds = 0.0
    var cuspPrefixTemplatePreparationSeconds = 0.0
    var cuspPrefixDecompositionSeconds = 0.0
    var cuspPrefixRootPrefixSeconds = 0.0
    var cuspPrefixTemplateSeconds = 0.0
    var cuspPrefixResidualJetCalls = 0
    var cuspPrefixResidualJetSeconds = 0.0
    var cuspPrefixResidualSubdivisionSeconds = 0.0
    var wholeDomainResidualCandidateCalls = 0
    var wholeDomainResidualCandidateSeconds = 0.0
    var wholeDomainResidualJetCalls = 0
    var wholeDomainResidualJetSeconds = 0.0
    var wholeDomainResidualSubdivisionSeconds = 0.0

    func recordAdaptiveIntervalTrace(_ event: String) {
        guard captureAdaptiveIntervalTrace, adaptiveIntervalTrace.count < 16_384 else { return }
        adaptiveIntervalTrace.append(event)
    }
}

struct AdaptiveCurveContinuation: Sendable {
    let sourceBasis: SamplingSourceBasis
    let definition: CurveSamplingDefinition
    let independentVariable: Symbol
    let domain: SamplingDomain
    let domainCondition: Condition?
    let quality: SamplingQuality
    let viewport: SamplingViewport?
    let evaluatorRevision: UInt64
    let evaluatorMethod: String
    var points: [Double: AdaptiveCurvePointState]
    var outputParameters: Set<Double>
    var discontinuityBreaks: Set<Double>
    var diagnostics: [SamplingDiagnostic]
    var evaluationCount: Int
    var refinementCount: Int
    var maximumDeviation: Double?
    var conditionEvidence: [SamplingConditionEvidence]
    var intervals: [(left: Double, right: Double, depth: Int)]
    var intervalHead: Int
    var shouldCheckForAliasing: Bool
    var pendingInitialIntervalCount: Int
    var affineProbeChecked: Bool
    var aliasRiskActive: Bool
    var aliasProbeBudgetUnavailable: Bool
    var schedulesByCurvaturePriority: Bool
    var schedulesByAliasRisk: Bool
    var curvaturePriorityQueue: CurveIntervalPriorityQueue
    var canCompleteAfterAffineProbe: Bool
    var activeCuspTemplate: AffineCuspRootIsolation.CuspInterpolationBoundTemplate?
    var cuspPrefixPatchRange: ClosedRange<Double>?
    var producerTrace: CurveSamplingProducerTrace?

    func matches(_ request: CurveSamplingRequest, capability: SamplingEvaluationCapability) -> Bool {
        sourceBasis == request.sourceBasis
            && definition == request.definition
            && independentVariable == request.independentVariable
            && domain == request.domain
            && domainCondition == request.domainCondition
            && quality == request.quality
            && viewport == request.viewport
            && evaluatorRevision == capability.revision
            && evaluatorMethod == capability.method
            && request.budget.maximumEvaluations >= evaluationCount
            && request.budget.maximumSubdivisions >= refinementCount
    }
}

struct PendingCurveInterval: Sendable {
    let left: Double
    let right: Double
    let depth: Int
    let priorityBound: Double
    private let hasCurvatureErrorBound: Bool

    var curvatureErrorBound: Double? {
        hasCurvatureErrorBound ? priorityBound : nil
    }

    init(left: Double, right: Double, depth: Int, curvatureErrorBound: Double? = nil) {
        self.left = left
        self.right = right
        self.depth = depth
        self.priorityBound = curvatureErrorBound ?? .infinity
        self.hasCurvatureErrorBound = curvatureErrorBound != nil
    }
}

/// Min-priority heap: process the interval with the smallest available conditional bound first.
struct CurveIntervalPriorityQueue: Sendable {
    private var storage: [PendingCurveInterval] = []
    var isEmpty: Bool { storage.isEmpty }
    var count: Int { storage.count }
    var allIntervals: [PendingCurveInterval] { storage }
    var maximumCurvatureErrorBound: Double? { storage.compactMap(\.curvatureErrorBound).max() }
    var hasCompleteCurvatureBounds: Bool { storage.allSatisfy { $0.curvatureErrorBound != nil } }

    func count(exceeding tolerance: Double) -> Int {
        storage.reduce(into: 0) { count, interval in
            if let bound = interval.curvatureErrorBound, bound > tolerance { count += 1 }
        }
    }

    func count(exceeding tolerance: Double, cappedAt limit: Int) -> Int? {
        var count = 0
        for interval in storage where interval.curvatureErrorBound.map({ $0 > tolerance }) == true {
            count += 1
            if count > limit { return nil }
        }
        return count
    }

    func intervalsRequiringRefinement(over tolerance: Double) -> [PendingCurveInterval] {
        storage.filter { interval in
            interval.curvatureErrorBound.map { $0 > tolerance } ?? true
        }
    }

    mutating func insert(_ interval: PendingCurveInterval) {
        storage.append(interval)
        var index = storage.count - 1
        while index > 0 {
            let parent = (index - 1) / 2
            guard higherPriority(storage[index], than: storage[parent]) else { break }
            storage.swapAt(index, parent)
            index = parent
        }
    }

    mutating func removeHighestPriority() -> PendingCurveInterval? {
        guard !storage.isEmpty else { return nil }
        if storage.count == 1 { return storage.removeLast() }
        let highest = storage[0]
        storage[0] = storage.removeLast()
        var index = 0
        while true {
            let left = 2 * index + 1
            let right = left + 1
            var child = index
            if left < storage.count, higherPriority(storage[left], than: storage[child]) { child = left }
            if right < storage.count, higherPriority(storage[right], than: storage[child]) { child = right }
            guard child != index else { break }
            storage.swapAt(index, child)
            index = child
        }
        return highest
    }

    private func higherPriority(_ lhs: PendingCurveInterval, than rhs: PendingCurveInterval) -> Bool {
        // First accept cells whose conditional interpolation bound is already small.
        // If the aggregate budget expires, this leaves a broader mesh of bounded
        // cells and unresolved cells as explicit gaps instead of spending the whole
        // budget repeatedly splitting only the worst-curvature region. With enough
        // budget the same acceptance criterion still processes every over-tolerance cell.
        if lhs.priorityBound != rhs.priorityBound {
            return lhs.priorityBound < rhs.priorityBound
        }
        return lhs.left < rhs.left
    }
}
