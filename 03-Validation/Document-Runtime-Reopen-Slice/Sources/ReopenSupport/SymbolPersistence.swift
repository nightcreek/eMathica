import Foundation
import DocumentModel
import DocumentRuntime
import MathSemantics
import Persistence

/// Stable host-owned location of a scope. These keys are distinct from runtime identity tokens.
public struct PersistedScopeReference: Codable, Hashable, Sendable {
    public let documentKey: String
    public let partitionKey: String
    public let ownerKey: String
    public let scopeKey: String

    public init(documentKey: String, partitionKey: String, ownerKey: String, scopeKey: String) {
        self.documentKey = documentKey
        self.partitionKey = partitionKey
        self.ownerKey = ownerKey
        self.scopeKey = scopeKey
    }

    fileprivate func validate() throws {
        try PersistedStableKey.validate(documentKey)
        try PersistedStableKey.validate(partitionKey)
        try PersistedStableKey.validate(ownerKey)
        try PersistedStableKey.validate(scopeKey)
    }
}

/// Stable local declaration key qualified by its full persisted scope owner.
public struct PersistedDeclarationReference: Codable, Hashable, Sendable {
    public let scope: PersistedScopeReference
    public let key: String

    public init(scope: PersistedScopeReference, key: String) {
        self.scope = scope
        self.key = key
    }

    fileprivate func validate() throws {
        try scope.validate()
        try PersistedStableKey.validate(key)
    }
}

/// The domain owner records keys when declarations are created; names remain display/input text.
public struct PersistedScopeRecord: Codable, Equatable, Sendable {
    public let reference: PersistedScopeReference
    public let declarations: [PersistedDeclarationRecord]

    public init(reference: PersistedScopeReference, declarations: [PersistedDeclarationRecord]) {
        self.reference = reference
        self.declarations = declarations
    }
}

public struct PersistedDeclarationRecord: Codable, Equatable, Sendable {
    public let reference: PersistedDeclarationReference
    public let displayName: String

    public init(reference: PersistedDeclarationReference, displayName: String) {
        self.reference = reference
        self.displayName = displayName
    }
}

/// One restore/install operation's immutable mapping from persisted references to fresh values.
public struct SymbolRestoreContext: Sendable {
    private struct RestoredScope: Sendable {
        let value: SymbolScope
        let declarations: [PersistedDeclarationReference: SymbolDeclaration]
    }

    private let scopes: [PersistedScopeReference: RestoredScope]

    public init(restoring records: [PersistedScopeRecord]) throws {
        var restored: [PersistedScopeReference: RestoredScope] = [:]
        for record in records {
            try record.reference.validate()
            guard restored[record.reference] == nil else {
                throw SymbolPersistenceError.ambiguousScopeReference(record.reference)
            }
            let budget = MathSemanticsResourceBudget.firstStage
            guard UInt(record.declarations.count) <= budget.maximumScopeDeclarationCount else {
                throw SymbolPersistenceError.scopeDeclarationLimitExceeded(
                    maximum: budget.maximumScopeDeclarationCount,
                    observed: UInt(record.declarations.count)
                )
            }

            var scope = SymbolScope()
            var declarations: [PersistedDeclarationReference: SymbolDeclaration] = [:]
            for item in record.declarations {
                try item.reference.validate()
                guard item.reference.scope == record.reference else {
                    throw SymbolPersistenceError.wrongOwner(
                        expected: record.reference,
                        actual: item.reference.scope
                    )
                }
                guard declarations[item.reference] == nil else {
                    throw SymbolPersistenceError.duplicateDeclarationReference(item.reference)
                }
                guard !item.displayName.isEmpty else {
                    throw SymbolPersistenceError.invalidDisplayName
                }
                var scalarCount: UInt = 0
                for _ in item.displayName.unicodeScalars {
                    guard scalarCount < budget.maximumDisplayNameLength else {
                        throw SymbolPersistenceError.displayNameLimitExceeded(
                            maximum: budget.maximumDisplayNameLength,
                            observedAtLeast: budget.maximumDisplayNameLength + 1
                        )
                    }
                    scalarCount += 1
                }

                let added = try scope.addingDeclaration(named: item.displayName)
                scope = added.scope
                declarations[item.reference] = added.declaration
            }
            do { try scope.validate(.pi) }
            catch let error as MathSemanticsValidationError {
                throw SymbolPersistenceError.invalidRestoredScope(error)
            }
            restored[record.reference] = RestoredScope(value: scope, declarations: declarations)
        }
        scopes = restored
    }

