import Formula
import MathSemantics
import NumericalComputation
import Sampling

/// Decodes the existing 2D keyboard tuple and its optional top-level closed t range.
package struct PlaneParametricTemplateInput {
    package enum Failure: Error, Equatable {
        case incompleteTuple, invalidRange, openRangeUnsupported
    }

    package let template: FormulaTemplate
    package let domain: SamplingDomain?

    package static func recognizes(_ formula: Formula) -> Bool {
        guard case .template(let template)? = formula.content.first, case .parametric = template.kind else {
            return false
        }
        return true
    }

    package init(_ formula: Formula) throws {
        guard case .template(let parsed)? = formula.content.first, case .parametric(2) = parsed.kind else {
            throw Failure.incompleteTuple
        }
        template = parsed
        guard formula.content.count > 1 else { domain = nil; return }
        guard formula.content.count > 2, case .operation(let separator) = formula.content[1],
              separator == "," || separator == "，" else { throw Failure.invalidRange }

        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
        let parameter = try scope.symbol(for: declaration)
        let suffix = try Formula(content: Array(formula.content.dropFirst(2)))
        guard case .condition(let result) = suffix.interpret(as: .condition, in: scope),
              case .allOf(let conditions) = result.condition, conditions.count == 2 else {
            throw Failure.invalidRange
        }

        var lower: Double?, upper: Double?
        for condition in conditions {
            guard case .comparison(let relation, let lhs, let rhs) = condition else { throw Failure.invalidRange }
            let forward = lhs == .symbol(parameter)
            guard forward != (rhs == .symbol(parameter)),
                  case .value(let limit) = RealScalarEvaluator().evaluate(forward ? rhs : lhs, bindings: [:]),
                  limit.isFinite else { throw Failure.invalidRange }
            switch (relation, forward) {
            case (.lessThanOrEqual, false), (.greaterThanOrEqual, true):
                guard lower == nil else { throw Failure.invalidRange }; lower = limit
            case (.lessThanOrEqual, true), (.greaterThanOrEqual, false):
                guard upper == nil else { throw Failure.invalidRange }; upper = limit
            case (.lessThan, _), (.greaterThan, _):
                throw Failure.openRangeUnsupported
            default: throw Failure.invalidRange
            }
        }
        guard let lower, let upper, let domain = try? SamplingDomain(lowerBound: lower, upperBound: upper)
        else { throw Failure.invalidRange }
        self.domain = domain
    }
}
