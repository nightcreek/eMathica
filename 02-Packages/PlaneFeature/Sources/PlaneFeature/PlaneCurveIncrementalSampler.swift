import Foundation
import MathSemantics
import Sampling

/// Sliding-window cache storing up to `maxCachedScreens` (default 3) screen widths
/// of sampled explicit curve segments across pan gestures.
public struct PlanePanWindowCache: Sendable {
    public let sourceBasis: SamplingSourceBasis
    public let definition: CurveSamplingDefinition
    public let independentVariable: Symbol
    public let quality: SamplingQuality
    public let evaluator: SamplingEvaluatorBasis
    public let viewport: SamplingViewport
    public let cachedDomain: ClosedRange<Double>
    public let segments: [CurveSegment]
    public let diagnostics: [SamplingDiagnostic]
    public let maximumObservedMidpointDeviation: Double?
    public let algorithmIdentifier: String
    public let algorithmVersion: UInt

    public init?(from result: CurveSamplingContractResult) {
        guard result.status == .completed,
              result.provenance.algorithmIdentifier != "adaptive-curve-historical-3797e27d",
              result.contractRequest.domainCondition == nil,
              let viewport = result.contractRequest.viewport else {
            return nil
        }
        switch result.contractRequest.definition {
        case .explicit, .implicit:
            break
        case .parametric, .polar:
            return nil
        }
        self.sourceBasis = result.contractRequest.sourceBasis
        self.definition = result.contractRequest.definition
        self.independentVariable = result.contractRequest.independentVariable
        self.quality = result.contractRequest.quality
        self.evaluator = result.contractRequest.evaluator
        self.viewport = viewport
        self.cachedDomain = result.contractRequest.domain.lowerBound...result.contractRequest.domain.upperBound
        self.segments = result.segments.map { segment in
            CurveSegment(samples: segment.vertices.map {
                CurveSample(x: $0.x, y: $0.y, parameter: $0.parameter)
            })
        }
        self.diagnostics = result.diagnostics.map(PlaneCurveIncrementalSampler.legacyDiagnostic(from:))
        self.maximumObservedMidpointDeviation = result.maximumObservedMidpointDeviation
        self.algorithmIdentifier = result.provenance.algorithmIdentifier
        self.algorithmVersion = result.provenance.algorithmVersion
    }

    init(
        sourceBasis: SamplingSourceBasis,
        definition: CurveSamplingDefinition,
        independentVariable: Symbol,
        quality: SamplingQuality,
        evaluator: SamplingEvaluatorBasis,
        viewport: SamplingViewport,
        cachedDomain: ClosedRange<Double>,
        segments: [CurveSegment],
        diagnostics: [SamplingDiagnostic],
        maximumObservedMidpointDeviation: Double?,
        algorithmIdentifier: String,
        algorithmVersion: UInt
    ) {
        self.sourceBasis = sourceBasis
        self.definition = definition
        self.independentVariable = independentVariable
        self.quality = quality
        self.evaluator = evaluator
        self.viewport = viewport
        self.cachedDomain = cachedDomain
        self.segments = segments
        self.diagnostics = diagnostics
        self.maximumObservedMidpointDeviation = maximumObservedMidpointDeviation
        self.algorithmIdentifier = algorithmIdentifier
        self.algorithmVersion = algorithmVersion
    }
}

/// Performs pan-only incremental curve sampling for explicit functions by reusing
/// overlapping segments from an accepted result and sampling only newly exposed edges.
public enum PlaneCurveIncrementalSampler {
    /// Retains up to 3 screen widths of sampled curve content centered on the active view.
    public static let defaultMaxCachedScreens: Double = 3.0

    public static func tryPanIncremental(
        previous: CurveSamplingContractResult,
        targetRequest: CurveSamplingContractRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation
    ) -> CurveSamplingContractResult? {
        guard let cache = PlanePanWindowCache(from: previous) else { return nil }
        return tryPanIncremental(
            cache: cache,
            targetRequest: targetRequest,
            using: capability,
            cancellation: cancellation
        )?.result
    }

