import Foundation

/// Identifies one immutable Formula snapshot. A basis is local to Formula and is not a document revision.
public struct FormulaBasis: Hashable, Sendable {
    fileprivate let token: UUID

    fileprivate init() {
        token = UUID()
    }
}

/// The supported, immutable written-form nodes in the first Formula slice.
public indirect enum FormulaNode: Hashable, Sendable, Codable {
    case symbol(String)
    /// Legacy opaque spelling retained for historical authored values. New keyboard actions use
    /// `typedOperation` or a structured template instead.
    case operation(String)
    case typedOperation(FormulaOperator)
    case number(String)
    /// Explicit exact-constant notation. A symbol spelled "pi" remains a separate case.
    case pi
    /// Explicit built-in application notation; this is not inferred from a symbol/operator spelling.
    case sine(argument: [FormulaNode])
    case cosine(argument: [FormulaNode])
    /// Explicit condition notation, separate from ordinary expression nodes.
    case condition(FormulaConditionNode)
    case fraction(numerator: [FormulaNode], denominator: [FormulaNode])
    case squareRoot(radicand: [FormulaNode])
    case group(delimiter: FormulaGroupDelimiter, content: [FormulaNode])
    case superscript(base: [FormulaNode], script: [FormulaNode])
    case subscripted(base: [FormulaNode], script: [FormulaNode])
    /// Unified script container supporting attached subscript and/or superscript branches on one base.
    case scripts(base: [FormulaNode], subscriptScript: [FormulaNode]?, superscriptScript: [FormulaNode]?)
    case slot(role: FormulaSlotRole, content: [FormulaNode])
    case template(FormulaTemplate)
    case incomplete
}

/// A closed set of visible mathematical operators. These are notation atoms, not CAS capabilities.
public enum FormulaOperator: String, Hashable, Sendable, Codable {
    case add, subtract, multiply, divide, decimalPoint, dot, approximatelyEqual, equivalent
    case equal, notEqual, lessThan, lessThanOrEqual, greaterThan, greaterThanOrEqual
    case proportional, plusMinus, minusPlus, composition, factorial, modulo, tensorProduct
    case cartesianProduct, gradient, infinity, perpendicular, parallel, angle, degree
    case membership, notMembership, contains, subset, strictSubset, notSubset, superset
    case strictSuperset, notSuperset, union, intersection, setDifference, logicalNot, logicalAnd
    case logicalOr, implies, iff, therefore, because, turnstile, models, muchLess, muchGreater

    public var comparison: FormulaComparisonOperator? {
        switch self {
        case .equal: .equal; case .notEqual: .notEqual
        case .lessThan: .lessThan; case .lessThanOrEqual: .lessThanOrEqual
        case .greaterThan: .greaterThan; case .greaterThanOrEqual: .greaterThanOrEqual
        default: nil
        }
    }

    public var glyph: String {
        switch self {
        case .add: "+"; case .subtract: "−"; case .multiply: "×"; case .divide: "/"
        case .equal: "="; case .notEqual: "≠"; case .lessThan: "<"; case .lessThanOrEqual: "≤"
        case .greaterThan: ">"; case .greaterThanOrEqual: "≥"
        case .decimalPoint: "."; case .dot: "·"; case .approximatelyEqual: "≈"; case .equivalent: "≡"
        case .proportional: "∝"; case .plusMinus: "±"; case .minusPlus: "∓"; case .composition: "∘"
        case .factorial: "!"; case .modulo: "mod"; case .tensorProduct: "⊗"; case .cartesianProduct: "×"
        case .gradient: "∇"; case .infinity: "∞"; case .perpendicular: "⊥"
        case .parallel: "∥"; case .angle: "∠"; case .degree: "°"; case .membership: "∈"
        case .notMembership: "∉"; case .contains: "∋"; case .subset: "⊆"; case .strictSubset: "⊂"
        case .notSubset: "⊈"; case .superset: "⊇"; case .strictSuperset: "⊃"; case .notSuperset: "⊉"
        case .union: "∪"; case .intersection: "∩"; case .setDifference: "∖"; case .logicalNot: "¬"
        case .logicalAnd: "∧"; case .logicalOr: "∨"; case .implies: "⇒"; case .iff: "⇔"
        case .therefore: "∴"; case .because: "∵"; case .turnstile: "⊢"; case .models: "⊨"
        case .muchLess: "≪"; case .muchGreater: "≫"
        }
    }
}

public enum FormulaFunction: String, Hashable, Sendable, Codable {
    case sine, cosine, tangent, naturalLog, logarithm, exponential
    case arcsine, arccosine, arctangent, hyperbolicSine, hyperbolicCosine, hyperbolicTangent
    case absoluteValue, floor, ceiling, sign, minimum, maximum

    public var name: String {
        switch self {
        case .sine: "sin"; case .cosine: "cos"; case .tangent: "tan"; case .naturalLog: "ln"
        case .logarithm: "log"; case .exponential: "exp"; case .arcsine: "arcsin"; case .arccosine: "arccos"
        case .arctangent: "arctan"; case .hyperbolicSine: "sinh"; case .hyperbolicCosine: "cosh"
        case .hyperbolicTangent: "tanh"; case .absoluteValue: "abs"; case .floor: "floor"
        case .ceiling: "ceil"; case .sign: "sgn"; case .minimum: "min"; case .maximum: "max"
        }
    }
}

public enum FormulaQuantifier: String, Hashable, Sendable, Codable {
    case universal, existential, uniqueExistential, notExists

    public var glyph: String {
        switch self {
        case .universal: "∀"
        case .existential: "∃"
        case .uniqueExistential: "∃!"
        case .notExists: "∄"
        }
    }
}

/// A structural slot identity inside a notation template. Indexed identities preserve row/case order.
public enum FormulaTemplateBranch: Hashable, Sendable, Codable {
    case argument
    case rootIndex
    case radicand
    case upper, lower
    case base, predicate, value
    case matrixCell(row: Int, column: Int)
    case caseValue(Int), caseCondition(Int)
    case component(Int)
    case variable, body, approach
    case lowerBound, upperBound
    case exponent, subscriptIndex
}

public struct FormulaTemplateBranchContent: Hashable, Sendable, Codable {
    public let branch: FormulaTemplateBranch
    public let content: [FormulaNode]

    public init(_ branch: FormulaTemplateBranch, content: [FormulaNode] = []) {
        self.branch = branch
        self.content = content
    }
}

/// Structural notation families represented by the keyboard. They do not imply evaluator support.
public enum FormulaTemplateKind: Hashable, Sendable, Codable {
    case application(FormulaFunction)
    case logarithmWithBase
    case indexedRoot
    case cubeRoot
    case binomial
    case matrix(rows: Int, columns: Int, determinant: Bool)
    case parenthesizedMatrix(rows: Int, columns: Int)
    case piecewise(caseCount: Int)
    case quantifier(FormulaQuantifier)
    case parametric(dimensions: Int)
    case vector
    case overline
    case setBuilder
    case powerSet
    case integral(IntegralForm)
    case summation(bounded: Bool)
    case product(bounded: Bool)
    case limit
    case derivative(order: Int, partial: Bool)
    case gradientApplication
    case power(PowerForm)

    public enum IntegralForm: String, Hashable, Sendable, Codable { case simple, bounded, double, triple, contour }
    public enum PowerForm: String, Hashable, Sendable, Codable { case square, cube, reciprocal, general }

    /// Canonical editable branch order, used for positions, serialization validation and navigation.
    public var branchOrder: [FormulaTemplateBranch] {
        switch self {
        case .application(let function):
            return function == .minimum || function == .maximum ? [.component(0), .component(1)] : [.argument]
        case .logarithmWithBase: return [.lower, .argument]
        case .indexedRoot: return [.rootIndex, .radicand]
        case .cubeRoot: return [.radicand]
        case .binomial: return [.upper, .lower]
        case .matrix(let rows, let columns, _):
            guard rows > 0, columns > 0, rows <= 16, columns <= 16 else { return [] }
            return (0..<rows).flatMap { row in (0..<columns).map { .matrixCell(row: row, column: $0) } }
        case .parenthesizedMatrix(let rows, let columns):
            guard rows > 0, columns > 0, rows <= 16, columns <= 16 else { return [] }
            return (0..<rows).flatMap { row in (0..<columns).map { .matrixCell(row: row, column: $0) } }
        case .piecewise(let count):
            guard (1...16).contains(count) else { return [] }
            return (0..<count).flatMap { [.caseValue($0), .caseCondition($0)] }
        case .quantifier: return [.variable, .body]
        case .parametric(let dimensions):
            guard (2...3).contains(dimensions) else { return [] }
            return (0..<dimensions).map(FormulaTemplateBranch.component)
        case .vector, .overline: return [.value]
        case .setBuilder: return [.variable, .predicate]
        case .powerSet: return [.base]
        case .integral(let form):
            switch form {
            case .simple, .double, .triple, .contour: return [.body, .variable]
            case .bounded: return [.lowerBound, .upperBound, .body, .variable]
            }
        case .summation(let bounded), .product(let bounded):
            return bounded ? [.lowerBound, .upperBound, .body, .variable] : [.body, .variable]
        case .limit: return [.variable, .approach, .body]
        case .derivative(let order, _): return order == 1 ? [.variable, .body] : [.exponent, .variable, .body]
        case .gradientApplication: return [.body]
        case .power(let form): return form == .general ? [.base, .exponent] : [.base]
        }
    }

    public func initialBranches() -> [FormulaTemplateBranchContent] {
        branchOrder.map { FormulaTemplateBranchContent($0, content: [.incomplete]) }
    }
}

public struct FormulaTemplate: Hashable, Sendable, Codable {
    public let kind: FormulaTemplateKind
    public let branches: [FormulaTemplateBranchContent]

