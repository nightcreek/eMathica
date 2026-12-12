import Foundation
import DocumentModel
import Formula
import FormulaUI
import FunctionDefinitions
import MathSemantics
import PlaneFeature
import Testing

@Suite("Formula function definition local characterization")
struct PlaneFunctionDefinitionCharacterizationTests {
    @Test func reportsLayoutInterpretationAndAcceptanceCost() throws {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        let x = try scope.symbol(for: declaration)
        let formula = try Formula(content: [
            .superscript(base: [.symbol("x")], script: [.number("2")]),
        ])
        let metrics = FixedLayoutMetrics()
        let request = LayoutRequest(availableWidth: 480)
        let layoutTimes = try (0..<100).map { _ in
            let start = Date()
            _ = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
            return Date().timeIntervalSince(start)
        }
        let interpretationTimes = (0..<100).map { _ in
            let start = Date()
            _ = formula.interpret(as: .expression, in: scope)
            return Date().timeIntervalSince(start)
        }

        var prepared: [(PlaneFunctionDefinitionHost, FormulaAuthoringProposal)] = []
        for index in 0..<200 {
            var host = try PlaneFunctionDefinitionHost(
                projection: formula,
                scope: scope,
                parameter: x,
                domainCondition: nil,
                functionIdentity: FunctionDefinitionIdentity(rawValue: UUID()),
                sessionIdentity: AuthoringSessionIdentity(rawValue: "perf-\(index)"),
                objectIdentity: AuthoringObjectIdentity(rawValue: "function-perf-\(index)"),
                metrics: metrics,
                layoutRequest: request
            )
            guard case .proposal(let plus, _) = try host.handle(.explicitVirtualKey(.insertOperation("+"))) else {
                Issue.record("Expected an operation proposal")
                return
            }
            guard case .editingFormulaRetained = host.resolve(plus) else {
                Issue.record("Trailing operation should retain the accepted definition")
                return
            }
            _ = try host.handle(.typedGrapheme("1"))
            guard case .proposal(let one, _) = try host.handle(.boundary(.explicitCommit)) else {
                Issue.record("Expected a numeric completion proposal")
                return
            }
            prepared.append((host, one))
        }
        let acceptanceStart = Date()
        for (index, var pair) in prepared.enumerated() {
            guard case .definitionAccepted = pair.0.resolve(pair.1) else {
                Issue.record("Prepared valid Formula should be accepted at index \(index)")
                return
            }
        }
        let acceptanceElapsed = Date().timeIntervalSince(acceptanceStart)

        func meanMicroseconds(_ values: [TimeInterval]) -> Int {
            Int(values.reduce(0, +) / Double(values.count) * 1_000_000)
        }
        print("LOCAL_CHARACTERIZATION layout_mean_us=\(meanMicroseconds(layoutTimes)) interpretation_mean_us=\(meanMicroseconds(interpretationTimes)) accepted_definition_batch_200_ms=\(Int(acceptanceElapsed * 1_000))")
    }
}