    public func scope(for reference: PersistedScopeReference) throws -> SymbolScope {
        guard let value = scopes[reference]?.value else {
            throw SymbolPersistenceError.missingScope(reference)
        }
        return value
    }

    public func declarations(in reference: PersistedScopeReference) throws -> [PersistedDeclarationReference: SymbolDeclaration] {
        guard let value = scopes[reference] else { throw SymbolPersistenceError.missingScope(reference) }
        return value.declarations
    }

    public func symbol(for reference: PersistedDeclarationReference,
                       expectedScope: PersistedScopeReference) throws -> Symbol {
        try reference.validate()
        guard reference.scope == expectedScope else {
            throw SymbolPersistenceError.wrongOwner(expected: expectedScope, actual: reference.scope)
        }
        guard let owner = scopes[expectedScope] else {
            throw SymbolPersistenceError.missingScope(expectedScope)
        }
        guard let declaration = owner.declarations[reference] else {
            throw SymbolPersistenceError.missingDeclaration(reference)
        }
        do {
            return try owner.value.symbol(for: declaration)
        } catch let error as MathSemanticsValidationError {
            throw SymbolPersistenceError.invalidRuntimeDeclaration(error)
        }
    }
}

public enum SymbolPersistenceError: Error, Equatable, Sendable {
    case malformedStableKey(String)
    case invalidDisplayName
    case ambiguousScopeReference(PersistedScopeReference)
    case duplicateDeclarationReference(PersistedDeclarationReference)
    case missingScope(PersistedScopeReference)
    case missingDeclaration(PersistedDeclarationReference)
    case wrongOwner(expected: PersistedScopeReference, actual: PersistedScopeReference)
    case invalidRuntimeDeclaration(MathSemanticsValidationError)
    case missingRuntimeMapping(Symbol)
    case multipleKeysForRuntimeDeclaration(Symbol)
    case multipleRuntimeDeclarationsForReference(PersistedDeclarationReference)
    case malformedPayload
    case invalidRestoredScope(MathSemanticsValidationError)
    case scopeDeclarationLimitExceeded(maximum: UInt, observed: UInt)
    case displayNameLimitExceeded(maximum: UInt, observedAtLeast: UInt)
    case scopeOwnerMismatch(expected: PersistedScopeReference, actual: PersistedScopeReference)
}

private enum PersistedStableKey {
    static func validate(_ value: String) throws {
        let bytes = Array(value.utf8)
        guard (1...128).contains(bytes.count),
              isAlphaNumeric(bytes[0]),
              bytes.dropFirst().allSatisfy({ isAlphaNumeric($0) || $0 == 45 || $0 == 46 || $0 == 95 })
        else {
            throw SymbolPersistenceError.malformedStableKey(value)
        }
    }

    private static func isAlphaNumeric(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
    }
}

private struct SymbolExpressionArchive: Codable, Sendable {
    let scope: PersistedScopeRecord
    let singleX: ExprWire
    let expression: ExprWire
    let sineX: ExprWire
    let repeated: ExprWire
    let sameNameDistinct: ExprWire
    let condition: ConditionWire
}

public struct RestoredSymbolExpressions: Sendable {
    public let scope: SymbolScope
    public let scopeRecord: PersistedScopeRecord
    public let runtimeDeclarations: [PersistedDeclarationReference: SymbolDeclaration]
    public let singleX: Expr
    public let expression: Expr
    public let sineX: Expr
    public let repeated: Expr
    public let sameNameDistinct: Expr
    public let condition: Condition

