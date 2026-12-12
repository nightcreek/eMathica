import Foundation
import MathSemantics
@testable import Sampling
import Testing

@Test func implicitSamplerTracesUnitCircle() throws {
    let (scope0, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scope0.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl)
    let y = try scope.symbol(for: yDecl)

    let two = Expr.number(try ExactNumber(numerator: 2))
    let one = Expr.number(try ExactNumber(numerator: 1))
    // (x^2 + y^2) - 1 = 0
    let circleExpr = Expr.binary(
        .subtract,
        .binary(.add, .binary(.power, .symbol(x), two), .binary(.power, .symbol(y), two)),
        one
    )

    let capability = SamplingEvaluationCapability(
        revision: 1,
        method: "test-2d",
        evaluate: { _, _, _ in .unsupported("1D not used") },
        evaluate2D: { _, _, xv, _, yv in
            .value(xv * xv + yv * yv - 1.0)
        }
    )

    let domain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let viewport = try SamplingViewport(xRange: domain, yRange: domain, pixelWidth: 400, pixelHeight: 400)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .implicit(circleExpr, secondaryVariable: y),
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .standard,
        budget: SamplingBudget(),
        viewport: viewport
    )

    let result = SamplingEngine().sample(request, using: capability)
    #expect(result.status == .completed)
    #expect(!result.segments.isEmpty)

    let samples = result.segments.flatMap(\.samples)
    #expect(samples.count > 60)
    for sample in samples {
        let radiusSquared = sample.x * sample.x + sample.y * sample.y
        #expect(abs(radiusSquared - 1.0) < 0.005)
    }
}

@Test func implicitSamplerFailsClosedWithout2DCapability() throws {
    let (scope0, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scope0.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl)
    let y = try scope.symbol(for: yDecl)

    let expr = Expr.binary(.subtract, .symbol(y), .symbol(x))
    let capability = SamplingEvaluationCapability(
        revision: 1,
        method: "test-1d-only",
        evaluate: { _, _, v in .value(v) }
    )

    let domain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .implicit(expr, secondaryVariable: y),
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .interactivePreview,
        budget: SamplingBudget(),
        viewport: nil
    )

    let result = SamplingEngine().sample(request, using: capability)
    guard case .unsupported = result.status else {
        Issue.record("Expected unsupported status when evaluate2D is absent, got \(result.status)")
        return
    }
}

@Test func implicitSamplerDiscoversSmallOffGridClosedLoopViaIntervalPruning() throws {
    let (scope0, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scope0.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl)
    let y = try scope.symbol(for: yDecl)

    let cx = Expr.number(try ExactNumber(numerator: 13, denominator: 100))
    let cy = Expr.number(try ExactNumber(numerator: 17, denominator: 100))
    let r2 = Expr.number(try ExactNumber(numerator: 25, denominator: 10_000)) // radius = 0.05
    let two = Expr.number(try ExactNumber(numerator: 2))
    let dxExpr = Expr.binary(.subtract, .symbol(x), cx)
    let dyExpr = Expr.binary(.subtract, .symbol(y), cy)
    let expr = Expr.binary(
        .subtract,
        .binary(.add, .binary(.power, dxExpr, two), .binary(.power, dyExpr, two)),
        r2
    )

    let capability = SamplingEvaluationCapability(
        revision: 1,
        method: "test-small-circle",
        evaluate: { _, _, _ in .unsupported("1D not used") },
        evaluate2D: { _, _, xv, _, yv in
            let dx = xv - 0.13
            let dy = yv - 0.17
            return .value(dx * dx + dy * dy - 0.0025)
        }
    )

    let domain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let viewport = try SamplingViewport(xRange: domain, yRange: domain, pixelWidth: 400, pixelHeight: 400)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .implicit(expr, secondaryVariable: y),
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(),
        viewport: viewport
    )

    let result = SamplingEngine().sample(request, using: capability)
    #expect(result.status == .completed)
    let samples = result.segments.flatMap(\.samples)
    #expect(samples.count >= 8)
    for sample in samples {
        let dx = sample.x - 0.13
        let dy = sample.y - 0.17
        #expect(abs(dx * dx + dy * dy - 0.0025) < 0.002)
    }
}

