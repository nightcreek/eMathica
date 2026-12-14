import Formula
import MathSemantics
import Testing
@testable import SpaceFeature

struct SpacePiecewiseParameterTests {
    private let t: FormulaNode = .symbol("t")
    private let zero: FormulaNode = .number("0")
    private let one: FormulaNode = .number("1")
    private let two: FormulaNode = .number("2")
    private let lt: FormulaNode = .typedOperation(.lessThan)
    private let le: FormulaNode = .typedOperation(.lessThanOrEqual)
    private let ge: FormulaNode = .typedOperation(.greaterThanOrEqual)

    private func parse(_ conditions: [[FormulaNode]], values: [[FormulaNode]]? = nil) throws -> SpacePiecewiseParameter {
        let scope = try SymbolScope().addingDeclaration(named: "t")
        let tSymbol = try scope.scope.symbol(for: scope.declaration)
        let branches = conditions.enumerated().flatMap { row, condition in
            [FormulaTemplateBranchContent(.caseValue(row), content: values?[row] ?? [.number(String(row + 1))]),
             FormulaTemplateBranchContent(.caseCondition(row), content: condition)]
        }
        let notation = try Formula(content: [.template(FormulaTemplate(kind: .piecewise(caseCount: conditions.count), branches: branches))])
        return try SpacePiecewiseParameter.parse(notation, scope: scope.scope, parameter: tSymbol)
    }

    @Test func onlyClosedSideOwnsSharedEndpoint() throws {
        let p = try parse([[t, lt, zero], [zero, le, t]])
        #expect(p.evaluate(at: -1) == .row(0, .value(1)))
        #expect(p.evaluate(at: 0.0.nextDown) == .row(0, .value(1)))
        #expect(p.evaluate(at: 0) == .row(1, .value(2)))
        #expect(p.evaluate(at: .infinity) == .invalidParameter)
    }

    @Test func threeBranchesKeepUncoveredSpace() throws {
        let p = try parse([[t, lt, zero], [zero, lt, t, le, one], [two, lt, t]])
        #expect(p.evaluate(at: 0) == .outsideDomain)
        #expect(p.evaluate(at: 0.5) == .row(1, .value(2)))
        #expect(p.evaluate(at: 1) == .row(1, .value(2)))
        #expect(p.evaluate(at: 1.5) == .outsideDomain)
        #expect(p.evaluate(at: 2) == .outsideDomain)
        #expect(p.evaluate(at: 3) == .row(2, .value(3)))
    }

    @Test func refusesOverlappingInteriorAndSharedClosedEndpoint() {
        #expect(throws: SpacePiecewiseParameter.Failure.overlappingRows(0, 1)) {
            try parse([[t, lt, one], [t, ge, zero]])
        }
        #expect(throws: SpacePiecewiseParameter.Failure.overlappingRows(0, 1)) {
            try parse([[t, le, zero], [t, ge, zero]])
        }
    }

    @Test func rejectsWrongParameterNonIntervalOrIncompleteRows() {
        for condition in [[.symbol("x"), lt, zero], [t, .typedOperation(.notEqual), zero], [t, lt, t], []] {
            #expect(throws: SpacePiecewiseParameter.Failure.invalidCondition(row: 0)) {
                try parse([condition, [zero, lt, t]])
            }
        }
        #expect(throws: SpacePiecewiseParameter.Failure.invalidValue(row: 1)) {
            try parse([[t, lt, zero], [zero, le, t]], values: [[one], []])
        }
        #expect(throws: SpacePiecewiseParameter.Failure.emptyOrPointDomain(row: 0)) {
            try parse([[zero, le, t, le, zero], [two, lt, t]])
        }
    }

    @Test func evaluatesOnlyTheSelectedCoordinateValue() throws {
        let p = try parse([[t, lt, zero], [t, ge, zero]],
            values: [[.squareRoot(radicand: [.typedOperation(.subtract), t])], [.squareRoot(radicand: [t])]])
        #expect(p.evaluate(at: -4) == .row(0, .value(2)))
        #expect(p.evaluate(at: 9) == .row(1, .value(3)))
        #expect(p.evaluate(at: 0) == .row(1, .value(0)))
    }
}