    fileprivate init(scope: SymbolScope, scopeRecord: PersistedScopeRecord,
                     runtimeDeclarations: [PersistedDeclarationReference: SymbolDeclaration],
                     singleX: Expr, expression: Expr, sineX: Expr, repeated: Expr,
                     sameNameDistinct: Expr, condition: Condition) {
        self.scope = scope
        self.scopeRecord = scopeRecord
        self.runtimeDeclarations = runtimeDeclarations
        self.singleX = singleX
        self.expression = expression
        self.sineX = sineX
        self.repeated = repeated
        self.sameNameDistinct = sameNameDistinct
        self.condition = condition
    }
}

public struct PlaneSymbolFixture: Sendable {
    public static let persistedScopeReference = PersistedScopeReference(
        documentKey: "persisted-document-alpha",
        partitionKey: "plane-expression",
        ownerKey: "plane-definition-main",
        scopeKey: "expression-input-scope"
    )

    public let scope: SymbolScope
    public let scopeRecord: PersistedScopeRecord
    public let runtimeDeclarations: [PersistedDeclarationReference: SymbolDeclaration]
    public let singleX: Expr
    public let expression: Expr
    public let sineX: Expr
    public let repeated: Expr
    public let sameNameDistinct: Expr
    public let condition: Condition

    public static func make() throws -> PlaneSymbolFixture {
        let reference = persistedScopeReference
        let xLeft = PersistedDeclarationReference(scope: reference, key: "decl-x-left")
        let xRight = PersistedDeclarationReference(scope: reference, key: "decl-x-right")
        let aReference = PersistedDeclarationReference(scope: reference, key: "decl-a")
        let record = PersistedScopeRecord(reference: reference, declarations: [
            PersistedDeclarationRecord(reference: xLeft, displayName: "x"),
            PersistedDeclarationRecord(reference: xRight, displayName: "x"),
            PersistedDeclarationRecord(reference: aReference, displayName: "a"),
        ])

        var scope = SymbolScope()
        let first = try scope.addingDeclaration(named: "x")
        scope = first.scope
        let second = try scope.addingDeclaration(named: "x")
        scope = second.scope
        let third = try scope.addingDeclaration(named: "a")
        scope = third.scope

        let declarations = [xLeft: first.declaration, xRight: second.declaration, aReference: third.declaration]
        let x1 = try scope.symbol(for: first.declaration)
        let x2 = try scope.symbol(for: second.declaration)
        let a = try scope.symbol(for: third.declaration)
        let zero = Expr.number(try ExactNumber(numerator: 0))
        return PlaneSymbolFixture(
            scope: scope,
            scopeRecord: record,
            runtimeDeclarations: declarations,
            singleX: .symbol(x1),
            expression: .binary(.add,
                                .binary(.multiply, .symbol(a), .symbol(x1)),
                                .sine(.symbol(x1))),
            sineX: .sine(.symbol(x1)),
            repeated: .binary(.add, .symbol(x1), .symbol(x1)),
            sameNameDistinct: .binary(.add, .symbol(x1), .symbol(x2)),
            condition: .comparison(.greaterThan, .symbol(x1), zero)
        )
    }

    public func payload() throws -> PartitionPayload {
        try PlaneSymbolPersistence.encode(
            scopeRecord: scopeRecord,
            runtimeScope: scope,
            declarations: runtimeDeclarations,
            singleX: singleX,
            expression: expression,
            sineX: sineX,
            repeated: repeated,
            sameNameDistinct: sameNameDistinct,
            condition: condition
        )
    }
}

public struct SymbolReopenProof: Codable, Equatable, Sendable {
    public let expressionBoundToExpectedDeclarations: Bool
    public let singleXBoundToRestoredDeclaration: Bool
    public let sineXBoundToRestoredDeclaration: Bool
    public let repeatedXUsesSameRuntimeDeclaration: Bool
    public let sameNameDeclarationsRemainDifferent: Bool
    public let lookupStillReportsAmbiguousXAndUniqueA: Bool
    public let conditionReferenceRestored: Bool
    public let restoredScopeBasisIsRuntimeOnly: Bool

