import MathSemantics
import NumericalComputation
import PluginSystem
import SymbolicComputation
import Testing
@testable import eMathica

@MainActor
struct DerivativeNumericalCheckPluginTests {
    @Test func smoothFunctionComposesSymbolicAndNumericalCapabilities() async throws {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        let x = try scope.symbol(for: declaration)
        let expression = try square(of: x)
        let activation = try await DerivativeNumericalCheckHostAdapter.activate(on: PluginHost())

        let receipt = await activation.invoke(DerivativeNumericalCheckRequest(
            expression: expression,
            variable: x,
            points: [0, 1, 2]
        ))

        guard case .completed(let report) = receipt.outcome else {
            #expect(Bool(false), "The plugin invocation should complete and return its report")
            return
        }
        #expect(report.completion == .completed)
        #expect(report.points.count == 3)
        #expect(report.points.allSatisfy { $0.comparison != nil })
        #expect(report.trace.contains { $0.capabilityIdentifier == DerivativeNumericalCheckPlugin.differentiationCapability.identifier })
        #expect(report.trace.contains { $0.capabilityIdentifier == DerivativeNumericalCheckPlugin.numericalCapability.identifier })
        for point in report.points {
            let comparison = try #require(point.comparison)
            #expect(abs(comparison.symbolicDerivative - 2 * point.parameter) < 1e-8)
            #expect(comparison.absoluteError < 1e-5)
        }
    }

    @Test func derivativeDomainBoundaryIsReportedAndOtherPointsContinue() async throws {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        let x = try scope.symbol(for: declaration)
        let expression = Expr.unary(.squareRoot, .symbol(x))
        let activation = try await DerivativeNumericalCheckHostAdapter.activate(on: PluginHost())

        let receipt = await activation.invoke(DerivativeNumericalCheckRequest(
            expression: expression,
            variable: x,
            points: [0, 0.25]
        ))

        guard case .completed(let report) = receipt.outcome else {
            #expect(Bool(false), "The plugin invocation should preserve a pointwise report")
            return
        }
        #expect(report.completion == .partial)
        #expect(report.points.count == 2)
        if case .conditionRejected = report.points[0].outcome {} else {
            #expect(Bool(false), "The derivative is undefined at the square-root boundary")
        }
        #expect(report.points[0].conditions.contains { observation in
            if case .evaluated(.observed(false)) = observation.outcome { return true }
            return false
        })
        if case .compared = report.points[1].outcome {} else {
            #expect(Bool(false), "The in-domain point should still be checked")
        }
    }

    @Test func missingRequiredCapabilityPreventsActivation() async throws {
        let host = PluginHost()

        do {
            _ = try await DerivativeNumericalCheckHostAdapter.activate(
                on: host,
                availableCapabilities: [DerivativeNumericalCheckPlugin.differentiationCapability]
            )
            #expect(Bool(false), "Activation should require both package capabilities")
        } catch PluginHostError.capabilitiesUnavailable(let report) {
            #expect(!report.canStart)
            #expect(report.issues.contains(.missingRequired(DerivativeNumericalCheckPlugin.numericalCapability.identifier)))
        } catch {
            #expect(Bool(false), "Unexpected activation error: \(error)")
        }
    }

    @Test func evaluatorFailurePreservesEarlierPointValuesAndTrace() async throws {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        let x = try scope.symbol(for: declaration)
        let expression = try square(of: x)
        let production = DerivativeNumericalCheckAdapters.production()
        let adapters = DerivativeNumericalCheckAdapters(
            differentiate: { request in try await production.differentiate(request) },
            evaluate: { request in
                if case .expression(let requestedExpression, let bindings) = request,
                   requestedExpression == expression,
                   (bindings[x] ?? -.infinity) > 1 {
                    return .adapterFailure("injected upper evaluation failure")
                }
                return try await production.evaluate(request)
            }
        )
        let activation = try await DerivativeNumericalCheckHostAdapter.activate(
            on: PluginHost(),
            adapters: adapters
        )

        let receipt = await activation.invoke(DerivativeNumericalCheckRequest(
            expression: expression,
            variable: x,
            points: [1]
        ))

        guard case .completed(let report) = receipt.outcome else {
            #expect(Bool(false), "A capability failure should be represented in the report")
            return
        }
        #expect(report.completion == .partial)
        let point = try #require(report.points.first)
        if case .capabilityFailure(let operation, let message) = point.outcome {
            #expect(operation == "upper function value")
            #expect(message.contains("injected upper evaluation failure"))
        } else {
            #expect(Bool(false), "The injected upper evaluation should fail visibly")
        }
        #expect(point.derivativeValue != nil)
        #expect(point.originalValueAtLower != nil)
        #expect(point.originalValueAtUpper == nil)
        #expect(report.trace.contains { $0.outcome.contains("original.upper.adapterFailure") })
    }

    private func square(of symbol: Symbol) throws -> Expr {
        .binary(.power, .symbol(symbol), .number(try ExactNumber(numerator: 2)))
    }
}
