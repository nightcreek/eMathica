import Foundation
import CanvasCore
import Formula
import MathSemantics
import PlaneFeature
import Sampling
import Testing

@Test func screenshotParabolaKeepsItsCurveAtViewportScale() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let notation = try Formula(content: [.template(.init(kind: .piecewise(caseCount: 2), branches: [
        .init(.caseValue(0), content: [.symbol("x"), .typedOperation(.add), .number("1")]),
        .init(.caseCondition(0), content: [.symbol("x"), .typedOperation(.lessThan), .number("1")]),
        .init(.caseValue(1), content: [.superscript(base: [.symbol("x")], script: [.number("2")])]),
        .init(.caseCondition(1), content: [.symbol("x"), .typedOperation(.greaterThan), .number("1")])
    ]))])
    let curve = try PlaneKeyboardPiecewiseCurve(notation, scope: scope, parameter: x)
    let viewport = try CanvasCartesianViewport(
        xRange: CanvasRange(lowerBound: -3.3, upperBound: 5.1),
        yRange: CanvasRange(lowerBound: -0.9, upperBound: 4.5),
        size: CanvasSize(width: 1_880, height: 1_200)
    )
    let sampled = try curve.projected(
        domain: SamplingDomain(lowerBound: -7.5, upperBound: 9.3),
        viewport: viewport, identity: UUID(), revision: 1,
        capability: PlaneScalarSamplingAdapter(revision: 1).capability,
        cancellation: SamplingCancellation()
    )
    let boundary = try viewport.project(.init(x: 1, y: 0)).x
    let branches = sampled.paths.compactMap { path -> [CanvasPoint]? in
        if case .polyline(let points) = path { return points }
        return nil
    }
    let right = try #require(branches.first { ($0.first?.x ?? -.infinity) >= boundary - 1e-8 })
    let chords = Array(zip(right, right.dropFirst()))
    var worst = 0.0
    for i in 1...95 {
        let x = 1 + Double(i) / 100
        let target = try viewport.project(.init(x: x, y: x * x))
        let (start, end) = try #require(chords.first { $0.0.x <= target.x && $0.1.x >= target.x })
        let actual = start.y + (end.y - start.y) * (target.x - start.x) / (end.x - start.x)
        worst = max(worst, abs(actual - target.y))
    }
    print("piecewise screenshot fixture max vertical error: \(worst) pt")
    #expect(worst <= 1.6)
    #expect(branches.count == 2)
}
