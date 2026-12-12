import Foundation
import MathSemantics

struct IntervalJetRanges: Sendable {
    let value: ClosedRange<Double>
    let firstDerivative: ClosedRange<Double>
    let secondDerivative: ClosedRange<Double>
}

/// Conservative interval automatic differentiation for the real Expr subset used by
/// scalar curves. A nil result means the expression/domain is outside this analyzer.
/// This is internal refinement evidence; public result provenance remains unchanged.
enum IntervalSecondDerivativeBound {
    /// Encloses sin(g/2 + π/4) from an outward interval for g, preserving
    /// the phase dependency needed to identify root-free cells of
    /// sqrt(1 + sin(g)) = sqrt(2) * |sin(g/2 + π/4)|.
    static func absoluteSineTransformRange(of phaseRange: ClosedRange<Double>) -> ClosedRange<Double>? {
        guard phaseRange.lowerBound.isFinite, phaseRange.upperBound.isFinite,
              phaseRange.lowerBound <= phaseRange.upperBound else { return nil }
        let phase = Interval(phaseRange.lowerBound, phaseRange.upperBound)
        let pi = Interval(Double.pi.nextDown, Double.pi.nextUp)
        guard let halfPhase = phase.multiplied(by: Interval(0.5, 0.5)),
              let quarterPi = pi.multiplied(by: Interval(0.25, 0.25)),
              let transformed = halfPhase.adding(quarterPi),
              let sine = Interval.sineAndCosineRanges(over: transformed)?.sine,
              sine.isFinite else { return nil }
        return sine.lower...sine.upper
    }

    static func jetRanges(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> IntervalJetRanges? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound,
              let jet = evaluate(expression, variable: variable, over: Interval(domain.lowerBound, domain.upperBound)),
              jet.value.isFinite, jet.first.isFinite, jet.second.isFinite else { return nil }
        return IntervalJetRanges(
            value: jet.value.lower...jet.value.upper,
            firstDerivative: jet.first.lower...jet.first.upper,
            secondDerivative: jet.second.lower...jet.second.upper
        )
    }

    static func valueRange(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> ClosedRange<Double>? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound,
              let jet = evaluate(expression, variable: variable, over: Interval(domain.lowerBound, domain.upperBound)),
              jet.value.isFinite else { return nil }
        return jet.value.lower...jet.value.upper
    }

    /// Encloses expression values without computing derivative intervals. For
    /// partially defined intervals this encloses only the defined value subset,
    /// like `definedValueRange`; it is suitable for singleton evaluator-error
    /// checks only when the scalar evaluation itself returned a finite value.
    static func valueOnlyRange(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> ClosedRange<Double>? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound,
              let range = evaluateValueRange(expression, variable: variable, over: Interval(domain.lowerBound, domain.upperBound)),
              range.isFinite else { return nil }
        return range.lower...range.upper
    }

    static func firstDerivativeRange(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> ClosedRange<Double>? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound,
              let jet = evaluate(expression, variable: variable, over: Interval(domain.lowerBound, domain.upperBound)),
              jet.first.isFinite else { return nil }
        return jet.first.lower...jet.first.upper
    }

    /// Encloses values at which an expression is defined on the requested interval.
    /// Unlike `valueRange`, this may return a range for only the defined subset when
    /// an operation such as square root has a partially invalid interval. It is a
    /// refinement-risk signal only and must not prove condition coverage or continuity.
    static func definedValueRange(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> ClosedRange<Double>? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound else { return nil }
        if case .binary(.divide, let numerator, let denominator) = expression,
           numerator == denominator {
            // Preserve the shared dependency in g/g. The value is exactly 1
            // wherever the quotient is defined, including intervals that also
            // contain zeros of g; this is a value-image fact, not a coverage proof.
            return 1...1
        }
        let interval = Interval(domain.lowerBound, domain.upperBound)
        // This API is used for a defined-value image, not a derivative bound.
        // Prefer value-only interval propagation so alias-risk checks avoid the
        // first/second derivative work of a full Jet. Retain Jet evaluation as
        // a fallback for expression shapes with specialized dependency handling.
        guard let range = evaluateValueRange(expression, variable: variable, over: interval)
                ?? evaluate(expression, variable: variable, over: interval)?.value,
              range.isFinite else { return nil }
        return range.lower...range.upper
    }

    /// Returns whether this interval may contain points where the Expr is not
    /// real-defined. A false result is conservative evidence only for the
    /// currently supported domain-sensitive operations; unsupported range
    /// analysis fails closed. This does not prove evaluator agreement.
    static func mayContainUndefinedValues(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> Bool {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound else { return true }
        guard containsDomainSensitiveOperation(expression) else { return false }
        return mayContainUndefinedValues(
            expression,
            variable: variable,
            over: Interval(domain.lowerBound, domain.upperBound)
        )
    }

    private static func mayContainUndefinedValues(
        _ expression: Expr,
        variable: Symbol,
        over domain: Interval
    ) -> Bool {
        switch expression {
        case .number, .pi, .symbol:
            return false
        case .unary(let operation, let operand):
            if mayContainUndefinedValues(operand, variable: variable, over: domain) { return true }
            guard operation == .squareRoot else { return false }
            guard let radicand = evaluateValueRange(operand, variable: variable, over: domain) else { return true }
            return radicand.lower < 0
        case .binary(let operation, let lhs, let rhs):
            if mayContainUndefinedValues(lhs, variable: variable, over: domain)
                || mayContainUndefinedValues(rhs, variable: variable, over: domain) { return true }
            switch operation {
            case .divide:
                guard let denominator = evaluateValueRange(rhs, variable: variable, over: domain) else { return true }
                return denominator.containsZero
            case .power:
                guard case .number(let exponent) = rhs else { return true }
                guard let base = evaluateValueRange(lhs, variable: variable, over: domain) else { return true }
                if exponent.denominator == 1 {
                    return exponent.numerator < 0 && base.containsZero
                }
                guard exponent.denominator == 2 else { return true }
                return base.lower < 0 || (exponent.numerator < 0 && base.containsZero)
            case .add, .subtract, .multiply:
                return false
            }
        case .sine(let argument), .cosine(let argument):
            return mayContainUndefinedValues(argument, variable: variable, over: domain)
        case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent,
             .arctangent, .exponential, .naturalLogarithm, .absoluteValue,
             .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return true
        }
    }

    private static func containsDomainSensitiveOperation(_ expression: Expr) -> Bool {
        switch expression {
        case .unary(.squareRoot, _): return true
        case .unary(_, let operand): return containsDomainSensitiveOperation(operand)
        case .binary(.divide, _, _): return true
        case .binary(.power, let base, let exponent):
            if case .number(let number) = exponent,
               number.denominator == 1,
               number.numerator >= 0 {
                return containsDomainSensitiveOperation(base)
            }
            return true
        case .binary(_, let lhs, let rhs):
            return containsDomainSensitiveOperation(lhs) || containsDomainSensitiveOperation(rhs)
        case .sine(let argument), .cosine(let argument):
            return containsDomainSensitiveOperation(argument)
        case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent,
             .arctangent, .exponential, .naturalLogarithm, .absoluteValue,
             .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return true
        case .number, .pi, .symbol: return false
        }
    }

    static func maximumMagnitude(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        disableAffineTrigJetFastPathForBenchmark: Bool = false
    ) -> Double? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound else { return nil }
        if !disableAffineTrigJetFastPathForBenchmark, case .sine(let argument) = expression {
            if let bound = affineTrigSecondDerivativeMagnitude(
                argument, variable: variable, over: Interval(domain.lowerBound, domain.upperBound), useSine: true
            ) { return bound }
        } else if !disableAffineTrigJetFastPathForBenchmark, case .cosine(let argument) = expression {
            if let bound = affineTrigSecondDerivativeMagnitude(
                argument, variable: variable, over: Interval(domain.lowerBound, domain.upperBound), useSine: false
            ) { return bound }
        }
        guard let jet = evaluate(
            expression,
            variable: variable,
            over: Interval(domain.lowerBound, domain.upperBound),
            enableAffineTrigJetFastPath: !disableAffineTrigJetFastPathForBenchmark
        ),
              jet.second.lower.isFinite, jet.second.upper.isFinite else { return nil }
        return max(abs(jet.second.lower), abs(jet.second.upper)).nextUp
    }

    /// Fast path for affine-angle sine/cosine. It computes only the local range
    /// needed by f'' instead of constructing a full second-order Expr jet.
    private static func affineTrigSecondDerivativeMagnitude(
        _ argument: Expr,
        variable: Symbol,
        over domain: Interval,
        useSine: Bool
    ) -> Double? {
        guard let affine = affineLinearPolynomial(argument, variable: variable),
              let angleDelta = affine.linear.multiplied(by: domain),
              let angle = angleDelta.adding(affine.constant),
              let trig = Interval.sineAndCosineRanges(over: angle),
              let squaredSlope = affine.linear.squared(),
              let secondDerivative = squaredSlope.multiplied(by: useSine ? trig.sine : trig.cosine) else { return nil }
        let bound = max(abs(secondDerivative.lower), abs(secondDerivative.upper)).nextUp
        return bound.isFinite ? bound : nil
    }

    private struct LinearPolynomial {
        let constant: Interval
        let linear: Interval
    }