    public init(kind: FormulaTemplateKind, branches: [FormulaTemplateBranchContent]? = nil) throws {
        let supplied = branches ?? kind.initialBranches()
        guard !kind.branchOrder.isEmpty,
              supplied.map(\.branch) == kind.branchOrder else {
            throw FormulaError.invalidNotation("Template branches do not match the template kind")
        }
        self.kind = kind
        self.branches = supplied
    }

    private enum CodingKeys: String, CodingKey { case kind, branches }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(kind: container.decode(FormulaTemplateKind.self, forKey: .kind),
                      branches: container.decode([FormulaTemplateBranchContent].self, forKey: .branches))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(branches, forKey: .branches)
    }

    public func content(for branch: FormulaTemplateBranch) -> [FormulaNode]? {
        branches.first(where: { $0.branch == branch })?.content
    }
}

public enum FormulaComparisonOperator: Hashable, Sendable, Codable {
    public var notationOperator: FormulaOperator {
        switch self {
        case .equal: .equal; case .notEqual: .notEqual
        case .lessThan: .lessThan; case .lessThanOrEqual: .lessThanOrEqual
        case .greaterThan: .greaterThan; case .greaterThanOrEqual: .greaterThanOrEqual
        }
    }

    case equal
    case notEqual
    case lessThan
    case lessThanOrEqual
    case greaterThan
    case greaterThanOrEqual
}

public indirect enum FormulaConditionNode: Hashable, Sendable, Codable {
    case comparison(FormulaComparisonOperator, lhs: [FormulaNode], rhs: [FormulaNode])
    /// Children must each be an explicit `.condition` FormulaNode; order and duplicates are retained.
    case allOf([FormulaNode])
    case isDefined([FormulaNode])
}

public enum FormulaGroupDelimiter: String, Hashable, Sendable, Codable {
    case parentheses
    case brackets
    case braces
}

public enum FormulaSlotRole: String, Hashable, Sendable, Codable {
    case generic
    case numerator
    case denominator
    case radicand
    case superscript
    case subscriptIndex
}

/// A typed step through a Formula branch. Sequence items use local indices, not persistent node IDs.
public enum FormulaPathComponent: Hashable, Sendable {
    case item(Int)
    case numerator
    case denominator
    case radicand
    case groupContent
    case scriptBase
    case superscriptContent
    case subscriptContent
    case slotContent
    case sineArgument
    case cosineArgument
    case conditionLeft
    case conditionRight
    case conditionItems
    case conditionExpression
    case templateBranch(FormulaTemplateBranch)
}

public enum FormulaPositionLocation: Hashable, Sendable {
    case sequenceGap(Int)
    /// Interior offset measured in Unicode scalar boundaries in the raw number lexeme.
    /// Number edges are represented by their containing sequence gaps.
    case leafOffset(Int)
}

public struct FormulaAddress: Hashable, Sendable {
    public let path: [FormulaPathComponent]
    public let location: FormulaPositionLocation

    public init(path: [FormulaPathComponent] = [], location: FormulaPositionLocation) {
        self.path = path
        self.location = location
    }
}

/// A Formula-produced or Formula-validated structural position.
public struct FormulaPosition: Hashable, Sendable {
    public let basis: FormulaBasis
    public let address: FormulaAddress

    fileprivate init(basis: FormulaBasis, address: FormulaAddress) {
        self.basis = basis
        self.address = address
    }
}

public struct FormulaSelection: Hashable, Sendable {
    public let anchor: FormulaPosition
    public let focus: FormulaPosition

    public init(anchor: FormulaPosition, focus: FormulaPosition) {
        self.anchor = anchor
        self.focus = focus
    }
}

public struct FormulaNormalizedSelection: Hashable, Sendable {
    public let lower: FormulaPosition
    public let upper: FormulaPosition
    public let isForward: Bool

    fileprivate init(lower: FormulaPosition, upper: FormulaPosition, isForward: Bool) {
        self.lower = lower
        self.upper = upper
        self.isForward = isForward
    }
}

public enum FormulaHorizontalDirection: Sendable {
    case left
    case right
}

public enum FormulaVerticalDirection: Equatable, Sendable {
    case up
    case down
}

/// Candidate positions within a structurally related branch. FormulaUI chooses among them using layout geometry.
public struct FormulaVerticalTarget: Hashable, Sendable {
    public let scope: [FormulaPathComponent]
    public let positions: [FormulaPosition]

    fileprivate init(scope: [FormulaPathComponent], positions: [FormulaPosition]) {
        self.scope = scope
        self.positions = positions
    }
}

public enum FormulaEdit: Sendable {
    case insert([FormulaNode], at: FormulaPosition)
    case replace(FormulaSelection, with: [FormulaNode])
    case delete(FormulaSelection)
    case fillSlot(at: FormulaPosition, with: [FormulaNode])
    /// Moves one legal, same-sequence selection into a typed wrapper in a single edit.
    case wrap(FormulaSelection, using: FormulaSelectionWrapper)
}

/// Formula-level structure used when a selected sequence fragment is wrapped by an authoring template.
public enum FormulaSelectionWrapper: Hashable, Sendable {
    case fraction
    case squareRoot
    case group(FormulaGroupDelimiter)
    case sine
    case cosine
    case superscript(exponent: [FormulaNode])
    case subscripted
    case template(kind: FormulaTemplateKind, branch: FormulaTemplateBranch)

    fileprivate func wrapping(_ content: [FormulaNode]) throws -> FormulaNode {
        switch self {
        case .fraction:
            return .fraction(numerator: content, denominator: [])
        case .squareRoot:
            return .squareRoot(radicand: content)
        case .group(let delimiter):
            return .group(delimiter: delimiter, content: content)
        case .sine:
            return .sine(argument: content)
        case .cosine:
            return .cosine(argument: content)
        case .superscript(let exponent):
            return .superscript(base: content, script: exponent)
        case .subscripted:
            return .subscripted(base: content, script: [])
        case .template(let kind, let branch):
            guard kind.branchOrder.contains(branch) else {
                throw FormulaError.unsupported("The selected template branch is not part of this template")
            }
            let branches = kind.initialBranches().map { item in
                FormulaTemplateBranchContent(item.branch, content: item.branch == branch ? content : item.content)
            }
            return .template(try FormulaTemplate(kind: kind, branches: branches))
        }
    }
}

/// Finite limits for Formula notation construction and structural operations.
///
/// These limits bound author notation, not the derived MathSemantics value. They are
/// deliberately independent from `MathSemanticsResourceBudget`.
public struct FormulaResourceBudget: Hashable, Sendable {
    public let maximumStructuralDepth: Int
    public let maximumTotalNodeCount: Int
    public let maximumSequenceChildCount: Int
    public let maximumRawLexemeScalarCount: Int
    public let maximumConditionChildCount: Int
    public let maximumCanonicalPositionCount: Int

    /// The initial bounded Formula surface. Limits are finite and shared by all Formula values.
    public static let firstStage = FormulaResourceBudget(
        maximumStructuralDepth: 32,
        maximumTotalNodeCount: 16_384,
        maximumSequenceChildCount: 256,
        maximumRawLexemeScalarCount: 4_096,
        maximumConditionChildCount: 256,
        maximumCanonicalPositionCount: 65_536
    )

    private init(
        maximumStructuralDepth: Int,
        maximumTotalNodeCount: Int,
        maximumSequenceChildCount: Int,
        maximumRawLexemeScalarCount: Int,
        maximumConditionChildCount: Int,
        maximumCanonicalPositionCount: Int
    ) {
        self.maximumStructuralDepth = maximumStructuralDepth
        self.maximumTotalNodeCount = maximumTotalNodeCount
        self.maximumSequenceChildCount = maximumSequenceChildCount
        self.maximumRawLexemeScalarCount = maximumRawLexemeScalarCount
        self.maximumConditionChildCount = maximumConditionChildCount
        self.maximumCanonicalPositionCount = maximumCanonicalPositionCount
    }

    var maximumPositionPathComponentCount: Int { maximumStructuralDepth * 2 }
}

/// The Formula-specific resource dimension that exceeded its first-stage limit.
public enum FormulaResourceLimit: Hashable, Sendable {
    case structuralDepth
    case totalNodeCount
    case sequenceChildCount
    case rawLexemeScalarCount
    case conditionChildCount
    case canonicalPositionCount
}

public enum FormulaError: Error, Equatable, Sendable {
    case staleBasis
    case invalidNotation(String)
    case invalidPosition(String)
    case unsupported(String)
    case resourceLimitExceeded(
        limit: FormulaResourceLimit,
        maximum: Int,
        observedAtLeast: Int
    )
}

/// Maps positions from one Formula snapshot to positions proven to survive one edit.
public struct FormulaPositionMapping: Sendable {
    public let sourceBasis: FormulaBasis
    public let targetBasis: FormulaBasis
    private let addresses: [FormulaAddress: FormulaAddress]

    fileprivate init(
        sourceBasis: FormulaBasis,
        targetBasis: FormulaBasis,
        addresses: [FormulaAddress: FormulaAddress]
    ) {
        self.sourceBasis = sourceBasis
        self.targetBasis = targetBasis
        self.addresses = addresses
    }

    /// Returns nil for stale, deleted, or otherwise unprovable source positions.
    public func map(_ position: FormulaPosition) -> FormulaPosition? {
        guard position.basis == sourceBasis,
              let address = addresses[position.address] else {
            return nil
        }
        return FormulaPosition(basis: targetBasis, address: address)
    }
}

public struct FormulaEditResult: Sendable {
    public let formula: Formula
    public let caret: FormulaPosition
    public let mapping: FormulaPositionMapping

    fileprivate init(formula: Formula, caret: FormulaPosition, mapping: FormulaPositionMapping) {
        self.formula = formula
        self.caret = caret
        self.mapping = mapping
    }
}

private final class FormulaAddressIndex: @unchecked Sendable {
    private let lock = NSLock()
    private let content: [FormulaNode]
    private var cachedOrdered: [FormulaAddress]?
    private var cachedRanks: [FormulaAddress: Int]?

    init(content: [FormulaNode]) {
        self.content = content
    }