    public static func inspect(_ value: RestoredSymbolExpressions) throws -> SymbolReopenProof {
        let comparisonRestore = try SymbolRestoreContext(restoring: [value.scopeRecord])
        let comparisonScope = try comparisonRestore.scope(for: value.scopeRecord.reference)
        let expressionSymbols = try value.expression.symbols()
        let singleSymbols = try value.singleX.symbols()
        let sineSymbols = try value.sineX.symbols()
        let repeatedSymbols = try value.repeated.symbols()
        let distinctSymbols = try value.sameNameDistinct.symbols()
        let conditionSymbols = try value.condition.symbols()
        guard expressionSymbols.count == 3, singleSymbols.count == 1, sineSymbols.count == 1,
              repeatedSymbols.count == 2,
              distinctSymbols.count == 2, conditionSymbols.count == 1 else {
            throw SymbolPersistenceError.malformedPayload
        }
        let lookup = value.scope.lookup(named: "x")
        let ambiguous: Bool
        if case .ambiguous(let matches) = lookup { ambiguous = matches.count == 2 } else { ambiguous = false }
        let uniqueA: Bool
        if case .unique(let a) = value.scope.lookup(named: "a") { uniqueA = a.name == "a" } else { uniqueA = false }
        try value.scope.validate(value.expression)
        try value.scope.validate(value.singleX)
        try value.scope.validate(value.sineX)
        try value.scope.validate(value.repeated)
        try value.scope.validate(value.sameNameDistinct)
        try value.scope.validate(value.condition)
        return SymbolReopenProof(
            expressionBoundToExpectedDeclarations: expressionSymbols[0].name == "a"
                && expressionSymbols[1].name == "x"
                && expressionSymbols[2] == expressionSymbols[1],
            singleXBoundToRestoredDeclaration: singleSymbols[0] == repeatedSymbols[0],
            sineXBoundToRestoredDeclaration: sineSymbols[0] == repeatedSymbols[0],
            repeatedXUsesSameRuntimeDeclaration: repeatedSymbols[0] == repeatedSymbols[1],
            sameNameDeclarationsRemainDifferent: distinctSymbols[0].name == distinctSymbols[1].name
                && distinctSymbols[0] != distinctSymbols[1],
            lookupStillReportsAmbiguousXAndUniqueA: ambiguous && uniqueA,
            conditionReferenceRestored: conditionSymbols[0] == repeatedSymbols[0],
            restoredScopeBasisIsRuntimeOnly: value.scope.basis != comparisonScope.basis
        )
    }
}

private indirect enum ExprWire: Codable, Sendable {
    case number(Int64, Int64)
    case pi
    case symbol(PersistedDeclarationReference)
    case unary(String, ExprWire)
    case binary(String, ExprWire, ExprWire)
    case sine(ExprWire)
    case cosine(ExprWire)

    init(_ value: Expr, references: [Symbol: PersistedDeclarationReference]) throws {
        switch value {
        case .number(let number): self = .number(number.numerator, number.denominator)
        case .pi: self = .pi
        case .symbol(let symbol):
            guard let reference = references[symbol] else {
                throw SymbolPersistenceError.missingRuntimeMapping(symbol)
            }
            self = .symbol(reference)
        case .unary(let operation, let operand):
            let tag: String
            switch operation {
            case .positive: tag = "positive"
            case .negate: tag = "negate"
            case .squareRoot: tag = "squareRoot"
            }
            self = .unary(tag, try ExprWire(operand, references: references))
        case .binary(let operation, let lhs, let rhs):
            let tag: String
            switch operation {
            case .add: tag = "add"
            case .subtract: tag = "subtract"
            case .multiply: tag = "multiply"
            case .divide: tag = "divide"
            case .power: tag = "power"
            }
            self = .binary(tag, try ExprWire(lhs, references: references),
                           try ExprWire(rhs, references: references))
        case .sine(let operand): self = .sine(try ExprWire(operand, references: references))
        case .cosine(let operand): self = .cosine(try ExprWire(operand, references: references))
        }
    }

    func value(using context: SymbolRestoreContext,
               expectedScope: PersistedScopeReference) throws -> Expr {
        switch self {
        case .number(let numerator, let denominator):
            return .number(try ExactNumber(numerator: numerator, denominator: denominator))
        case .pi: return .pi
        case .symbol(let reference):
            return .symbol(try context.symbol(for: reference, expectedScope: expectedScope))
        case .unary(let tag, let operand):
            let operation: UnaryOperation
            switch tag {
            case "positive": operation = .positive
            case "negate": operation = .negate
            case "squareRoot": operation = .squareRoot
            default: throw SymbolPersistenceError.malformedPayload
            }
            return .unary(operation, try operand.value(using: context, expectedScope: expectedScope))
        case .binary(let tag, let lhs, let rhs):
            let operation: BinaryOperation
            switch tag {
            case "add": operation = .add
            case "subtract": operation = .subtract
            case "multiply": operation = .multiply
            case "divide": operation = .divide
            case "power": operation = .power
            default: throw SymbolPersistenceError.malformedPayload
            }
            return .binary(operation,
                           try lhs.value(using: context, expectedScope: expectedScope),
                           try rhs.value(using: context, expectedScope: expectedScope))
        case .sine(let operand):
            return .sine(try operand.value(using: context, expectedScope: expectedScope))
        case .cosine(let operand):
            return .cosine(try operand.value(using: context, expectedScope: expectedScope))
        }
    }
}

