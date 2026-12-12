import Foundation

/// Opaque identity for one in-memory mathematical scope.
///
/// This value is not a document identifier and has no persistence guarantee.
public struct ScopeIdentity: Hashable, Sendable {
    private let rawValue: UUID

    fileprivate init() {
        rawValue = UUID()
    }
}

/// Opaque identity for one declaration within a mathematical scope.
///
/// Copies of a declaration keep this identity. It is not a database key.
public struct DeclarationIdentity: Hashable, Sendable {
    private let rawValue: UUID

    fileprivate init() {
        rawValue = UUID()
    }
}

/// Revision identity for the immutable contents of a symbol scope.
public struct ScopeBasis: Hashable, Sendable {
    /// The scope whose declaration set this revision identifies.
    public let scopeIdentity: ScopeIdentity
    private let revision: UUID

    fileprivate init(scopeIdentity: ScopeIdentity) {
        self.scopeIdentity = scopeIdentity
        revision = UUID()
    }
}

/// A declaration's identity and the spelling used to refer to it.
public struct SymbolDeclaration: Hashable, Sendable {
    /// The declaration's opaque value identity.
    public let identity: DeclarationIdentity

    /// The scope that owns this declaration.
    public let scopeIdentity: ScopeIdentity

    /// The spelling used for display and input lookup.
    public let name: String

    fileprivate init(identity: DeclarationIdentity, scopeIdentity: ScopeIdentity, name: String) {
        self.identity = identity
        self.scopeIdentity = scopeIdentity
        self.name = name
    }

    public static func == (lhs: SymbolDeclaration, rhs: SymbolDeclaration) -> Bool {
        lhs.identity == rhs.identity && lhs.scopeIdentity == rhs.scopeIdentity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(scopeIdentity)
        hasher.combine(identity)
    }
}

/// A resolved reference to one declared symbol.
///
/// Equality and hashing use declaration and scope identity; `name` is display/input text only.
public struct Symbol: Hashable, Sendable {
    /// The identity of the declaration this reference resolves to.
    public let declarationIdentity: DeclarationIdentity

    /// The scope that owns the referenced declaration.
    public let scopeIdentity: ScopeIdentity

    /// The spelling retained for display; it does not participate in equality.
    public let name: String

    init(declaration: SymbolDeclaration) {
        declarationIdentity = declaration.identity
        scopeIdentity = declaration.scopeIdentity
        name = declaration.name
    }

    public static func == (lhs: Symbol, rhs: Symbol) -> Bool {
        lhs.declarationIdentity == rhs.declarationIdentity &&
            lhs.scopeIdentity == rhs.scopeIdentity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(scopeIdentity)
        hasher.combine(declarationIdentity)
    }
}

/// The result of looking up a spelling in one scope.
public enum SymbolLookup: Hashable, Sendable {
    case unresolved
    case unique(Symbol)
    case ambiguous([SymbolDeclaration])
}

/// An immutable, flat collection of symbol declarations for one interpretation request.
///
/// Adding a declaration returns a new scope revision while preserving this scope's identity.
public struct SymbolScope: Hashable, Sendable {
    /// The identity shared by all immutable revisions of this scope.
    public let identity: ScopeIdentity

    /// The identity of this exact immutable declaration-set revision.
    public let basis: ScopeBasis
    private let declarations: [SymbolDeclaration]

    /// Creates a new empty scope with a fresh scope identity and basis.
    public init() {
        identity = ScopeIdentity()
        basis = ScopeBasis(scopeIdentity: identity)
        declarations = []
    }

    private init(
        identity: ScopeIdentity,
        basis: ScopeBasis,
        declarations: [SymbolDeclaration]
    ) {
        self.identity = identity
        self.basis = basis
        self.declarations = declarations
    }

    /// Returns a new scope revision containing a declaration with the given spelling.
    ///
    /// Duplicate spellings are retained and later resolve as `.ambiguous`.
    public func addingDeclaration(
        named name: String
    ) throws -> (scope: SymbolScope, declaration: SymbolDeclaration) {
        guard !name.isEmpty else {
            throw MathSemanticsConstructionError.invalidSymbolName
        }

        let declaration = SymbolDeclaration(
            identity: DeclarationIdentity(),
            scopeIdentity: identity,
            name: name
        )
        let nextScope = SymbolScope(
            identity: identity,
            basis: ScopeBasis(scopeIdentity: identity),
            declarations: declarations + [declaration]
        )
        return (nextScope, declaration)
    }

    /// Looks up every declaration with the given spelling without selecting an ambiguous match.
    public func lookup(named name: String) -> SymbolLookup {
        let matches = declarations.filter { $0.name == name }
        switch matches.count {
        case 0:
            return .unresolved
        case 1:
            return .unique(Symbol(declaration: matches[0]))
        default:
            return .ambiguous(matches)
        }
    }

