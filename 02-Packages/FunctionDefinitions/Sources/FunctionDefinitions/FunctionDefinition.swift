import Foundation
import MathSemantics

/// Host supplied identity for one function object.
///
/// FunctionDefinitions does not allocate, persist, or globally register identities.
public struct FunctionDefinitionIdentity: Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

/// One ordered real-valued input declaration, bound by MathSemantics identity.
public struct FunctionDefinitionParameter: Hashable, Sendable {
    public let symbol: Symbol

    public init(_ symbol: Symbol) {
        self.symbol = symbol
    }
}

/// Construction failures for the single-real-parameter scalar definition slice.
public enum FunctionDefinitionError: Error, Equatable, Sendable {
    case requiresExactlyOneParameter
    case invalidScopeReference
    case unsupportedExternalSymbol(String)
}

/// An immutable scalar function definition with one ordered, identity-bound real parameter.
///
/// This value owns its signature and output expression, but not its commit revision,
/// Formula projection, editing session, or persistence identity lifecycle.
public struct FunctionDefinition: Equatable, Sendable {
    public let identity: FunctionDefinitionIdentity
    public let parameters: [FunctionDefinitionParameter]
    public let output: Expr
    /// The function's input-domain restriction. This package validates its references but does not evaluate it.
    public let condition: Condition?

    /// Creates a one-parameter scalar definition after validating all semantic references.
    public init(
        identity: FunctionDefinitionIdentity,
        parameters: [FunctionDefinitionParameter],
        output: Expr,
        condition: Condition?,
        in scope: SymbolScope,
        allowedExternalSymbols: Set<DeclarationIdentity> = []
    ) throws {
        guard parameters.count == 1, let parameter = parameters.first else {
            throw FunctionDefinitionError.requiresExactlyOneParameter
        }

        do {
            try scope.validate(.symbol(parameter.symbol), using: .firstStage)
            try scope.validate(output, using: .firstStage)
            if let condition {
                try scope.validate(condition, using: .firstStage)
            }
        } catch {
            throw FunctionDefinitionError.invalidScopeReference
        }

        let allowedIdentity = parameter.symbol.declarationIdentity
        for symbol in try output.symbols(using: .firstStage)
        where symbol.declarationIdentity != allowedIdentity && !allowedExternalSymbols.contains(symbol.declarationIdentity) {
            throw FunctionDefinitionError.unsupportedExternalSymbol(symbol.name)
        }
        if let condition {
            for symbol in try condition.symbols(using: .firstStage)
            where symbol.declarationIdentity != allowedIdentity && !allowedExternalSymbols.contains(symbol.declarationIdentity) {
                throw FunctionDefinitionError.unsupportedExternalSymbol(symbol.name)
            }
        }

        self.identity = identity
        self.parameters = parameters
        self.output = output
        self.condition = condition
    }
}