@Test func implicitSamplerPrunesProvablyEmptyDomainAndClassifiesRegions() throws {
    let (scope0, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scope0.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl)
    let y = try scope.symbol(for: yDecl)

    let two = Expr.number(try ExactNumber(numerator: 2))
    let one = Expr.number(try ExactNumber(numerator: 1))
    // x^2 + y^2 + 1 = 0 has no real solutions.
    let emptyExpr = Expr.binary(
        .add,
        .binary(.add, .binary(.power, .symbol(x), two), .binary(.power, .symbol(y), two)),
        one
    )
    let capability = SamplingEvaluationCapability(
        revision: 1,
        method: "test-empty-2d",
        evaluate: { _, _, _ in .unsupported("1D not used") },
        evaluate2D: { _, _, xv, _, yv in .value(xv * xv + yv * yv + 1) }
    )
    let domain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .implicit(emptyExpr, secondaryVariable: y),
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .standard,
        budget: SamplingBudget(),
        viewport: nil
    )
    let result = SamplingEngine().sample(request, using: capability)
    #expect(result.status == .completed)
    #expect(result.segments.isEmpty)
    #expect(result.refinementCount == 0)

    // Region classification for x^2 + y^2 - 1 <= 0
    let circleExpr = Expr.binary(
        .subtract,
        .binary(.add, .binary(.power, .symbol(x), two), .binary(.power, .symbol(y), two)),
        one
    )
    let cells = ImplicitCurveSampler.classifyRegions(
        expression: circleExpr,
        xVariable: x, xDomain: domain,
        yVariable: y, yDomain: domain,
        relation: .lessThanOrEqual,
        depth: 3
    )
    #expect(cells.contains { $0.classification == .inside })
    #expect(cells.contains { $0.classification == .outside })
    #expect(cells.contains { $0.classification == .boundary })
}

@Test func implicitSamplerRejectsPoleAsymptoteOnRationalEquation() throws {
    let (scope0, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scope0.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl)
    let y = try scope.symbol(for: yDecl)

    let one = Expr.number(try ExactNumber(numerator: 1))
    let two = Expr.number(try ExactNumber(numerator: 2))
    // x * y^2 - 1 / (x + y) = 0 (pole at x + y = 0)
    let expr = Expr.binary(
        .subtract,
        .binary(.multiply, .symbol(x), .binary(.power, .symbol(y), two)),
        .binary(.divide, one, .binary(.add, .symbol(x), .symbol(y)))
    )
    let capability = SamplingEvaluationCapability(
        revision: 1,
        method: "test-rational-2d",
        evaluate: { _, _, _ in .unsupported("1D not used") },
        evaluate2D: { _, _, xv, _, yv in
            let denom = xv + yv
            guard denom != 0 else { return .undefined("division by zero") }
            return .value(xv * yv * yv - 1.0 / denom)
        }
    )

    let xDomain = try SamplingDomain(lowerBound: -4, upperBound: 4)
    let yDomain = try SamplingDomain(lowerBound: -3, upperBound: 3)
    let viewport = try SamplingViewport(xRange: xDomain, yRange: yDomain, pixelWidth: 800, pixelHeight: 600)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .implicit(expr, secondaryVariable: y),
        independentVariable: x,
        domain: xDomain,
        domainCondition: nil,
        quality: .standard,
        budget: SamplingBudget(maximumEvaluations: 49_152),
        viewport: viewport
    )

    let result = SamplingEngine().sample(request, using: capability)
    #expect(result.status == .completed)
    let samples = result.segments.flatMap(\.samples)
    #expect(samples.count > 100)
    for sample in samples {
        let denom = sample.x + sample.y
        #expect(abs(denom) > 0.01)
        let residual = abs(sample.x * sample.y * sample.y - 1.0 / denom)
        #expect(residual < 0.2)
    }
}