    public static func tryPanIncremental(
        cache: PlanePanWindowCache,
        targetRequest: CurveSamplingContractRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation,
        maxCachedScreens: Double = defaultMaxCachedScreens
    ) -> (result: CurveSamplingContractResult, updatedCache: PlanePanWindowCache)? {
        guard !cancellation.isCancelled,
              case .explicit = targetRequest.definition,
              targetRequest.definition == cache.definition,
              targetRequest.independentVariable == cache.independentVariable,
              targetRequest.domainCondition == nil,
              targetRequest.quality == cache.quality,
              targetRequest.sourceBasis == cache.sourceBasis,
              targetRequest.evaluator.revision == capability.revision,
              targetRequest.evaluator.method == capability.method,
              cache.evaluator == targetRequest.evaluator,
              let nextViewport = targetRequest.viewport,
              isPurePan(from: cache.viewport, to: nextViewport) else {
            return nil
        }

        let prevLower = cache.cachedDomain.lowerBound
        let prevUpper = cache.cachedDomain.upperBound
        let newLower = targetRequest.domain.lowerBound
        let newUpper = targetRequest.domain.upperBound
        // Require overlap so we can stitch or reuse cleanly.
        guard newLower < prevUpper, newUpper > prevLower else { return nil }

        let sampler = SamplingEngine()
        var totalEvaluations = 0
        var totalRefinements = 0
        var allDiagnostics = cache.diagnostics
        var maxDeviation = cache.maximumObservedMidpointDeviation

        var leftSegments: [CurveSegment] = []
        if newLower < prevLower,
           let leftDomain = try? SamplingDomain(lowerBound: newLower, upperBound: prevLower) {
            guard let strip = sampleStrip(
                domain: leftDomain,
                viewport: nextViewport,
                targetRequest: targetRequest,
                sampler: sampler,
                using: capability,
                cancellation: cancellation
            ), strip.status == .completed else {
                return nil
            }
            leftSegments = strip.segments
            totalEvaluations += strip.evaluationCount
            totalRefinements += strip.refinementCount
            allDiagnostics.append(contentsOf: strip.diagnostics)
            if let d = strip.maximumObservedMidpointDeviation {
                maxDeviation = maxDeviation.map { max($0, d) } ?? d
            }
        }

        var rightSegments: [CurveSegment] = []
        if newUpper > prevUpper,
           let rightDomain = try? SamplingDomain(lowerBound: prevUpper, upperBound: newUpper) {
            guard let strip = sampleStrip(
                domain: rightDomain,
                viewport: nextViewport,
                targetRequest: targetRequest,
                sampler: sampler,
                using: capability,
                cancellation: cancellation
            ), strip.status == .completed else {
                return nil
            }
            rightSegments = strip.segments
            totalEvaluations += strip.evaluationCount
            totalRefinements += strip.refinementCount
            allDiagnostics.append(contentsOf: strip.diagnostics)
            if let d = strip.maximumObservedMidpointDeviation {
                maxDeviation = maxDeviation.map { max($0, d) } ?? d
            }
        }

        // Expand cached window with newly sampled strips, then evict beyond maxCachedScreens.
        var fullStitched = leftSegments
        fullStitched = stitch(fullStitched, with: cache.segments, seam: prevLower, diagnostics: allDiagnostics)
        fullStitched = stitch(fullStitched, with: rightSegments, seam: prevUpper, diagnostics: allDiagnostics)

        let screenSpan = nextViewport.xRange.upperBound - nextViewport.xRange.lowerBound
        let newCenter = (newLower + newUpper) * 0.5
        let halfWindow = max(newUpper - newLower, screenSpan * max(1.0, maxCachedScreens)) * 0.5
        let unionLower = min(prevLower, newLower)
        let unionUpper = max(prevUpper, newUpper)
        let windowLower = max(unionLower, min(newLower, newCenter - halfWindow))
        let windowUpper = min(unionUpper, max(newUpper, newCenter + halfWindow))
        let windowRange = windowLower...windowUpper

        let cachedSegments = clipCurveSegments(fullStitched, to: windowRange)
        let cachedDiagnostics = allDiagnostics.filter { diag in
            guard let p = diag.parameterValue else { return true }
            return windowRange.contains(p)
        }
        let updatedCache = PlanePanWindowCache(
            sourceBasis: cache.sourceBasis,
            definition: cache.definition,
            independentVariable: cache.independentVariable,
            quality: cache.quality,
            evaluator: cache.evaluator,
            viewport: nextViewport,
            cachedDomain: windowRange,
            segments: cachedSegments,
            diagnostics: cachedDiagnostics,
            maximumObservedMidpointDeviation: maxDeviation,
            algorithmIdentifier: cache.algorithmIdentifier,
            algorithmVersion: cache.algorithmVersion
        )

        let visibleSegments = clipCurveSegments(cachedSegments, to: newLower...newUpper)
        let visibleDiagnostics = cachedDiagnostics.filter { diag in
            guard let p = diag.parameterValue else { return false }
            return p >= newLower && p <= newUpper
        }

        let provenance = SamplingProvenance(
            algorithmIdentifier: cache.algorithmIdentifier,
            algorithmVersion: cache.algorithmVersion,
            evaluatorRevision: capability.revision,
            evaluatorMethod: capability.method,
            quality: targetRequest.quality,
            connectionEvidence: .viewportPixelMidpointDeviationEstimate,
            conditionEvidence: []
        )
        guard let legacyRequest = try? CurveSamplingRequest(
            sourceBasis: targetRequest.sourceBasis,
            definition: targetRequest.definition,
            independentVariable: targetRequest.independentVariable,
            domain: targetRequest.domain,
            domainCondition: targetRequest.domainCondition,
            quality: targetRequest.quality,
            budget: targetRequest.budget,
            viewport: targetRequest.viewport
        ) else { return nil }
        let mergedLegacy = CurveSamplingResult(
            basis: legacyRequest.basis(evaluatorRevision: capability.revision),
            status: .completed,
            segments: visibleSegments,
            diagnostics: visibleDiagnostics,
            evaluationCount: totalEvaluations,
            refinementCount: totalRefinements,
            maximumObservedMidpointDeviation: maxDeviation,
            provenance: provenance
        )
        guard let contractResult = try? CurveSamplingLegacyAdapter.map(mergedLegacy, for: targetRequest) else {
            return nil
        }
        return (contractResult, updatedCache)
    }

