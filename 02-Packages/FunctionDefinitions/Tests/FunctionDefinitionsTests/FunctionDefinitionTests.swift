import Foundation
import FunctionDefinitions
import MathSemantics
import Testing

@Suite("Single parameter scalar FunctionDefinition")
struct FunctionDefinitionTests {
    @Test func keepsTheHostIdentityAndParameterDeclaration() throws {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        let x = try scope.symbol(for: declaration)
        let identity = FunctionDefinitionIdentity(rawValue: UUID())

        let definition = try FunctionDefinition(
            identity: identity,
            parameters: [FunctionDefinitionParameter(x)],
            output: .binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2))),
            condition: nil,
            in: scope
        )

        #expect(definition.identity == identity)
        #expect(definition.parameters == [FunctionDefinitionParameter(x)])
        let expected: Expr = .binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2)))
        #expect(definition.output == expected)
        #expect(definition.condition == nil)
    }

    @Test func rejectsMultipleParametersAndUnboundExternalSymbols() throws {
        var scope = SymbolScope()
        let xResult = try scope.addingDeclaration(named: "x")
        scope = xResult.scope
        let yResult = try scope.addingDeclaration(named: "y")
        scope = yResult.scope
        let x = try scope.symbol(for: xResult.declaration)
        let y = try scope.symbol(for: yResult.declaration)
        let identity = FunctionDefinitionIdentity(rawValue: UUID())

        #expect(throws: FunctionDefinitionError.requiresExactlyOneParameter) {
            try FunctionDefinition(
                identity: identity,
                parameters: [FunctionDefinitionParameter(x), FunctionDefinitionParameter(y)],
                output: .symbol(x),
                condition: nil,
                in: scope
            )
        }
        #expect(throws: FunctionDefinitionError.unsupportedExternalSymbol("y")) {
            try FunctionDefinition(
                identity: identity,
                parameters: [FunctionDefinitionParameter(x)],
                output: .binary(.add, .symbol(x), .symbol(y)),
                condition: nil,
                in: scope
            )
        }
    }
}
