import Foundation
import MathSemantics

/// Outward root enclosures for the cusp set of `sqrt(1 + sin(a*x + b))`.
///
/// This is an internal geometry primitive only. It does not provide a mesh, spend a
/// SamplingBudget, or certify evaluator agreement. Unsupported/unsafe expressions
/// and root ranges that exceed `maximumRoots` fail closed with `nil`.
enum AffineCuspRootIsolation {
    private static func elapsedSystemUptimeSeconds(since start: TimeInterval) -> TimeInterval {
        max(0, ProcessInfo.processInfo.systemUptime - start)
    }
    private struct Interval {
        let lower: Double
        let upper: Double

        static func point(_ value: Double) -> Interval? {
            guard value.isFinite else { return nil }
            return Interval(lower: value, upper: value)
        }

        var isFinite: Bool { lower.isFinite && upper.isFinite && lower <= upper }
        var excludesZero: Bool { upper < 0 || lower > 0 }

        func adding(_ other: Interval) -> Interval? {
            Self.make((lower + other.lower).nextDown, (upper + other.upper).nextUp)
        }

        func subtracting(_ other: Interval) -> Interval? {
            Self.make((lower - other.upper).nextDown, (upper - other.lower).nextUp)
        }

        func negated() -> Interval? {
            Self.make((-upper).nextDown, (-lower).nextUp)
        }

        func multiplied(by other: Interval) -> Interval? {
            let products = [lower * other.lower, lower * other.upper,
                            upper * other.lower, upper * other.upper]
            guard products.allSatisfy(\.isFinite) else { return nil }
            return Self.make(products.min()!.nextDown, products.max()!.nextUp)
        }

        func divided(by other: Interval) -> Interval? {
            guard other.excludesZero else { return nil }
            let quotients = [lower / other.lower, lower / other.upper,
                             upper / other.lower, upper / other.upper]
            guard quotients.allSatisfy(\.isFinite) else { return nil }
            return Self.make(quotients.min()!.nextDown, quotients.max()!.nextUp)
        }

        static func make(_ lower: Double, _ upper: Double) -> Interval? {
            guard lower.isFinite, upper.isFinite, lower <= upper else { return nil }
            return Interval(lower: lower, upper: upper)
        }
    }

    private struct Affine {
        let slope: Interval
        let intercept: Interval
        let dependsOnVariable: Bool
    }

    /// Returns intervals enclosing every cusp root in the closed domain.
    ///
    /// Each root solves `a*x+b = -π/2 + 2πk`. Roots at either domain endpoint
    /// are included. Enumeration is refused if integer indices cannot be
    /// represented exactly as Double or if the conservative preflight exceeds
    /// the caller's cap.
    static func roots(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        maximumRoots: Int
    ) -> [ClosedRange<Double>]? {
        guard maximumRoots >= 0,
              domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound,
              case .unary(.squareRoot, let radicand) = expression,
              case .binary(.add, let lhs, let rhs) = radicand else { return nil }

        let phaseExpression: Expr
        if isOne(lhs), case .sine(let phase) = rhs {
            phaseExpression = phase
        } else if isOne(rhs), case .sine(let phase) = lhs {
            phaseExpression = phase
        } else {
            return nil
        }

        guard let phase = affine(phaseExpression, variable: variable),
              phase.dependsOnVariable, phase.slope.excludesZero,
              let domainInterval = Interval.make(domain.lowerBound, domain.upperBound),
              let phaseProduct = phase.slope.multiplied(by: domainInterval),
              let phaseRange = phaseProduct.adding(phase.intercept),
              let pi = Interval.make(Double.pi.nextDown, Double.pi.nextUp),
              let halfPi = pi.multiplied(by: Interval(lower: 0.5, upper: 0.5)),
              let shiftedPhase = phaseRange.adding(halfPi),
              let twoPi = pi.multiplied(by: Interval(lower: 2, upper: 2)),
              let indexRange = shiftedPhase.divided(by: twoPi) else { return nil }

        // Expand by one index on both sides so a root exactly at a rounded
        // phase-range endpoint cannot be dropped by floor/ceil conversion.
        guard let firstBase = safeInteger(floor(indexRange.lower)),
              let lastBase = safeInteger(ceil(indexRange.upper)) else { return nil }
        let (first, firstOverflow) = firstBase.subtractingReportingOverflow(1)
        let (last, lastOverflow) = lastBase.addingReportingOverflow(1)
        let (difference, differenceOverflow) = last.subtractingReportingOverflow(first)
        let (count, countOverflow) = difference.addingReportingOverflow(1)
        guard !firstOverflow, !lastOverflow, !differenceOverflow, !countOverflow,
              count >= 0, count <= maximumRoots else { return nil }

        var roots: [ClosedRange<Double>] = []
        roots.reserveCapacity(count)
        for index in first...last {
            guard abs(Double(index)) <= 9_007_199_254_740_992,
                  let indexInterval = Interval.point(Double(index)),
                  let period = twoPi.multiplied(by: indexInterval),
                  let numerator = period.subtracting(halfPi),
                  let shiftedNumerator = numerator.subtracting(phase.intercept),
                  let root = shiftedNumerator.divided(by: phase.slope) else { return nil }
            if root.upper < domain.lowerBound || root.lower > domain.upperBound { continue }
            roots.append(root.lower...root.upper)
        }

        roots.sort { $0.lowerBound < $1.lowerBound }
        guard zip(roots, roots.dropFirst()).allSatisfy({ $0.upperBound < $1.lowerBound }) else {
            return nil
        }
        return roots
    }

