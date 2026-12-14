import Foundation
import Formula
import MathSemantics
import NumericalComputation

import Sampling
/// The authoring and persistence path accepts the same notation as plotting and point inspection.
public struct SpaceParametricCurvePlotDefinition: Sendable {
    private enum Parsed: Sendable {
        case scalar(SpaceParametricCurveExpression)
        case piecewise(SpacePiecewiseParametricCurve)
    }

    private let parsed: Parsed
    public let xFormula: Formula
    public let yFormula: Formula
    public let zFormula: Formula
    public let sourceText: String

    public static func isPiecewiseCoordinate(_ formula: Formula) -> Bool {
        guard formula.content.count == 1, case .template(let template) = formula.content[0],
              case .piecewise = template.kind else { return false }
        return true
    }

    public static func parse(
        xFormula: Formula, yFormula: Formula, zFormula: Formula,
        sourceText: String = "(Formula, Formula, Formula)"
    ) throws -> Self {
        let parsed: Parsed
        if [xFormula, yFormula, zFormula].contains(where: isPiecewiseCoordinate) {
            parsed = .piecewise(try SpacePiecewiseParametricCurve.parse(x: xFormula, y: yFormula, z: zFormula))
        } else {
            parsed = .scalar(try SpaceParametricCurveExpressionParser.parse(
                xFormula: xFormula, yFormula: yFormula, zFormula: zFormula, sourceText: sourceText
            ))
        }
        return Self(parsed: parsed, xFormula: xFormula, yFormula: yFormula, zFormula: zFormula, sourceText: sourceText)
    }

    public func evaluate(parameterValue: Double) -> SpaceParametricCurvePointEvaluation {
        switch parsed {
        case .scalar(let expression): return expression.evaluate(parameterValue: parameterValue)
        case .piecewise(let curve):
            guard parameterValue.isFinite else { return .invalidParameter }
            guard let strip = curve.strips(in: parameterValue...parameterValue).first else { return .outsideDomain }
            let evaluator = RealScalarEvaluator()
            let bindings = [curve.parameter: parameterValue]
            let items: [(SpaceParametricCurveCoordinate, Expr)] = [(.x, strip.x), (.y, strip.y), (.z, strip.z)]
            var values: [Double] = []
            for (coordinate, expr) in items {
                let evaluation = evaluator.evaluate(expr, bindings: bindings)
                guard case .value(let value) = evaluation, value.isFinite else { return .componentFailure(coordinate, evaluation) }
                values.append(value)
            }
            return .point(SpacePoint3D(x: values[0], y: values[1], z: values[2]))
        }
    }

    public func sample(
        parameterRange: ClosedRange<Double>, subdivisions: Int,
        identity: UUID, cancellation: SpaceSamplingCancellation = SpaceSamplingCancellation()
    ) throws -> SpaceParametricCurveMesh {
        let sampler = SpaceParametricCurveSampler()
        switch parsed {
        case .scalar(let expression):
            return try sampler.sample(expression, parameterRange: parameterRange, subdivisions: subdivisions,
                                      identity: identity, cancellation: cancellation)
        case .piecewise(let curve):
            return try sampler.sample(curve, parameterRange: parameterRange, subdivisions: subdivisions,
                                      identity: identity, sourceText: sourceText, cancellation: cancellation)
        }
    }
}