private indirect enum ConditionWire: Codable, Sendable {
    case comparison(String, ExprWire, ExprWire)
    case allOf([ConditionWire])
    case isDefined(ExprWire)

    init(_ value: Condition, references: [Symbol: PersistedDeclarationReference]) throws {
        switch value {
        case .comparison(let relation, let lhs, let rhs):
            let tag: String
            switch relation {
            case .equal: tag = "equal"
            case .notEqual: tag = "notEqual"
            case .lessThan: tag = "lessThan"
            case .lessThanOrEqual: tag = "lessThanOrEqual"
            case .greaterThan: tag = "greaterThan"
            case .greaterThanOrEqual: tag = "greaterThanOrEqual"
            }
            self = .comparison(tag, try ExprWire(lhs, references: references),
                               try ExprWire(rhs, references: references))
        case .allOf(let values):
            self = .allOf(try values.map { try ConditionWire($0, references: references) })
        case .isDefined(let expression):
            self = .isDefined(try ExprWire(expression, references: references))
        }
    }

    func value(using context: SymbolRestoreContext,
               expectedScope: PersistedScopeReference) throws -> Condition {
        switch self {
        case .comparison(let tag, let lhs, let rhs):
            let relation: ComparisonRelation
            switch tag {
            case "equal": relation = .equal
            case "notEqual": relation = .notEqual
            case "lessThan": relation = .lessThan
            case "lessThanOrEqual": relation = .lessThanOrEqual
            case "greaterThan": relation = .greaterThan
            case "greaterThanOrEqual": relation = .greaterThanOrEqual
            default: throw SymbolPersistenceError.malformedPayload
            }
            return .comparison(relation,
                               try lhs.value(using: context, expectedScope: expectedScope),
                               try rhs.value(using: context, expectedScope: expectedScope))
        case .allOf(let values):
            return .allOf(try values.map { try $0.value(using: context, expectedScope: expectedScope) })
        case .isDefined(let expression):
            return .isDefined(try expression.value(using: context, expectedScope: expectedScope))
        }
    }
}

/// Plane domain codec used only by the persistence integration slice.
public enum PlaneSymbolPersistence {
    private static let codec = PersistenceCodec<SymbolExpressionArchive>(
        identifier: "plane-expression-with-scope",
        contentType: "validation.plane-semantic-scope",
        version: 0,
        encode: { value in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return Array(try encoder.encode(value))
        },
        decode: { bytes in
            do { return try JSONDecoder().decode(SymbolExpressionArchive.self, from: Data(bytes)) }
            catch { throw SymbolPersistenceError.malformedPayload }
        }
    )