    /// Reuses exact-parameter samples from `cache` when zooming into an overlapping domain,
    /// avoiding redundant underlying evaluator calls while refining to the new viewport tolerance.
    public static func tryZoomIncremental(
        cache: PlanePanWindowCache,
        targetRequest: CurveSamplingContractRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation
    ) -> (result: CurveSamplingContractResult, updatedCache: PlanePanWindowCache?)? {
        guard !cancellation.isCancelled,
              targetRequest.definition == cache.definition,
              targetRequest.independentVariable == cache.independentVariable,
              targetRequest.domainCondition == nil,
              targetRequest.quality == cache.quality,
              targetRequest.sourceBasis == cache.sourceBasis,
              targetRequest.evaluator.revision == capability.revision,
              targetRequest.evaluator.method == capability.method,
              cache.evaluator == targetRequest.evaluator else {
            return nil
        }
        if case .implicit(let targetExpr, let secondaryVar) = targetRequest.definition {
            guard let viewport = targetRequest.viewport,
                  targetRequest.domain.lowerBound >= cache.cachedDomain.lowerBound,
                  targetRequest.domain.upperBound <= cache.cachedDomain.upperBound,
                  viewport.yRange.lowerBound >= cache.viewport.yRange.lowerBound,
                  viewport.yRange.upperBound <= cache.viewport.yRange.upperBound else {
                return nil
            }
            return refineImplicitZoomIn(
                cache: cache,
                expression: targetExpr,
                secondaryVariable: secondaryVar,
                targetRequest: targetRequest,
                viewport: viewport,
                using: capability,
                cancellation: cancellation
            )
        }
        guard case .explicit(let targetExpression) = targetRequest.definition else {
            return nil
        }
        let newLower = targetRequest.domain.lowerBound
        let newUpper = targetRequest.domain.upperBound
        guard newLower < cache.cachedDomain.upperBound,
              newUpper > cache.cachedDomain.lowerBound else {
            return nil
        }

        var memo: [Double: Double] = [:]
        for segment in cache.segments {
            for sample in segment.samples {
                let param = sample.parameter ?? sample.x
                if param >= newLower, param <= newUpper, sample.y.isFinite {
                    memo[param] = sample.y
                }
            }
        }
        guard !memo.isEmpty else { return nil }

        let immutableMemo = memo
        let targetVariable = targetRequest.independentVariable
        let memoCapability = SamplingEvaluationCapability(
            revision: capability.revision,
            method: capability.method,
            evaluate: { expression, binding, value in
                if expression == targetExpression, binding == targetVariable, let cachedY = immutableMemo[value] {
                    return .value(cachedY)
                }
                return capability.evaluate(expression, binding: binding, value: value)
            },
            evaluateBatch: { expression, binding, values in
                if expression == targetExpression, binding == targetVariable {
                    return values.map { value in
                        if let cachedY = immutableMemo[value] { return .value(cachedY) }
                        return capability.evaluate(expression, binding: binding, value: value)
                    }
                }
                return capability.evaluateBatch(expression, binding: binding, values: values)
            },
            evaluateCondition: { condition, binding, value in
                capability.evaluate(condition, binding: binding, value: value)
            },
            evaluate2D: { expression, firstVar, firstVal, secondVar, secondVal in
                capability.evaluate(expression, firstBinding: firstVar, firstValue: firstVal,
                                    secondBinding: secondVar, secondValue: secondVal)
            }
        )
        guard let result = try? SamplingEngine().sample(
            targetRequest, using: memoCapability, cancellation: cancellation
        ) else {
            return nil
        }
        return (result, PlanePanWindowCache(from: result))
    }