    var ordered: [FormulaAddress] {
        lock.lock()
        defer { lock.unlock() }
        if let cachedOrdered { return cachedOrdered }
        let computed = Formula.orderedAddresses(in: content)
        cachedOrdered = computed
        return computed
    }

    var ranks: [FormulaAddress: Int] {
        lock.lock()
        defer { lock.unlock() }
        if let cachedRanks { return cachedRanks }
        let orderedList: [FormulaAddress]
        if let cachedOrdered {
            orderedList = cachedOrdered
        } else {
            orderedList = Formula.orderedAddresses(in: content)
            cachedOrdered = orderedList
        }
        let computed = Dictionary(uniqueKeysWithValues: orderedList.enumerated().map { ($1, $0) })
        cachedRanks = computed
        return computed
    }
}

/// Immutable written-form value and its pure structural editing operations.
public struct Formula: Hashable, Sendable, Codable {
    public let content: [FormulaNode]
    public let basis: FormulaBasis
    private let addressIndex: FormulaAddressIndex

    public init(content: [FormulaNode] = []) throws {
        try Self.validate(content, using: .firstStage)
        self.content = content
        self.basis = FormulaBasis()
        self.addressIndex = FormulaAddressIndex(content: content)
    }

    private init(validatedContent content: [FormulaNode]) {
        self.content = content
        self.basis = FormulaBasis()
        self.addressIndex = FormulaAddressIndex(content: content)
    }

    public static func == (lhs: Formula, rhs: Formula) -> Bool {
        lhs.content == rhs.content && lhs.basis == rhs.basis
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(content)
        hasher.combine(basis)
    }

    private enum CodingKeys: String, CodingKey { case content }