@Test func implicitSamplerClearsDenominatorsAndExcludesExtraneousRoots() throws {
    let (scope0, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scope0.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl)
    let y = try scope.symbol(for: yDecl)

    let one = Expr.number(try ExactNumber(numerator: 1))
    let xMinusOne = Expr.binary(.subtract, .symbol(x), one)
    // ((x - 1) * y) / (x - 1) = 0 -> clears to (x - 1) * y = 0, but x = 1 must be excluded.
    let numeratorExpr = Expr.binary(.multiply, xMinusOne, .symbol(y))
    let expr = Expr.binary(.divide, numeratorExpr, xMinusOne)

    let capability = SamplingEvaluationCapability(
        revision: 1,
        method: "test-expr-aware-rational",
        evaluate: { _, _, _ in .unsupported("1D not used") },
        evaluate2D: { e, _, xv, _, yv in
            if e == xMinusOne {
                return .value(xv - 1.0)
            }
            if e == numeratorExpr {
                return .value((xv - 1.0) * yv)
            }
            guard xv != 1.0 else { return .undefined("division by zero") }
            return .value(((xv - 1.0) * yv) / (xv - 1.0))
        }
    )

    let xDomain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let yDomain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let viewport = try SamplingViewport(xRange: xDomain, yRange: yDomain, pixelWidth: 400, pixelHeight: 400)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .implicit(expr, secondaryVariable: y),
        independentVariable: x,
        domain: xDomain,
        domainCondition: nil,
        quality: .standard,
        budget: SamplingBudget(maximumEvaluations: 24_576),
        viewport: viewport
    )

    let result = SamplingEngine().sample(request, using: capability)
    #expect(result.status == .completed)
    let samples = result.segments.flatMap(\.samples)
    #expect(samples.count > 20)
    for sample in samples {
        #expect(abs(sample.y) < 0.02)
        #expect(abs(sample.x - 1.0) > 1e-6)
    }
}

@Test func implicitSamplerHandlesTangentAsymptotesWithoutSpuriousBridges() throws {
    let (scope0, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scope0.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl)
    let y = try scope.symbol(for: yDecl)

    // y - tan(x) = 0 has vertical asymptotes at x = ±pi/2 ≈ ±1.5708.
    let expr = Expr.binary(.subtract, .symbol(y), .tangent(.symbol(x)))
    let capability = SamplingEvaluationCapability(
        revision: 1,
        method: "test-tangent-2d",
        evaluate: { _, _, _ in .unsupported("1D not used") },
        evaluate2D: { _, _, xv, _, yv in
            let c = cos(xv)
            guard abs(c) > 1e-9 else { return .undefined("tan pole") }
            return .value(yv - sin(xv) / c)
        }
    )

    let xDomain = try SamplingDomain(lowerBound: -3, upperBound: 3)
    let yDomain = try SamplingDomain(lowerBound: -4, upperBound: 4)
    let viewport = try SamplingViewport(xRange: xDomain, yRange: yDomain, pixelWidth: 600, pixelHeight: 600)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .implicit(expr, secondaryVariable: y),
        independentVariable: x,
        domain: xDomain,
        domainCondition: nil,
        quality: .standard,
        budget: SamplingBudget(maximumEvaluations: 49_152),
        viewport: viewport
    )

    let result = SamplingEngine().sample(request, using: capability)
    #expect(result.status == .completed)
    let samples = result.segments.flatMap(\.samples)
    #expect(samples.count > 60)
    for sample in samples {
        #expect(abs(cos(sample.x)) > 0.02)
        #expect(abs(sample.y - tan(sample.x)) < 0.15)
    }
}