    private static func refineImplicitZoomIn(
        cache: PlanePanWindowCache,
        expression: Expr,
        secondaryVariable: Symbol,
        targetRequest: CurveSamplingContractRequest,
        viewport: SamplingViewport,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation
    ) -> (result: CurveSamplingContractResult, updatedCache: PlanePanWindowCache?)? {
        let xRange = viewport.xRange.lowerBound...viewport.xRange.upperBound
        let yRange = viewport.yRange.lowerBound...viewport.yRange.upperBound
        let xSpan = max(1e-12, xRange.upperBound - xRange.lowerBound)
        let ySpan = max(1e-12, yRange.upperBound - yRange.lowerBound)
        let pxPerX = viewport.pixelWidth / xSpan
        let pxPerY = viewport.pixelHeight / ySpan
        let maxChordPx = 12.0
        let maxEvals = max(1, targetRequest.budget.maximumEvaluations)
        var evalCount = 0
        var refinementCount = 0
        var visibleSegments: [CurveSegment] = []

        for segment in cache.segments {
            var current: [CurveSample] = []
            for (idx, s) in segment.samples.enumerated() {
                let inBox = s.x >= xRange.lowerBound && s.x <= xRange.upperBound
                    && s.y >= yRange.lowerBound && s.y <= yRange.upperBound
                if inBox {
                    if current.isEmpty && idx > 0 { current.append(segment.samples[idx - 1]) }
                    current.append(s)
                } else if !current.isEmpty {
                    current.append(s)
                    if current.count >= 2 { visibleSegments.append(CurveSegment(samples: current)) }
                    current.removeAll(keepingCapacity: true)
                }
            }
            if current.count >= 2 { visibleSegments.append(CurveSegment(samples: current)) }
        }
        guard !visibleSegments.isEmpty else { return nil }

        var refinedSegments: [CurveSegment] = []
        refinedSegments.reserveCapacity(visibleSegments.count)

        for seg in visibleSegments {
            var current = seg.samples
            var pass = 0
            while pass < 4 && evalCount < maxEvals {
                if cancellation.isCancelled { return nil }
                var next: [CurveSample] = []
                next.reserveCapacity(current.count * 2)
                var insertedAny = false
                for i in 0..<(current.count - 1) {
                    let a = current[i]
                    let b = current[i + 1]
                    next.append(a)
                    let dx = b.x - a.x
                    let dy = b.y - a.y
                    let chordPx = hypot(dx * pxPerX, dy * pxPerY)
                    guard chordPx > maxChordPx, evalCount + 8 <= maxEvals else { continue }
                    let len = hypot(dx, dy)
                    guard len > 1e-12 else { continue }

                    let mx = 0.5 * (a.x + b.x)
                    let my = 0.5 * (a.y + b.y)
                    let nx = -dy / len
                    let ny = dx / len
                    let probeOffset = 0.5 * len

                    evalCount += 2
                    guard case .value(var vNeg) = capability.evaluate(
                        expression, firstBinding: targetRequest.independentVariable, firstValue: mx - probeOffset * nx,
                        secondBinding: secondaryVariable, secondValue: my - probeOffset * ny
                    ), vNeg.isFinite,
                          case .value(var vPos) = capability.evaluate(
                        expression, firstBinding: targetRequest.independentVariable, firstValue: mx + probeOffset * nx,
                        secondBinding: secondaryVariable, secondValue: my + probeOffset * ny
                    ), vPos.isFinite else {
                        return nil
                    }
                    guard (vNeg <= 0 && vPos >= 0) || (vNeg >= 0 && vPos <= 0) else {
                        // Curvature/topology too complex for single normal probe; fall back to full sampler.
                        return nil
                    }

                    var sLo = -probeOffset
                    var sHi = probeOffset
                    for _ in 0..<5 {
                        let sMid = 0.5 * (sLo + sHi)
                        evalCount += 1
                        refinementCount += 1
                        guard case .value(let vMid) = capability.evaluate(
                            expression,
                            firstBinding: targetRequest.independentVariable,
                            firstValue: mx + sMid * nx,
                            secondBinding: secondaryVariable,
                            secondValue: my + sMid * ny
                        ), vMid.isFinite else {
                            return nil
                        }
                        if vMid == 0 {
                            sLo = sMid; sHi = sMid; vNeg = 0; vPos = 0
                            break
                        }
                        if (vNeg < 0 && vMid < 0) || (vNeg > 0 && vMid > 0) {
                            sLo = sMid; vNeg = vMid
                        } else {
                            sHi = sMid; vPos = vMid
                        }
                    }
                    let denom = vNeg - vPos
                    let t = denom == 0 ? 0.5 : min(1.0, max(0.0, vNeg / denom))
                    let sRoot = sLo + t * (sHi - sLo)
                    let rx = mx + sRoot * nx
                    let ry = my + sRoot * ny
                    next.append(CurveSample(x: rx, y: ry, parameter: rx))
                    insertedAny = true
                }
                next.append(current[current.count - 1])
                current = next
                if !insertedAny { break }
                pass += 1
            }
            refinedSegments.append(CurveSegment(samples: current))
        }

        guard !refinedSegments.isEmpty,
              let legacyRequest = try? CurveSamplingRequest(
                sourceBasis: targetRequest.sourceBasis,
                definition: targetRequest.definition,
                independentVariable: targetRequest.independentVariable,
                domain: targetRequest.domain,
                domainCondition: targetRequest.domainCondition,
                quality: targetRequest.quality,
                budget: targetRequest.budget,
                viewport: targetRequest.viewport
              ) else {
            return nil
        }

        let provenance = SamplingProvenance(
            algorithmIdentifier: cache.algorithmIdentifier,
            algorithmVersion: cache.algorithmVersion,
            evaluatorRevision: capability.revision,
            evaluatorMethod: capability.method,
            quality: targetRequest.quality,
            connectionEvidence: .viewportPixelMidpointDeviationEstimate,
            conditionEvidence: []
        )
        let legacyResult = CurveSamplingResult(
            basis: legacyRequest.basis(evaluatorRevision: capability.revision),
            status: .completed,
            segments: refinedSegments,
            diagnostics: [],
            evaluationCount: evalCount,
            refinementCount: refinementCount,
            maximumObservedMidpointDeviation: nil,
            provenance: provenance
        )
        guard let contractResult = try? CurveSamplingLegacyAdapter.map(legacyResult, for: targetRequest) else {
            return nil
        }
        return (contractResult, PlanePanWindowCache(from: contractResult) ?? cache)
    }

