import Foundation
import Formula
import FormulaUI
import FunctionDefinitions
import MathSemantics
import PlaneFeature
import Sampling
import Testing

@Suite("Equation and implicit curve definition host")
struct PlaneEquationDefinitionHostTests {
    private let metrics = FixedLayoutMetrics()
    private let layoutRequest = LayoutRequest(availableWidth: 480)

    private func scopeWithXY() throws -> (SymbolScope, Symbol, Symbol) {
        let (baseScope, xDecl) = try SymbolScope().addingDeclaration(named: "x")
        let x = try baseScope.symbol(for: xDecl)
        let (scope, yDecl) = try baseScope.addingDeclaration(named: "y")
        let y = try scope.symbol(for: yDecl)
        return (scope, x, y)
    }

    private func makeHost(scope: SymbolScope, x: Symbol, y: Symbol) throws -> PlaneFunctionDefinitionHost {
        let empty = try Formula(content: [])
        return try PlaneFunctionDefinitionHost(
            projection: empty,
            scope: scope,
            parameter: x,
            secondaryParameter: y,
            domainCondition: nil,
            functionIdentity: FunctionDefinitionIdentity(rawValue: UUID()),
            sessionIdentity: AuthoringSessionIdentity(rawValue: "eq-session"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "eq-object"),
            metrics: metrics,
            layoutRequest: layoutRequest
        )
    }

    private func send(_ event: FormulaAuthoringInputEvent, to host: inout PlaneFunctionDefinitionHost) throws -> PlaneFunctionProposalResolution? {
        let result = try host.handle(event)
        guard case .proposal(let proposal, _) = result else { return nil }
        guard case .applied = host.applyEditingProposal(proposal) else {
            throw NSError(domain: "PlaneEquationDefinitionHostTests", code: 2)
        }
        return host.resolveCurrentEditingFormula()
    }

    @Test func acceptsExplicitYEqualsXEquation() throws {
        let (scope, x, y) = try scopeWithXY()
        var host = try makeHost(scope: scope, x: x, y: y)

        _ = try send(.typedGrapheme("y"), to: &host)
        _ = try send(.boundary(.explicitCommit), to: &host)
        _ = try send(.explicitVirtualKey(.comparisonTemplate(.equal)), to: &host)
        _ = try send(.typedGrapheme("x"), to: &host)
        let resolution = try #require(try send(.boundary(.explicitCommit), to: &host))
        guard case .definitionAccepted = resolution else {
            Issue.record("Expected y = x to be accepted, got \(resolution)")
            return
        }
        let input = try #require(host.downstreamInput)
        #expect(input.definition == .explicit(.symbol(x)))
    }

    @Test func acceptsImplicitUnitCircleEquation() throws {
        let (scope, x, y) = try scopeWithXY()
        var host = try makeHost(scope: scope, x: x, y: y)

        _ = try send(.typedGrapheme("x"), to: &host)
        _ = try send(.boundary(.explicitCommit), to: &host)
        _ = try send(.explicitVirtualKey(.superscriptTemplate), to: &host)
        _ = try send(.typedGrapheme("2"), to: &host)
        _ = try send(.boundary(.explicitCommit), to: &host)
        _ = try send(.moveHorizontal(.right), to: &host)
        _ = try send(.explicitVirtualKey(.insertOperation("+")), to: &host)
        _ = try send(.typedGrapheme("y"), to: &host)
        _ = try send(.boundary(.explicitCommit), to: &host)
        _ = try send(.explicitVirtualKey(.superscriptTemplate), to: &host)
        _ = try send(.typedGrapheme("2"), to: &host)
        _ = try send(.boundary(.explicitCommit), to: &host)
        _ = try send(.moveHorizontal(.right), to: &host)
        _ = try send(.explicitVirtualKey(.comparisonTemplate(.equal)), to: &host)
        _ = try send(.typedGrapheme("1"), to: &host)
        let resolution = try #require(try send(.boundary(.explicitCommit), to: &host))
        guard case .definitionAccepted = resolution else {
            Issue.record("Expected x^2 + y^2 = 1 to be accepted, got \(resolution)")
            return
        }
        let input = try #require(host.downstreamInput)
        guard case .implicit(let expr, let secondary) = input.definition else {
            Issue.record("Expected implicit CurveSamplingDefinition, got \(input.definition)")
            return
        }
        #expect(secondary == y)
        if case .binary(.subtract, _, let rhs) = expr {
            #expect(rhs == .number(try ExactNumber(numerator: 1)))
        } else {
            Issue.record("Expected subtraction expression lhs - rhs, got \(expr)")
        }
    }
}
