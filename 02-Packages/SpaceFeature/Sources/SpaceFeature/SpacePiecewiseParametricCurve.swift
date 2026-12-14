import Formula
import MathSemantics

/// A path with at least one piecewise coordinate. Admission and evaluation share a single t binding.
struct SpacePiecewiseParametricCurve: Sendable {
    struct Strip: Sendable {
        let domain: SpacePiecewiseParameter.Interval
        let x: Expr
        let y: Expr
        let z: Expr
    }

    let parameter: Symbol
    private let coordinates: [[SpacePiecewiseParameter.Row]]

    static func parse(x: Formula, y: Formula, z: Formula) throws -> Self {
        let declaration = try SymbolScope().addingDeclaration(named: "t")
        let scope = declaration.scope
        let parameter = try scope.symbol(for: declaration.declaration)
        var hasCases = false
        let coordinates = try [x, y, z].map { formula in
            if formula.content.count == 1, case .template(let template) = formula.content[0],
               case .piecewise = template.kind {
                hasCases = true
                return try SpacePiecewiseParameter.parse(formula, scope: scope, parameter: parameter).rows
            }
            guard case .expression(let parsed) = formula.interpret(as: .expression, in: scope),
                  parsed.isCurrent(for: formula, in: scope) else {
                throw SpaceSurfaceExpressionError.unsupportedFormula("Expected a scalar expression or a piecewise coordinate.")
            }
            return [SpacePiecewiseParameter.Row(index: 0, expression: parsed.expression, domain: .init())]
        }
        guard hasCases else { throw SpacePiecewiseParameter.Failure.expectedPiecewiseTemplate }
        return Self(parameter: parameter, coordinates: coordinates)
    }

    func strips(in requested: ClosedRange<Double>) -> [Strip] {
        // At most 3 × 3 × 3 bounded combinations. No grid heuristics for membership.
        var result: [Strip] = []
        for x in coordinates[0] {
            for y in coordinates[1] {
                for z in coordinates[2] {
                    var interval = SpacePiecewiseParameter.Interval(
                        lower: requested.lowerBound, upper: requested.upperBound,
                        includesLower: true, includesUpper: true
                    )
                    for d in [x.domain, y.domain, z.domain] {
                        interval.setLower(d.lower, closed: d.includesLower)
                        interval.setUpper(d.upper, closed: d.includesUpper)
                    }
                    if interval.lower < interval.upper || interval.contains(interval.lower) {
                        result.append(Strip(domain: interval, x: x.expression, y: y.expression, z: z.expression))
                    }
                }
            }
        }
        return result.sorted {
            ($0.domain.lower, $0.domain.upper) < ($1.domain.lower, $1.domain.upper)
        }
    }
}