    private static func isPurePan(from lhs: SamplingViewport, to rhs: SamplingViewport) -> Bool {
        guard abs(lhs.pixelWidth - rhs.pixelWidth) <= 1e-9,
              abs(lhs.pixelHeight - rhs.pixelHeight) <= 1e-9 else { return false }
        let lhsXSpan = lhs.xRange.upperBound - lhs.xRange.lowerBound
        let rhsXSpan = rhs.xRange.upperBound - rhs.xRange.lowerBound
        let lhsYSpan = lhs.yRange.upperBound - lhs.yRange.lowerBound
        let rhsYSpan = rhs.yRange.upperBound - rhs.yRange.lowerBound
        return abs(lhsXSpan - rhsXSpan) <= max(1e-9, abs(lhsXSpan) * 1e-9)
            && abs(lhsYSpan - rhsYSpan) <= max(1e-9, abs(lhsYSpan) * 1e-9)
    }

    private static func sampleStrip(
        domain: SamplingDomain,
        viewport: SamplingViewport,
        targetRequest: CurveSamplingContractRequest,
        sampler: SamplingEngine,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation
    ) -> CurveSamplingResult? {
        guard let stripRequest = try? CurveSamplingRequest(
            sourceBasis: targetRequest.sourceBasis,
            definition: targetRequest.definition,
            independentVariable: targetRequest.independentVariable,
            domain: domain,
            domainCondition: nil,
            quality: targetRequest.quality,
            budget: targetRequest.budget,
            viewport: viewport
        ) else { return nil }
        return sampler.sample(stripRequest, using: capability, cancellation: cancellation)
    }