    /// Encodes typed values using the host's explicit persisted declaration mapping.
    /// The stable keys are carried by the domain payload; runtime token values are never encoded.
    public static func encode(
        scopeRecord: PersistedScopeRecord,
        runtimeScope: SymbolScope,
        declarations: [PersistedDeclarationReference: SymbolDeclaration],
        singleX: Expr,
        expression: Expr,
        sineX: Expr,
        repeated: Expr,
        sameNameDistinct: Expr,
        condition: Condition
    ) throws -> PartitionPayload {
        try scopeRecord.reference.validate()
        var referencesBySymbol: [Symbol: PersistedDeclarationReference] = [:]
        var runtimeSymbolsByReference: [PersistedDeclarationReference: Symbol] = [:]
        for (reference, declaration) in declarations {
            try reference.validate()
            guard reference.scope == scopeRecord.reference else {
                throw SymbolPersistenceError.wrongOwner(expected: scopeRecord.reference, actual: reference.scope)
            }
            guard scopeRecord.declarations.contains(where: { $0.reference == reference }) else {
                throw SymbolPersistenceError.missingDeclaration(reference)
            }
            let symbol = try runtimeScope.symbol(for: declaration)
            guard referencesBySymbol[symbol] == nil else {
                throw SymbolPersistenceError.multipleKeysForRuntimeDeclaration(symbol)
            }
            if let prior = runtimeSymbolsByReference[reference], prior != symbol {
                throw SymbolPersistenceError.multipleRuntimeDeclarationsForReference(reference)
            }
            referencesBySymbol[symbol] = reference
            runtimeSymbolsByReference[reference] = symbol
        }

        try runtimeScope.validate(expression)
        try runtimeScope.validate(singleX)
        try runtimeScope.validate(sineX)
        try runtimeScope.validate(repeated)
        try runtimeScope.validate(sameNameDistinct)
        try runtimeScope.validate(condition)
        let archive = SymbolExpressionArchive(
            scope: scopeRecord,
            singleX: try ExprWire(singleX, references: referencesBySymbol),
            expression: try ExprWire(expression, references: referencesBySymbol),
            sineX: try ExprWire(sineX, references: referencesBySymbol),
            repeated: try ExprWire(repeated, references: referencesBySymbol),
            sameNameDistinct: try ExprWire(sameNameDistinct, references: referencesBySymbol),
            condition: try ConditionWire(condition, references: referencesBySymbol)
        )
        return try codec.encode(archive)
    }

    /// Decodes bytes, restores fresh runtime scope/declaration tokens, and binds every Expr/Condition reference.
    public static func decode(_ payload: PartitionPayload,
                              expectedScope: PersistedScopeReference) throws -> RestoredSymbolExpressions {
        let archive = try codec.decode(payload)
        guard archive.scope.reference == expectedScope else {
            throw SymbolPersistenceError.scopeOwnerMismatch(expected: expectedScope,
                                                            actual: archive.scope.reference)
        }
        let context = try SymbolRestoreContext(restoring: [archive.scope])
        let scope = try context.scope(for: archive.scope.reference)
        let restored = RestoredSymbolExpressions(
            scope: scope,
            scopeRecord: archive.scope,
            runtimeDeclarations: try context.declarations(in: archive.scope.reference),
            singleX: try archive.singleX.value(using: context, expectedScope: archive.scope.reference),
            expression: try archive.expression.value(using: context, expectedScope: archive.scope.reference),
            sineX: try archive.sineX.value(using: context, expectedScope: archive.scope.reference),
            repeated: try archive.repeated.value(using: context, expectedScope: archive.scope.reference),
            sameNameDistinct: try archive.sameNameDistinct.value(using: context, expectedScope: archive.scope.reference),
            condition: try archive.condition.value(using: context, expectedScope: archive.scope.reference)
        )
        try scope.validate(restored.expression)
        try scope.validate(restored.singleX)
        try scope.validate(restored.sineX)
        try scope.validate(restored.repeated)
        try scope.validate(restored.sameNameDistinct)
        try scope.validate(restored.condition)
        return restored
    }
}