    /// Returns at most the first `maximumRoots` cusp enclosures in parameter order.
    /// Unlike `roots`, this is deliberately a prefix and says nothing about roots
    /// later in the requested domain. It supports budgeted local patches without
    /// first materializing an over-budget full-domain root list.
    static func rootPrefix(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        maximumRoots: Int
    ) -> [ClosedRange<Double>]? {
        guard maximumRoots >= 0,
              domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound else { return nil }
        guard maximumRoots > 0 else { return [] }
        guard case .unary(.squareRoot, let radicand) = expression,
              case .binary(.add, let lhs, let rhs) = radicand else { return nil }

        let phaseExpression: Expr
        if isOne(lhs), case .sine(let phase) = rhs {
            phaseExpression = phase
        } else if isOne(rhs), case .sine(let phase) = lhs {
            phaseExpression = phase
        } else {
            return nil
        }

        guard let phase = affine(phaseExpression, variable: variable),
              phase.dependsOnVariable, phase.slope.excludesZero,
              let domainInterval = Interval.make(domain.lowerBound, domain.upperBound),
              let phaseProduct = phase.slope.multiplied(by: domainInterval),
              let phaseRange = phaseProduct.adding(phase.intercept),
              let pi = Interval.make(Double.pi.nextDown, Double.pi.nextUp),
              let halfPi = pi.multiplied(by: Interval(lower: 0.5, upper: 0.5)),
              let shiftedPhase = phaseRange.adding(halfPi),
              let twoPi = pi.multiplied(by: Interval(lower: 2, upper: 2)),
              let indexRange = shiftedPhase.divided(by: twoPi),
              let firstBase = safeInteger(floor(indexRange.lower)),
              let lastBase = safeInteger(ceil(indexRange.upper)) else { return nil }
        let (first, firstOverflow) = firstBase.subtractingReportingOverflow(1)
        let (last, lastOverflow) = lastBase.addingReportingOverflow(1)
        let (rangeCount, rangeOverflow) = last.subtractingReportingOverflow(first)
        guard !firstOverflow, !lastOverflow, !rangeOverflow, rangeCount >= 0 else { return nil }

        let increasingX = phase.slope.lower > 0
        var index = increasingX ? first : last
        let terminalIndex = increasingX ? last : first
        let step = increasingX ? 1 : -1
        var roots: [ClosedRange<Double>] = []
        let candidateIndexCount = rangeCount == Int.max ? Int.max : rangeCount + 1
        let expectedRootCapacity = min(maximumRoots, candidateIndexCount)
        roots.reserveCapacity(min(expectedRootCapacity, 256))

        while roots.count < maximumRoots {
            guard abs(Double(index)) <= 9_007_199_254_740_992,
                  let indexInterval = Interval.point(Double(index)),
                  let period = twoPi.multiplied(by: indexInterval),
                  let numerator = period.subtracting(halfPi),
                  let shiftedNumerator = numerator.subtracting(phase.intercept),
                  let root = shiftedNumerator.divided(by: phase.slope) else { return nil }
            if root.upper >= domain.lowerBound, root.lower <= domain.upperBound {
                roots.append(root.lower...root.upper)
            }
            if index == terminalIndex { break }
            let (next, overflow) = index.addingReportingOverflow(step)
            guard !overflow else { return nil }
            index = next
        }

        guard zip(roots, roots.dropFirst()).allSatisfy({ $0.upperBound < $1.lowerBound }) else { return nil }
        return roots
    }

    /// Outward upper bound for `|a|` in the recognized affine cusp phase `a*x+b`.
    static func phaseSlopeMagnitudeUpperBound(
        of expression: Expr, variable: Symbol
    ) -> Double? {
        guard case .unary(.squareRoot, let radicand) = expression,
              case .binary(.add, let lhs, let rhs) = radicand else { return nil }
        let phaseExpression: Expr
        if isOne(lhs), case .sine(let phase) = rhs {
            phaseExpression = phase
        } else if isOne(rhs), case .sine(let phase) = lhs {
            phaseExpression = phase
        } else {
            return nil
        }
        guard let phase = affine(phaseExpression, variable: variable), phase.dependsOnVariable else { return nil }
        let result = max(abs(phase.slope.lower), abs(phase.slope.upper)).nextUp
        return result.isFinite ? result : nil
    }

    struct SevenEdgeCandidate: Sendable {
        let parameters: [Double]
        /// Complete root-to-root cells only; excludes task boundary pieces.
        let coveredParameterRange: ClosedRange<Double>
        let maximumInterpolationBound: Double
        let baseInterpolationBound: Double
        let maximumNormalizedDisplacement: Double
        let rootCount: Int
        let residualSecondDerivativeBound: Double

        var interpolationBoundTemplate: CuspInterpolationBoundTemplate {
            CuspInterpolationBoundTemplate(
                parameters: parameters,
                coveredParameterRange: coveredParameterRange,
                maximumInterpolationBound: maximumInterpolationBound,
                baseInterpolationBound: baseInterpolationBound,
                residualSecondDerivativeBound: residualSecondDerivativeBound
            )
        }

        /// Restricting a nominal concave chord to a subinterval cannot increase
        /// its residual. The same mapping allowance applies after inserting seeds.
        func interpolationBound(over interval: ClosedRange<Double>) -> Double? {
            guard interval.lowerBound < interval.upperBound,
                  coveredParameterRange.contains(interval.lowerBound),
                  coveredParameterRange.contains(interval.upperBound) else { return nil }
            var low = 0, high = parameters.count - 1
            while high - low > 1 {
                let middle = (low + high)/2
                if parameters[middle] <= interval.lowerBound { low = middle } else { high = middle }
            }
            guard interval.upperBound <= parameters[low+1] else { return nil }
            if residualSecondDerivativeBound == 0 { return baseInterpolationBound }
            let residualWidth = interval.upperBound - interval.lowerBound
            let residualBound = ((residualSecondDerivativeBound * (residualWidth * residualWidth).nextUp).nextUp / 8).nextUp
            return (baseInterpolationBound + residualBound).nextUp
        }
    }

    /// Interval interpolation evidence shared by root-cell and whole-domain plans.
    struct CuspInterpolationBoundTemplate: Sendable {
        let parameters: [Double]
        let coveredParameterRange: ClosedRange<Double>
        let maximumInterpolationBound: Double
        let baseInterpolationBound: Double
        let residualSecondDerivativeBound: Double