    /// Decoding revalidates the typed notation and creates a fresh in-memory basis.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(content: container.decode([FormulaNode].self, forKey: .content))
    }

    /// FormulaBasis is runtime freshness identity, so only author notation is serialized.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(content, forKey: .content)
    }

    /// Validates an address and canonicalizes number leaf edges to their containing sequence gaps.
    public func position(at address: FormulaAddress) throws -> FormulaPosition {
        guard address.path.count <= FormulaResourceBudget.firstStage.maximumPositionPathComponentCount else {
            throw FormulaError.invalidPosition("Address path exceeds Formula's bounded structural depth")
        }
        guard let canonical = canonicalAddress(address), isValid(canonical) else {
            throw FormulaError.invalidPosition("Address does not identify a caret stop in this Formula")
        }
        return FormulaPosition(basis: basis, address: canonical)
    }

    /// Returns the Formula item immediately before a caret in its own structural sequence.
    /// The range uses that same sequence path, so callers never need to infer structure from text.
    public func precedingItem(before position: FormulaPosition) throws -> (node: FormulaNode, range: FormulaSelection)? {
        try validate(position)
        guard case .sequenceGap(let boundary) = position.address.location,
              boundary > 0 else { return nil }
        let sequence = try Self.sequence(at: position.address.path, in: content)
        guard sequence.indices.contains(boundary - 1) else { return nil }
        let start = try self.position(at: FormulaAddress(
            path: position.address.path,
            location: .sequenceGap(boundary - 1)
        ))
        let end = try self.position(at: FormulaAddress(
            path: position.address.path,
            location: .sequenceGap(boundary)
        ))
        return (sequence[boundary - 1], FormulaSelection(anchor: start, focus: end))
    }

    /// Returns the adjacent stop in deterministic Formula tree order, without visual layout assumptions.
    public func logicalNeighbor(
        of position: FormulaPosition,
        direction: FormulaHorizontalDirection
    ) throws -> FormulaPosition? {
        try validate(position)
        let ordered = addressIndex.ordered
        guard let sourceRank = addressIndex.ranks[position.address] else {
            throw FormulaError.invalidPosition("Position is absent from Formula tree order")
        }
        let targetIndex: Int
        switch direction {
        case .left:
            targetIndex = sourceRank - 1
        case .right:
            targetIndex = sourceRank + 1
        }
        guard ordered.indices.contains(targetIndex) else { return nil }
        return FormulaPosition(basis: basis, address: ordered[targetIndex])
    }

    /// Returns every canonical caret position in deterministic Formula tree order.
    /// Construction guarantees that this array is bounded by `FormulaResourceBudget.firstStage`.
    /// The returned positions are bound to this Formula snapshot's basis.
    public func logicalPositions() -> [FormulaPosition] {
        addressIndex.ordered.map { FormulaPosition(basis: basis, address: $0) }
    }

    /// Returns the structural edit that removes an empty authoring template at `position`.
    /// A script template with a populated base is unwrapped to that base; a fraction with
    /// one empty side is unwrapped to the populated side. Empty templates with no authored
    /// content are deleted as a whole. Returns `nil` when the caret is not in an empty template.
    public func removingEmptyTemplate(at position: FormulaPosition) throws -> FormulaEdit? {
        try validate(position)
        guard case .sequenceGap = position.address.location else { return nil }

        var emptyBranchPath = position.address.path
        guard !emptyBranchPath.isEmpty,
              try Self.sequence(at: emptyBranchPath, in: content).allSatisfy(Self.isEmptyTemplateScaffold) else {
            return nil
        }

        while emptyBranchPath.count >= 2,
              case .item = emptyBranchPath[emptyBranchPath.count - 2] {
            let ownerPath = Array(emptyBranchPath.dropLast())
            let ownerSequencePath = Array(emptyBranchPath.dropLast(2))
            let branch = emptyBranchPath[emptyBranchPath.count - 1]
            let owner = try node(at: ownerPath)

            if case .slot(_, let slotContent) = owner {
                guard slotContent.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                let slotIndex = Self.itemIndex(in: ownerPath) ?? 0
                let siblingSequence = try Self.sequence(at: ownerSequencePath, in: content)
                let onlyEmptySlot = siblingSequence.count == 1
                    && siblingSequence.indices.contains(slotIndex)
                    && Self.isEmptyTemplateScaffold(siblingSequence[slotIndex])
                if onlyEmptySlot {
                    emptyBranchPath = ownerSequencePath
                    continue
                }
                return try editRemovingNode(at: ownerPath, replacingWith: [])
            }

            switch (owner, branch) {
            case (.superscript(let base, let script), .superscriptContent),
                 (.subscripted(let base, let script), .subscriptContent):
                guard script.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: base)

            case (.scripts(let base, let subScript, let supScript), .subscriptContent):
                guard let subScript, subScript.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                if let supScript {
                    return try editRemovingNode(
                        at: ownerPath,
                        replacingWith: [.scripts(base: base, subscriptScript: nil, superscriptScript: supScript)]
                    )
                }
                return try editRemovingNode(at: ownerPath, replacingWith: base)

            case (.scripts(let base, let subScript, let supScript), .superscriptContent):
                guard let supScript, supScript.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                if let subScript {
                    return try editRemovingNode(
                        at: ownerPath,
                        replacingWith: [.scripts(base: base, subscriptScript: subScript, superscriptScript: nil)]
                    )
                }
                return try editRemovingNode(at: ownerPath, replacingWith: base)

            case (.fraction(let numerator, let denominator), .numerator):
                guard numerator.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: denominator)

            case (.fraction(let numerator, let denominator), .denominator):
                guard denominator.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: numerator)

            case (.squareRoot(let radicand), .radicand):
                guard radicand.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: [])

            case (.group(_, let content), .groupContent):
                guard content.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: [])

            case (.sine(let argument), .sineArgument):
                guard argument.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: [])

            case (.cosine(let argument), .cosineArgument):
                guard argument.allSatisfy(Self.isEmptyTemplateScaffold) else { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: [])

            case (.template(let template), .templateBranch(let branch)):
                if case .power(.general) = template.kind, branch == .exponent,
                   let exponent = template.content(for: .exponent),
                   let base = template.content(for: .base),
                   exponent.allSatisfy(Self.isEmptyTemplateScaffold),
                   !base.allSatisfy(Self.isEmptyTemplateScaffold) {
                    return try editRemovingNode(at: ownerPath, replacingWith: base)
                }
                guard template.branches.allSatisfy({ $0.content.allSatisfy(Self.isEmptyTemplateScaffold) }) else { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: [])

            case (.condition(.comparison(_, let lhs, let rhs)), .conditionLeft),
                 (.condition(.comparison(_, let lhs, let rhs)), .conditionRight):
                // A comparison key creates a Condition node. Backspace removes an incomplete
                // relation while retaining whichever operand the author has already entered.
                // A complete comparison is preserved so deleting from one branch cannot erase
                // the relation or the other operand implicitly.
                guard lhs.isEmpty || rhs.isEmpty else { return nil }
                if ownerPath.contains(.conditionItems), !(lhs.isEmpty && rhs.isEmpty) { return nil }
                return try editRemovingNode(at: ownerPath, replacingWith: lhs + rhs)

            default:
                return nil
            }
        }
        return nil
    }

    /// Returns the reachable positions in the nearest structurally related vertical branch.
    public func verticalTarget(
        from position: FormulaPosition,
        direction: FormulaVerticalDirection
    ) throws -> FormulaVerticalTarget? {
        try validate(position)
        let path = position.address.path
        guard path.count >= 2 else { return nil }

        for componentIndex in path.indices.reversed() where componentIndex > 0 {
            let branch = path[componentIndex]
            let ownerPath = Array(path.prefix(componentIndex))
            guard let owner = try? node(at: ownerPath) else { continue }

            // Direct superscript <-> subscript vertical jump across nested .superscript(.subscripted)
            // or .subscripted(.superscript) pairs.
            if case .superscript(let base, _) = owner,
               branch == .superscriptContent,
               direction == .down,
               base.count == 1,
               case .subscripted = base[0] {
                let targetPath = ownerPath + [.scriptBase, .item(0), .subscriptContent]
                let candidates = Self.orderedAddresses(in: content).filter {
                    $0.path.starts(with: targetPath)
                }.map { FormulaPosition(basis: basis, address: $0) }
                if !candidates.isEmpty {
                    return FormulaVerticalTarget(scope: targetPath, positions: candidates)
                }
            }
            if case .subscripted(let base, _) = owner,
               branch == .subscriptContent,
               direction == .up,
               base.count == 1,
               case .superscript = base[0] {
                let targetPath = ownerPath + [.scriptBase, .item(0), .superscriptContent]
                let candidates = Self.orderedAddresses(in: content).filter {
                    $0.path.starts(with: targetPath)
                }.map { FormulaPosition(basis: basis, address: $0) }
                if !candidates.isEmpty {
                    return FormulaVerticalTarget(scope: targetPath, positions: candidates)
                }
            }
            if case .subscripted = owner,
               branch == .subscriptContent,
               direction == .up,
               ownerPath.count >= 3,
               ownerPath[ownerPath.count - 2] == .scriptBase,
               case .superscript = try? node(at: Array(ownerPath.dropLast(2))) {
                let targetPath = Array(ownerPath.dropLast(2)) + [.superscriptContent]
                let candidates = Self.orderedAddresses(in: content).filter {
                    $0.path.starts(with: targetPath)
                }.map { FormulaPosition(basis: basis, address: $0) }
                if !candidates.isEmpty {
                    return FormulaVerticalTarget(scope: targetPath, positions: candidates)
                }
            }
            if case .superscript = owner,
               branch == .superscriptContent,
               direction == .down,
               ownerPath.count >= 3,
               ownerPath[ownerPath.count - 2] == .scriptBase,
               case .subscripted = try? node(at: Array(ownerPath.dropLast(2))) {
                let targetPath = Array(ownerPath.dropLast(2)) + [.subscriptContent]
                let candidates = Self.orderedAddresses(in: content).filter {
                    $0.path.starts(with: targetPath)
                }.map { FormulaPosition(basis: basis, address: $0) }
                if !candidates.isEmpty {
                    return FormulaVerticalTarget(scope: targetPath, positions: candidates)
                }
            }

            guard let targetComponent = Self.verticalBranch(
                    owner: owner,
                    current: branch,
                    direction: direction
                  ) else {
                continue
            }

            let targetPath = ownerPath + [targetComponent]
            let candidates = addressIndex.ordered.filter {
                $0.path.starts(with: targetPath)
            }.map { FormulaPosition(basis: basis, address: $0) }
            guard !candidates.isEmpty else { return nil }
            return FormulaVerticalTarget(scope: targetPath, positions: candidates)
        }
        return nil
    }

    public func normalize(_ selection: FormulaSelection) throws -> FormulaNormalizedSelection {
        try validate(selection.anchor)
        try validate(selection.focus)
        let ranks = addressIndex.ranks
        guard let anchorRank = ranks[selection.anchor.address],
              let focusRank = ranks[selection.focus.address] else {
            throw FormulaError.invalidPosition("Selection endpoint is absent from Formula tree order")
        }
        if anchorRank <= focusRank {
            return FormulaNormalizedSelection(
                lower: selection.anchor,
                upper: selection.focus,
                isForward: true
            )
        }
        return FormulaNormalizedSelection(
            lower: selection.focus,
            upper: selection.anchor,
            isForward: false
        )
    }

    /// Applies one immutable structural edit. Any failure throws before a result Formula is produced.
    public func apply(_ edit: FormulaEdit) throws -> FormulaEditResult {
        switch edit {
        case .insert(let fragment, let position):
            try validate(fragment)
            try validate(position)
            // Nested branches that start with a single `.incomplete` scaffold replace that scaffold
            // when inserting at either adjacent gap (0 or 1), unifying template and non-template branches.
            let selection: FormulaSelection
            let isNestedBranch = !position.address.path.isEmpty && position.address.path.count.isMultiple(of: 2)
            let branchContent = isNestedBranch
                ? try Self.sequence(at: position.address.path, in: content)
                : []
            let isAdjacentToScaffold = position.address.location == .sequenceGap(0)
                || position.address.location == .sequenceGap(1)
            if isNestedBranch, branchContent == [.incomplete], isAdjacentToScaffold {
                let start = try self.position(at: FormulaAddress(
                    path: position.address.path,
                    location: .sequenceGap(0)
                ))
                let end = try self.position(at: FormulaAddress(
                    path: position.address.path,
                    location: .sequenceGap(1)
                ))
                selection = FormulaSelection(anchor: start, focus: end)
            } else {
                selection = FormulaSelection(anchor: position, focus: position)
            }
            return try apply(selection: selection, inserting: fragment)

        case .replace(let selection, let fragment):
            try validate(fragment)
            return try apply(selection: selection, inserting: fragment)

        case .delete(let selection):
            return try apply(selection: selection, inserting: [])

        case .wrap(let selection, let wrapper):
            let normalized = try normalize(selection)
            guard normalized.lower != normalized.upper else {
                throw FormulaError.unsupported("An empty selection cannot be wrapped as selected content")
            }
            guard Self.sequencePath(for: normalized.lower.address) == Self.sequencePath(for: normalized.upper.address) else {
                throw FormulaError.unsupported("Wrapping requires both selection endpoints in the same Formula sequence")
            }
            let fragment = try selectedFragment(from: normalized)
            guard !fragment.isEmpty else {
                throw FormulaError.unsupported("The selected range does not contain Formula content")
            }
            let node = try wrapper.wrapping(fragment)
            return try apply(selection: selection, inserting: [node])

        case .fillSlot(let position, let fragment):
            try validate(fragment)
            try validate(position)
            guard case .sequenceGap(0) = position.address.location,
                  position.address.path.last == .slotContent,
                  let owner = try? node(at: Array(position.address.path.dropLast())),
                  case .slot(_, let existingContent) = owner else {
                throw FormulaError.unsupported("fillSlot requires the gap inside an explicit slot")
            }
            guard existingContent.isEmpty else {
                throw FormulaError.unsupported("fillSlot only fills an empty slot")
            }
            let selection = FormulaSelection(anchor: position, focus: position)
            return try apply(selection: selection, inserting: fragment)
        }
    }

    private func apply(
        selection: FormulaSelection,
        inserting fragment: [FormulaNode]
    ) throws -> FormulaEditResult {
        let normalized = try normalize(selection)
        let ranks = addressIndex.ranks
        guard let lowerRank = ranks[normalized.lower.address],
              let upperRank = ranks[normalized.upper.address] else {
            throw FormulaError.invalidPosition("Normalized selection has no tree-order rank")
        }

        var context = RewriteContext(
            ranks: ranks,
            lowerRank: lowerRank,
            upperRank: upperRank,
            anchor: normalized.lower.address,
            inserted: fragment
        )
        let rewritten = try Self.rewriteSequence(
            content,
            oldPath: [],
            newPath: [],
            context: &context
        )
        guard let caretAddress = context.caret else {
            throw FormulaError.unsupported("Edit start could not be represented in the resulting Formula")
        }

        try Self.validate(rewritten, using: .firstStage)
        let resultFormula = rewritten == content ? self : Formula(validatedContent: rewritten)
        guard let canonicalCaret = resultFormula.canonicalAddress(caretAddress),
              resultFormula.isValid(canonicalCaret) else {
            throw FormulaError.invalidPosition("Edit produced a caret outside the resulting Formula")
        }
        let caret = FormulaPosition(basis: resultFormula.basis, address: canonicalCaret)
        context.mapped[selection.anchor.address] = canonicalCaret
        context.mapped[selection.focus.address] = canonicalCaret
        let canonicalMappings: [FormulaAddress: FormulaAddress] = context.mapped.compactMapValues {
            (address: FormulaAddress) -> FormulaAddress? in
            guard let canonical = resultFormula.canonicalAddress(address),
                  resultFormula.isValid(canonical) else { return nil }
            return canonical
        }

        let mapping = FormulaPositionMapping(
            sourceBasis: basis,
            targetBasis: resultFormula.basis,
            addresses: canonicalMappings
        )
        return FormulaEditResult(formula: resultFormula, caret: caret, mapping: mapping)
    }

    private func selectedFragment(from selection: FormulaNormalizedSelection) throws -> [FormulaNode] {
        let sequencePath = Self.sequencePath(for: selection.lower.address)
        guard sequencePath == Self.sequencePath(for: selection.upper.address) else {
            throw FormulaError.unsupported("Wrapping requires a same-sequence selection")
        }
        let values = try Self.sequence(at: sequencePath, in: content)

        enum Endpoint {
            case gap(Int)
            case number(index: Int, offset: Int)

            var itemIndex: Int {
                switch self {
                case .gap(let index): index
                case .number(let index, _): index
                }
            }
        }

        func endpoint(_ address: FormulaAddress) throws -> Endpoint {
            switch address.location {
            case .sequenceGap(let index):
                guard (0...values.count).contains(index) else {
                    throw FormulaError.invalidPosition("Selection gap is outside its sequence")
                }
                return .gap(index)
            case .leafOffset(let offset):
                guard address.path.count == sequencePath.count + 1,
                      Array(address.path.dropLast()) == sequencePath,
                      case .item(let index)? = address.path.last,
                      values.indices.contains(index),
                      case .number(let lexeme) = values[index],
                      (1..<lexeme.unicodeScalars.count).contains(offset) else {
                    throw FormulaError.invalidPosition("Selection offset is not inside a number in the selected sequence")
                }
                return .number(index: index, offset: offset)
            }
        }

        let lower = try endpoint(selection.lower.address)
        let upper = try endpoint(selection.upper.address)
        guard lower.itemIndex <= upper.itemIndex else {
            throw FormulaError.invalidPosition("Normalized selection endpoints are out of order")
        }

        func numberSlice(at index: Int, from start: Int, to end: Int) throws -> FormulaNode? {
            guard values.indices.contains(index), case .number(let lexeme) = values[index] else {
                throw FormulaError.invalidPosition("A partial selection must be contained by a number node")
            }
            let scalars = Array(lexeme.unicodeScalars)
            guard (0...scalars.count).contains(start), (0...scalars.count).contains(end), start <= end else {
                throw FormulaError.invalidPosition("Number selection offsets are out of bounds")
            }
            guard start < end else { return nil }
            return .number(String(String.UnicodeScalarView(scalars[start..<end])))
        }

        switch (lower, upper) {
        case (.gap(let start), .gap(let end)):
            guard start < end else { return [] }
            return Array(values[start..<end])

        case (.number(let index, let start), .number(let sameIndex, let end)) where index == sameIndex:
            return try numberSlice(at: index, from: start, to: end).map { [$0] } ?? []

        case (.number(let index, let offset), .gap(let end)):
            guard case .number(let lexeme) = values[index] else { throw FormulaError.invalidPosition("Selection start is not a number") }
            var result: [FormulaNode] = []
            if let suffix = try numberSlice(at: index, from: offset, to: lexeme.unicodeScalars.count) { result.append(suffix) }
            if index + 1 < end { result.append(contentsOf: values[(index + 1)..<end]) }
            return result

        case (.gap(let start), .number(let index, let offset)):
            var result = Array(values[start..<index])
            if let prefix = try numberSlice(at: index, from: 0, to: offset) { result.append(prefix) }
            return result

        case (.number(let startIndex, let startOffset), .number(let endIndex, let endOffset)):
            guard startIndex < endIndex,
                  case .number(let startLexeme) = values[startIndex] else {
                throw FormulaError.invalidPosition("Selection number endpoints are invalid")
            }
            var result: [FormulaNode] = []
            if let suffix = try numberSlice(at: startIndex, from: startOffset, to: startLexeme.unicodeScalars.count) {
                result.append(suffix)
            }
            if startIndex + 1 < endIndex { result.append(contentsOf: values[(startIndex + 1)..<endIndex]) }
            if let prefix = try numberSlice(at: endIndex, from: 0, to: endOffset) { result.append(prefix) }
            return result
        }
    }

    private static func sequencePath(for address: FormulaAddress) -> [FormulaPathComponent] {
        if case .leafOffset = address.location { return Array(address.path.dropLast()) }
        return address.path
    }

    private func validate(_ position: FormulaPosition) throws {
        guard position.basis == basis else { throw FormulaError.staleBasis }
        guard isValid(position.address) else {
            throw FormulaError.invalidPosition("Position address is not valid for this Formula")
        }
    }

    private func isValid(_ address: FormulaAddress) -> Bool {
        switch address.location {
        case .sequenceGap(let boundary):
            guard let values = try? Self.sequence(at: address.path, in: content) else { return false }
            return (0...values.count).contains(boundary)
        case .leafOffset(let offset):
            guard let node = try? node(at: address.path),
                  case .number(let lexeme) = node else { return false }
            return (1..<lexeme.unicodeScalars.count).contains(offset)
        }
    }

    /// Converts raw-number edge offsets to the containing sequence gaps.
    private func canonicalAddress(_ address: FormulaAddress) -> FormulaAddress? {
        switch address.location {
        case .sequenceGap:
            return isValidSequenceGap(address) ? address : nil
        case .leafOffset(let offset):
            guard let node = try? node(at: address.path),
                  case .number(let lexeme) = node else { return nil }
            let scalarCount = lexeme.unicodeScalars.count
            guard (0...scalarCount).contains(offset) else { return nil }
            guard offset == 0 || offset == scalarCount else { return address }
            guard let itemIndex = Self.itemIndex(in: address.path) else { return nil }
            let parentPath = Array(address.path.dropLast())
            let gap = FormulaAddress(
                path: parentPath,
                location: .sequenceGap(offset == 0 ? itemIndex : itemIndex + 1)
            )
            return isValidSequenceGap(gap) ? gap : nil
        }
    }

    private func isValidSequenceGap(_ address: FormulaAddress) -> Bool {
        guard case .sequenceGap(let boundary) = address.location,
              let values = try? Self.sequence(at: address.path, in: content) else { return false }
        return (0...values.count).contains(boundary)
    }

    private func validate(_ fragment: [FormulaNode]) throws {
        try Self.validate(fragment, using: .firstStage)
    }

    private struct ValidationWorkItem {
        let node: FormulaNode
        let depth: Int
    }

    /// Iterative validation bounds every Formula before any recursive public operation can run.
    private static func validate(
        _ nodes: [FormulaNode],
        using budget: FormulaResourceBudget
    ) throws {
        var pending: [ValidationWorkItem] = []
        var scheduledNodeCount = 0
        var canonicalPositionCount = 0
        try enqueue(
            nodes,
            atDepth: 1,
            sequenceLimit: budget.maximumSequenceChildCount,
            using: budget,
            pending: &pending,
            scheduledNodeCount: &scheduledNodeCount,
            canonicalPositionCount: &canonicalPositionCount
        )

        while let work = pending.popLast() {
            guard work.depth <= budget.maximumStructuralDepth else {
                throw FormulaError.resourceLimitExceeded(
                    limit: .structuralDepth,
                    maximum: budget.maximumStructuralDepth,
                    observedAtLeast: work.depth
                )
            }

            switch work.node {
            case .symbol(let value), .operation(let value):
                guard !value.isEmpty else {
                    throw FormulaError.invalidNotation("Symbol and operation lexemes must not be empty")
                }
                _ = try validateLexeme(value, using: budget)

            case .typedOperation:
                break

            case .number(let lexeme):
                guard !lexeme.unicodeScalars.isEmpty else {
                    throw FormulaError.invalidNotation("Raw number lexemes must not be empty")
                }
                let scalarCount = try validateLexeme(lexeme, using: budget)
                try reserveCanonicalPositions(
                    scalarCount - 1,
                    using: budget,
                    currentCount: &canonicalPositionCount
                )

            case .pi, .incomplete:
                break

            case .template(let template):
                guard !template.kind.branchOrder.isEmpty,
                      template.branches.map(\.branch) == template.kind.branchOrder else {
                    throw FormulaError.invalidNotation("Template branches do not match the template kind")
                }
                for branch in template.branches {
                    try enqueue(branch.content, atDepth: work.depth + 1,
                                sequenceLimit: budget.maximumSequenceChildCount, using: budget,
                                pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                                canonicalPositionCount: &canonicalPositionCount)
                }

            case .sine(let argument), .cosine(let argument):
                try enqueue(
                    argument,
                    atDepth: work.depth + 1,
                    sequenceLimit: budget.maximumSequenceChildCount,
                    using: budget,
                    pending: &pending,
                    scheduledNodeCount: &scheduledNodeCount,
                    canonicalPositionCount: &canonicalPositionCount
                )

            case .condition(let condition):
                switch condition {
                case .comparison(_, let lhs, let rhs):
                    try enqueue(lhs, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                                using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                                canonicalPositionCount: &canonicalPositionCount)
                    try enqueue(rhs, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                                using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                                canonicalPositionCount: &canonicalPositionCount)

                case .allOf(let children):
                    guard children.count <= budget.maximumConditionChildCount else {
                        throw FormulaError.resourceLimitExceeded(
                            limit: .conditionChildCount,
                            maximum: budget.maximumConditionChildCount,
                            observedAtLeast: children.count
                        )
                    }
                    guard children.allSatisfy({ if case .condition = $0 { return true }; return false }) else {
                        throw FormulaError.invalidNotation("allOf children must be explicit condition nodes")
                    }
                    try enqueue(children, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                                using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                                canonicalPositionCount: &canonicalPositionCount)

                case .isDefined(let expression):
                    try enqueue(expression, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                                using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                                canonicalPositionCount: &canonicalPositionCount)
                }

            case .fraction(let numerator, let denominator):
                try enqueue(numerator, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                            using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                            canonicalPositionCount: &canonicalPositionCount)
                try enqueue(denominator, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                            using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                            canonicalPositionCount: &canonicalPositionCount)

            case .squareRoot(let radicand):
                try enqueue(radicand, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                            using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                            canonicalPositionCount: &canonicalPositionCount)

            case .group(_, let content), .slot(_, let content):
                try enqueue(content, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                            using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                            canonicalPositionCount: &canonicalPositionCount)

            case .superscript(let base, let script), .subscripted(let base, let script):
                try enqueue(base, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                            using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                            canonicalPositionCount: &canonicalPositionCount)
                try enqueue(script, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                            using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                            canonicalPositionCount: &canonicalPositionCount)

            case .scripts(let base, let subScript, let supScript):
                guard subScript != nil || supScript != nil else {
                    throw FormulaError.invalidNotation("scripts node must have at least one subscript or superscript branch")
                }
                try enqueue(base, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                            using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                            canonicalPositionCount: &canonicalPositionCount)
                if let subScript {
                    try enqueue(subScript, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                                using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                                canonicalPositionCount: &canonicalPositionCount)
                }
                if let supScript {
                    try enqueue(supScript, atDepth: work.depth + 1, sequenceLimit: budget.maximumSequenceChildCount,
                                using: budget, pending: &pending, scheduledNodeCount: &scheduledNodeCount,
                                canonicalPositionCount: &canonicalPositionCount)
                }
            }
        }
    }

    private static func enqueue(
        _ nodes: [FormulaNode],
        atDepth depth: Int,
        sequenceLimit: Int,
        using budget: FormulaResourceBudget,
        pending: inout [ValidationWorkItem],
        scheduledNodeCount: inout Int,
        canonicalPositionCount: inout Int
    ) throws {
        guard nodes.count <= sequenceLimit else {
            throw FormulaError.resourceLimitExceeded(
                limit: .sequenceChildCount,
                maximum: sequenceLimit,
                observedAtLeast: nodes.count
            )
        }
        let (nextCount, overflow) = scheduledNodeCount.addingReportingOverflow(nodes.count)
        guard !overflow, nextCount <= budget.maximumTotalNodeCount else {
            throw FormulaError.resourceLimitExceeded(
                limit: .totalNodeCount,
                maximum: budget.maximumTotalNodeCount,
                observedAtLeast: overflow ? Int.max : nextCount
            )
        }
        scheduledNodeCount = nextCount
        try reserveCanonicalPositions(
            nodes.count + 1,
            using: budget,
            currentCount: &canonicalPositionCount
        )
        for node in nodes.reversed() {
            pending.append(ValidationWorkItem(node: node, depth: depth))
        }
    }

    private static func reserveCanonicalPositions(
        _ additionalCount: Int,
        using budget: FormulaResourceBudget,
        currentCount: inout Int
    ) throws {
        let (nextCount, overflow) = currentCount.addingReportingOverflow(additionalCount)
        guard !overflow, nextCount <= budget.maximumCanonicalPositionCount else {
            throw FormulaError.resourceLimitExceeded(
                limit: .canonicalPositionCount,
                maximum: budget.maximumCanonicalPositionCount,
                observedAtLeast: overflow ? Int.max : nextCount
            )
        }
        currentCount = nextCount
    }

    private static func validateLexeme(_ lexeme: String, using budget: FormulaResourceBudget) throws -> Int {
        var scalarCount = 0
        for _ in lexeme.unicodeScalars {
            guard scalarCount < budget.maximumRawLexemeScalarCount else {
                throw FormulaError.resourceLimitExceeded(
                    limit: .rawLexemeScalarCount,
                    maximum: budget.maximumRawLexemeScalarCount,
                    observedAtLeast: budget.maximumRawLexemeScalarCount + 1
                )
            }
            scalarCount += 1
        }
        return scalarCount
    }

    private static func verticalBranch(
        owner: FormulaNode,
        current: FormulaPathComponent,
        direction: FormulaVerticalDirection
    ) -> FormulaPathComponent? {
        switch (owner, current, direction) {
        case (.fraction, .numerator, .down), (.fraction, .denominator, .up):
            return current == .numerator ? .denominator : .numerator
        case (.superscript, .scriptBase, .up), (.superscript, .superscriptContent, .down):
            return current == .scriptBase ? .superscriptContent : .scriptBase
        case (.subscripted, .scriptBase, .down), (.subscripted, .subscriptContent, .up):
            return current == .scriptBase ? .subscriptContent : .scriptBase
        case (.scripts(_, _, let supScript), .scriptBase, .up):
            return supScript != nil ? .superscriptContent : nil
        case (.scripts(_, let subScript, _), .scriptBase, .down):
            return subScript != nil ? .subscriptContent : nil
        case (.scripts(_, let subScript, _), .superscriptContent, .down):
            return subScript != nil ? .subscriptContent : .scriptBase
        case (.scripts(_, _, let supScript), .subscriptContent, .up):
            return supScript != nil ? .superscriptContent : .scriptBase
        case (.template(let template), .templateBranch(let branch), .up),
             (.template(let template), .templateBranch(let branch), .down):
            let step = direction == .up ? -1 : 1
            switch (template.kind, branch) {
            case (.matrix(let rows, let columns, _), .matrixCell(let row, let column)),
                 (.parenthesizedMatrix(let rows, let columns), .matrixCell(let row, let column)):
                let nextRow = row + step
                guard rows > 0, columns > 0, (0..<rows).contains(nextRow), (0..<columns).contains(column) else { return nil }
                return .templateBranch(.matrixCell(row: nextRow, column: column))
            case (.piecewise(let count), .caseValue(let row)):
                let next = row + step
                guard (0..<count).contains(next) else { return nil }
                return .templateBranch(.caseValue(next))
            case (.piecewise(let count), .caseCondition(let row)):
                let next = row + step
                guard (0..<count).contains(next) else { return nil }
                return .templateBranch(.caseCondition(next))
            case (.integral(.bounded), .upperBound),
                 (.summation(bounded: true), .upperBound),
                 (.product(bounded: true), .upperBound):
                return direction == .down ? .templateBranch(.lowerBound) : nil
            case (.integral(.bounded), .lowerBound),
                 (.summation(bounded: true), .lowerBound),
                 (.product(bounded: true), .lowerBound):
                return direction == .up ? .templateBranch(.upperBound) : nil
            case (.integral, _), (.summation, _), (.product, _):
                return nil
            default:
                guard let index = template.kind.branchOrder.firstIndex(of: branch) else { return nil }
                let target = index + step
                guard template.kind.branchOrder.indices.contains(target) else { return nil }
                return .templateBranch(template.kind.branchOrder[target])
            }
        default:
            return nil
        }
    }

    private func node(at path: [FormulaPathComponent]) throws -> FormulaNode {
        guard !path.isEmpty, path.count.isMultiple(of: 2) == false else {
            throw FormulaError.invalidPosition("Node path must end at a sequence item")
        }
        var nodes = content
        var cursor = 0
        while cursor < path.count {
            guard case .item(let index) = path[cursor], nodes.indices.contains(index) else {
                throw FormulaError.invalidPosition("Node path item is out of bounds")
            }
            let selected = nodes[index]
            if cursor == path.count - 1 { return selected }
            guard cursor + 1 < path.count,
                  let branch = Self.branch(of: selected, named: path[cursor + 1]) else {
                throw FormulaError.invalidPosition("Path does not name a branch on this node")
            }
            nodes = branch
            cursor += 2
        }
        throw FormulaError.invalidPosition("Node path is incomplete")
    }

    private func editRemovingNode(
        at nodePath: [FormulaPathComponent],
        replacingWith replacement: [FormulaNode]
    ) throws -> FormulaEdit {
        guard let index = Self.itemIndex(in: nodePath) else {
            throw FormulaError.invalidPosition("Template node path has no sequence item")
        }
        let sequencePath = Array(nodePath.dropLast())
        let parentSequence = try Self.sequence(at: sequencePath, in: content)
        guard parentSequence.indices.contains(index) else {
            throw FormulaError.invalidPosition("Template node is absent from its parent sequence")
        }
        let start = try position(at: FormulaAddress(path: sequencePath, location: .sequenceGap(index)))
        let end = try position(at: FormulaAddress(path: sequencePath, location: .sequenceGap(index + 1)))
        let selection = FormulaSelection(anchor: start, focus: end)
        return replacement.isEmpty ? .delete(selection) : .replace(selection, with: replacement)
    }

    private static func isEmptyTemplateScaffold(_ node: FormulaNode) -> Bool {
        switch node {
        case .incomplete:
            return true
        case .slot(_, let content):
            return content.allSatisfy(isEmptyTemplateScaffold)
        case .fraction(let numerator, let denominator):
            return numerator.allSatisfy(isEmptyTemplateScaffold)
                && denominator.allSatisfy(isEmptyTemplateScaffold)
        case .squareRoot(let radicand):
            return radicand.allSatisfy(isEmptyTemplateScaffold)
        case .group(_, let content):
            return content.allSatisfy(isEmptyTemplateScaffold)
        case .superscript(let base, let script), .subscripted(let base, let script):
            return base.allSatisfy(isEmptyTemplateScaffold)
                && script.allSatisfy(isEmptyTemplateScaffold)
        case .scripts(let base, let subScript, let supScript):
            return base.allSatisfy(isEmptyTemplateScaffold)
                && (subScript?.allSatisfy(isEmptyTemplateScaffold) ?? true)
                && (supScript?.allSatisfy(isEmptyTemplateScaffold) ?? true)
        case .sine(let argument), .cosine(let argument):
            return argument.allSatisfy(isEmptyTemplateScaffold)
        case .template(let template):
            return template.branches.allSatisfy { $0.content.allSatisfy(isEmptyTemplateScaffold) }
        case .symbol, .operation, .typedOperation, .number, .pi, .condition:
            return false
        }
    }

    private static func sequence(
        at path: [FormulaPathComponent],
        in root: [FormulaNode]
    ) throws -> [FormulaNode] {
        guard path.count.isMultiple(of: 2) else {
            throw FormulaError.invalidPosition("Sequence path must end at a branch")
        }
        var nodes = root
        var cursor = 0
        while cursor < path.count {
            guard case .item(let index) = path[cursor], nodes.indices.contains(index),
                  let branch = branch(of: nodes[index], named: path[cursor + 1]) else {
                throw FormulaError.invalidPosition("Sequence path does not resolve")
            }
            nodes = branch
            cursor += 2
        }
        return nodes
    }

    private static func branch(
        of node: FormulaNode,
        named component: FormulaPathComponent
    ) -> [FormulaNode]? {
        switch (node, component) {
        case (.fraction(let numerator, _), .numerator): return numerator
        case (.fraction(_, let denominator), .denominator): return denominator
        case (.squareRoot(let radicand), .radicand): return radicand
        case (.group(_, let content), .groupContent): return content
        case (.superscript(let base, _), .scriptBase): return base
        case (.superscript(_, let script), .superscriptContent): return script
        case (.subscripted(let base, _), .scriptBase): return base
        case (.subscripted(_, let script), .subscriptContent): return script
        case (.scripts(let base, _, _), .scriptBase): return base
        case (.scripts(_, let subScript, _), .subscriptContent): return subScript
        case (.scripts(_, _, let supScript), .superscriptContent): return supScript
        case (.slot(_, let content), .slotContent): return content
        case (.sine(let argument), .sineArgument): return argument
        case (.cosine(let argument), .cosineArgument): return argument
        case (.condition(.comparison(_, let lhs, _)), .conditionLeft): return lhs
        case (.condition(.comparison(_, _, let rhs)), .conditionRight): return rhs
        case (.condition(.allOf(let children)), .conditionItems): return children
        case (.condition(.isDefined(let expression)), .conditionExpression): return expression
        case (.template(let template), .templateBranch(let branch)): return template.content(for: branch)
        default: return nil
        }
    }

    fileprivate static func orderedAddresses(in nodes: [FormulaNode]) -> [FormulaAddress] {
        enum WorkItem {
            case sequence([FormulaNode], [FormulaPathComponent])
            case node(FormulaNode, [FormulaPathComponent])
            case position(FormulaAddress)
        }

        var result: [FormulaAddress] = []
        var pending: [WorkItem] = [.sequence(nodes, [])]

        while let item = pending.popLast() {
            switch item {
            case .position(let address):
                result.append(address)

            case .sequence(let sequence, let path):
                pending.append(.position(FormulaAddress(path: path, location: .sequenceGap(sequence.count))))
                for index in sequence.indices.reversed() {
                    pending.append(.node(sequence[index], path + [.item(index)]))
                    pending.append(.position(FormulaAddress(path: path, location: .sequenceGap(index))))
                }

            case .node(let node, let path):
                switch node {
                case .number(let lexeme):
                    let scalarCount = lexeme.unicodeScalars.count
                    if scalarCount > 1 {
                        for offset in stride(from: scalarCount - 1, through: 1, by: -1) {
                            pending.append(.position(FormulaAddress(path: path, location: .leafOffset(offset))))
                        }
                    }

                case .fraction(let numerator, let denominator):
                    pending.append(.sequence(denominator, path + [.denominator]))
                    pending.append(.sequence(numerator, path + [.numerator]))

                case .squareRoot(let radicand):
                    pending.append(.sequence(radicand, path + [.radicand]))

                case .group(_, let content):
                    pending.append(.sequence(content, path + [.groupContent]))

                case .superscript(let base, let script):
                    pending.append(.sequence(script, path + [.superscriptContent]))
                    pending.append(.sequence(base, path + [.scriptBase]))

                case .subscripted(let base, let script):
                    pending.append(.sequence(script, path + [.subscriptContent]))
                    pending.append(.sequence(base, path + [.scriptBase]))

                case .scripts(let base, let subScript, let supScript):
                    if let supScript { pending.append(.sequence(supScript, path + [.superscriptContent])) }
                    if let subScript { pending.append(.sequence(subScript, path + [.subscriptContent])) }
                    pending.append(.sequence(base, path + [.scriptBase]))

                case .slot(_, let content):
                    pending.append(.sequence(content, path + [.slotContent]))

                case .sine(let argument):
                    pending.append(.sequence(argument, path + [.sineArgument]))

                case .cosine(let argument):
                    pending.append(.sequence(argument, path + [.cosineArgument]))

                case .template(let template):
                    for branch in template.branches.reversed() {
                        pending.append(.sequence(branch.content, path + [.templateBranch(branch.branch)]))
                    }

                case .condition(let condition):
                    switch condition {
                    case .comparison(_, let lhs, let rhs):
                        pending.append(.sequence(rhs, path + [.conditionRight]))
                        pending.append(.sequence(lhs, path + [.conditionLeft]))
                    case .allOf(let children):
                        pending.append(.sequence(children, path + [.conditionItems]))
                    case .isDefined(let expression):
                        pending.append(.sequence(expression, path + [.conditionExpression]))
                    }

                case .symbol, .operation, .typedOperation, .incomplete, .pi:
                    break
                }
            }
        }
        return result
    }

    private struct RewriteContext {
        let ranks: [FormulaAddress: Int]
        let lowerRank: Int
        let upperRank: Int
        let anchor: FormulaAddress
        let inserted: [FormulaNode]
        var mapped: [FormulaAddress: FormulaAddress] = [:]
        var caret: FormulaAddress?

        func isSelected(_ address: FormulaAddress) -> Bool {
            guard let rank = ranks[address] else { return false }
            return lowerRank <= rank && rank <= upperRank
        }

        func isOutsideSelection(_ address: FormulaAddress) -> Bool {
            guard let rank = ranks[address] else { return false }
            return rank < lowerRank || rank > upperRank
        }

        func wholeNodeIsSelected(before: FormulaAddress, after: FormulaAddress) -> Bool {
            guard lowerRank < upperRank,
                  let start = ranks[before], let end = ranks[after] else { return false }
            return lowerRank <= start && end <= upperRank
        }

        func scalarIsSelected(path: [FormulaPathComponent], offset: Int, scalarCount: Int) -> Bool {
            let start = Formula.numberBoundary(path: path, offset: offset, scalarCount: scalarCount)
            let end = Formula.numberBoundary(path: path, offset: offset + 1, scalarCount: scalarCount)
            guard let startRank = ranks[start], let endRank = ranks[end] else { return false }
            return lowerRank <= startRank && endRank <= upperRank
        }
    }

    private static func rewriteSequence(
        _ nodes: [FormulaNode],
        oldPath: [FormulaPathComponent],
        newPath: [FormulaPathComponent],
        context: inout RewriteContext
    ) throws -> [FormulaNode] {
        var result: [FormulaNode] = []
        for boundary in 0...nodes.count {
            let oldGap = FormulaAddress(path: oldPath, location: .sequenceGap(boundary))
            if oldGap == context.anchor {
                result.append(contentsOf: context.inserted)
                context.caret = FormulaAddress(
                    path: newPath,
                    location: .sequenceGap(result.count)
                )
            } else if context.isOutsideSelection(oldGap) {
                context.mapped[oldGap] = FormulaAddress(
                    path: newPath,
                    location: .sequenceGap(result.count)
                )
            }
            guard boundary < nodes.count else { continue }

            let afterGap = FormulaAddress(path: oldPath, location: .sequenceGap(boundary + 1))
            if context.wholeNodeIsSelected(before: oldGap, after: afterGap) {
                continue
            }
            let oldNodePath = oldPath + [.item(boundary)]
            let newNodePath = newPath + [.item(result.count)]
            let rewritten = try rewriteNode(
                nodes[boundary],
                oldPath: oldNodePath,
                newPath: newNodePath,
                context: &context
            )
            result.append(contentsOf: rewritten)
        }
        if context.inserted.isEmpty,
           context.lowerRank < context.upperRank,
           context.caret?.path == newPath {
            return coalesceDeletedNumberBoundary(
                in: result,
                newPath: newPath,
                context: &context
            )
        }
        return result
    }

    /// When a deletion removes the separator between two raw number nodes, coalesce them
    /// into a single number lexeme and keep the caret at the join boundary.
    private static func coalesceDeletedNumberBoundary(
        in nodes: [FormulaNode],
        newPath: [FormulaPathComponent],
        context: inout RewriteContext
    ) -> [FormulaNode] {
        guard context.inserted.isEmpty,
              context.lowerRank < context.upperRank,
              let caret = context.caret,
              caret.path == newPath,
              case .sequenceGap(let joinIndex) = caret.location,
              joinIndex > 0, joinIndex < nodes.count,
              case .number(let leftLexeme) = nodes[joinIndex - 1],
              case .number(let rightLexeme) = nodes[joinIndex] else {
            return nodes
        }
        let leftCount = leftLexeme.unicodeScalars.count
        let rightCount = rightLexeme.unicodeScalars.count
        let merged = leftLexeme + rightLexeme
        let mergedCount = leftCount + rightCount
        var updated = nodes
        updated.replaceSubrange((joinIndex - 1)...joinIndex, with: [.number(merged)])
        let mergedItemPath = newPath + [.item(joinIndex - 1)]
        context.caret = FormulaAddress(path: mergedItemPath, location: .leafOffset(leftCount))

        let oldRightItemPath = newPath + [.item(joinIndex)]
        let remapped: [FormulaAddress: FormulaAddress] = context.mapped.mapValues { target in
            if target.path == oldRightItemPath, case .leafOffset(let offset) = target.location {
                return Self.numberBoundary(path: mergedItemPath, offset: leftCount + offset, scalarCount: mergedCount)
            }
            if target.path == newPath, case .sequenceGap(let gap) = target.location, gap > joinIndex {
                return FormulaAddress(path: newPath, location: .sequenceGap(gap - 1))
            }
            if target.path.starts(with: newPath),
               target.path.count > newPath.count,
               case .item(let itemIdx) = target.path[newPath.count],
               itemIdx > joinIndex {
                var shifted = target.path
                shifted[newPath.count] = .item(itemIdx - 1)
                return FormulaAddress(path: shifted, location: target.location)
            }
            return target
        }
        context.mapped = remapped
        return updated
    }

    private static func rewriteNode(
        _ node: FormulaNode,
        oldPath: [FormulaPathComponent],
        newPath: [FormulaPathComponent],
        context: inout RewriteContext
    ) throws -> [FormulaNode] {
        switch node {
        case .number(let lexeme):
            return rewriteNumber(
                lexeme,
                oldPath: oldPath,
                newPath: newPath,
                context: &context
            )
        case .fraction(let numerator, let denominator):
            return [.fraction(
                numerator: try rewriteSequence(
                    numerator,
                    oldPath: oldPath + [.numerator],
                    newPath: newPath + [.numerator],
                    context: &context
                ),
                denominator: try rewriteSequence(
                    denominator,
                    oldPath: oldPath + [.denominator],
                    newPath: newPath + [.denominator],
                    context: &context
                )
            )]
        case .squareRoot(let radicand):
            return [.squareRoot(radicand: try rewriteSequence(
                radicand,
                oldPath: oldPath + [.radicand],
                newPath: newPath + [.radicand],
                context: &context
            ))]
        case .group(let delimiter, let content):
            return [.group(
                delimiter: delimiter,
                content: try rewriteSequence(
                    content,
                    oldPath: oldPath + [.groupContent],
                    newPath: newPath + [.groupContent],
                    context: &context
                )
            )]
        case .superscript(let base, let script):
            return [.superscript(
                base: try rewriteSequence(
                    base,
                    oldPath: oldPath + [.scriptBase],
                    newPath: newPath + [.scriptBase],
                    context: &context
                ),
                script: try rewriteSequence(
                    script,
                    oldPath: oldPath + [.superscriptContent],
                    newPath: newPath + [.superscriptContent],
                    context: &context
                )
            )]
        case .subscripted(let base, let script):
            return [.subscripted(
                base: try rewriteSequence(
                    base,
                    oldPath: oldPath + [.scriptBase],
                    newPath: newPath + [.scriptBase],
                    context: &context
                ),
                script: try rewriteSequence(
                    script,
                    oldPath: oldPath + [.subscriptContent],
                    newPath: newPath + [.subscriptContent],
                    context: &context
                )
            )]
        case .scripts(let base, let subScript, let supScript):
            return [.scripts(
                base: try rewriteSequence(
                    base,
                    oldPath: oldPath + [.scriptBase],
                    newPath: newPath + [.scriptBase],
                    context: &context
                ),
                subscriptScript: try subScript.map {
                    try rewriteSequence(
                        $0,
                        oldPath: oldPath + [.subscriptContent],
                        newPath: newPath + [.subscriptContent],
                        context: &context
                    )
                },
                superscriptScript: try supScript.map {
                    try rewriteSequence(
                        $0,
                        oldPath: oldPath + [.superscriptContent],
                        newPath: newPath + [.superscriptContent],
                        context: &context
                    )
                }
            )]
        case .slot(let role, let content):
            return [.slot(
                role: role,
                content: try rewriteSequence(
                    content,
                    oldPath: oldPath + [.slotContent],
                    newPath: newPath + [.slotContent],
                    context: &context
                )
            )]
        case .sine(let argument):
            return [.sine(argument: try rewriteSequence(
                argument,
                oldPath: oldPath + [.sineArgument],
                newPath: newPath + [.sineArgument],
                context: &context
            ))]
        case .cosine(let argument):
            return [.cosine(argument: try rewriteSequence(
                argument,
                oldPath: oldPath + [.cosineArgument],
                newPath: newPath + [.cosineArgument],
                context: &context
            ))]
        case .template(let template):
            let rewrittenBranches = try template.branches.map { branch in
                FormulaTemplateBranchContent(
                    branch.branch,
                    content: try rewriteSequence(
                        branch.content,
                        oldPath: oldPath + [.templateBranch(branch.branch)],
                        newPath: newPath + [.templateBranch(branch.branch)],
                        context: &context
                    )
                )
            }
            return [.template(try FormulaTemplate(kind: template.kind, branches: rewrittenBranches))]
        case .condition(let condition):
            switch condition {
            case .comparison(let relation, let lhs, let rhs):
                return [.condition(.comparison(
                    relation,
                    lhs: try rewriteSequence(
                        lhs,
                        oldPath: oldPath + [.conditionLeft],
                        newPath: newPath + [.conditionLeft],
                        context: &context
                    ),
                    rhs: try rewriteSequence(
                        rhs,
                        oldPath: oldPath + [.conditionRight],
                        newPath: newPath + [.conditionRight],
                        context: &context
                    )
                ))]
            case .allOf(let children):
                return [.condition(.allOf(try rewriteSequence(
                    children,
                    oldPath: oldPath + [.conditionItems],
                    newPath: newPath + [.conditionItems],
                    context: &context
                )))]
            case .isDefined(let expression):
                return [.condition(.isDefined(try rewriteSequence(
                    expression,
                    oldPath: oldPath + [.conditionExpression],
                    newPath: newPath + [.conditionExpression],
                    context: &context
                )))]
            }
        case .symbol, .operation, .typedOperation, .incomplete, .pi:
            return [node]
        }
    }

    private static func rewriteNumber(
        _ lexeme: String,
        oldPath: [FormulaPathComponent],
        newPath: [FormulaPathComponent],
        context: inout RewriteContext
    ) -> [FormulaNode] {
        let scalars = Array(lexeme.unicodeScalars)
        let retainedIndices = scalars.indices.filter {
            !context.scalarIsSelected(path: oldPath, offset: $0, scalarCount: scalars.count)
        }
        let retainedPrefixCounts = Self.prefixCounts(
            retainedIndices: retainedIndices,
            scalarCount: scalars.count
        )
        let anchorOffset: Int? = {
            guard context.anchor.path == oldPath,
                  case .leafOffset(let offset) = context.anchor.location else { return nil }
            return offset
        }()

        if let anchorOffset, !context.inserted.isEmpty,
           context.inserted.allSatisfy(isNumber) {
            let prefix = retainedIndices.filter { $0 < anchorOffset }
            let suffix = retainedIndices.filter { $0 >= anchorOffset }
            let insertedLexeme = context.inserted.compactMap { node -> String? in
                guard case .number(let value) = node else { return nil }
                return value
            }.joined()
            let insertedScalars = Array(insertedLexeme.unicodeScalars)
            let combinedScalars = prefix.map { scalars[$0] } + insertedScalars + suffix.map { scalars[$0] }
            let combined = String(String.UnicodeScalarView(combinedScalars))
            let parentPath = Array(newPath.dropLast())
            let newIndex = itemIndex(in: newPath) ?? 0
            let targetPath = parentPath + [.item(newIndex)]
            context.caret = FormulaAddress(
                path: targetPath,
                location: .leafOffset(prefix.count + insertedScalars.count)
            )
            for oldOffset in 1..<scalars.count where context.isOutsideSelection(
                FormulaAddress(path: oldPath, location: .leafOffset(oldOffset))
            ) {
                let targetOffset: Int
                if oldOffset < anchorOffset {
                    targetOffset = retainedPrefixCounts[oldOffset]
                } else {
                    targetOffset = prefix.count + insertedScalars.count +
                        retainedPrefixCounts[oldOffset] - retainedPrefixCounts[anchorOffset]
                }
                context.mapped[FormulaAddress(path: oldPath, location: .leafOffset(oldOffset))] =
                    Self.numberBoundary(
                        path: targetPath,
                        offset: targetOffset,
                        scalarCount: combinedScalars.count
                    )
            }
            return combined.isEmpty ? [] : [.number(combined)]
        }

        if let anchorOffset, !context.inserted.isEmpty {
            let prefix = retainedIndices.filter { $0 < anchorOffset }
            let suffix = retainedIndices.filter { $0 >= anchorOffset }
            let parentPath = Array(newPath.dropLast())
            let baseIndex = itemIndex(in: newPath) ?? 0
            var rewritten: [FormulaNode] = []
            if !prefix.isEmpty {
                rewritten.append(.number(String(String.UnicodeScalarView(prefix.map { scalars[$0] }))))
            }
            rewritten.append(contentsOf: context.inserted)
            if !suffix.isEmpty {
                rewritten.append(.number(String(String.UnicodeScalarView(suffix.map { scalars[$0] }))))
            }
            let caretBoundary = baseIndex + (prefix.isEmpty ? 0 : 1) + context.inserted.count
            context.caret = FormulaAddress(path: parentPath, location: .sequenceGap(caretBoundary))
            let leftPath = prefix.isEmpty ? nil : parentPath + [.item(baseIndex)]
            let suffixIndex = baseIndex + (prefix.isEmpty ? 0 : 1) + context.inserted.count
            let rightPath = suffix.isEmpty ? nil : parentPath + [.item(suffixIndex)]
            for oldOffset in 1..<scalars.count where context.isOutsideSelection(
                FormulaAddress(path: oldPath, location: .leafOffset(oldOffset))
            ) {
                if oldOffset < anchorOffset, let leftPath {
                    let offset = retainedPrefixCounts[oldOffset]
                    context.mapped[FormulaAddress(path: oldPath, location: .leafOffset(oldOffset))] =
                        Self.numberBoundary(
                            path: leftPath,
                            offset: offset,
                            scalarCount: prefix.count
                        )
                } else if oldOffset > anchorOffset, let rightPath {
                    let offset = retainedPrefixCounts[oldOffset] - retainedPrefixCounts[anchorOffset]
                    context.mapped[FormulaAddress(path: oldPath, location: .leafOffset(oldOffset))] =
                        Self.numberBoundary(
                            path: rightPath,
                            offset: offset,
                            scalarCount: suffix.count
                        )
                }
            }
            return rewritten
        }

        let kept = String(String.UnicodeScalarView(retainedIndices.map { scalars[$0] }))
        if let anchorOffset {
            if kept.isEmpty {
                let parentPath = Array(newPath.dropLast())
                context.caret = FormulaAddress(
                    path: parentPath,
                    location: .sequenceGap(itemIndex(in: newPath) ?? 0)
                )
            } else {
                context.caret = FormulaAddress(
                    path: newPath,
                    location: .leafOffset(retainedPrefixCounts[anchorOffset])
                )
            }
        }
        guard !kept.isEmpty else { return [] }
        for oldOffset in 1..<scalars.count where context.isOutsideSelection(
            FormulaAddress(path: oldPath, location: .leafOffset(oldOffset))
        ) {
            let targetOffset = retainedPrefixCounts[oldOffset]
            context.mapped[FormulaAddress(path: oldPath, location: .leafOffset(oldOffset))] =
                Self.numberBoundary(
                    path: newPath,
                    offset: targetOffset,
                    scalarCount: retainedIndices.count
                )
        }
        return [.number(kept)]
    }

    private static func isNumber(_ node: FormulaNode) -> Bool {
        if case .number = node { return true }
        return false
    }

    private static func itemIndex(in path: [FormulaPathComponent]) -> Int? {
        guard case .item(let index)? = path.last else { return nil }
        return index
    }

    private static func numberBoundary(
        path: [FormulaPathComponent],
        offset: Int,
        scalarCount: Int
    ) -> FormulaAddress {
        guard let itemIndex = itemIndex(in: path) else {
            return FormulaAddress(path: path, location: .leafOffset(offset))
        }
        if offset == 0 {
            return FormulaAddress(path: Array(path.dropLast()), location: .sequenceGap(itemIndex))
        }
        if offset == scalarCount {
            return FormulaAddress(path: Array(path.dropLast()), location: .sequenceGap(itemIndex + 1))
        }
        return FormulaAddress(path: path, location: .leafOffset(offset))
    }

    private static func prefixCounts(retainedIndices: [Int], scalarCount: Int) -> [Int] {
        var result: [Int] = []
        result.reserveCapacity(scalarCount + 1)
        var retainedBefore = 0
        var cursor = 0
        for offset in 0...scalarCount {
            while cursor < retainedIndices.count && retainedIndices[cursor] < offset {
                retainedBefore += 1
                cursor += 1
            }
            result.append(retainedBefore)
        }
        return result
    }
}