    private static func affineLinearPolynomial(_ expression: Expr, variable: Symbol) -> LinearPolynomial? {
        switch expression {
        case .number(let number):
            guard let constant = Interval.enclosing(number) else { return nil }
            return LinearPolynomial(constant: constant, linear: .zero)
        case .pi:
            return LinearPolynomial(constant: Interval(Double.pi.nextDown, Double.pi.nextUp), linear: .zero)
        case .symbol(let symbol):
            guard symbol == variable else { return nil }
            return LinearPolynomial(constant: .zero, linear: .one)
        case .unary(let operation, let operand):
            guard let input = affineLinearPolynomial(operand, variable: variable) else { return nil }
            switch operation {
            case .positive: return input
            case .negate:
                guard let constant = input.constant.negated(),
                      let linear = input.linear.negated() else { return nil }
                return LinearPolynomial(constant: constant, linear: linear)
            case .squareRoot: return nil
            }
        case .binary(let operation, let lhs, let rhs):
            guard let left = affineLinearPolynomial(lhs, variable: variable),
                  let right = affineLinearPolynomial(rhs, variable: variable) else { return nil }
            switch operation {
            case .add:
                guard let constant = left.constant.adding(right.constant),
                      let linear = left.linear.adding(right.linear) else { return nil }
                return LinearPolynomial(constant: constant, linear: linear)
            case .subtract:
                guard let constant = left.constant.subtracting(right.constant),
                      let linear = left.linear.subtracting(right.linear) else { return nil }
                return LinearPolynomial(constant: constant, linear: linear)
            case .multiply:
                if left.linear.isExactZero {
                    guard let constant = left.constant.multiplied(by: right.constant),
                          let linear = left.constant.multiplied(by: right.linear) else { return nil }
                    return LinearPolynomial(constant: constant, linear: linear)
                }
                if right.linear.isExactZero {
                    guard let constant = right.constant.multiplied(by: left.constant),
                          let linear = right.constant.multiplied(by: left.linear) else { return nil }
                    return LinearPolynomial(constant: constant, linear: linear)
                }
                return nil
            case .divide:
                guard right.linear.isExactZero,
                      let constant = left.constant.divided(by: right.constant),
                      let linear = left.linear.divided(by: right.constant) else { return nil }
                return LinearPolynomial(constant: constant, linear: linear)
            case .power: return nil
            }
        case .sine, .cosine, .tangent, .hyperbolicSine, .hyperbolicCosine,
             .hyperbolicTangent, .arctangent, .exponential, .naturalLogarithm,
             .absoluteValue, .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        }
    }

    /// Conditional linear-interpolation error bound for the exact structure
    /// `sqrt(1 + sin(g))`. The identity `sqrt(1+sin(g)) = sqrt(2)*|sin(g/2+π/4)|`
    /// gives a Lipschitz bound that remains valid across cusp roots. If the
    /// interval enclosure proves the transformed sine has fixed sign, a C²
    /// interpolation bound is tighter. Validity depends on the scalar evaluator
    /// agreeing with this Expr and on the interval jet/range enclosures being sound.
    static func squareRootOnePlusSineChordErrorBound(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> Double? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound,
              let phase = squareRootOnePlusSinePhase(in: expression),
              let jet = jetRanges(of: phase, variable: variable, over: domain) else { return nil }
        let slope = max(abs(jet.firstDerivative.lowerBound), abs(jet.firstDerivative.upperBound)).nextUp
        let width = (domain.upperBound - domain.lowerBound).nextUp
        guard slope.isFinite, width.isFinite else { return nil }

        let rootTwo = sqrt(2.0).nextUp
        let lipschitzProduct = (rootTwo * slope).nextUp
        let lipschitzBound = ((lipschitzProduct * width).nextUp / 4).nextUp
        guard lipschitzBound.isFinite else { return nil }

        guard let transformedRange = absoluteSineTransformRange(of: jet.value),
              transformedRange.lowerBound > 0 || transformedRange.upperBound < 0 else {
            return lipschitzBound
        }
        let curvature = max(abs(jet.secondDerivative.lowerBound), abs(jet.secondDerivative.upperBound)).nextUp
        let slopeSquared = (slope * slope).nextUp
        let twiceCurvature = (2 * curvature).nextUp
        let derivativeSum = (slopeSquared + twiceCurvature).nextUp
        let secondDerivativeBound = ((rootTwo / 4).nextUp * derivativeSum).nextUp
        let widthSquared = (width * width).nextUp
        let smoothBound = ((secondDerivativeBound * widthSquared).nextUp / 8).nextUp
        guard smoothBound.isFinite else { return lipschitzBound }
        return min(lipschitzBound, smoothBound)
    }

    /// Conditional interpolation bound for an affine cusp-aligned chord.
    /// `rootEnclosures` must be the complete, sorted, disjoint output from
    /// `AffineCuspRootIsolation` for this exact affine-phase expression and a
    /// containing domain. Root-free chords use the C² interpolation bound;
    /// chords adjacent to one enclosed cusp add the root-location correction.
    /// Returns nil when a root is interior to the chord or multiple enclosures
    /// intersect it.
    static func squareRootOnePlusSineAlignedChordErrorBound(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        rootEnclosures: [ClosedRange<Double>]
    ) -> Double? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound,
              let phase = squareRootOnePlusSinePhase(in: expression),
              let jet = jetRanges(of: phase, variable: variable, over: domain) else { return nil }

        let slope = max(abs(jet.firstDerivative.lowerBound), abs(jet.firstDerivative.upperBound)).nextUp
        let curvature = max(abs(jet.secondDerivative.lowerBound), abs(jet.secondDerivative.upperBound)).nextUp
        let width = (domain.upperBound - domain.lowerBound).nextUp
        guard slope.isFinite, curvature.isFinite, width.isFinite else { return nil }

        // The exact affine-phase recognizer guarantees that this expression's
        // phase has a constant derivative and zero second derivative; interval
        // widening may leave a tiny nonzero curvature enclosure. Use the general
        // C² composition bound, which remains valid for that enclosure.
        let slopeSquared = (slope * slope).nextUp
        let twiceCurvature = (2 * curvature).nextUp
        let derivativeSum = (slopeSquared + twiceCurvature).nextUp
        let secondDerivative = ((sqrt(2.0).nextUp / 4).nextUp * derivativeSum).nextUp
        let widthSquared = (width * width).nextUp
        let smoothBound = ((secondDerivative * widthSquared).nextUp / 8).nextUp
        guard smoothBound.isFinite else { return nil }

        // Root enclosures are parameter-sorted and disjoint by contract. Find
        // the first possible overlap logarithmically; scanning the complete root
        // list for every chord made high-frequency aligned curves quadratic work.
        var lowerIndex = 0
        var upperIndex = rootEnclosures.count
        while lowerIndex < upperIndex {
            let midpoint = lowerIndex + (upperIndex - lowerIndex) / 2
            if rootEnclosures[midpoint].upperBound < domain.lowerBound {
                lowerIndex = midpoint + 1
            } else {
                upperIndex = midpoint
            }
        }
        var intersectingRoots: [ClosedRange<Double>] = []
        var rootIndex = lowerIndex
        while rootIndex < rootEnclosures.count,
              rootEnclosures[rootIndex].lowerBound <= domain.upperBound {
            if rootEnclosures[rootIndex].upperBound >= domain.lowerBound {
                intersectingRoots.append(rootEnclosures[rootIndex])
            }
            rootIndex += 1
        }
        guard !intersectingRoots.isEmpty else {
            // Complete affine root enumeration proves this chord is root-free.
            // Do not fall back to the global Lipschitz estimate merely because
            // interval sine ranges still touch zero near a nearby endpoint.
            return smoothBound
        }
        guard intersectingRoots.count == 1,
              let root = intersectingRoots.first,
              (root.lowerBound <= domain.lowerBound && domain.lowerBound <= root.upperBound
               || root.lowerBound <= domain.upperBound && domain.upperBound <= root.upperBound) else {
            return nil
        }

