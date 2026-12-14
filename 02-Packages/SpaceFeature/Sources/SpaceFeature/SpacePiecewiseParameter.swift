import Formula
import MathSemantics
import NumericalComputation

/// Admission for the keyboard's top-level piecewise coordinate template. It is deliberately
/// independent of plotting: a line renderer must sample each disjoint interval separately.
struct SpacePiecewiseParameter: Sendable {
    enum Failure: Error, Equatable, CustomStringConvertible {
        case expectedPiecewiseTemplate
        case invalidValue(row: Int)
        case invalidCondition(row: Int)
        case emptyOrPointDomain(row: Int)
        case overlappingRows(Int, Int)

        var description: String {
            switch self {
            case .expectedPiecewiseTemplate: "Use a two- or three-row piecewise coordinate."
            case .invalidValue(let row): "Piecewise row \(row + 1) needs a complete expression in t."
            case .invalidCondition(let row): "Piecewise row \(row + 1) needs a range such as 0 < t ≤ 1."
            case .emptyOrPointDomain(let row): "Piecewise row \(row + 1) must contain an interval of positive length."
            case .overlappingRows(let a, let b): "Piecewise rows \(a + 1) and \(b + 1) overlap."
            }
        }
    }

    struct Interval: Equatable, Sendable {
        var lower: Double = -.infinity
        var upper: Double = .infinity
        var includesLower = false
        var includesUpper = false

        func contains(_ value: Double) -> Bool {
            value.isFinite && (value > lower || (includesLower && value == lower))
                && (value < upper || (includesUpper && value == upper))
        }

        mutating func setLower(_ value: Double, closed: Bool) {
            if value > lower { lower = value; includesLower = closed }
            else if value == lower { includesLower = includesLower && closed }
        }

        mutating func setUpper(_ value: Double, closed: Bool) {
            if value < upper { upper = value; includesUpper = closed }
            else if value == upper { includesUpper = includesUpper && closed }
        }

        func overlaps(_ other: Self) -> Bool {
            let start = max(lower, other.lower)
            let end = min(upper, other.upper)
            return start < end || (start == end && contains(start) && other.contains(start))
        }
    }

    struct Row: Sendable {
        let index: Int
        let expression: Expr
        let domain: Interval
    }

    enum Value: Equatable {
        case invalidParameter
        case outsideDomain
        case row(Int, RealScalarEvaluation)
    }

    let parameter: Symbol
    let rows: [Row]

    /// Conditions use the normal Formula interpreter, then a bounded subset: one side must
    /// be t; the other must be a finite constant. Boundaries use the real evaluator's precision.
    static func parse(_ formula: Formula, scope: SymbolScope, parameter: Symbol) throws -> Self {
        guard formula.content.count == 1, case .template(let template) = formula.content[0],
              case .piecewise(let count) = template.kind, (2...3).contains(count) else {
            throw Failure.expectedPiecewiseTemplate
        }
        var rows: [Row] = []
        for index in 0..<count {
            let valueFormula = try Formula(content: template.content(for: .caseValue(index)) ?? [])
            guard case .expression(let parsed) = valueFormula.interpret(as: .expression, in: scope),
                  parsed.isCurrent(for: valueFormula, in: scope) else {
                throw Failure.invalidValue(row: index)
            }
            let predicate = try Formula(content: template.content(for: .caseCondition(index)) ?? [])
            guard case .condition(let parsedCondition) = predicate.interpret(as: .condition, in: scope),
                  parsedCondition.isCurrent(for: predicate, in: scope) else {
                throw Failure.invalidCondition(row: index)
            }
            var domain = Interval()
            guard apply(parsedCondition.condition, parameter: parameter, to: &domain) else {
                throw Failure.invalidCondition(row: index)
            }
            guard domain.lower < domain.upper else { throw Failure.emptyOrPointDomain(row: index) }
            if let other = rows.first(where: { $0.domain.overlaps(domain) }) {
                throw Failure.overlappingRows(other.index, index)
            }
            rows.append(Row(index: index, expression: parsed.expression, domain: domain))
        }
        return Self(parameter: parameter, rows: rows)
    }

    func evaluate(at value: Double) -> Value {
        guard value.isFinite else { return .invalidParameter }
        guard let row = rows.first(where: { $0.domain.contains(value) }) else { return .outsideDomain }
        return .row(row.index, RealScalarEvaluator().evaluate(row.expression, bindings: [parameter: value]))
    }

    private static func apply(_ condition: Condition, parameter: Symbol, to domain: inout Interval) -> Bool {
        switch condition {
        case .allOf(let list):
            guard !list.isEmpty else { return false }
            for item in list where !apply(item, parameter: parameter, to: &domain) { return false }
            return true
        case .comparison(let relation, let lhs, let rhs):
            let isForward = lhs == .symbol(parameter)
            guard isForward != (rhs == .symbol(parameter)),
                  case .value(let bound) = RealScalarEvaluator().evaluate(isForward ? rhs : lhs, bindings: [:]),
                  bound.isFinite else { return false }
            switch (relation, isForward) {
            case (.lessThan, true), (.greaterThan, false): domain.setUpper(bound, closed: false)
            case (.lessThanOrEqual, true), (.greaterThanOrEqual, false): domain.setUpper(bound, closed: true)
            case (.greaterThan, true), (.lessThan, false): domain.setLower(bound, closed: false)
            case (.greaterThanOrEqual, true), (.lessThanOrEqual, false): domain.setLower(bound, closed: true)
            case (.equal, _), (.notEqual, _): return false
            }
            return true
        case .isDefined:
            return false
        }
    }
}