    /// Creates a resolved symbol reference for a declaration handle owned by this scope.
    ///
    /// This is useful when a caller restores declarations by stable external references and
    /// must preserve distinct declarations that share the same display name. The handle is
    /// checked against this immutable scope before a reference is returned.
    ///
    /// - Parameter declaration: A declaration previously obtained from a scope value.
    /// - Returns: A symbol bound to that exact declaration identity.
    /// - Throws: `MathSemanticsValidationError.invalidReference` when the declaration belongs
    ///   to another scope or is absent from this scope revision, or a resource-limit error.
    /// - Complexity: O(number of declarations in this scope).
    public func symbol(for declaration: SymbolDeclaration) throws -> Symbol {
        let identities = try validatedDeclarationIdentities(using: .firstStage)
        try validateReference(
            scopeIdentity: declaration.scopeIdentity,
            declarationIdentity: declaration.identity,
            declarationIdentities: identities
        )
        return Symbol(declaration: declaration)
    }

    /// Checks that every expression symbol belongs to this scope and that the tree fits `budget`.
    public func validate(
        _ expression: Expr,
        using budget: MathSemanticsResourceBudget = .firstStage
    ) throws {
        let identities = try validatedDeclarationIdentities(using: budget)
        do {
            try MathSemanticsTraversal.forEachSymbol(in: expression, using: budget) { symbol in
                try validateReference(
                    scopeIdentity: symbol.scopeIdentity,
                    declarationIdentity: symbol.declarationIdentity,
                    declarationIdentities: identities
                )
            }
        } catch let error as MathSemanticsValidationError {
            throw error
        } catch let error as MathSemanticsResourceLimitExceeded {
            throw MathSemanticsValidationError.resourceLimitExceeded(error)
        }
    }

    /// Checks that every condition symbol belongs to this scope and that the tree fits `budget`.
    public func validate(
        _ condition: Condition,
        using budget: MathSemanticsResourceBudget = .firstStage
    ) throws {
        let identities = try validatedDeclarationIdentities(using: budget)
        do {
            try MathSemanticsTraversal.forEachSymbol(in: condition, using: budget) { symbol in
                try validateReference(
                    scopeIdentity: symbol.scopeIdentity,
                    declarationIdentity: symbol.declarationIdentity,
                    declarationIdentities: identities
                )
            }
        } catch let error as MathSemanticsValidationError {
            throw error
        } catch let error as MathSemanticsResourceLimitExceeded {
            throw MathSemanticsValidationError.resourceLimitExceeded(error)
        }
    }

    private func validatedDeclarationIdentities(
        using budget: MathSemanticsResourceBudget
    ) throws -> Set<DeclarationIdentity> {
        guard UInt(declarations.count) <= budget.maximumScopeDeclarationCount else {
            throw MathSemanticsValidationError.resourceLimitExceeded(
                MathSemanticsResourceLimitExceeded(
                    limit: .scopeDeclarationCount,
                    maximum: budget.maximumScopeDeclarationCount,
                    observedAtLeast: UInt(declarations.count)
                )
            )
        }

        for declaration in declarations {
            do {
                try MathSemanticsResourceCheck.checkLength(
                    of: declaration.name,
                    maximum: budget.maximumDisplayNameLength,
                    limit: .displayNameLength
                )
            } catch let error as MathSemanticsResourceLimitExceeded {
                throw MathSemanticsValidationError.resourceLimitExceeded(error)
            }
        }
        return Set(declarations.map(\.identity))
    }

    func validateReference(
        scopeIdentity referenceScopeIdentity: ScopeIdentity,
        declarationIdentity: DeclarationIdentity,
        declarationIdentities: Set<DeclarationIdentity>
    ) throws {
        guard referenceScopeIdentity == identity else {
            throw MathSemanticsValidationError.invalidReference(
                MathSemanticsInvalidReference(
                    reason: .foreignScope,
                    targetScopeIdentity: identity,
                    referenceScopeIdentity: referenceScopeIdentity,
                    declarationIdentity: declarationIdentity
                )
            )
        }
        guard declarationIdentities.contains(declarationIdentity) else {
            throw MathSemanticsValidationError.invalidReference(
                MathSemanticsInvalidReference(
                    reason: .missingDeclaration,
                    targetScopeIdentity: identity,
                    referenceScopeIdentity: referenceScopeIdentity,
                    declarationIdentity: declarationIdentity
                )
            )
        }
    }
}

/// The reason a resolved symbol reference is invalid for a validation scope.
public enum MathSemanticsInvalidReferenceReason: Hashable, Sendable {
    case foreignScope
    case missingDeclaration
}

/// Identifies a symbol reference that does not belong to the validation scope.
public struct MathSemanticsInvalidReference: Hashable, Sendable {
    public let reason: MathSemanticsInvalidReferenceReason
    public let targetScopeIdentity: ScopeIdentity
    public let referenceScopeIdentity: ScopeIdentity
    public let declarationIdentity: DeclarationIdentity

    init(
        reason: MathSemanticsInvalidReferenceReason,
        targetScopeIdentity: ScopeIdentity,
        referenceScopeIdentity: ScopeIdentity,
        declarationIdentity: DeclarationIdentity
    ) {
        self.reason = reason
        self.targetScopeIdentity = targetScopeIdentity
        self.referenceScopeIdentity = referenceScopeIdentity
        self.declarationIdentity = declarationIdentity
    }
}

/// Structural validation failures. Validation never evaluates or rewrites mathematical values.
public enum MathSemanticsValidationError: Error, Equatable, Sendable {
    case invalidReference(MathSemanticsInvalidReference)
    case resourceLimitExceeded(MathSemanticsResourceLimitExceeded)
}