        let rootWidth = (root.upperBound - root.lowerBound).nextUp
        guard rootWidth.isFinite else { return nil }
        let derivativeJump = (sqrt(2.0).nextUp * slope).nextUp
        let kinkBound = (derivativeJump * rootWidth).nextUp
        let totalBound = (smoothBound + kinkBound).nextUp
        return totalBound.isFinite ? totalBound : nil
    }

    /// Conditional chord bound for a top-level sum/difference containing one or
    /// more `sqrt(1 + sin(g))` terms and otherwise C² terms. Linear interpolation
    /// is additive, so the scalar error is bounded by the sum of each term's
    /// interpolation bound. This deliberately does not distribute through
    /// products or nonlinear functions.
    static func additiveSquareRootOnePlusSineChordErrorBound(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> Double? {
        var terms: [Expr] = []
        func collectAdditiveTerms(_ expression: Expr) {
            switch expression {
            case .unary(.positive, let operand), .unary(.negate, let operand):
                collectAdditiveTerms(operand)
            case .binary(.add, let lhs, let rhs), .binary(.subtract, let lhs, let rhs):
                collectAdditiveTerms(lhs)
                collectAdditiveTerms(rhs)
            default:
                terms.append(expression)
            }
        }
        collectAdditiveTerms(expression)
        guard terms.contains(where: {
            if squareRootOnePlusSinePhase(in: $0) != nil { return true }
            guard case .binary(.multiply, let lhs, let rhs) = $0 else { return false }
            return squareRootOnePlusSinePhase(in: lhs) != nil
                || squareRootOnePlusSinePhase(in: rhs) != nil
        }),
              domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound else { return nil }

        let width = (domain.upperBound - domain.lowerBound).nextUp
        let widthSquared = (width * width).nextUp
        var totalBound = 0.0
        for term in terms {
            let termBound: Double
            if squareRootOnePlusSinePhase(in: term) != nil {
                guard let bound = squareRootOnePlusSineChordErrorBound(
                    of: term, variable: variable, over: domain
                ) else { return nil }
                termBound = bound
            } else if let bound = squareRootOnePlusSineProductChordErrorBound(
                of: term, variable: variable, over: domain
            ) {
                termBound = bound
            } else {
                guard let secondDerivative = maximumMagnitude(
                    of: term, variable: variable, over: domain
                ) else { return nil }
                termBound = ((secondDerivative * widthSquared).nextUp / 8).nextUp
            }
            totalBound = (totalBound + termBound).nextUp
        }
        return totalBound.isFinite ? totalBound : nil
    }

    /// Conditional error bound for a top-level additive expression containing
    /// the supplied affine square-root-sine cusp term. The cusp uses its complete
    /// root-aligned enclosure set; every other additive term must be C² on this
    /// exact interval and uses `M h²/8`. The caller must prove the request
    /// condition across the interval before using this bound.
    static func additiveAlignedSquareRootOnePlusSineChordErrorBound(
        of expression: Expr,
        cuspTerm: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>,
        rootEnclosures: [ClosedRange<Double>]
    ) -> Double? {
        guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound,
              squareRootOnePlusSinePhase(in: cuspTerm) != nil else { return nil }
        var terms: [Expr] = []
        func collectAdditiveTerms(_ expression: Expr) {
            switch expression {
            case .unary(.positive, let operand), .unary(.negate, let operand):
                collectAdditiveTerms(operand)
            case .binary(.add, let lhs, let rhs), .binary(.subtract, let lhs, let rhs):
                collectAdditiveTerms(lhs)
                collectAdditiveTerms(rhs)
            default:
                terms.append(expression)
            }
        }
        collectAdditiveTerms(expression)
        guard terms.contains(cuspTerm) else { return nil }

        let width = (domain.upperBound - domain.lowerBound).nextUp
        let widthSquared = (width * width).nextUp
        var totalBound = 0.0
        for term in terms {
            let termBound: Double
            if term == cuspTerm {
                guard let bound = squareRootOnePlusSineAlignedChordErrorBound(
                    of: term, variable: variable, over: domain,
                    rootEnclosures: rootEnclosures
                ) else { return nil }
                termBound = bound
            } else {
                guard squareRootOnePlusSinePhase(in: term) == nil,
                      let secondDerivative = maximumMagnitude(
                        of: term, variable: variable, over: domain
                      ) else { return nil }
                termBound = ((secondDerivative * widthSquared).nextUp / 8).nextUp
            }
            totalBound = (totalBound + termBound).nextUp
        }
        return totalBound.isFinite ? totalBound : nil
    }

    /// Conditional chord error for one recognized cusp factor multiplied by a
    /// C² factor. Write `uv = v(a)u + u(a)(v-v(a)) + (u-u(a))(v-v(a))`
    /// at the left endpoint `a`. The first two terms use the cusp and smooth
    /// interpolation bounds. The final product vanishes at `a`; its value and
    /// endpoint chord are each bounded by `L_u L_v h²`, giving the factor 2.
    /// The result depends on faithful evaluation and sound outward interval jets.
    private static func squareRootOnePlusSineProductChordErrorBound(
        of expression: Expr,
        variable: Symbol,
        over domain: ClosedRange<Double>
    ) -> Double? {
        guard case .binary(.multiply, let lhs, let rhs) = expression,
              domain.lowerBound.isFinite, domain.upperBound.isFinite,
              domain.lowerBound <= domain.upperBound else { return nil }
        let cusp: Expr
        let smooth: Expr
        if squareRootOnePlusSinePhase(in: lhs) != nil {
            cusp = lhs
            smooth = rhs
        } else if squareRootOnePlusSinePhase(in: rhs) != nil {
            cusp = rhs
            smooth = lhs
        } else {
            return nil
        }
        guard let phase = squareRootOnePlusSinePhase(in: cusp),
              let phaseJet = jetRanges(of: phase, variable: variable, over: domain),
              let smoothJet = jetRanges(of: smooth, variable: variable, over: domain),
              let cuspBound = squareRootOnePlusSineChordErrorBound(
                of: cusp, variable: variable, over: domain
              ) else { return nil }

        let width = (domain.upperBound - domain.lowerBound).nextUp
        let widthSquared = (width * width).nextUp
        let cuspLipschitz = ((sqrt(2.0).nextUp / 2).nextUp
            * max(abs(phaseJet.firstDerivative.lowerBound), abs(phaseJet.firstDerivative.upperBound)).nextUp).nextUp
        let smoothLipschitz = max(
            abs(smoothJet.firstDerivative.lowerBound), abs(smoothJet.firstDerivative.upperBound)
        ).nextUp
        let smoothCurvature = max(
            abs(smoothJet.secondDerivative.lowerBound), abs(smoothJet.secondDerivative.upperBound)
        ).nextUp
        let smoothMagnitude = max(abs(smoothJet.value.lowerBound), abs(smoothJet.value.upperBound)).nextUp
        let cuspMagnitude = sqrt(2.0).nextUp

        let cuspTerm = (smoothMagnitude * cuspBound).nextUp
        let smoothTerm = ((cuspMagnitude * smoothCurvature).nextUp * widthSquared / 8).nextUp
        let productSlope = (cuspLipschitz * smoothLipschitz).nextUp
        let crossTerm = ((2 * productSlope).nextUp * widthSquared).nextUp
        let total = ((cuspTerm + smoothTerm).nextUp + crossTerm).nextUp
        return total.isFinite ? total : nil
    }

    private static func squareRootOnePlusSinePhase(in expression: Expr) -> Expr? {
        guard case .unary(.squareRoot, let radicand) = expression,
              case .binary(.add, let lhs, let rhs) = radicand else { return nil }
        if isExactOne(lhs), case .sine(let phase) = rhs { return phase }
        if isExactOne(rhs), case .sine(let phase) = lhs { return phase }
        return nil
    }

    private static func isExactOne(_ expression: Expr) -> Bool {
        guard case .number(let exact) = expression else { return false }
        return exact.numerator == exact.denominator
    }

    private struct Interval {
        let lower: Double
        let upper: Double

        init(_ lower: Double, _ upper: Double) {
            self.lower = lower
            self.upper = upper
        }

        static let zero = Interval(0, 0)
        static let one = Interval(1, 1)
        static let unit = Interval(-1, 1)

        var excludesZero: Bool { upper < 0 || lower > 0 }
        var containsZero: Bool { lower <= 0 && upper >= 0 }
        var isExactZero: Bool { lower == 0 && upper == 0 }
        var isFinite: Bool { lower.isFinite && upper.isFinite && lower <= upper }

        func adding(_ other: Interval) -> Interval? {
            if isExactZero { return other }
            if other.isExactZero { return self }
            return Self.finite((lower + other.lower).nextDown, (upper + other.upper).nextUp)
        }

        func subtracting(_ other: Interval) -> Interval? {
            if other.isExactZero { return self }
            if isExactZero { return other.negated() }
            return Self.finite((lower - other.upper).nextDown, (upper - other.lower).nextUp)
        }

        func negated() -> Interval? {
            if isExactZero { return .zero }
            return Self.finite((-upper).nextDown, (-lower).nextUp)
        }

        func multiplied(by other: Interval) -> Interval? {
            if isExactZero || other.isExactZero { return .zero }
            let lowerLower = lower * other.lower
            let lowerUpper = lower * other.upper
            let upperLower = upper * other.lower
            let upperUpper = upper * other.upper
            guard lowerLower.isFinite, lowerUpper.isFinite,
                  upperLower.isFinite, upperUpper.isFinite else { return nil }

            // Match Array.min/max's first-value tie behavior while avoiding a
            // four-element temporary array and its generic traversal overhead.
            var minimum = lowerLower
            if lowerUpper < minimum { minimum = lowerUpper }
            if upperLower < minimum { minimum = upperLower }
            if upperUpper < minimum { minimum = upperUpper }
            var maximum = lowerLower
            if lowerUpper > maximum { maximum = lowerUpper }
            if upperLower > maximum { maximum = upperLower }
            if upperUpper > maximum { maximum = upperUpper }
            return Self.finite(minimum.nextDown, maximum.nextUp)
        }

        func reciprocal() -> Interval? {
            guard excludesZero else { return nil }
            let a = 1 / lower
            let b = 1 / upper
            return Self.finite(min(a, b).nextDown, max(a, b).nextUp)
        }

        func divided(by other: Interval) -> Interval? {
            guard let reciprocal = other.reciprocal() else { return nil }
            return multiplied(by: reciprocal)
        }

        func squared() -> Interval? {
            if isExactZero { return .zero }
            let maximum = max(abs(lower), abs(upper))
            let high = maximum * maximum
            let low = containsZero ? 0 : min(lower * lower, upper * upper)
            return Self.finite(low == 0 ? 0 : low.nextDown, high.nextUp)
        }

        func addingSymmetricError(_ error: Double) -> Interval? {
            guard error.isFinite, error >= 0 else { return nil }
            return Self.finite((lower - error).nextDown, (upper + error).nextUp)
        }

        func intersecting(_ other: Interval) -> Interval? {
            Self.finite(max(lower, other.lower), min(upper, other.upper))
        }

        static func hull(_ lhs: Interval, _ rhs: Interval) -> Interval? {
            finite(min(lhs.lower, rhs.lower), max(lhs.upper, rhs.upper))
        }

        func restrictedToUnitRange() -> Interval? {
            let boundedLower = max(-1, lower)
            let boundedUpper = min(1, upper)
            guard boundedLower <= boundedUpper else { return nil }
            return Interval(boundedLower, boundedUpper)
        }

        func raised(to exponent: Int64) -> Interval? {
            if exponent == 0 { return .one }
            if exponent < 0 {
                guard exponent != Int64.min,
                      let positive = raised(to: -exponent) else { return nil }
                return positive.reciprocal()
            }
            if exponent == 2 { return squared() }
            var remaining = UInt64(exponent)
            var factor = self
            var result = Interval.one
            while remaining > 0 {
                if remaining & 1 == 1 {
                    guard let product = result.multiplied(by: factor) else { return nil }
                    result = product
                }
                remaining >>= 1
                if remaining > 0 {
                    guard let square = factor.squared() else { return nil }
                    factor = square
                }
            }
            return result
        }

        func squareRoot() -> Interval? {
            guard lower >= 0 else { return nil }
            let low = sqrt(lower)
            let high = sqrt(upper)
            return Self.finite(low == 0 ? 0 : low.nextDown, high.nextUp)
        }

        static func enclosing(_ number: ExactNumber) -> Interval? {
            let value = Double(number.numerator) / Double(number.denominator)
            guard value.isFinite else { return nil }
            if number.numerator == 0 { return .zero }
            // Widen for integer conversion and binary64 division rounding.
            var lower = value
            var upper = value
            for _ in 0..<4 { lower = lower.nextDown; upper = upper.nextUp }
            return finite(lower, upper)
        }

        static func coefficient(_ value: Double) -> Interval? {
            guard value.isFinite else { return nil }
            if value == 0 { return .zero }
            return finite(value.nextDown, value.nextUp)
        }

        /// Certified Taylor enclosures after reducing a short finite phase to
        /// at most about pi/4 from a multiple of pi/2. Larger/unsupported
        /// phases conservatively retain the full sine/cosine range.
        static func sineAndCosineRanges(over phase: Interval) -> (sine: Interval, cosine: Interval)? {
            guard phase.isFinite,
                  max(abs(phase.lower), abs(phase.upper)) <= 1_000_000,
                  phase.upper - phase.lower <= Double.pi / 2 else {
                return (unit, unit)
            }

            let midpoint = phase.lower + (phase.upper - phase.lower) / 2
            let nearestQuadrant = (midpoint / (Double.pi / 2)).rounded()
            guard nearestQuadrant.isFinite,
                  abs(nearestQuadrant) <= 1_000_000 else {
                return (unit, unit)
            }
            let quadrant = Int64(nearestQuadrant)
            let pi = Interval(Double.pi.nextDown, Double.pi.nextUp)
            guard let halfPi = pi.multiplied(by: Interval(0.5, 0.5)),
                  let shift = halfPi.multiplied(by: Interval(Double(quadrant), Double(quadrant))),
                  let reduced = phase.subtracting(shift) else {
                return (unit, unit)
            }
            guard max(abs(reduced.lower), abs(reduced.upper)) <= 0.9,
                  let local = localSineAndCosineRanges(over: reduced) else {
                return (unit, unit)
            }

            switch ((quadrant % 4) + 4) % 4 {
            case 0:
                return (local.sine, local.cosine)
            case 1:
                guard let cosine = local.sine.negated() else { return nil }
                let sine = local.cosine
                return (sine, cosine)
            case 2:
                guard let sine = local.sine.negated(), let cosine = local.cosine.negated() else { return nil }
                return (sine, cosine)
            default:
                guard let sine = local.cosine.negated() else { return nil }
                let cosine = local.sine
                return (sine, cosine)
            }
        }

        /// Value-only propagation avoids computing the unused trigonometric
        /// component. The same phase reduction and Taylor remainder bounds as
        /// `sineAndCosineRanges` are used, preserving an outward enclosure.
        static func sineRange(over phase: Interval) -> Interval? {
            singleTrigonometricRange(over: phase, sine: true)
        }

        static func cosineRange(over phase: Interval) -> Interval? {
            singleTrigonometricRange(over: phase, sine: false)
        }

        private static func singleTrigonometricRange(over phase: Interval, sine: Bool) -> Interval? {
            guard phase.isFinite,
                  max(abs(phase.lower), abs(phase.upper)) <= 1_000_000,
                  phase.upper - phase.lower <= Double.pi / 2 else { return unit }
            let midpoint = phase.lower + (phase.upper - phase.lower) / 2
            let nearestQuadrant = (midpoint / (Double.pi / 2)).rounded()
            guard nearestQuadrant.isFinite, abs(nearestQuadrant) <= 1_000_000 else { return unit }
            let quadrant = Int64(nearestQuadrant)
            let pi = Interval(Double.pi.nextDown, Double.pi.nextUp)
            guard let halfPi = pi.multiplied(by: Interval(0.5, 0.5)),
                  let shift = halfPi.multiplied(by: Interval(Double(quadrant), Double(quadrant))),
                  let reduced = phase.subtracting(shift),
                  max(abs(reduced.lower), abs(reduced.upper)) <= 0.9 else { return unit }
            let modulo = ((quadrant % 4) + 4) % 4
            let usesSine = sine ? modulo == 0 || modulo == 2 : modulo == 1 || modulo == 3
            let local = localSingleTrigonometricRange(over: reduced, sine: usesSine)
            guard let local else { return unit }
            let isNegative = sine ? modulo >= 2 : modulo == 1 || modulo == 2
            return isNegative ? local.negated() : local
        }

        private static func localSingleTrigonometricRange(over x: Interval, sine: Bool) -> Interval? {
            let center = x.lower + (x.upper - x.lower) / 2
            let radius = max((center - x.lower).nextUp, (x.upper - center).nextUp)
            let point = Interval(center, center)
            guard radius.isFinite, let z = point.squared() else { return nil }
            if sine {
                guard var polynomial = coefficient(1, factorial: 13) else { return nil }
                for k in stride(from: 5, through: 0, by: -1) {
                    guard let product = polynomial.multiplied(by: z),
                          let term = coefficient(sign: k.isMultiple(of: 2) ? 1 : -1,
                                                 factorial: 2 * k + 1),
                          let sum = product.adding(term) else { return nil }
                    polynomial = sum
                }
                guard let value = point.multiplied(by: polynomial),
                      let remainder = remainderBound(maximumMagnitude: abs(center), power: 14, factorial: 14) else { return nil }
                return value.addingSymmetricError((remainder + radius).nextUp)?.restrictedToUnitRange()
            }
            guard var polynomial = coefficient(sign: 1, factorial: 14) else { return nil }
            for k in stride(from: 6, through: 0, by: -1) {
                guard let product = polynomial.multiplied(by: z),
                      let term = coefficient(sign: k.isMultiple(of: 2) ? 1 : -1,
                                             factorial: max(1, 2 * k)),
                      let sum = product.adding(term) else { return nil }
                polynomial = sum
            }
            guard let remainder = remainderBound(maximumMagnitude: abs(center), power: 15, factorial: 15) else { return nil }
            return polynomial.addingSymmetricError((remainder + radius).nextUp)?.restrictedToUnitRange()
        }

        private static func localSineAndCosineRanges(over x: Interval) -> (sine: Interval, cosine: Interval)? {
            let center = x.lower + (x.upper - x.lower) / 2
            let radius = max((center - x.lower).nextUp, (x.upper - center).nextUp)
            let point = Interval(center, center)
            guard radius.isFinite, let z = point.squared() else { return nil }

            // sin(x) = x * sum((-1)^k x^(2k)/(2k+1)!), k=0...6.
            guard var sine = coefficient(1, factorial: 13) else { return nil }
            for k in stride(from: 5, through: 0, by: -1) {
                guard let product = sine.multiplied(by: z),
                      let term = coefficient(sign: k.isMultiple(of: 2) ? 1 : -1,
                                             factorial: 2 * k + 1),
                      let sum = product.adding(term) else { return nil }
                sine = sum
            }
            guard let sineValue = point.multiplied(by: sine),
                  let sineRemainder = remainderBound(maximumMagnitude: abs(center),
                                                     power: 14, factorial: 14) else { return nil }
            let sineError = (sineRemainder + radius).nextUp
            guard let enclosedSine = sineValue.addingSymmetricError(sineError)?.restrictedToUnitRange() else {
                return nil
            }

            // cos(x) = sum((-1)^k x^(2k)/(2k)!), k=0...7.
            guard var cosine = coefficient(sign: 1, factorial: 14) else { return nil }
            for k in stride(from: 6, through: 0, by: -1) {
                guard let product = cosine.multiplied(by: z),
                      let term = coefficient(sign: k.isMultiple(of: 2) ? 1 : -1,
                                             factorial: max(1, 2 * k)),
                      let sum = product.adding(term) else { return nil }
                cosine = sum
            }
            guard let cosineRemainder = remainderBound(maximumMagnitude: abs(center),
                                                       power: 15, factorial: 15) else { return nil }
            let cosineError = (cosineRemainder + radius).nextUp
            guard let enclosedCosine = cosine.addingSymmetricError(cosineError)?.restrictedToUnitRange() else {
                return nil
            }
            return (sine: enclosedSine, cosine: enclosedCosine)
        }

        private static func coefficient(_ sign: Int, factorial: Int) -> Interval? {
            coefficient(sign: sign, factorial: factorial)
        }

        private static func coefficient(sign: Int, factorial: Int) -> Interval? {
            // The Taylor coefficient denominator is n!, not n. The largest
            // denominator used here is 15!, which is exactly representable as
            // an integer in binary64; coefficient(_:) widens the final division.
            guard let factorialValue = factorialDenominator(factorial) else { return nil }
            return coefficient(Double(sign) / factorialValue)
        }

        private static func remainderBound(maximumMagnitude: Double, power: Int, factorial: Int) -> Double? {
            guard maximumMagnitude.isFinite, maximumMagnitude >= 0,
                  let factorialValue = factorialDenominator(factorial),
                  let powered = Interval(0, maximumMagnitude).raised(to: Int64(power)),
                  let quotient = powered.divided(by: Interval(factorialValue, factorialValue)) else { return nil }
            return quotient.upper
        }

        /// The Taylor degree is at most 15, so each integer product is exactly
        /// representable in binary64. The result is the factorial itself, not its
        /// index; confusing these yields remainder bounds thousands of times too wide.
        private static func factorialDenominator(_ value: Int) -> Double? {
            guard (0...15).contains(value) else { return nil }
            if value < 2 { return 1 }
            return (2...value).reduce(1.0) { partial, factor in
                partial * Double(factor)
            }
        }

        private static func finite(_ lower: Double, _ upper: Double) -> Interval? {
            guard lower.isFinite, upper.isFinite, lower <= upper else { return nil }
            return Interval(lower, upper)
        }
    }

    private struct Jet {
        let value: Interval
        let first: Interval
        let second: Interval

        func negated() -> Jet? {
            guard let value = value.negated(),
                  let first = first.negated(),
                  let second = second.negated() else { return nil }
            return Jet(value: value, first: first, second: second)
        }

        func adding(_ other: Jet) -> Jet? {
            guard let value = value.adding(other.value),
                  let first = first.adding(other.first),
                  let second = second.adding(other.second) else { return nil }
            return Jet(value: value, first: first, second: second)
        }

        func subtracting(_ other: Jet) -> Jet? {
            guard let value = value.subtracting(other.value),
                  let first = first.subtracting(other.first),
                  let second = second.subtracting(other.second) else { return nil }
            return Jet(value: value, first: first, second: second)
        }

        func multiplied(by other: Jet) -> Jet? {
            guard let value = value.multiplied(by: other.value),
                  let firstA = self.first.multiplied(by: other.value),
                  let firstB = self.value.multiplied(by: other.first),
                  let combinedFirst = firstA.adding(firstB),
                  let secondA = self.second.multiplied(by: other.value),
                  let crossA = self.first.multiplied(by: other.first),
                  let cross = crossA.multiplied(by: Interval(2, 2)),
                  let secondB = self.value.multiplied(by: other.second),
                  let secondAB = secondA.adding(cross),
                  let combinedSecond = secondAB.adding(secondB) else { return nil }
            return Jet(value: value, first: combinedFirst, second: combinedSecond)
        }

        func squared() -> Jet? {
            guard let value = self.value.squared(),
                  let firstProduct = self.value.multiplied(by: self.first),
                  let first = firstProduct.multiplied(by: Interval(2, 2)),
                  let firstSquared = self.first.squared(),
                  let valueSecond = self.value.multiplied(by: self.second),
                  let secondSum = firstSquared.adding(valueSecond),
                  let second = secondSum.multiplied(by: Interval(2, 2)) else { return nil }
            return Jet(value: value, first: first, second: second)
        }

        func reciprocal() -> Jet? {
            guard let value = value.reciprocal(),
                  let square = self.value.squared(),
                  let cube = square.multiplied(by: self.value),
                  let outerFirst = Interval(-1, -1).divided(by: square),
                  let combinedFirst = outerFirst.multiplied(by: self.first),
                  let outerSecond = Interval(2, 2).divided(by: cube),
                  let firstSquared = self.first.squared(),
                  let secondChain = outerSecond.multiplied(by: firstSquared),
                  let secondLinear = outerFirst.multiplied(by: self.second),
                  let combinedSecond = secondChain.adding(secondLinear) else { return nil }
            return Jet(value: value, first: combinedFirst, second: combinedSecond)
        }

        func composed(value newValue: Interval, first outerFirst: Interval, second outerSecond: Interval) -> Jet? {
            guard let combinedFirst = outerFirst.multiplied(by: self.first),
                  let firstSquared = self.first.squared(),
                  let secondA = outerSecond.multiplied(by: firstSquared),
                  let secondB = outerFirst.multiplied(by: self.second),
                  let combinedSecond = secondA.adding(secondB) else { return nil }
            return Jet(value: newValue, first: combinedFirst, second: combinedSecond)
        }
    }

    /// Coefficients of a dependency-preserving polynomial `c₀ + c₁x + c₂x²`.
    private struct QuadraticPolynomial {
        let constant: Interval
        let linear: Interval
        let quadratic: Interval
    }

    private static func evaluateQuadraticPolynomial(
        _ expression: Expr,
        variable: Symbol,
        over domain: Interval
    ) -> Jet? {
        guard let polynomial = quadraticPolynomial(expression, variable: variable) else { return nil }
        return evaluateQuadraticPolynomial(polynomial, over: domain)
    }

    private static func evaluateQuadraticPolynomial(
        _ polynomial: QuadraticPolynomial,
        over domain: Interval
    ) -> Jet? {

        func value(at x: Interval) -> Interval? {
            guard let square = x.squared(),
                  let quadraticTerm = polynomial.quadratic.multiplied(by: square),
                  let linearTerm = polynomial.linear.multiplied(by: x),
                  let partial = quadraticTerm.adding(linearTerm) else { return nil }
            return partial.adding(polynomial.constant)
        }

        let valueRange: Interval
        if polynomial.quadratic.lower == 0, polynomial.quadratic.upper == 0 {
            guard let left = value(at: Interval(domain.lower, domain.lower)),
                  let right = value(at: Interval(domain.upper, domain.upper)),
                  let hull = Interval.hull(left, right) else { return nil }
            valueRange = hull
        } else if polynomial.quadratic.excludesZero {
            guard let twiceQuadratic = polynomial.quadratic.multiplied(by: Interval(2, 2)),
                  let negativeLinear = polynomial.linear.negated(),
                  let criticalPointRange = negativeLinear.divided(by: twiceQuadratic),
                  let left = value(at: Interval(domain.lower, domain.lower)),
                  let right = value(at: Interval(domain.upper, domain.upper)),
                  var range = Interval.hull(left, right) else { return nil }
            if let criticalPointsInDomain = criticalPointRange.intersecting(domain) {
                guard let criticalValues = value(at: criticalPointsInDomain),
                      let expanded = Interval.hull(range, criticalValues) else { return nil }
                range = expanded
            }
            valueRange = range
        } else {
            // If the leading coefficient enclosure includes zero, a critical point
            // can move anywhere in the interval. Natural interval evaluation is
            // wider but remains a safe fallback for the full polynomial.
            guard let enclosure = value(at: domain) else { return nil }
            valueRange = enclosure
        }

        guard let twiceQuadratic = polynomial.quadratic.multiplied(by: Interval(2, 2)),
              let quadraticDerivative = twiceQuadratic.multiplied(by: domain),
              let firstDerivative = quadraticDerivative.adding(polynomial.linear) else { return nil }
        return Jet(value: valueRange, first: firstDerivative, second: twiceQuadratic)
    }

    private static func quadraticPolynomial(_ expression: Expr, variable: Symbol) -> QuadraticPolynomial? {
        let zero = Interval.zero
        let one = Interval.one

        switch expression {
        case .number(let number):
            guard let value = Interval.enclosing(number) else { return nil }
            return QuadraticPolynomial(constant: value, linear: zero, quadratic: zero)
        case .pi:
            return QuadraticPolynomial(
                constant: Interval(Double.pi.nextDown, Double.pi.nextUp), linear: zero, quadratic: zero
            )
        case .symbol(let symbol):
            guard symbol == variable else { return nil }
            return QuadraticPolynomial(constant: zero, linear: one, quadratic: zero)
        case .unary(let operation, let operand):
            guard let input = quadraticPolynomial(operand, variable: variable) else { return nil }
            switch operation {
            case .positive: return input
            case .negate:
                guard let constant = input.constant.negated(),
                      let linear = input.linear.negated(),
                      let quadratic = input.quadratic.negated() else { return nil }
                return QuadraticPolynomial(constant: constant, linear: linear, quadratic: quadratic)
            case .squareRoot: return nil
            }
        case .binary(let operation, let lhs, let rhs):
            if operation == .power {
                guard case .number(let exponent) = rhs, exponent.denominator == 1,
                      (0...2).contains(exponent.numerator),
                      let base = quadraticPolynomial(lhs, variable: variable) else { return nil }
                var result = QuadraticPolynomial(constant: one, linear: zero, quadratic: zero)
                if exponent.numerator == 0 { return result }
                for _ in 0..<exponent.numerator {
                    guard let product = multiply(result, base) else { return nil }
                    result = product
                }
                return result
            }
            guard let left = quadraticPolynomial(lhs, variable: variable),
                  let right = quadraticPolynomial(rhs, variable: variable) else { return nil }
            switch operation {
            case .add:
                guard let constant = left.constant.adding(right.constant),
                      let linear = left.linear.adding(right.linear),
                      let quadratic = left.quadratic.adding(right.quadratic) else { return nil }
                return QuadraticPolynomial(constant: constant, linear: linear, quadratic: quadratic)
            case .subtract:
                guard let constant = left.constant.subtracting(right.constant),
                      let linear = left.linear.subtracting(right.linear),
                      let quadratic = left.quadratic.subtracting(right.quadratic) else { return nil }
                return QuadraticPolynomial(constant: constant, linear: linear, quadratic: quadratic)
            case .multiply: return multiply(left, right)
            case .divide, .power: return nil
            }
        case .sine, .cosine, .tangent, .hyperbolicSine, .hyperbolicCosine,
             .hyperbolicTangent, .arctangent, .exponential, .naturalLogarithm,
             .absoluteValue, .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        }
    }

    private static func multiply(
        _ lhs: QuadraticPolynomial,
        _ rhs: QuadraticPolynomial
    ) -> QuadraticPolynomial? {
        guard let c0 = lhs.constant.multiplied(by: rhs.constant),
              let l0r1 = lhs.constant.multiplied(by: rhs.linear),
              let l1r0 = lhs.linear.multiplied(by: rhs.constant),
              let c1 = l0r1.adding(l1r0),
              let l0r2 = lhs.constant.multiplied(by: rhs.quadratic),
              let l1r1 = lhs.linear.multiplied(by: rhs.linear),
              let l2r0 = lhs.quadratic.multiplied(by: rhs.constant),
              let c2a = l0r2.adding(l1r1),
              let c2 = c2a.adding(l2r0),
              let l1r2 = lhs.linear.multiplied(by: rhs.quadratic),
              let l2r1 = lhs.quadratic.multiplied(by: rhs.linear),
              let l2r2 = lhs.quadratic.multiplied(by: rhs.quadratic) else { return nil }
        guard l1r2.lower == 0, l1r2.upper == 0,
              l2r1.lower == 0, l2r1.upper == 0,
              l2r2.lower == 0, l2r2.upper == 0 else { return nil }
        return QuadraticPolynomial(constant: c0, linear: c1, quadratic: c2)
    }

    private static func evaluate(
        _ expression: Expr,
        variable: Symbol,
        over domain: Interval,
        enableAffineTrigJetFastPath: Bool = false
    ) -> Jet? {
        if case .unary(.squareRoot, let radicand) = expression,
           let (base, sign) = signedSquareRootBase(radicand),
           let baseJet = evaluate(base, variable: variable, over: domain,
                enableAffineTrigJetFastPath: enableAffineTrigJetFastPath) {
            // sqrt(g²)=|g|. For the globally signed forms recognized below,
            // this reduces the typed expression to a C² Jet without weakening
            // the interval enclosure or differentiating through a zero.
            return sign > 0 ? baseJet : baseJet.negated()
        }
        let intervalEstimate = evaluateFromElementaryOperations(
            expression,
            variable: variable,
            over: domain,
            enableAffineTrigJetFastPath: enableAffineTrigJetFastPath
        )
        if let intervalEstimate, intervalEstimate.value.excludesZero { return intervalEstimate }
        return evaluateQuadraticPolynomial(expression, variable: variable, over: domain) ?? intervalEstimate
    }

    private static func signedSquareRootBase(_ expression: Expr) -> (base: Expr, sign: Int)? {
        let base: Expr
        switch expression {
        case .binary(.power, let operand, .number(let exponent))
            where exponent.denominator == 1 && exponent.numerator == 2:
            base = operand
        case .binary(.multiply, let lhs, let rhs) where lhs == rhs:
            base = lhs
        default:
            return nil
        }

        guard let sign = globallyKnownSign(of: base) else { return nil }
        return (base, sign)
    }

    private static func globallyKnownSign(of expression: Expr) -> Int? {
        switch expression {
        case .binary(.subtract, let lhs, let rhs):
            if isExactOne(lhs), case .cosine = rhs { return 1 }
            if case .cosine = lhs, isExactOne(rhs) { return -1 }
        case .binary(.add, let lhs, let rhs):
            if isExactOne(lhs), case .cosine = rhs { return 1 }
            if case .cosine = lhs, isExactOne(rhs) { return 1 }
        case .binary(.multiply, let lhs, let rhs):
            if case .number(let number) = lhs, number.numerator != 0,
               let innerSign = globallyKnownSign(of: rhs) {
                return number.numerator > 0 ? innerSign : -innerSign
            }
            if case .number(let number) = rhs, number.numerator != 0,
               let innerSign = globallyKnownSign(of: lhs) {
                return number.numerator > 0 ? innerSign : -innerSign
            }
        case .unary(.negate, let operand):
            if let innerSign = globallyKnownSign(of: operand) { return -innerSign }
        default:
            break
        }
        return nil
    }

    private static func evaluateValueRange(_ expression: Expr, variable: Symbol, over domain: Interval) -> Interval? {
        switch expression {
        case .number(let number):
            return Interval.enclosing(number)
        case .pi:
            return Interval(Double.pi, Double.pi.nextUp)
        case .symbol(let symbol):
            return symbol == variable ? domain : nil
        case .unary(let operation, let operand):
            guard let range = evaluateValueRange(operand, variable: variable, over: domain) else { return nil }
            switch operation {
            case .positive: return range
            case .negate: return range.negated()
            case .squareRoot:
                // Preserve the real-valued image for the portion of this interval
                // where the radicand is nonnegative. This says nothing about whether
                // the whole interval belongs to the function's domain.
                guard range.upper >= 0 else { return nil }
                return Interval(max(0, range.lower), range.upper).squareRoot()
            }
        case .binary(let operation, let lhs, let rhs):
            if operation == .subtract, lhs == rhs { return .zero }
            guard let left = evaluateValueRange(lhs, variable: variable, over: domain),
                  let right = evaluateValueRange(rhs, variable: variable, over: domain) else { return nil }
            switch operation {
            case .add: return left.adding(right)
            case .subtract: return left.subtracting(right)
            case .multiply: return lhs == rhs ? left.squared() : left.multiplied(by: right)
            case .divide: return left.divided(by: right)
            case .power:
                guard case .number(let exponent) = rhs else { return nil }
                if exponent.denominator == 1 { return left.raised(to: exponent.numerator) }
                guard exponent.denominator == 2, left.lower >= 0,
                      (-1_024...1_024).contains(exponent.numerator),
                      exponent.numerator >= 0 || left.lower > 0,
                      let root = left.squareRoot() else { return nil }
                return root.raised(to: exponent.numerator)
            }
        case .sine(let argument):
            guard let phase = evaluateValueRange(argument, variable: variable, over: domain) else { return nil }
            return Interval.sineRange(over: phase)
        case .cosine(let argument):
            guard let phase = evaluateValueRange(argument, variable: variable, over: domain) else { return nil }
            return Interval.cosineRange(over: phase)
        case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent,
             .arctangent, .exponential, .naturalLogarithm, .absoluteValue,
             .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        }
    }

    private static func evaluateFromElementaryOperations(
        _ expression: Expr,
        variable: Symbol,
        over domain: Interval,
        enableAffineTrigJetFastPath: Bool = false
    ) -> Jet? {
        switch expression {
        case .number(let number):
            guard let value = Interval.enclosing(number) else { return nil }
            return Jet(value: value, first: .zero, second: .zero)
        case .pi:
            return Jet(value: Interval(Double.pi, Double.pi.nextUp), first: .zero, second: .zero)
        case .symbol(let symbol):
            guard symbol == variable else { return nil }
            return Jet(value: domain, first: .one, second: .zero)
        case .unary(let operation, let operand):
            guard let input = evaluate(operand, variable: variable, over: domain,
                enableAffineTrigJetFastPath: enableAffineTrigJetFastPath) else { return nil }
            switch operation {
            case .positive: return input
            case .negate:
                guard let value = input.value.negated(),
                      let first = input.first.negated(),
                      let second = input.second.negated() else { return nil }
                return Jet(value: value, first: first, second: second)
            case .squareRoot:
                guard input.value.lower > 0,
                      let root = input.value.squareRoot(),
                      let denominator = root.multiplied(by: Interval(2, 2)),
                      let outerFirst = Interval.one.divided(by: denominator),
                      let rootSquared = root.squared(),
                      let rootCubed = rootSquared.multiplied(by: root),
                      let outerSecondDenominator = rootCubed.multiplied(by: Interval(4, 4)),
                      let outerSecond = Interval(-1, -1).divided(by: outerSecondDenominator),
                      let result = input.composed(value: root, first: outerFirst, second: outerSecond) else { return nil }
                return result
            }
        case .binary(let operation, let lhs, let rhs):
            guard let left = evaluate(lhs, variable: variable, over: domain,
                    enableAffineTrigJetFastPath: enableAffineTrigJetFastPath),
                  let right = evaluate(rhs, variable: variable, over: domain,
                    enableAffineTrigJetFastPath: enableAffineTrigJetFastPath) else { return nil }
            switch operation {
            case .add: return left.adding(right)
            case .subtract: return left.subtracting(right)
            case .multiply:
                return lhs == rhs ? left.squared() : left.multiplied(by: right)
            case .divide:
                guard let reciprocal = right.reciprocal() else { return nil }
                return left.multiplied(by: reciprocal)
            case .power:
                guard case .number(let exponent) = rhs else { return nil }
                if exponent.denominator == 1 { return power(left, exponent: exponent.numerator) }
                guard exponent.denominator == 2, left.value.lower > 0,
                      (-1_024...1_024).contains(exponent.numerator),
                      let root = left.value.squareRoot(),
                      let value = root.raised(to: exponent.numerator) else { return nil }
                let q = Double(exponent.numerator) / 2
                let outerFirst: Interval
                let outerSecond: Interval
                if q == 0 {
                    outerFirst = .zero
                    outerSecond = .zero
                } else {
                    guard let firstCoefficient = Interval.coefficient(q),
                          let firstPowerRoot = root.raised(to: exponent.numerator - 2),
                          let first = firstCoefficient.multiplied(by: firstPowerRoot) else { return nil }
                    outerFirst = first
                    if q == 1 {
                        outerSecond = .zero
                    } else {
                        guard let secondCoefficient = Interval.coefficient(q * (q - 1)),
                              let secondPowerRoot = root.raised(to: exponent.numerator - 4),
                              let second = secondCoefficient.multiplied(by: secondPowerRoot) else { return nil }
                        outerSecond = second
                    }
                }
                return left.composed(value: value, first: outerFirst, second: outerSecond)
            }
        case .sine(let argument):
            if enableAffineTrigJetFastPath,
               let fast = affineTrigJet(argument, variable: variable, over: domain, useSine: true) {
                return fast
            }
            guard let input = evaluate(argument, variable: variable, over: domain,
                    enableAffineTrigJetFastPath: enableAffineTrigJetFastPath),
                  let ranges = Interval.sineAndCosineRanges(over: input.value),
                  let negativeSine = ranges.sine.negated(),
                  let result = input.composed(value: ranges.sine, first: ranges.cosine, second: negativeSine) else { return nil }
            return result
        case .cosine(let argument):
            if enableAffineTrigJetFastPath,
               let fast = affineTrigJet(argument, variable: variable, over: domain, useSine: false) {
                return fast
            }
            guard let input = evaluate(argument, variable: variable, over: domain,
                    enableAffineTrigJetFastPath: enableAffineTrigJetFastPath),
                  let ranges = Interval.sineAndCosineRanges(over: input.value),
                  let negativeSine = ranges.sine.negated(),
                  let negativeCosine = ranges.cosine.negated(),
                  let result = input.composed(value: ranges.cosine, first: negativeSine, second: negativeCosine) else { return nil }
            return result
        case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent,
             .arctangent, .exponential, .naturalLogarithm, .absoluteValue,
             .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        }
    }

    /// Evaluates the second-order Jet of sine/cosine of an affine angle without
    /// recursively building Jets for every angle AST node. Interval coefficients
    /// retain outward enclosure: for affine g, (sin g)''=-sin(g)(g')² and
    /// (cos g)''=-cos(g)(g')², while g'' is exactly zero.
    private static func affineTrigJet(
        _ argument: Expr,
        variable: Symbol,
        over domain: Interval,
        useSine: Bool
    ) -> Jet? {
        guard let affine = affineLinearPolynomial(argument, variable: variable),
              let angleDelta = affine.linear.multiplied(by: domain),
              let angle = angleDelta.adding(affine.constant),
              let ranges = Interval.sineAndCosineRanges(over: angle),
              let slopeSquared = affine.linear.squared() else { return nil }
        let value = useSine ? ranges.sine : ranges.cosine
        let firstBase: Interval
        if useSine {
            firstBase = ranges.cosine
        } else {
            guard let negativeSine = ranges.sine.negated() else { return nil }
            firstBase = negativeSine
        }
        guard let first = firstBase.multiplied(by: affine.linear),
              let secondBase = value.negated(),
              let second = secondBase.multiplied(by: slopeSquared) else { return nil }
        return Jet(value: value, first: first, second: second)
    }

    private static func power(_ input: Jet, exponent: Int64) -> Jet? {
        guard (-1_024...1_024).contains(exponent) else { return nil }
        guard let value = input.value.raised(to: exponent) else { return nil }
        let first: Interval
        let second: Interval
        if exponent == 0 {
            first = .zero
            second = .zero
        } else {
            guard let coefficient1 = Interval.coefficient(Double(exponent)),
                  let outerFirst = input.value.raised(to: exponent - 1)?.multiplied(by: coefficient1) else { return nil }
            let outerSecond: Interval
            if exponent == 1 {
                outerSecond = .zero
            } else {
                guard let coefficient2 = Interval.coefficient(Double(exponent) * Double(exponent - 1)),
                      let secondDerivative = input.value.raised(to: exponent - 2)?.multiplied(by: coefficient2) else { return nil }
                outerSecond = secondDerivative
            }
            guard let result = input.composed(value: value, first: outerFirst, second: outerSecond) else { return nil }
            first = result.first
            second = result.second
        }
        return Jet(value: value, first: first, second: second)
    }

    struct PreparedExpression: Sendable {
        private let root: PreparedNode
        private let topAffineTrig: (linear: LinearPolynomial, useSine: Bool)?
        private let quadraticPolynomial: QuadraticPolynomial?
        private let hasDomainSensitiveOperation: Bool
        private let isIdentityQuotient: Bool

        init(_ expression: Expr, variable: Symbol) {
            self.root = PreparedExpression.compile(expression, variable: variable)
            if case .sine(let argument) = expression,
               let affine = IntervalSecondDerivativeBound.affineLinearPolynomial(argument, variable: variable) {
                self.topAffineTrig = (affine, true)
            } else if case .cosine(let argument) = expression,
                      let affine = IntervalSecondDerivativeBound.affineLinearPolynomial(argument, variable: variable) {
                self.topAffineTrig = (affine, false)
            } else {
                self.topAffineTrig = nil
            }
            self.quadraticPolynomial = IntervalSecondDerivativeBound.quadraticPolynomial(expression, variable: variable)
            self.hasDomainSensitiveOperation = IntervalSecondDerivativeBound.containsDomainSensitiveOperation(expression)
            if case .binary(.divide, let numerator, let denominator) = expression, numerator == denominator {
                self.isIdentityQuotient = true
            } else {
                self.isIdentityQuotient = false
            }
        }

        func maximumMagnitude(
            over domain: ClosedRange<Double>,
            disableAffineTrigJetFastPathForBenchmark: Bool = false
        ) -> Double? {
            guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
                  domain.lowerBound <= domain.upperBound else { return nil }
            let interval = Interval(domain.lowerBound, domain.upperBound)
            if !disableAffineTrigJetFastPathForBenchmark, let topAffineTrig,
               let angleDelta = topAffineTrig.linear.linear.multiplied(by: interval),
               let angle = angleDelta.adding(topAffineTrig.linear.constant),
               let trig = Interval.sineAndCosineRanges(over: angle),
               let squaredSlope = topAffineTrig.linear.linear.squared(),
               let secondDerivative = squaredSlope.multiplied(by: topAffineTrig.useSine ? trig.sine : trig.cosine) {
                let bound = max(abs(secondDerivative.lower), abs(secondDerivative.upper)).nextUp
                if bound.isFinite { return bound }
            }
            let intervalEstimate = evaluateNode(
                root, over: interval, enableAffineTrigJetFastPath: !disableAffineTrigJetFastPathForBenchmark
            )
            let jet: Jet?
            if let intervalEstimate, intervalEstimate.value.excludesZero {
                jet = intervalEstimate
            } else if let quadraticPolynomial {
                jet = IntervalSecondDerivativeBound.evaluateQuadraticPolynomial(quadraticPolynomial, over: interval) ?? intervalEstimate
            } else {
                jet = intervalEstimate
            }
            guard let jet, jet.second.lower.isFinite, jet.second.upper.isFinite else { return nil }
            return max(abs(jet.second.lower), abs(jet.second.upper)).nextUp
        }

        func definedValueRange(over domain: ClosedRange<Double>) -> ClosedRange<Double>? {
            guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
                  domain.lowerBound <= domain.upperBound else { return nil }
            if isIdentityQuotient { return 1...1 }
            let interval = Interval(domain.lowerBound, domain.upperBound)
            if let range = evaluateValueNode(root, over: interval), range.isFinite {
                return range.lower...range.upper
            }
            if let jet = evaluateNode(root, over: interval, enableAffineTrigJetFastPath: false), jet.value.isFinite {
                return jet.value.lower...jet.value.upper
            }
            return nil
        }

        func mayContainUndefinedValues(over domain: ClosedRange<Double>) -> Bool {
            guard domain.lowerBound.isFinite, domain.upperBound.isFinite,
                  domain.lowerBound <= domain.upperBound else { return true }
            guard hasDomainSensitiveOperation else { return false }
            return nodeMayContainUndefinedValues(root, over: intervalFromRange(domain))
        }

        private func intervalFromRange(_ domain: ClosedRange<Double>) -> Interval {
            Interval(domain.lowerBound, domain.upperBound)
        }

        private static func compile(_ expression: Expr, variable: Symbol) -> PreparedNode {
            if !referencesSymbol(expression, variable: variable) {
                let jetFast = IntervalSecondDerivativeBound.evaluate(
                    expression, variable: variable, over: .zero, enableAffineTrigJetFastPath: true
                )
                let jetSlow = IntervalSecondDerivativeBound.evaluate(
                    expression, variable: variable, over: .zero, enableAffineTrigJetFastPath: false
                )
                let valRange = IntervalSecondDerivativeBound.evaluateValueRange(
                    expression, variable: variable, over: .zero
                )
                return .constant(jetFast: jetFast, jetSlow: jetSlow, valueRange: valRange, hasDomainSensitive: containsDomainSensitiveOperation(expression))
            }
            switch expression {
            case .number, .pi:
                return .constant(jetFast: nil, jetSlow: nil, valueRange: nil, hasDomainSensitive: false)
            case .symbol(let symbol):
                return symbol == variable ? .variable : .unsupported
            case .unary(let operation, let operand):
                let compiledOperand = compile(operand, variable: variable)
                let signedSqrt: (base: PreparedNode, sign: Int)?
                if operation == .squareRoot,
                   let (baseExpr, sign) = IntervalSecondDerivativeBound.signedSquareRootBase(operand) {
                    signedSqrt = (compile(baseExpr, variable: variable), sign)
                } else {
                    signedSqrt = nil
                }
                return .unary(operation, operand: compiledOperand, signedSquareRoot: signedSqrt)
            case .binary(let operation, let lhs, let rhs):
                let exponent: ExactNumber? = if operation == .power, case .number(let n) = rhs { n } else { nil }
                return .binary(
                    operation,
                    lhs: compile(lhs, variable: variable),
                    rhs: compile(rhs, variable: variable),
                    sameOperands: lhs == rhs,
                    exponent: exponent
                )
            case .sine(let argument):
                return .sine(
                    argument: compile(argument, variable: variable),
                    affine: IntervalSecondDerivativeBound.affineLinearPolynomial(argument, variable: variable)
                )
            case .cosine(let argument):
                return .cosine(
                    argument: compile(argument, variable: variable),
                    affine: IntervalSecondDerivativeBound.affineLinearPolynomial(argument, variable: variable)
                )
            case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent,
                 .arctangent, .exponential, .naturalLogarithm, .absoluteValue,
                 .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
                return .unsupported
            }
        }

        private static func referencesSymbol(_ expression: Expr, variable: Symbol) -> Bool {
            switch expression {
            case .number, .pi: return false
            case .symbol(let s): return s == variable
            case .unary(_, let op), .sine(let op), .cosine(let op), .tangent(let op),
                 .hyperbolicSine(let op), .hyperbolicCosine(let op), .hyperbolicTangent(let op),
                 .arctangent(let op), .exponential(let op), .naturalLogarithm(let op),
                 .absoluteValue(let op), .floor(let op), .ceiling(let op), .sign(let op):
                return referencesSymbol(op, variable: variable)
            case .binary(_, let l, let r), .logarithm(base: let l, argument: let r),
                 .minimum(let l, let r), .maximum(let l, let r):
                return referencesSymbol(l, variable: variable) || referencesSymbol(r, variable: variable)
            }
        }

        private func evaluateNode(
            _ node: PreparedNode,
            over domain: Interval,
            enableAffineTrigJetFastPath: Bool
        ) -> Jet? {
            switch node {
            case .constant(let jetFast, let jetSlow, _, _):
                return enableAffineTrigJetFastPath ? jetFast : jetSlow
            case .variable:
                return Jet(value: domain, first: .one, second: .zero)
            case .unary(let operation, let operand, let signedSquareRoot):
                if let signedSquareRoot,
                   let baseJet = evaluateNode(signedSquareRoot.base, over: domain, enableAffineTrigJetFastPath: enableAffineTrigJetFastPath) {
                    return signedSquareRoot.sign > 0 ? baseJet : baseJet.negated()
                }
                guard let input = evaluateNode(operand, over: domain, enableAffineTrigJetFastPath: enableAffineTrigJetFastPath) else { return nil }
                switch operation {
                case .positive: return input
                case .negate: return input.negated()
                case .squareRoot:
                    guard input.value.lower > 0,
                          let root = input.value.squareRoot(),
                          let denominator = root.multiplied(by: Interval(2, 2)),
                          let outerFirst = Interval.one.divided(by: denominator),
                          let rootSquared = root.squared(),
                          let rootCubed = rootSquared.multiplied(by: root),
                          let outerSecondDenominator = rootCubed.multiplied(by: Interval(4, 4)),
                          let outerSecond = Interval(-1, -1).divided(by: outerSecondDenominator),
                          let result = input.composed(value: root, first: outerFirst, second: outerSecond) else { return nil }
                    return result
                }
            case .binary(let operation, let lhs, let rhs, let sameOperands, let exponent):
                guard let left = evaluateNode(lhs, over: domain, enableAffineTrigJetFastPath: enableAffineTrigJetFastPath),
                      let right = evaluateNode(rhs, over: domain, enableAffineTrigJetFastPath: enableAffineTrigJetFastPath) else { return nil }
                switch operation {
                case .add: return left.adding(right)
                case .subtract: return left.subtracting(right)
                case .multiply: return sameOperands ? left.squared() : left.multiplied(by: right)
                case .divide:
                    guard let reciprocal = right.reciprocal() else { return nil }
                    return left.multiplied(by: reciprocal)
                case .power:
                    guard let exponent else { return nil }
                    if exponent.denominator == 1 { return IntervalSecondDerivativeBound.power(left, exponent: exponent.numerator) }
                    guard exponent.denominator == 2, left.value.lower > 0,
                          (-1_024...1_024).contains(exponent.numerator),
                          let root = left.value.squareRoot(),
                          let value = root.raised(to: exponent.numerator) else { return nil }
                    let q = Double(exponent.numerator) / 2
                    let outerFirst: Interval
                    let outerSecond: Interval
                    if q == 0 {
                        outerFirst = .zero
                        outerSecond = .zero
                    } else {
                        guard let firstCoefficient = Interval.coefficient(q),
                              let firstPowerRoot = root.raised(to: exponent.numerator - 2),
                              let first = firstCoefficient.multiplied(by: firstPowerRoot) else { return nil }
                        outerFirst = first
                        if q == 1 {
                            outerSecond = .zero
                        } else {
                            guard let secondCoefficient = Interval.coefficient(q * (q - 1)),
                                  let secondPowerRoot = root.raised(to: exponent.numerator - 4),
                                  let second = secondCoefficient.multiplied(by: secondPowerRoot) else { return nil }
                            outerSecond = second
                        }
                    }
                    return left.composed(value: value, first: outerFirst, second: outerSecond)
                }
            case .sine(let argument, let affine):
                if enableAffineTrigJetFastPath, let affine,
                   let fast = affineTrigJet(affine, over: domain, useSine: true) {
                    return fast
                }
                guard let input = evaluateNode(argument, over: domain, enableAffineTrigJetFastPath: enableAffineTrigJetFastPath),
                      let ranges = Interval.sineAndCosineRanges(over: input.value),
                      let negativeSine = ranges.sine.negated(),
                      let result = input.composed(value: ranges.sine, first: ranges.cosine, second: negativeSine) else { return nil }
                return result
            case .cosine(let argument, let affine):
                if enableAffineTrigJetFastPath, let affine,
                   let fast = affineTrigJet(affine, over: domain, useSine: false) {
                    return fast
                }
                guard let input = evaluateNode(argument, over: domain, enableAffineTrigJetFastPath: enableAffineTrigJetFastPath),
                      let ranges = Interval.sineAndCosineRanges(over: input.value),
                      let negativeSine = ranges.sine.negated(),
                      let negativeCosine = ranges.cosine.negated(),
                      let result = input.composed(value: ranges.cosine, first: negativeSine, second: negativeCosine) else { return nil }
                return result
            case .unsupported:
                return nil
            }
        }

        private func affineTrigJet(_ affine: LinearPolynomial, over domain: Interval, useSine: Bool) -> Jet? {
            guard let angleDelta = affine.linear.multiplied(by: domain),
                  let angle = angleDelta.adding(affine.constant),
                  let ranges = Interval.sineAndCosineRanges(over: angle),
                  let slopeSquared = affine.linear.squared() else { return nil }
            let value = useSine ? ranges.sine : ranges.cosine
            let firstBase: Interval
            if useSine {
                firstBase = ranges.cosine
            } else {
                guard let negativeSine = ranges.sine.negated() else { return nil }
                firstBase = negativeSine
            }
            guard let first = firstBase.multiplied(by: affine.linear),
                  let secondBase = value.negated(),
                  let second = secondBase.multiplied(by: slopeSquared) else { return nil }
            return Jet(value: value, first: first, second: second)
        }

        private func evaluateValueNode(_ node: PreparedNode, over domain: Interval) -> Interval? {
            switch node {
            case .constant(_, _, let valueRange, _):
                return valueRange
            case .variable:
                return domain
            case .unary(let operation, let operand, _):
                guard let range = evaluateValueNode(operand, over: domain) else { return nil }
                switch operation {
                case .positive: return range
                case .negate: return range.negated()
                case .squareRoot:
                    guard range.upper >= 0 else { return nil }
                    return Interval(max(0, range.lower), range.upper).squareRoot()
                }
            case .binary(let operation, let lhs, let rhs, let sameOperands, let exponent):
                if operation == .subtract, sameOperands { return .zero }
                guard let left = evaluateValueNode(lhs, over: domain),
                      let right = evaluateValueNode(rhs, over: domain) else { return nil }
                switch operation {
                case .add: return left.adding(right)
                case .subtract: return left.subtracting(right)
                case .multiply: return sameOperands ? left.squared() : left.multiplied(by: right)
                case .divide: return left.divided(by: right)
                case .power:
                    guard let exponent else { return nil }
                    if exponent.denominator == 1 { return left.raised(to: exponent.numerator) }
                    guard exponent.denominator == 2, left.lower >= 0,
                          (-1_024...1_024).contains(exponent.numerator),
                          exponent.numerator >= 0 || left.lower > 0,
                          let root = left.squareRoot() else { return nil }
                    return root.raised(to: exponent.numerator)
                }
            case .sine(let argument, _):
                guard let phase = evaluateValueNode(argument, over: domain) else { return nil }
                return Interval.sineRange(over: phase)
            case .cosine(let argument, _):
                guard let phase = evaluateValueNode(argument, over: domain) else { return nil }
                return Interval.cosineRange(over: phase)
            case .unsupported:
                return nil
            }
        }

        private func nodeMayContainUndefinedValues(_ node: PreparedNode, over domain: Interval) -> Bool {
            switch node {
            case .constant(_, _, _, let hasDomainSensitive):
                return hasDomainSensitive
            case .variable:
                return false
            case .unary(let operation, let operand, _):
                if nodeMayContainUndefinedValues(operand, over: domain) { return true }
                guard operation == .squareRoot else { return false }
                guard let radicand = evaluateValueNode(operand, over: domain) else { return true }
                return radicand.lower < 0
            case .binary(let operation, let lhs, let rhs, _, let exponent):
                if nodeMayContainUndefinedValues(lhs, over: domain)
                    || nodeMayContainUndefinedValues(rhs, over: domain) { return true }
                switch operation {
                case .divide:
                    guard let denominator = evaluateValueNode(rhs, over: domain) else { return true }
                    return denominator.containsZero
                case .power:
                    guard let exponent else { return true }
                    guard let base = evaluateValueNode(lhs, over: domain) else { return true }
                    if exponent.denominator == 1 {
                        return exponent.numerator < 0 && base.containsZero
                    }
                    guard exponent.denominator == 2 else { return true }
                    return base.lower < 0 || (exponent.numerator < 0 && base.containsZero)
                case .add, .subtract, .multiply:
                    return false
                }
            case .sine(let argument, _), .cosine(let argument, _):
                return nodeMayContainUndefinedValues(argument, over: domain)
            case .unsupported:
                return true
            }
        }
    }

    private indirect enum PreparedNode: Sendable {
        case constant(jetFast: Jet?, jetSlow: Jet?, valueRange: Interval?, hasDomainSensitive: Bool)
        case variable
        case unary(UnaryOperation, operand: PreparedNode, signedSquareRoot: (base: PreparedNode, sign: Int)?)
        case binary(BinaryOperation, lhs: PreparedNode, rhs: PreparedNode, sameOperands: Bool, exponent: ExactNumber?)
        case sine(argument: PreparedNode, affine: LinearPolynomial?)
        case cosine(argument: PreparedNode, affine: LinearPolynomial?)
        case unsupported
    }
}
