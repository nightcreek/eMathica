import Foundation
import MathSemantics
import PlaneFeature
import Sampling
import Testing

@Test func planeDefaultsToHistoricalAndAllowsExplicitExperimentalProducer() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let adapter = PlaneScalarSamplingAdapter(revision: 1)
    let plane = PlaneCurveSamplingConsumer(expression: .symbol(x), independentVariable: x,
        domain: try SamplingDomain(lowerBound: -1, upperBound: 1), domainCondition: nil,
        quality: .standard, evaluatorRevision: adapter.evaluatorRevision)
    let historical = try plane.sample(using: adapter.capability)
    let experimental = try plane.sample(using: adapter.capability, strategy: .experimentalCurrentV2)
    #expect(historical.provenance.algorithmIdentifier == "adaptive-curve-historical-3797e27d")
    #expect(historical.mappingFidelity == .lossy)
    #expect(experimental.mappingFidelity == .nativeProducer)
    #expect(SamplingEngine().strategy == .experimentalCurrentV2)
    if case .some = PlanePanWindowCache(from: historical) {
        Issue.record("Historical results cannot enter the v2 incremental cache")
    }
}
