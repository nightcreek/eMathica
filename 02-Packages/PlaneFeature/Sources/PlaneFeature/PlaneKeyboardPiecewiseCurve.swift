import Foundation
import CanvasCore
import Formula
import FunctionDefinitions
import MathSemantics
import NumericalComputation
import Sampling

/// The Plane host authorizes a keyboard piecewise template as disjoint x-intervals.
package struct PlaneKeyboardPiecewiseCurve: Sendable {
    package enum Failure: Error, Equatable {
        case invalidValue(Int), invalidInterval(Int), overlap(Int, Int)
    }

    private struct Interval {
        var lower = -Double.infinity
        var upper = Double.infinity
        var closedLower = false
        var closedUpper = false

        mutating func setLower(_ candidate: Double, inclusive: Bool) {
            if candidate > lower { lower = candidate; closedLower = inclusive }
            else if candidate == lower { closedLower = closedLower && inclusive }
        }

        mutating func setUpper(_ candidate: Double, inclusive: Bool) {
            if candidate < upper { upper = candidate; closedUpper = inclusive }
            else if candidate == upper { closedUpper = closedUpper && inclusive }
        }

        func contains(_ x: Double) -> Bool {
            (x > lower || (closedLower && x == lower)) && (x < upper || (closedUpper && x == upper))
        }

        func overlaps(_ other: Self) -> Bool {
            let lo = max(lower, other.lower), hi = min(upper, other.upper)
            return lo < hi || (lo == hi && contains(lo) && other.contains(lo))
        }
    }

    private struct Branch {
        let id: CurveSamplingBranchID
        let row: Int
        let expression: Expr
        let interval: Interval
    }

    private let parameter: Symbol
    private let branches: [Branch]

    package static func recognizes(_ formula: Formula) -> Bool {
        guard formula.content.count == 1, case .template(let template) = formula.content[0],
              case .piecewise = template.kind else { return false }
        return true
    }

    package let firstDraftIssue: Failure?
    package var branchCount: Int { branches.count }

    package init(_ formula: Formula, scope: SymbolScope, parameter: Symbol) throws {
        try self.init(formula, scope: scope, parameter: parameter, allowsPartialDraft: false)
    }

    /// A preview may contain only the finished, mutually disjoint rows.
    /// The strict initializer still validates the whole template for commit and restore.
    package init(previewing formula: Formula, scope: SymbolScope, parameter: Symbol) throws {
        try self.init(formula, scope: scope, parameter: parameter, allowsPartialDraft: true)
    }

    private init(_ formula: Formula, scope: SymbolScope, parameter: Symbol, allowsPartialDraft: Bool) throws {
        guard Self.recognizes(formula), case .template(let template) = formula.content[0],
              case .piecewise(let count) = template.kind, (2...3).contains(count) else {
            throw Failure.invalidInterval(0)
        }
        var branches: [Branch] = []
        var firstIssue: Failure?
        for row in 0..<count {
            do {
                let branch = try Self.parseBranch(template, row: row, scope: scope, parameter: parameter)
                if let previous = branches.first(where: { $0.interval.overlaps(branch.interval) }) {
                    throw Failure.overlap(previous.row, row)
                }
                branches.append(branch)
            } catch let failure as Failure {
                guard allowsPartialDraft else { throw failure }
                if firstIssue == nil { firstIssue = failure }
            }
        }
        self.parameter = parameter
        self.branches = branches
        self.firstDraftIssue = firstIssue
    }

    private static func parseBranch(_ template: FormulaTemplate, row: Int, scope: SymbolScope,
                                    parameter: Symbol) throws -> Branch {
        guard let value = try? Formula(content: template.content(for: .caseValue(row)) ?? []),
              case .expression(let expression) = value.interpret(as: .expression, in: scope),
              (try? FunctionDefinition(identity: .init(rawValue: UUID()),
                parameters: [.init(parameter)], output: expression.expression,
                condition: nil, in: scope, allowedExternalSymbols: [])) != nil else {
            throw Failure.invalidValue(row)
        }
        guard let test = try? Formula(content: template.content(for: .caseCondition(row)) ?? []),
              case .condition(let condition) = test.interpret(as: .condition, in: scope) else {
            throw Failure.invalidInterval(row)
        }
        var interval = Interval()
        guard include(condition.condition, parameter: parameter, interval: &interval),
              interval.lower < interval.upper else { throw Failure.invalidInterval(row) }
        return Branch(id: .init(rawValue: UUID()), row: row, expression: expression.expression, interval: interval)
    }

    private static func include(_ condition: Condition, parameter: Symbol, interval: inout Interval) -> Bool {
        switch condition {
        case .allOf(let items):
            guard !items.isEmpty else { return false }
            for item in items where !include(item, parameter: parameter, interval: &interval) { return false }
            return true
        case .comparison(let relation, let left, let right):
            let forward = left == .symbol(parameter)
            guard forward != (right == .symbol(parameter)),
                  case .value(let bound) = RealScalarEvaluator().evaluate(forward ? right : left, bindings: [:]),
                  bound.isFinite else { return false }
            switch (relation, forward) {
            case (.lessThan, true), (.greaterThan, false): interval.setUpper(bound, inclusive: false)
            case (.lessThanOrEqual, true), (.greaterThanOrEqual, false): interval.setUpper(bound, inclusive: true)
            case (.greaterThan, true), (.lessThan, false): interval.setLower(bound, inclusive: false)
            case (.greaterThanOrEqual, true), (.lessThanOrEqual, false): interval.setLower(bound, inclusive: true)
            default: return false
            }
            return true
        default: return false
        }
    }

    package func projected(
        domain: SamplingDomain, viewport: CanvasCartesianViewport, identity: UUID, revision: UInt64,
        capability: SamplingEvaluationCapability, cancellation: SamplingCancellation
    ) throws -> CanvasProjectedCurve {
        let requests = branches.compactMap { branch -> PiecewiseCurveSamplingContractRequest.Branch? in
            let interval = branch.interval
            let low = max(domain.lowerBound, interval.closedLower ? interval.lower : interval.lower.nextUp)
            let high = min(domain.upperBound, interval.closedUpper ? interval.upper : interval.upper.nextDown)
            guard low < high, let domain = try? SamplingDomain(lowerBound: low, upperBound: high) else { return nil }
            return .init(id: branch.id, definition: .explicit(branch.expression), independentVariable: parameter,
                         domain: domain, domainCondition: nil)
        }
        guard !requests.isEmpty else {
            return try CanvasCurveProjector.project(
                CanvasCurvePresentation(sourceBasis: nil, status: .noGraph, segments: [], diagnostics: [], viewport: viewport)
            )
        }
        let evaluator = try SamplingEvaluatorBasis(identity: identity, revision: capability.revision, method: capability.method)
        let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: .init(rawValue: identity)),
                                                    maximumError: 0.02, minimumEvidenceStrength: .finiteDiagnostic)
        // The historical producer switches from world-space to screen-space
        // flatness only when it receives the actual viewport.
        let samplingViewport = try SamplingViewport(
            xRange: SamplingDomain(lowerBound: viewport.xRange.lowerBound, upperBound: viewport.xRange.upperBound),
            yRange: SamplingDomain(lowerBound: viewport.yRange.lowerBound, upperBound: viewport.yRange.upperBound),
            pixelWidth: viewport.size.width, pixelHeight: viewport.size.height
        )
        let request = try PiecewiseCurveSamplingContractRequest(
            sourceBasis: .init(sourceIdentity: identity, revision: revision),
            branches: requests, quality: .interactivePreview, viewport: samplingViewport,
            evaluator: evaluator, targets: [target]
        )
        var consumer = PlanePiecewiseCurveSamplingConsumer(request: request)
        let result = try consumer.sample(using: capability, cancellation: cancellation)
        guard consumer.accept(result) == .accepted else { throw CancellationError() }
        return try CanvasCurveProjector.project(PlaneCanvasPresentationProjection.makePresentation(from: result, viewport: viewport))
    }
}