    private static func clipCurveSegments(
        _ segments: [CurveSegment],
        to domain: ClosedRange<Double>
    ) -> [CurveSegment] {
        var result: [CurveSegment] = []
        result.reserveCapacity(segments.count)
        for segment in segments {
            let samples = segment.samples
            var current: [CurveSample] = []
            for (index, sample) in samples.enumerated() {
                let param = sample.parameter ?? sample.x
                let inside = param >= domain.lowerBound && param <= domain.upperBound
                if inside {
                    if current.isEmpty && index > 0 {
                        current.append(samples[index - 1])
                    }
                    current.append(sample)
                } else if !current.isEmpty {
                    current.append(sample)
                    if current.count >= 2 {
                        result.append(CurveSegment(samples: current))
                    }
                    current.removeAll(keepingCapacity: true)
                }
            }
            if current.count >= 2 {
                result.append(CurveSegment(samples: current))
            }
        }
        return result
    }

    private static func stitch(
        _ left: [CurveSegment],
        with right: [CurveSegment],
        seam: Double,
        diagnostics: [SamplingDiagnostic]
    ) -> [CurveSegment] {
        guard !left.isEmpty else { return right }
        guard !right.isEmpty else { return left }
        let hasSeamBreak = diagnostics.contains { diag in
            guard let p = diag.parameterValue, abs(p - seam) <= 1e-12 else { return false }
            switch diag.kind {
            case .undefined, .pointEvaluationIndeterminate, .nonFiniteValue,
                 .connectionOmittedAtMaximumDepth, .conditionNotSatisfied,
                 .conditionUndefined, .conditionUnknown, .unsupported, .evaluationFailure:
                return true
            }
        }
        guard !hasSeamBreak,
              let leftLastSeg = left.last,
              let rightFirstSeg = right.first,
              let leftTail = leftLastSeg.samples.last,
              let rightHead = rightFirstSeg.samples.first,
              let leftParam = leftTail.parameter,
              let rightParam = rightHead.parameter,
              abs(leftParam - seam) <= 1e-12,
              abs(rightParam - seam) <= 1e-12,
              leftTail.y.isFinite, rightHead.y.isFinite,
              abs(leftTail.y - rightHead.y) <= max(1e-9, abs(leftTail.y) * 1e-9) else {
            return left + right
        }

        var mergedSamples = leftLastSeg.samples
        mergedSamples.append(contentsOf: rightFirstSeg.samples.dropFirst())
        var result = Array(left.dropLast())
        result.append(CurveSegment(samples: mergedSamples))
        result.append(contentsOf: right.dropFirst())
        return result
    }

    static func legacyDiagnostic(from diag: CurveSamplingContractDiagnostic) -> SamplingDiagnostic {
        let kind: SamplingDiagnostic.Kind
        switch diag.kind {
        case .undefined(let r): kind = .undefined(r)
        case .unsupported(let r): kind = .unsupported(r)
        case .pointEvaluationIndeterminate(let r): kind = .pointEvaluationIndeterminate(r)
        case .evaluationFailure(let r): kind = .evaluationFailure(r)
        case .conditionNotSatisfied: kind = .conditionNotSatisfied
        case .conditionUndefined(let r): kind = .conditionUndefined(r)
        case .conditionUnknown(let r): kind = .conditionUnknown(r)
        case .nonFiniteValue: kind = .nonFiniteValue
        case .connectionOmittedAtMaximumDepth: kind = .connectionOmittedAtMaximumDepth
        }
        return SamplingDiagnostic(parameterValue: diag.parameter, kind: kind)
    }
}