        func interpolationBound(over interval: ClosedRange<Double>) -> Double? {
            guard interval.lowerBound < interval.upperBound,
                  coveredParameterRange.contains(interval.lowerBound),
                  coveredParameterRange.contains(interval.upperBound) else { return nil }
            var low = 0, high = parameters.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if parameters[middle] <= interval.lowerBound { low = middle } else { high = middle }
            }
            guard interval.upperBound <= parameters[low + 1] else { return nil }
            if residualSecondDerivativeBound == 0 { return baseInterpolationBound }
            let width = interval.upperBound - interval.lowerBound
            let residualBound = ((residualSecondDerivativeBound * (width * width).nextUp).nextUp / 8).nextUp
            return (baseInterpolationBound + residualBound).nextUp
        }
    }

    struct WholeDomainResidualCandidate: Sendable {
        let parameters: [Double]
        let interpolationBounds: CuspInterpolationBoundTemplate
    }

    struct PrefixSevenEdgeTemplate: Sendable {
        let cusp: Expr
        let residual: Expr?
        let variable: Symbol
        let domain: ClosedRange<Double>
        let rootEnclosures: [ClosedRange<Double>]
        let parameters: [Double]
        /// Maximum normalized root-representative displacement for the first k cells.
        let prefixMaximumDisplacements: [Double]

        var maximumRootCells: Int { min(rootEnclosures.count - 1, prefixMaximumDisplacements.count) }
    }

    /// Complete-domain hybrid candidate for a recognized affine cusp.
    /// Boundary cells retain the existing uniform planner; only complete lobes
    /// are replaced. Failure of either conservative preflight returns nil.
    static func wholeDomainSevenEdgeCandidate(
        of expression: Expr, variable: Symbol, over domain: ClosedRange<Double>,
        tolerance: Double, maximumRoots: Int, maximumPoints: Int
    ) -> (parameters: [Double], template: SevenEdgeCandidate, roots: [ClosedRange<Double>])? {
        guard let roots = roots(of: expression, variable: variable, over: domain, maximumRoots: maximumRoots) else {
            return nil
        }
        return wholeDomainSevenEdgeCandidate(
            of: expression, variable: variable, over: domain,
            rootEnclosures: roots, tolerance: tolerance,
            maximumPoints: maximumPoints
        )
    }

    /// Builds the whole-domain plan from roots the caller has already isolated
    /// completely over `domain`. The caller owns that completeness proof.
    static func wholeDomainSevenEdgeCandidate(
        of expression: Expr, variable: Symbol, over domain: ClosedRange<Double>,
        rootEnclosures roots: [ClosedRange<Double>], tolerance: Double,
        maximumPoints: Int
    ) -> (parameters: [Double], template: SevenEdgeCandidate, roots: [ClosedRange<Double>])? {
        guard zip(roots, roots.dropFirst()).allSatisfy({ $0.upperBound < $1.lowerBound }),
              roots.allSatisfy({ $0.lowerBound.isFinite && $0.upperBound.isFinite
                  && $0.lowerBound <= $0.upperBound
                  && $0.upperBound >= domain.lowerBound && $0.lowerBound <= domain.upperBound }),
              let template = sevenEdgeRootCellCandidate(of: expression, variable: variable,
                over: domain, rootEnclosures: roots, maximumPoints: maximumPoints),
              template.maximumInterpolationBound <= tolerance,
              let boundary = uniformRootCellBoundaryMeshParameters(of: expression, variable: variable,
                over: domain, rootEnclosures: roots, tolerance: tolerance, maximumPoints: maximumPoints) else { return nil }
        let parameters = Array(Set(boundary + template.parameters)).sorted()
        guard parameters.count <= maximumPoints,
              parameters.first == domain.lowerBound,
              parameters.last == domain.upperBound else { return nil }
        // Compare against the complete uniform mesh when it fits the output cap.
        // If it exceeds that cap, a valid in-cap hybrid remains useful: requiring
        // the over-budget baseline mesh to materialize would reject the only plan
        // that can meet this request's declared subdivision/evaluation limits.
        if let uniform = uniformRootCellMeshParameters(of: expression, variable: variable,
            over: domain, rootEnclosures: roots, tolerance: tolerance, maximumPoints: maximumPoints),
           parameters.count >= uniform.count {
            return nil
        }
        return (parameters, template, roots)
    }

    /// Builds a complete-domain mesh for a recognized affine cusp plus a C²
    /// residual. The cusp mesh spends half the tolerance, leaving the other
    /// half for the residual's interval second-derivative bound on every edge,
    /// including the two task-boundary cells.
    static func wholeDomainSmoothResidualCandidate(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        rootEnclosures: [ClosedRange<Double>],
        tolerance: Double,
        maximumPoints: Int,
        workRecorder: AdaptiveCurveSamplingWorkRecorder? = nil
    ) -> WholeDomainResidualCandidate? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound < domain.upperBound,
              tolerance.isFinite, tolerance > 0,
              maximumPoints >= 2,
              zip(rootEnclosures, rootEnclosures.dropFirst()).allSatisfy({ $0.upperBound < $1.lowerBound }),
              rootEnclosures.allSatisfy({ $0.lowerBound.isFinite && $0.upperBound.isFinite
                  && $0.lowerBound <= $0.upperBound
                  && $0.upperBound >= domain.lowerBound && $0.lowerBound <= domain.upperBound }),
              let decomposition = cuspPlusSmoothResidual(expression, variable: variable),
              let residual = decomposition.residual else { return nil }

        let baseTolerance = (tolerance * 0.5).nextDown
        let residualMargin = (tolerance - baseTolerance).nextDown
        guard baseTolerance.isFinite, baseTolerance > 0,
              residualMargin.isFinite, residualMargin > 0,
              let baseParameters = uniformRootCellMeshParameters(
                of: decomposition.cusp,
                variable: variable,
                over: domain,
                rootEnclosures: rootEnclosures,
                tolerance: baseTolerance,
                maximumPoints: maximumPoints
              ),
              baseParameters.count >= 2,
              baseParameters.first == domain.lowerBound,
              baseParameters.last == domain.upperBound,
              baseParameters.count >= 2,
              baseParameters.first == domain.lowerBound,
              baseParameters.last == domain.upperBound else { return nil }

        let residualJetStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let residualJet = IntervalSecondDerivativeBound.jetRanges(
            of: residual, variable: variable, over: domain
        )
        if let residualJetStartedAt, let workRecorder {
            workRecorder.wholeDomainResidualJetCalls += 1
            workRecorder.wholeDomainResidualJetSeconds += elapsedSystemUptimeSeconds(since: residualJetStartedAt)
        }
        guard let residualJet else { return nil }

        let residualBound = max(abs(residualJet.secondDerivative.lowerBound),
                                abs(residualJet.secondDerivative.upperBound)).nextUp
        guard residualBound.isFinite else { return nil }
        let splitScale = residualBound == 0
            ? 0
            : sqrt((residualBound / (8 * residualMargin)).nextUp).nextUp
        guard splitScale.isFinite else { return nil }

        let residualSubdivisionStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        var parameters = [baseParameters[0]]
        parameters.reserveCapacity(baseParameters.count)
        for (left, right) in zip(baseParameters, baseParameters.dropFirst()) {
            let width = (right - left).nextUp
            let requestedCount = residualBound == 0 ? 1 : (width * splitScale).nextUp
            guard requestedCount.isFinite, requestedCount < Double(Int.max - 1) else { return nil }
            let required = max(1, Int(ceil(requestedCount)))
            guard required > 0,
                  parameters.count <= maximumPoints - required else { return nil }
            for index in 1...required {
                let parameter = index == required
                    ? right
                    : left + (right - left) * (Double(index) / Double(required))
                guard parameter.isFinite,
                      parameter > parameters[parameters.count - 1], parameter <= right else { return nil }
                parameters.append(parameter)
            }
        }
        guard parameters.count <= maximumPoints,
              parameters.first == domain.lowerBound,
              parameters.last == domain.upperBound,
              let maximumWidth = zip(parameters, parameters.dropFirst())
                .map({ $1 - $0 }).max(), maximumWidth.isFinite else { return nil }
        let residualError = residualBound == 0 ? 0
            : ((residualBound * (maximumWidth * maximumWidth).nextUp).nextUp / 8).nextUp
        let maximumBound = residualBound == 0 ? baseTolerance
            : (baseTolerance + residualError).nextUp
        guard maximumBound.isFinite, maximumBound <= tolerance else { return nil }

        if let residualSubdivisionStartedAt, let workRecorder {
            workRecorder.wholeDomainResidualSubdivisionSeconds += elapsedSystemUptimeSeconds(since: residualSubdivisionStartedAt)
        }

        return WholeDomainResidualCandidate(
            parameters: parameters,
            interpolationBounds: CuspInterpolationBoundTemplate(
                parameters: parameters,
                coveredParameterRange: domain,
                maximumInterpolationBound: maximumBound,
                baseInterpolationBound: baseTolerance,
                residualSecondDerivativeBound: residualBound
            )
        )
    }

    /// Unadopted internal candidate based on the exact-rational Iteration 168
    /// certificate. Bound excludes evaluator and interpolation roundoff.
    /// This primitive does not execute a SamplingRequest or claim task coverage.
    static func sevenEdgeRootCellCandidate(
        of expression: Expr, variable: Symbol, over domain: ClosedRange<Double>,
        maximumRoots: Int, maximumPoints: Int
    ) -> SevenEdgeCandidate? {
        guard let enclosed = roots(of: expression, variable: variable, over: domain, maximumRoots: maximumRoots) else {
            return nil
        }
        return sevenEdgeRootCellCandidate(
            of: expression, variable: variable, over: domain,
            rootEnclosures: enclosed, maximumPoints: maximumPoints
        )
    }

    /// Constructs the same template from already isolated, ordered root enclosures.
    /// The caller owns completeness and domain-clipping evidence for this list.
    static func sevenEdgeRootCellCandidate(
        of expression: Expr, variable: Symbol, over domain: ClosedRange<Double>,
        rootEnclosures enclosed: [ClosedRange<Double>], maximumPoints: Int
    ) -> SevenEdgeCandidate? {
        guard enclosed.count >= 2, maximumPoints >= 2,
              zip(enclosed, enclosed.dropFirst()).allSatisfy({ $0.upperBound < $1.lowerBound }),
              enclosed.allSatisfy({ $0.upperBound >= domain.lowerBound && $0.lowerBound <= domain.upperBound }) else {
            return nil
        }
        let (edgeCount, overflow) = (enclosed.count - 1).multipliedReportingOverflow(by: 7)
        guard !overflow, edgeCount < maximumPoints else { return nil }
        let weights = [0, 2063, 3412, 4615, 5791, 7027, 8485, 10000]
        var parameters: [Double] = []
        parameters.reserveCapacity(edgeCount + 1)
        var maximumEta = 0.0
        for (left, right) in zip(enclosed, enclosed.dropFirst()) {
            let a = left.lowerBound <= domain.lowerBound && domain.lowerBound <= left.upperBound
                ? domain.lowerBound : left.lowerBound/2 + left.upperBound/2
            let b = right.lowerBound <= domain.upperBound && domain.upperBound <= right.upperBound
                ? domain.upperBound : right.lowerBound/2 + right.upperBound/2
            let separation = (right.lowerBound - left.upperBound).nextDown
            guard separation.isFinite, separation > 0 else { return nil }
            let l = Interval(lower: left.lowerBound, upper: left.upperBound)
            let r = Interval(lower: right.lowerBound, upper: right.upperBound)
            for (index, numerator) in weights.enumerated() {
                let q = Double(numerator)/10000
                let parameter = a*(1-q)+b*q
                let weight = Interval(lower: q.nextDown, upper: q.nextUp)
                let complement = Interval(lower: (1-weight.upper).nextDown, upper: (1-weight.lower).nextUp)
                guard parameter.isFinite,
                      let lowerPart = l.multiplied(by: complement),
                      let upperPart = r.multiplied(by: weight),
                      let ideal = lowerPart.adding(upperPart) else { return nil }
                let displacement = max(abs(parameter-ideal.lower), abs(parameter-ideal.upper)).nextUp
                let eta = (displacement/separation).nextUp
                guard eta.isFinite, eta <= 1e-5 else { return nil }
                maximumEta = max(maximumEta, eta)
                if index == 0, let last = parameters.last {
                    guard last == parameter else { return nil }
                    continue
                }
                if let last = parameters.last, parameter <= last { return nil }
                parameters.append(parameter)
            }
        }
        // For F(q)=sqrt(2)|sin(pi*q)|, L <= sqrt(2)*pi.
        let lipschitz = (sqrt(2).nextUp * Double.pi.nextUp).nextUp
        let mappingError = (((2*lipschitz).nextUp * maximumEta).nextUp)
        let bound = (0.0241.nextUp + mappingError).nextUp
        guard bound.isFinite, bound < 0.025,
              let first = parameters.first, let last = parameters.last,
              domain.contains(first), domain.contains(last),
              parameters.count == edgeCount + 1 else { return nil }
        return SevenEdgeCandidate(parameters: parameters, coveredParameterRange: first...last,
            maximumInterpolationBound: bound, baseInterpolationBound: bound,
            maximumNormalizedDisplacement: maximumEta,
            rootCount: enclosed.count, residualSecondDerivativeBound: 0)
    }

    /// Budget-limited candidate over the first complete cusp-to-cusp lobes.
    /// The returned range is local to that prefix; it never implies full-domain
    /// coverage. `maximumRootCells` limits the number of represented root cells.
    static func prefixSevenEdgeRootCellCandidate(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        maximumRootCells: Int,
        maximumPoints: Int,
        tolerance: Double = 0.025,
        workRecorder: AdaptiveCurveSamplingWorkRecorder? = nil
    ) -> SevenEdgeCandidate? {
        guard maximumRootCells > 0, maximumRootCells < Int.max,
              maximumPoints >= 8 else { return nil }
        let decompositionStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let decomposition = cuspPlusSmoothResidual(expression, variable: variable)
        if let decompositionStartedAt, let workRecorder {
            workRecorder.cuspPrefixDecompositionSeconds += Self.elapsedSystemUptimeSeconds(since: decompositionStartedAt)
        }
        guard let decomposition else { return nil }
        let rootsStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let prefix = rootPrefix(
                of: decomposition.cusp, variable: variable, over: domain,
                maximumRoots: maximumRootCells + 1
        )
        if let rootsStartedAt, let workRecorder {
            workRecorder.cuspPrefixRootPrefixSeconds += Self.elapsedSystemUptimeSeconds(since: rootsStartedAt)
        }
        guard let prefix, prefix.count >= 2, prefix.count <= Int.max - 4 else { return nil }
        let first = prefix[0].lowerBound / 2 + prefix[0].upperBound / 2
        let lastRoot = prefix[prefix.count - 1]
        let last = lastRoot.lowerBound / 2 + lastRoot.upperBound / 2
        guard first < last else { return nil }
        let templateStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let candidate = sevenEdgeRootCellCandidate(
            of: decomposition.cusp,
            variable: variable,
            over: first...last,
            rootEnclosures: prefix,
            maximumPoints: maximumPoints
        )
        if let templateStartedAt, let workRecorder {
            workRecorder.cuspPrefixTemplateSeconds += Self.elapsedSystemUptimeSeconds(since: templateStartedAt)
        }
        guard let candidate else { return nil }
        return Self.candidateByAddingResidual(
            to: candidate, residual: decomposition.residual, variable: variable,
            tolerance: tolerance, maximumPoints: maximumPoints, workRecorder: workRecorder
        )
    }

    /// Precomputes the geometric seven-edge template once for repeated budget
    /// search queries. If the largest requested prefix cannot be represented,
    /// the caller can fall back to independently planning each smaller prefix.
    static func prefixSevenEdgeTemplate(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        maximumRootCells: Int,
        maximumPoints: Int,
        workRecorder: AdaptiveCurveSamplingWorkRecorder? = nil
    ) -> PrefixSevenEdgeTemplate? {
        guard maximumRootCells > 0, maximumRootCells < Int.max,
              maximumPoints >= 8 else { return nil }
        let decompositionStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let decomposition = cuspPlusSmoothResidual(expression, variable: variable)
        if let decompositionStartedAt, let workRecorder {
            workRecorder.cuspPrefixDecompositionSeconds += Self.elapsedSystemUptimeSeconds(since: decompositionStartedAt)
        }
        guard let decomposition else { return nil }

        // The existing candidate builder requires 7*cells < maximumPoints.
        let pointLimitedCells = max(0, (maximumPoints - 1) / 7)
        let buildCells = min(maximumRootCells, pointLimitedCells)
        guard buildCells > 0 else { return nil }
        let rootsStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let rootEnclosures = rootPrefix(
            of: decomposition.cusp, variable: variable, over: domain,
            maximumRoots: buildCells + 1
        )
        if let rootsStartedAt, let workRecorder {
            workRecorder.cuspPrefixRootPrefixSeconds += Self.elapsedSystemUptimeSeconds(since: rootsStartedAt)
        }
        guard let rootEnclosures, rootEnclosures.count >= 2,
              rootEnclosures.count <= Int.max - 4 else { return nil }

        let templateStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        let edgeCount = (rootEnclosures.count - 1) * 7
        let weights = [0, 2063, 3412, 4615, 5791, 7027, 8485, 10000]
        var parameters: [Double] = []
        parameters.reserveCapacity(edgeCount + 1)
        var prefixMaximumDisplacements: [Double] = []
        prefixMaximumDisplacements.reserveCapacity(rootEnclosures.count - 1)
        var maximumDisplacement = 0.0
        var valid = true

        for (left, right) in zip(rootEnclosures, rootEnclosures.dropFirst()) {
            let a = left.lowerBound <= domain.lowerBound && domain.lowerBound <= left.upperBound
                ? domain.lowerBound : left.lowerBound / 2 + left.upperBound / 2
            let b = right.lowerBound <= domain.upperBound && domain.upperBound <= right.upperBound
                ? domain.upperBound : right.lowerBound / 2 + right.upperBound / 2
            let separation = (right.lowerBound - left.upperBound).nextDown
            guard separation.isFinite, separation > 0 else { valid = false; break }
            let leftInterval = Interval(lower: left.lowerBound, upper: left.upperBound)
            let rightInterval = Interval(lower: right.lowerBound, upper: right.upperBound)
            var cellMaximumDisplacement = 0.0
            for (index, numerator) in weights.enumerated() {
                let q = Double(numerator) / 10000
                let parameter = a * (1 - q) + b * q
                let weight = Interval(lower: q.nextDown, upper: q.nextUp)
                let complement = Interval(lower: (1 - weight.upper).nextDown,
                                          upper: (1 - weight.lower).nextUp)
                guard parameter.isFinite,
                      let lowerPart = leftInterval.multiplied(by: complement),
                      let upperPart = rightInterval.multiplied(by: weight),
                      let ideal = lowerPart.adding(upperPart) else { valid = false; break }
                let displacement = max(abs(parameter - ideal.lower), abs(parameter - ideal.upper)).nextUp
                let normalized = (displacement / separation).nextUp
                guard normalized.isFinite, normalized <= 1e-5 else { valid = false; break }
                cellMaximumDisplacement = max(cellMaximumDisplacement, normalized)
                if index == 0, let last = parameters.last {
                    guard last == parameter else { valid = false; break }
                    continue
                }
                guard parameters.last.map({ parameter > $0 }) ?? true else { valid = false; break }
                parameters.append(parameter)
            }
            guard valid else { break }
            maximumDisplacement = max(maximumDisplacement, cellMaximumDisplacement)
            prefixMaximumDisplacements.append(maximumDisplacement)
        }
        if let templateStartedAt, let workRecorder {
            workRecorder.cuspPrefixTemplateSeconds += Self.elapsedSystemUptimeSeconds(since: templateStartedAt)
        }
        guard valid,
              prefixMaximumDisplacements.count == rootEnclosures.count - 1,
              parameters.count == edgeCount + 1 else { return nil }
        return PrefixSevenEdgeTemplate(cusp: decomposition.cusp,
            residual: decomposition.residual, variable: variable, domain: domain,
            rootEnclosures: rootEnclosures, parameters: parameters,
            prefixMaximumDisplacements: prefixMaximumDisplacements)
    }

    /// Derives one budget-search candidate from the precomputed root-cell template.
    static func prefixSevenEdgeCandidate(
        from template: PrefixSevenEdgeTemplate,
        maximumRootCells: Int,
        maximumPoints: Int,
        tolerance: Double,
        workRecorder: AdaptiveCurveSamplingWorkRecorder? = nil
    ) -> SevenEdgeCandidate? {
        guard maximumRootCells > 0, maximumPoints >= 8,
              template.maximumRootCells > 0 else { return nil }
        let cellCount = min(maximumRootCells, template.maximumRootCells)
        let rootCount = cellCount + 1
        let firstRoot = template.rootEnclosures[0]
        let lastRoot = template.rootEnclosures[cellCount]
        let first = firstRoot.lowerBound <= template.domain.lowerBound
            && template.domain.lowerBound <= firstRoot.upperBound
            ? template.domain.lowerBound : firstRoot.lowerBound / 2 + firstRoot.upperBound / 2
        let last = lastRoot.lowerBound <= template.domain.upperBound
            && template.domain.upperBound <= lastRoot.upperBound
            ? template.domain.upperBound : lastRoot.lowerBound / 2 + lastRoot.upperBound / 2
        let parameterCount = cellCount * 7 + 1
        guard first < last, parameterCount <= template.parameters.count,
              7 * cellCount < maximumPoints else { return nil }
        let maximumDisplacement = template.prefixMaximumDisplacements[cellCount - 1]
        let lipschitz = (sqrt(2).nextUp * Double.pi.nextUp).nextUp
        let mappingError = (((2 * lipschitz).nextUp * maximumDisplacement).nextUp)
        let baseBound = (0.0241.nextUp + mappingError).nextUp
        guard baseBound.isFinite, baseBound < 0.025 else { return nil }
        let baseCandidate = SevenEdgeCandidate(
            parameters: Array(template.parameters.prefix(parameterCount)),
            coveredParameterRange: first...last,
            maximumInterpolationBound: baseBound,
            baseInterpolationBound: baseBound,
            maximumNormalizedDisplacement: maximumDisplacement,
            rootCount: rootCount,
            residualSecondDerivativeBound: 0
        )

        return Self.candidateByAddingResidual(
            to: baseCandidate, residual: template.residual, variable: template.variable,
            tolerance: tolerance, maximumPoints: maximumPoints, workRecorder: workRecorder
        )
    }

    private static func candidateByAddingResidual(
        to candidate: SevenEdgeCandidate,
        residual: Expr?,
        variable: Symbol,
        tolerance: Double,
        maximumPoints: Int,
        workRecorder: AdaptiveCurveSamplingWorkRecorder?
    ) -> SevenEdgeCandidate? {
        let residualBound: Double
        if let residual {
            let jetStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
            guard let jet = IntervalSecondDerivativeBound.jetRanges(
                of: residual, variable: variable, over: candidate.coveredParameterRange
            ) else {
                if let jetStartedAt, let workRecorder {
                    workRecorder.cuspPrefixResidualJetSeconds += Self.elapsedSystemUptimeSeconds(since: jetStartedAt)
                    workRecorder.cuspPrefixResidualJetCalls += 1
                }
                return nil
            }
            if let jetStartedAt, let workRecorder {
                workRecorder.cuspPrefixResidualJetSeconds += Self.elapsedSystemUptimeSeconds(since: jetStartedAt)
                workRecorder.cuspPrefixResidualJetCalls += 1
            }
            residualBound = max(abs(jet.secondDerivative.lowerBound),
                                abs(jet.secondDerivative.upperBound)).nextUp
            guard residualBound.isFinite else { return nil }
        } else {
            residualBound = 0
        }
        guard tolerance.isFinite, tolerance > candidate.baseInterpolationBound else { return nil }
        let residualMargin = (tolerance - candidate.baseInterpolationBound).nextDown
        guard residualMargin.isFinite, residualMargin > 0 else { return nil }
        let splitScale = residualBound == 0
            ? 0
            : sqrt((residualBound / (8 * residualMargin)).nextUp).nextUp
        guard splitScale.isFinite else { return nil }
        let subdivisionStartedAt = workRecorder.map { _ in ProcessInfo.processInfo.systemUptime }
        var refinedParameters: [Double] = [candidate.parameters[0]]
        refinedParameters.reserveCapacity(min(maximumPoints, candidate.parameters.count * 2))
        for (left, right) in zip(candidate.parameters, candidate.parameters.dropFirst()) {
            let width = (right - left).nextUp
            let required = max(1, ((width * splitScale).nextUp).rounded(.up))
            guard required.isFinite, required < Double(Int.max),
                  required <= Double(maximumPoints) else {
                if let subdivisionStartedAt, let workRecorder {
                    workRecorder.cuspPrefixResidualSubdivisionSeconds += Self.elapsedSystemUptimeSeconds(since: subdivisionStartedAt)
                }
                return nil
            }
            let count = Int(required)
            guard refinedParameters.count <= maximumPoints - count else {
                if let subdivisionStartedAt, let workRecorder {
                    workRecorder.cuspPrefixResidualSubdivisionSeconds += Self.elapsedSystemUptimeSeconds(since: subdivisionStartedAt)
                }
                return nil
            }
            for index in 1...count {
                let value = index == count ? right : left + (right - left) * (Double(index) / Double(count))
                guard value > refinedParameters[refinedParameters.count - 1], value <= right else {
                    if let subdivisionStartedAt, let workRecorder {
                        workRecorder.cuspPrefixResidualSubdivisionSeconds += Self.elapsedSystemUptimeSeconds(since: subdivisionStartedAt)
                    }
                    return nil
                }
                refinedParameters.append(value)
            }
        }
        guard refinedParameters.count <= maximumPoints else {
            if let subdivisionStartedAt, let workRecorder {
                workRecorder.cuspPrefixResidualSubdivisionSeconds += Self.elapsedSystemUptimeSeconds(since: subdivisionStartedAt)
            }
            return nil
        }
        let widths = zip(refinedParameters, refinedParameters.dropFirst()).map { $1 - $0 }
        guard let maximumWidth = widths.max(), maximumWidth.isFinite else {
            if let subdivisionStartedAt, let workRecorder {
                workRecorder.cuspPrefixResidualSubdivisionSeconds += Self.elapsedSystemUptimeSeconds(since: subdivisionStartedAt)
            }
            return nil
        }
        let residualError = residualBound == 0 ? 0
            : ((residualBound * (maximumWidth * maximumWidth).nextUp).nextUp / 8).nextUp
        let combinedBound = residualBound == 0
            ? candidate.maximumInterpolationBound
            : (candidate.maximumInterpolationBound + residualError).nextUp
        guard combinedBound.isFinite else {
            if let subdivisionStartedAt, let workRecorder {
                workRecorder.cuspPrefixResidualSubdivisionSeconds += Self.elapsedSystemUptimeSeconds(since: subdivisionStartedAt)
            }
            return nil
        }
        if let subdivisionStartedAt, let workRecorder {
            workRecorder.cuspPrefixResidualSubdivisionSeconds += Self.elapsedSystemUptimeSeconds(since: subdivisionStartedAt)
        }
        return SevenEdgeCandidate(parameters: refinedParameters,
            coveredParameterRange: candidate.coveredParameterRange,
            maximumInterpolationBound: combinedBound,
            baseInterpolationBound: candidate.baseInterpolationBound,
            maximumNormalizedDisplacement: candidate.maximumNormalizedDisplacement,
            rootCount: candidate.rootCount,
            residualSecondDerivativeBound: residualBound)
    }

    private static func cuspPlusSmoothResidual(
        _ expression: Expr, variable: Symbol
    ) -> (cusp: Expr, residual: Expr?)? {
        if phaseSlopeMagnitudeUpperBound(of: expression, variable: variable) != nil {
            return (expression, nil)
        }
        guard case .binary(.add, let lhs, let rhs) = expression else { return nil }
        for (cusp, residual) in [(lhs, rhs), (rhs, lhs)] {
            guard phaseSlopeMagnitudeUpperBound(of: cusp, variable: variable) != nil else { continue }
            return (cusp, residual)
        }
        return nil
    }

    /// Builds a uniform-per-root-cell candidate mesh for an affine-phase cusp.
    /// Every root representative is a cell boundary; the interval count comes
    /// from the C² interpolation bound plus the one-kink enclosure correction.
    /// Returns nil if the expression, root list, floating-point arithmetic, or
    /// point budget cannot support the plan.
    static func uniformRootCellMeshParameters(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        rootEnclosures: [ClosedRange<Double>],
        tolerance: Double,
        maximumPoints: Int
    ) -> [Double]? {
        uniformRootCellMeshParameters(
            of: expression, variable: variable, over: domain,
            rootEnclosures: rootEnclosures, tolerance: tolerance,
            maximumPoints: maximumPoints, onlyBoundaryCells: false
        )
    }

    private static func uniformRootCellBoundaryMeshParameters(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        rootEnclosures: [ClosedRange<Double>],
        tolerance: Double,
        maximumPoints: Int
    ) -> [Double]? {
        uniformRootCellMeshParameters(
            of: expression, variable: variable, over: domain,
            rootEnclosures: rootEnclosures, tolerance: tolerance,
            maximumPoints: maximumPoints, onlyBoundaryCells: true
        )
    }

    private static func uniformRootCellMeshParameters(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        rootEnclosures: [ClosedRange<Double>],
        tolerance: Double,
        maximumPoints: Int,
        onlyBoundaryCells: Bool
    ) -> [Double]? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound < domain.upperBound,
              tolerance.isFinite, tolerance > 0,
              maximumPoints >= 2,
              case .unary(.squareRoot, let radicand) = expression,
              case .binary(.add, let lhs, let rhs) = radicand else { return nil }

        let phaseExpression: Expr
        if isOne(lhs), case .sine(let phase) = rhs {
            phaseExpression = phase
        } else if isOne(rhs), case .sine(let phase) = lhs {
            phaseExpression = phase
        } else {
            return nil
        }
        guard let phase = affine(phaseExpression, variable: variable),
              phase.dependsOnVariable, phase.slope.excludesZero,
              zip(rootEnclosures, rootEnclosures.dropFirst()).allSatisfy({ $0.upperBound < $1.lowerBound }),
              rootEnclosures.allSatisfy({ $0.lowerBound.isFinite && $0.upperBound.isFinite
                  && $0.lowerBound <= $0.upperBound
                  && $0.upperBound >= domain.lowerBound && $0.lowerBound <= domain.upperBound }) else { return nil }

        let angularFrequency = max(abs(phase.slope.lower), abs(phase.slope.upper)).nextUp
        let rootWidth = rootEnclosures.map { ($0.upperBound - $0.lowerBound).nextUp }.max() ?? 0
        let rootTwo = sqrt(2.0).nextUp
        let derivativeJump = (rootTwo * angularFrequency).nextUp
        let correction = (derivativeJump * rootWidth).nextUp
        let smoothAllowance = (tolerance - correction).nextDown
        guard angularFrequency.isFinite, rootWidth.isFinite,
              derivativeJump.isFinite, correction.isFinite, smoothAllowance > 0 else { return nil }

        let angularSquare = (angularFrequency * angularFrequency).nextUp
        let curvatureBound = ((rootTwo / 4).nextUp * angularSquare).nextUp
        let ratio = (curvatureBound / (8 * smoothAllowance).nextDown).nextUp
        let intervalScale = sqrt(ratio).nextUp
        guard curvatureBound.isFinite, ratio.isFinite, intervalScale.isFinite else { return nil }

        var boundaries = [domain.lowerBound]
        boundaries.reserveCapacity(rootEnclosures.count + 2)
        for root in rootEnclosures {
            let representative: Double
            if root.lowerBound <= domain.lowerBound && domain.lowerBound <= root.upperBound {
                representative = domain.lowerBound
            } else if root.lowerBound <= domain.upperBound && domain.upperBound <= root.upperBound {
                representative = domain.upperBound
            } else {
                representative = root.lowerBound / 2 + root.upperBound / 2
            }
            guard representative.isFinite,
                  representative >= domain.lowerBound, representative <= domain.upperBound else { return nil }
            if representative > boundaries[boundaries.count - 1] {
                boundaries.append(representative)
            }
        }
        if boundaries.last != domain.upperBound { boundaries.append(domain.upperBound) }
        guard boundaries.count >= 2 else { return nil }

        var parameters: [Double] = [domain.lowerBound]
        let (capacityEstimate, capacityOverflow) = boundaries.count.multipliedReportingOverflow(by: 10)
        let reserveEstimate = onlyBoundaryCells ? min(maximumPoints, 32)
            : min(maximumPoints, capacityOverflow ? maximumPoints : capacityEstimate)
        parameters.reserveCapacity(reserveEstimate)
        let firstRootIsAtLowerEndpoint = rootEnclosures.first.map {
            $0.lowerBound <= domain.lowerBound && domain.lowerBound <= $0.upperBound
        } ?? false
        let lastRootIsAtUpperEndpoint = rootEnclosures.last.map {
            $0.lowerBound <= domain.upperBound && domain.upperBound <= $0.upperBound
        } ?? false
        for cell in 0..<(boundaries.count - 1) {
            if onlyBoundaryCells {
                let lowerBoundaryCell = cell == 0 && !firstRootIsAtLowerEndpoint
                let upperBoundaryCell = cell == boundaries.count - 2 && !lastRootIsAtUpperEndpoint
                if !lowerBoundaryCell && !upperBoundaryCell { continue }
            }
            let left = boundaries[cell]
            let right = boundaries[cell + 1]
            let width = (right - left).nextUp
            let required = (width * intervalScale).nextUp
            guard required.isFinite, required < Double(Int.max - 1) else { return nil }
            // The upward-rounded width/scale and downward-rounded error margin
            // make ceil(required) sufficient; per-chord checks can still refine
            // any interval affected by representable-point rounding.
            let intervalCount = max(1, Int(ceil(required)))
            let (newCount, overflow) = parameters.count.addingReportingOverflow(intervalCount)
            guard !overflow, newCount <= maximumPoints else { return nil }
            if intervalCount > 1 {
                for step in 1..<intervalCount {
                    let parameter = left + (right - left) * Double(step) / Double(intervalCount)
                    guard parameter.isFinite, parameter > left, parameter < right,
                          parameters.last.map({ parameter > $0 }) ?? true else { return nil }
                    parameters.append(parameter)
                }
            }
            guard parameters.last != right else { return nil }
            parameters.append(right)
        }
        if onlyBoundaryCells, parameters.last != domain.upperBound {
            parameters.append(domain.upperBound)
        }
        guard parameters.count <= maximumPoints,
              parameters.first == domain.lowerBound, parameters.last == domain.upperBound else { return nil }
        return parameters
    }

    private static func safeInteger(_ value: Double) -> Int? {
        guard value.isFinite,
              value > Double(Int.min), value < Double(Int.max),
              abs(value) <= 9_007_199_254_740_992 else { return nil }
        return Int(value)
    }

    private static func affine(_ expression: Expr, variable: Symbol) -> Affine? {
        switch expression {
        case .number, .pi:
            guard let value = constant(expression) else { return nil }
            return Affine(slope: Interval(lower: 0, upper: 0), intercept: value,
                          dependsOnVariable: false)
        case .symbol(let symbol):
            guard symbol == variable else { return nil }
            return Affine(slope: Interval(lower: 1, upper: 1), intercept: Interval(lower: 0, upper: 0),
                          dependsOnVariable: true)
        case .unary(.positive, let operand):
            return affine(operand, variable: variable)
        case .unary(.negate, let operand):
            guard let value = affine(operand, variable: variable),
                  let slope = value.slope.negated(),
                  let intercept = value.intercept.negated() else { return nil }
            return Affine(slope: slope, intercept: intercept,
                          dependsOnVariable: value.dependsOnVariable)
        case .unary(.squareRoot, _), .sine, .cosine, .tangent,
             .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent,
             .arctangent, .exponential, .naturalLogarithm, .absoluteValue,
             .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        case .binary(.add, let lhs, let rhs), .binary(.subtract, let lhs, let rhs):
            guard let left = affine(lhs, variable: variable),
                  let right = affine(rhs, variable: variable) else { return nil }
            let subtract: Bool
            if case .binary(.subtract, _, _) = expression { subtract = true } else { subtract = false }
            let rightSlope = subtract ? right.slope.negated() : right.slope
            let rightIntercept = subtract ? right.intercept.negated() : right.intercept
            guard let rightSlope, let rightIntercept,
                  let slope = left.slope.adding(rightSlope),
                  let intercept = left.intercept.adding(rightIntercept) else { return nil }
            return Affine(slope: slope, intercept: intercept,
                          dependsOnVariable: left.dependsOnVariable || right.dependsOnVariable)
        case .binary(.multiply, let lhs, let rhs):
            guard let left = affine(lhs, variable: variable),
                  let right = affine(rhs, variable: variable),
                  !(left.dependsOnVariable && right.dependsOnVariable) else { return nil }
            if left.dependsOnVariable {
                return multiply(left, by: right.intercept)
            }
            return multiply(right, by: left.intercept)
        case .binary(.divide, let lhs, let rhs):
            guard let left = affine(lhs, variable: variable),
                  let right = affine(rhs, variable: variable),
                  !right.dependsOnVariable,
                  let slope = left.slope.divided(by: right.intercept),
                  let intercept = left.intercept.divided(by: right.intercept) else { return nil }
            return Affine(slope: slope, intercept: intercept,
                          dependsOnVariable: left.dependsOnVariable)
        case .binary(.power, _, _):
            return nil
        }
    }

    private static func multiply(_ affine: Affine, by scalar: Interval) -> Affine? {
        guard let slope = affine.slope.multiplied(by: scalar),
              let intercept = affine.intercept.multiplied(by: scalar) else { return nil }
        return Affine(slope: slope, intercept: intercept,
                      dependsOnVariable: affine.dependsOnVariable)
    }

    private static func constant(_ expression: Expr) -> Interval? {
        switch expression {
        case .number(let number):
            let numerator = Interval(lower: Double(number.numerator).nextDown,
                                     upper: Double(number.numerator).nextUp)
            let denominator = Interval(lower: Double(number.denominator).nextDown,
                                       upper: Double(number.denominator).nextUp)
            return numerator.divided(by: denominator)
        case .pi:
            return Interval.make(Double.pi.nextDown, Double.pi.nextUp)
        case .unary(.positive, let operand):
            return constant(operand)
        case .unary(.negate, let operand):
            return constant(operand)?.negated()
        case .binary(.add, let lhs, let rhs):
            guard let left = constant(lhs), let right = constant(rhs) else { return nil }
            return left.adding(right)
        case .binary(.subtract, let lhs, let rhs):
            guard let left = constant(lhs), let right = constant(rhs) else { return nil }
            return left.subtracting(right)
        case .binary(.multiply, let lhs, let rhs):
            guard let left = constant(lhs), let right = constant(rhs) else { return nil }
            return left.multiplied(by: right)
        case .binary(.divide, let lhs, let rhs):
            guard let left = constant(lhs), let right = constant(rhs) else { return nil }
            return left.divided(by: right)
        case .binary(.power, _, _), .symbol, .sine, .cosine, .unary(.squareRoot, _),
             .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent,
             .arctangent, .exponential, .naturalLogarithm, .absoluteValue,
             .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        }
    }

    private static func isOne(_ expression: Expr) -> Bool {
        guard case .number(let value) = expression else { return false }
        return value.numerator == 1 && value.denominator == 1
    }
}
