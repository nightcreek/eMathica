import MathSemantics

/// A component locating a node in an Expr or Condition tree derived from Formula.
/// This path is metadata only and does not change semantic identity.
public enum FormulaSemanticPathComponent: Hashable, Sendable {
    case operand
    case leftOperand
    case rightOperand
    case comparisonOperator
    case comparisonLeftExpression
    case comparisonRightExpression
    case allOfCondition(Int)
    case isDefinedExpression
}

/// A Formula-basis-bound structural range. It contains canonical Formula positions, not text offsets.
public struct FormulaSourceRange: Hashable, Sendable {
    public let basis: FormulaBasis
    public let selection: FormulaNormalizedSelection

    fileprivate init(basis: FormulaBasis, selection: FormulaNormalizedSelection) {
        self.basis = basis
        self.selection = selection
    }
}

public struct FormulaSemanticSource: Hashable, Sendable {
    public let semanticPath: [FormulaSemanticPathComponent]
    public let range: FormulaSourceRange

    fileprivate init(semanticPath: [FormulaSemanticPathComponent], range: FormulaSourceRange) {
        self.semanticPath = semanticPath
        self.range = range
    }
}

public enum FormulaSourceMappingError: Error, Equatable, Sendable {
    /// The supplied Formula has a different FormulaBasis from the source map.
    case staleBasis

    /// The supplied scope has a different ScopeBasis from the source map.
    case staleScopeBasis
}

/// Derived links from MathSemantics Expr/Condition paths to the authoring Formula snapshot.
public struct FormulaSourceMap: Sendable {
    /// The Formula snapshot from which the structural source ranges were derived.
    public let basis: FormulaBasis

    /// The scope revision used to produce the mapped semantic expression.
    public let scopeBasis: ScopeBasis

    /// The derived links from semantic paths to Formula source ranges.
    public let entries: [FormulaSemanticSource]

    fileprivate init(basis: FormulaBasis, scopeBasis: ScopeBasis, entries: [FormulaSemanticSource]) {
        self.basis = basis
        self.scopeBasis = scopeBasis
        self.entries = entries
    }

    /// Returns mapped Formula ranges after validating both source bases.
    ///
    /// - Throws: `FormulaSourceMappingError.staleBasis` or `.staleScopeBasis` when either input changed.
    public func ranges(
        for semanticPath: [FormulaSemanticPathComponent],
        in formula: Formula,
        scope: SymbolScope
    ) throws -> [FormulaSourceRange] {
        guard formula.basis == basis else { throw FormulaSourceMappingError.staleBasis }
        guard scope.basis == scopeBasis else { throw FormulaSourceMappingError.staleScopeBasis }
        return entries.lazy
            .filter { $0.semanticPath == semanticPath }
            .map(\.range)
    }
}

public enum FormulaInterpretationCategory: Hashable, Sendable {
    case incomplete
    case ambiguous
    case unresolved
    case unsupported
    case invalidSyntax
    case constructionFailure
    case resourceLimitExceeded
    case typeMismatch
}

public enum FormulaInterpretationReason: Hashable, Sendable {
    case emptyFormula
    case emptySlot
    case incompleteNotation
    case incompleteNumber
    case missingOperand
    case adjacentExpressions
    case namedOperatorNeedsApplication(String)
    case unresolvedSymbol(String)
    case ambiguousSymbol(String)
    case unsupportedOperation(String)
    case unsupportedSubscript
    case unsupportedSlot
    case malformedNumber
    case unexpectedOperator(String)
    case numberOutOfRange
    case sourcePositionUnavailable
    case expectedExpression
    case expectedCondition
    case semanticValidationFailure
    case semanticResourceLimitExceeded(
        limit: MathSemanticsResourceLimit,
        maximum: UInt,
        observedAtLeast: UInt
    )
}

/// A source-mapped failure produced while interpreting Formula notation.
public struct FormulaInterpretationDiagnostic: Hashable, Sendable {
    public let category: FormulaInterpretationCategory
    public let reason: FormulaInterpretationReason

    /// The Formula-only structural location of the failure.
    public let source: FormulaSourceRange

    /// The scope revision against which the failure was determined.
    public let scopeBasis: ScopeBasis

    fileprivate init(
        category: FormulaInterpretationCategory,
        reason: FormulaInterpretationReason,
        source: FormulaSourceRange,
        scopeBasis: ScopeBasis
    ) {
        self.category = category
        self.reason = reason
        self.source = source
        self.scopeBasis = scopeBasis
    }

    /// Reports whether this diagnostic still describes the supplied Formula and scope snapshots.
    public func isCurrent(for formula: Formula, in scope: SymbolScope) -> Bool {
        source.basis == formula.basis && scopeBasis == scope.basis
    }
}

/// A derived MathSemantics Expr and its Formula/scope source bases.
public struct FormulaExpressionInterpretationResult: Sendable {
    /// The resolved semantic expression.
    public let expression: Expr

    /// The Formula snapshot interpreted to produce this result.
    public let basis: FormulaBasis

    /// The scope revision used to resolve all symbol references.
    public let scopeBasis: ScopeBasis

    /// Formula-layer links from expression paths back to author notation.
    public let sourceMap: FormulaSourceMap

    fileprivate init(
        expression: Expr,
        basis: FormulaBasis,
        scopeBasis: ScopeBasis,
        sourceMap: FormulaSourceMap
    ) {
        self.expression = expression
        self.basis = basis
        self.scopeBasis = scopeBasis
        self.sourceMap = sourceMap
    }

    /// Reports whether this interpretation still describes the supplied Formula and scope snapshots.
    public func isCurrent(for formula: Formula, in scope: SymbolScope) -> Bool {
        basis == formula.basis && scopeBasis == scope.basis
    }
}

/// A derived MathSemantics Condition and its Formula/scope source bases.
public struct FormulaConditionInterpretationResult: Sendable {
    public let condition: Condition
    public let basis: FormulaBasis
    public let scopeBasis: ScopeBasis
    public let sourceMap: FormulaSourceMap

    fileprivate init(condition: Condition, basis: FormulaBasis, scopeBasis: ScopeBasis, sourceMap: FormulaSourceMap) {
        self.condition = condition
        self.basis = basis
        self.scopeBasis = scopeBasis
        self.sourceMap = sourceMap
    }

    public func isCurrent(for formula: Formula, in scope: SymbolScope) -> Bool {
        basis == formula.basis && scopeBasis == scope.basis
    }
}

public enum FormulaInterpretationKind: Hashable, Sendable {
    case expression
    case condition
}

public enum FormulaInterpretationOutcome: Sendable {
    case expression(FormulaExpressionInterpretationResult)
    case condition(FormulaConditionInterpretationResult)
    case failure(FormulaInterpretationDiagnostic)
}

private struct ParsedExpression {
    let expression: Expr
    let start: Int
    let end: Int
    var sources: [FormulaSemanticSource]
}

private struct InterpretationAbort: Error {
    let category: FormulaInterpretationCategory
    let reason: FormulaInterpretationReason
    let source: FormulaSourceRange
}

private struct FormulaExpressionParser {
    let formula: Formula
    let scope: SymbolScope
    let nodes: [FormulaNode]
    let sequencePath: [FormulaPathComponent]
    var sequenceOffset = 0
    var index = 0

    mutating func parse() throws -> ParsedExpression {
        guard !nodes.isEmpty else {
            try abort(.incomplete, .emptyFormula, start: 0, end: 0)
        }

        let parsed = try parseAdditive()
        guard index == nodes.count else {
            switch nodes[index] {
            case .symbol(_), .number(_), .pi, .sine(_), .cosine(_), .fraction(_, _), .squareRoot(_), .group(_, _),
                 .superscript(_, _), .subscripted(_, _), .scripts(_, _, _), .slot(_, _):
                try abort(.ambiguous, .adjacentExpressions, start: parsed.start, end: index + 1)
            case .template(_):
                try abort(.unsupported, .unsupportedOperation("structured template"), start: index, end: index + 1)
            case .typedOperation(let operation):
                try abort(.unsupported, .unsupportedOperation(operation.glyph), start: index, end: index + 1)
            case .condition:
                try abort(.typeMismatch, .expectedExpression, start: index, end: index + 1)
            case .incomplete:
                try abort(.incomplete, .incompleteNotation, start: index, end: index + 1)
            case .operation(let token):
                if Self.isNamedOperator(token) {
                    try abort(.ambiguous, .namedOperatorNeedsApplication(token), start: index, end: index + 1)
                }
                try abort(.unsupported, .unsupportedOperation(token), start: index, end: index + 1)
            }
        }

        return parsed
    }

    private mutating func parseAdditive() throws -> ParsedExpression {
        var expression = try parseMultiplicative()
        while index < nodes.count,
              let token = operationToken(nodes[index]),
              token == "+" || token == "-" {
            let operation: BinaryOperation = token == "+" ? .add : .subtract
            index += 1
            let rhs = try parseMultiplicative()
            expression = try combine(operation, expression, rhs)
        }
        return expression
    }

    private mutating func parseMultiplicative() throws -> ParsedExpression {
        var expression = try parseUnary()
        while index < nodes.count {
            if let token = operationToken(nodes[index]), token == "*" || token == "/" {
                let operation: BinaryOperation = token == "*" ? .multiply : .divide
                index += 1
                let rhs = try parseUnary()
                expression = try combine(operation, expression, rhs)
            } else if index > 0, Self.canImplicitlyMultiply(after: nodes[index - 1], before: nodes[index]) {
                let rhs = try parsePrimary()
                expression = try combine(.multiply, expression, rhs)
            } else {
                break
            }
        }
        return expression
    }

    private static func canImplicitlyMultiply(after lhs: FormulaNode, before rhs: FormulaNode) -> Bool {
        let validLhs: Bool
        switch lhs {
        case .number, .symbol, .pi, .group, .fraction, .squareRoot, .sine, .cosine, .superscript, .template:
            validLhs = true
        default:
            validLhs = false
        }
        guard validLhs else { return false }

        switch rhs {
        case .group(delimiter: .parentheses, _):
            // Keep `f(x)` ambiguous rather than silently turning function-call notation into `f * x`.
            if case .symbol = lhs { return false }
            return true
        case .symbol, .pi, .group, .fraction, .squareRoot, .sine, .cosine, .superscript, .template:
            return true
        case .number:
            // Avoid merging adjacent raw number nodes into implicit multiplication.
            if case .number = lhs { return false }
            return true
        default:
            return false
        }
    }

    private mutating func parseUnary() throws -> ParsedExpression {
        var operators: [(token: String, index: Int)] = []
        while index < nodes.count,
              let token = operationToken(nodes[index]),
              token == "+" || token == "-" {
            operators.append((token, index))
            index += 1
        }

        var result = try parsePrimary()
        for (token, start) in operators.reversed() {
            let operation: UnaryOperation = token == "+" ? .positive : .negate
            let source = try sourceRange(start: start, end: result.end)
            let sources = [FormulaSemanticSource(semanticPath: [], range: source)] +
                result.sources.map {
                    FormulaSemanticSource(semanticPath: [.operand] + $0.semanticPath, range: $0.range)
                }
            result = ParsedExpression(
                expression: .unary(operation, result.expression),
                start: start,
                end: result.end,
                sources: sources
            )
        }
        return result
    }

    private mutating func parsePrimary() throws -> ParsedExpression {
        guard index < nodes.count else {
            try abort(.incomplete, .missingOperand, start: index, end: index)
        }

        let nodeIndex = index
        let node = nodes[nodeIndex]
        index += 1
        let outerRange = try sourceRange(start: nodeIndex, end: nodeIndex + 1)

        switch node {
        case .pi:
            return ParsedExpression(
                expression: .pi,
                start: nodeIndex,
                end: index,
                sources: [FormulaSemanticSource(semanticPath: [], range: outerRange)]
            )

        case .number(let lexeme):
            let number = try makeNumber(lexeme, source: outerRange)
            return ParsedExpression(
                expression: .number(number),
                start: nodeIndex,
                end: index,
                sources: [FormulaSemanticSource(semanticPath: [], range: outerRange)]
            )

        case .symbol(let name):
            let semanticBudget = MathSemanticsResourceBudget.firstStage
            if let observed = Self.firstExcessScalarCount(
                in: name,
                maximum: Int(semanticBudget.maximumDisplayNameLength)
            ) {
                throw InterpretationAbort(
                    category: .resourceLimitExceeded,
                    reason: .semanticResourceLimitExceeded(
                        limit: .displayNameLength,
                        maximum: semanticBudget.maximumDisplayNameLength,
                        observedAtLeast: UInt(observed)
                    ),
                    source: outerRange
                )
            }
            switch scope.lookup(named: name) {
            case .unique(let symbol):
                return ParsedExpression(
                    expression: .symbol(symbol),
                    start: nodeIndex,
                    end: index,
                    sources: [FormulaSemanticSource(semanticPath: [], range: outerRange)]
                )
            case .unresolved:
                if let product = try splitImplicitSymbolProduct(
                    named: name,
                    nodeIndex: nodeIndex,
                    endIndex: index,
                    source: outerRange
                ) {
                    return product
                }
                throw InterpretationAbort(
                    category: .unresolved,
                    reason: .unresolvedSymbol(name),
                    source: outerRange
                )
            case .ambiguous:
                throw InterpretationAbort(
                    category: .ambiguous,
                    reason: .ambiguousSymbol(name),
                    source: outerRange
                )
            }

        case .operation(let token):
            if token == "*" || token == "/" {
                throw InterpretationAbort(
                    category: .invalidSyntax,
                    reason: .unexpectedOperator(token),
                    source: outerRange
                )
            }
            if Self.isNamedOperator(token) {
                throw InterpretationAbort(
                    category: .ambiguous,
                    reason: .namedOperatorNeedsApplication(token),
                    source: outerRange
                )
            }
            if token == "+" || token == "-" {
                throw InterpretationAbort(
                    category: .invalidSyntax,
                    reason: .unexpectedOperator(token),
                    source: outerRange
                )
            }
            throw InterpretationAbort(
                category: .unsupported,
                reason: .unsupportedOperation(token),
                source: outerRange
            )

        case .typedOperation(let operation):
            let token = operation.glyph
            throw InterpretationAbort(
                category: token == "+" || token == "−" || token == "×" || token == "/" ? .invalidSyntax : .unsupported,
                reason: .unsupportedOperation(token),
                source: outerRange
            )

        case .group(_, let content):
            let parsed = try parseNested(content, suffix: .groupContent)
            return addingOuterSource(parsed, outerRange: outerRange, start: nodeIndex, end: index)

        case .fraction(let numerator, let denominator):
            let top = try parseNested(numerator, suffix: .numerator)
            let bottom = try parseNested(denominator, suffix: .denominator)
            return combine(
                .divide,
                top,
                bottom,
                outerRange: outerRange,
                start: nodeIndex,
                end: index
            )

        case .squareRoot(let radicand):
            let child = try parseNested(radicand, suffix: .radicand)
            let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)] +
                child.sources.map {
                    FormulaSemanticSource(semanticPath: [.operand] + $0.semanticPath, range: $0.range)
                }
            return ParsedExpression(
                expression: .unary(.squareRoot, child.expression),
                start: nodeIndex,
                end: index,
                sources: sources
            )

        case .sine(let argument):
            guard !argument.isEmpty else {
                throw InterpretationAbort(
                    category: .incomplete,
                    reason: .missingOperand,
                    source: try nestedEmptyRange(suffix: .sineArgument)
                )
            }
            let child = try parseNested(argument, suffix: .sineArgument)
            let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)] +
                child.sources.map {
                    FormulaSemanticSource(semanticPath: [.operand] + $0.semanticPath, range: $0.range)
                }
            return ParsedExpression(expression: .sine(child.expression), start: nodeIndex, end: index, sources: sources)

        case .cosine(let argument):
            guard !argument.isEmpty else {
                throw InterpretationAbort(
                    category: .incomplete,
                    reason: .missingOperand,
                    source: try nestedEmptyRange(suffix: .cosineArgument)
                )
            }
            let child = try parseNested(argument, suffix: .cosineArgument)
            let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)] +
                child.sources.map {
                    FormulaSemanticSource(semanticPath: [.operand] + $0.semanticPath, range: $0.range)
                }
            return ParsedExpression(expression: .cosine(child.expression), start: nodeIndex, end: index, sources: sources)

        case .superscript(let base, let script):
            let baseExpression = try parseNested(base, suffix: .scriptBase)
            let exponent = try parseNested(script, suffix: .superscriptContent)
            return combine(
                .power,
                baseExpression,
                exponent,
                outerRange: outerRange,
                start: nodeIndex,
                end: index
            )

        case .subscripted:
            throw InterpretationAbort(
                category: .unsupported,
                reason: .unsupportedSubscript,
                source: outerRange
            )

        case .scripts(let base, let subScript, let supScript):
            if subScript != nil {
                throw InterpretationAbort(
                    category: .unsupported,
                    reason: .unsupportedSubscript,
                    source: outerRange
                )
            }
            guard let supScript else {
                throw InterpretationAbort(
                    category: .incomplete,
                    reason: .incompleteNotation,
                    source: outerRange
                )
            }
            let baseExpression = try parseNested(base, suffix: .scriptBase)
            let exponent = try parseNested(supScript, suffix: .superscriptContent)
            return combine(
                .power,
                baseExpression,
                exponent,
                outerRange: outerRange,
                start: nodeIndex,
                end: index
            )

        case .slot(_, let content):
            guard !content.isEmpty else {
                let innerRange = try nestedEmptyRange(suffix: .slotContent)
                throw InterpretationAbort(category: .incomplete, reason: .emptySlot, source: innerRange)
            }
            throw InterpretationAbort(
                category: .unsupported,
                reason: .unsupportedSlot,
                source: outerRange
            )

        case .incomplete:
            throw InterpretationAbort(
                category: .incomplete,
                reason: .incompleteNotation,
                source: outerRange
            )

        case .condition:
            throw InterpretationAbort(
                category: .typeMismatch,
                reason: .expectedExpression,
                source: outerRange
            )

        case .template(let template):
            return try parseTemplate(template, nodeIndex: nodeIndex, outerRange: outerRange)
        }
    }

    @inline(never)
    private mutating func parseTemplate(
        _ template: FormulaTemplate,
        nodeIndex: Int,
        outerRange: FormulaSourceRange
    ) throws -> ParsedExpression {
        if template.kind == .logarithmWithBase,
           let base = template.content(for: .lower),
           let argument = template.content(for: .argument) {
            guard !base.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.lower)))
            }
            guard !argument.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.argument)))
            }
            let parsedBase = try parseNested(base, suffix: .templateBranch(.lower))
            let parsedArgument = try parseNested(argument, suffix: .templateBranch(.argument))
            let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)]
                + parsedBase.sources.map { FormulaSemanticSource(semanticPath: [.leftOperand] + $0.semanticPath, range: $0.range) }
                + parsedArgument.sources.map { FormulaSemanticSource(semanticPath: [.rightOperand] + $0.semanticPath, range: $0.range) }
            return ParsedExpression(
                expression: .logarithm(base: parsedBase.expression, argument: parsedArgument.expression),
                start: nodeIndex,
                end: index,
                sources: sources
            )
        }
        if case .application(let function) = template.kind,
           function == .minimum || function == .maximum,
           let first = template.content(for: .component(0)),
           let second = template.content(for: .component(1)) {
            guard !first.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.component(0))))
            }
            guard !second.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.component(1))))
            }
            let parsedFirst = try parseNested(first, suffix: .templateBranch(.component(0)))
            let parsedSecond = try parseNested(second, suffix: .templateBranch(.component(1)))
            let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)]
                + parsedFirst.sources.map { FormulaSemanticSource(semanticPath: [.leftOperand] + $0.semanticPath, range: $0.range) }
                + parsedSecond.sources.map { FormulaSemanticSource(semanticPath: [.rightOperand] + $0.semanticPath, range: $0.range) }
            let expression: Expr = function == .minimum
                ? .minimum(parsedFirst.expression, parsedSecond.expression)
                : .maximum(parsedFirst.expression, parsedSecond.expression)
            return ParsedExpression(expression: expression, start: nodeIndex, end: index, sources: sources)
        }
        if case .application(let function) = template.kind,
           function == .sine || function == .cosine || function == .tangent || function == .hyperbolicSine || function == .hyperbolicCosine || function == .hyperbolicTangent || function == .arctangent || function == .exponential || function == .naturalLog || function == .absoluteValue || function == .floor || function == .ceiling || function == .sign,
           let argument = template.content(for: .argument) {
            guard !argument.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.argument)))
            }
            let child = try parseNested(argument, suffix: .templateBranch(.argument))
            let expression: Expr
            switch function {
            case .sine: expression = .sine(child.expression)
            case .cosine: expression = .cosine(child.expression)
            case .tangent: expression = .tangent(child.expression)
            case .hyperbolicSine: expression = .hyperbolicSine(child.expression)
            case .hyperbolicCosine: expression = .hyperbolicCosine(child.expression)
            case .hyperbolicTangent: expression = .hyperbolicTangent(child.expression)
            case .arctangent: expression = .arctangent(child.expression)
            case .exponential: expression = .exponential(child.expression)
            case .naturalLog: expression = .naturalLogarithm(child.expression)
            case .absoluteValue: expression = .absoluteValue(child.expression)
            case .floor: expression = .floor(child.expression)
            case .ceiling: expression = .ceiling(child.expression)
            case .sign: expression = .sign(child.expression)
            default:
                throw InterpretationAbort(
                    category: .unsupported,
                    reason: .unsupportedOperation(function.rawValue),
                    source: outerRange
                )
            }
            let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)] +
                child.sources.map { FormulaSemanticSource(semanticPath: [.operand] + $0.semanticPath, range: $0.range) }
            return ParsedExpression(expression: expression, start: nodeIndex, end: index, sources: sources)
        }
        if case .power(let form) = template.kind,
           let base = template.content(for: .base) {
            guard !base.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.base)))
            }
            let parsedBase = try parseNested(base, suffix: .templateBranch(.base))
            let parsedExponent: ParsedExpression
            switch form {
            case .square:
                parsedExponent = ParsedExpression(expression: .number(try ExactNumber(decimalLexeme: "2")),
                                                  start: nodeIndex, end: index, sources: [])
            case .cube:
                parsedExponent = ParsedExpression(expression: .number(try ExactNumber(decimalLexeme: "3")),
                                                  start: nodeIndex, end: index, sources: [])
            case .reciprocal:
                parsedExponent = ParsedExpression(
                    expression: .unary(.negate, .number(try ExactNumber(decimalLexeme: "1"))),
                    start: nodeIndex, end: index, sources: []
                )
            case .general:
                guard let exponent = template.content(for: .exponent), !exponent.isEmpty else {
                    throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                              source: try nestedEmptyRange(suffix: .templateBranch(.exponent)))
                }
                parsedExponent = try parseNested(exponent, suffix: .templateBranch(.exponent))
            }
            return combine(.power, parsedBase, parsedExponent, outerRange: outerRange, start: nodeIndex, end: index)
        }
        if template.kind == .cubeRoot,
           let radicand = template.content(for: .radicand) {
            guard !radicand.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.radicand)))
            }
            let parsedRadicand = try parseNested(radicand, suffix: .templateBranch(.radicand))
            let oneThird = Expr.binary(.divide, .number(try ExactNumber(decimalLexeme: "1")),
                                        .number(try ExactNumber(decimalLexeme: "3")))
            let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)]
                + parsedRadicand.sources.map { FormulaSemanticSource(semanticPath: [.leftOperand] + $0.semanticPath, range: $0.range) }
            return ParsedExpression(expression: .binary(.power, parsedRadicand.expression, oneThird),
                                    start: nodeIndex, end: index, sources: sources)
        }
        if template.kind == .indexedRoot,
           let rootIndex = template.content(for: .rootIndex),
           let radicand = template.content(for: .radicand) {
            guard !rootIndex.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.rootIndex)))
            }
            guard !radicand.isEmpty else {
                throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                          source: try nestedEmptyRange(suffix: .templateBranch(.radicand)))
            }
            let parsedIndex = try parseNested(rootIndex, suffix: .templateBranch(.rootIndex))
            let parsedRadicand = try parseNested(radicand, suffix: .templateBranch(.radicand))
            let reciprocalIndex = Expr.binary(.divide, .number(try ExactNumber(decimalLexeme: "1")), parsedIndex.expression)
            let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)]
                + parsedRadicand.sources.map { FormulaSemanticSource(semanticPath: [.leftOperand] + $0.semanticPath, range: $0.range) }
                + parsedIndex.sources.map { FormulaSemanticSource(semanticPath: [.rightOperand, .rightOperand] + $0.semanticPath, range: $0.range) }
            return ParsedExpression(expression: .binary(.power, parsedRadicand.expression, reciprocalIndex),
                                    start: nodeIndex, end: index, sources: sources)
        }
        throw InterpretationAbort(category: .unsupported, reason: .unsupportedOperation("structured template"), source: outerRange)
    }

    private func splitImplicitSymbolProduct(
        named name: String,
        nodeIndex: Int,
        endIndex: Int,
        source outerRange: FormulaSourceRange
    ) throws -> ParsedExpression? {
        let scalars = Array(name)
        guard scalars.count > 1 else { return nil }
        var factors: [Symbol] = []
        factors.reserveCapacity(scalars.count)
        for ch in scalars {
            let part = String(ch)
            switch scope.lookup(named: part) {
            case .unique(let symbol):
                factors.append(symbol)
            case .unresolved:
                return nil
            case .ambiguous:
                throw InterpretationAbort(
                    category: .ambiguous,
                    reason: .ambiguousSymbol(part),
                    source: outerRange
                )
            }
        }
        var current = ParsedExpression(
            expression: .symbol(factors[0]),
            start: nodeIndex,
            end: endIndex,
            sources: [FormulaSemanticSource(semanticPath: [], range: outerRange)]
        )
        for factor in factors.dropFirst() {
            let rhs = ParsedExpression(
                expression: .symbol(factor),
                start: nodeIndex,
                end: endIndex,
                sources: [FormulaSemanticSource(semanticPath: [], range: outerRange)]
            )
            current = try combine(.multiply, current, rhs)
        }
        return current
    }

    private func operationToken(_ node: FormulaNode) -> String? {
        switch node {
        case .operation(let token):
            switch token {
            case "−": "-"
            case "×", "·": "*"
            case "÷": "/"
            default: token
            }
        case .typedOperation(let operation):
            switch operation {
            case .add: "+"
            case .subtract: "-"
            case .multiply, .dot: "*"
            case .divide: "/"
            default: operation.glyph
            }
        default: nil
        }
    }

    private mutating func parseNested(
        _ nested: [FormulaNode],
        suffix: FormulaPathComponent
    ) throws -> ParsedExpression {
        let nestedPath = sequencePath + [.item(sequenceOffset + index - 1), suffix]
        var parser = FormulaExpressionParser(
            formula: formula,
            scope: scope,
            nodes: nested,
            sequencePath: nestedPath
        )
        return try parser.parse()
    }

    private func addingOuterSource(
        _ expression: ParsedExpression,
        outerRange: FormulaSourceRange,
        start: Int,
        end: Int
    ) -> ParsedExpression {
        ParsedExpression(
            expression: expression.expression,
            start: start,
            end: end,
            sources: expression.sources + [FormulaSemanticSource(semanticPath: [], range: outerRange)]
        )
    }

    private func combine(
        _ operation: BinaryOperation,
        _ lhs: ParsedExpression,
        _ rhs: ParsedExpression
    ) throws -> ParsedExpression {
        let range = try sourceRange(start: lhs.start, end: rhs.end)
        return combine(operation, lhs, rhs, outerRange: range, start: lhs.start, end: rhs.end)
    }

    private func combine(
        _ operation: BinaryOperation,
        _ lhs: ParsedExpression,
        _ rhs: ParsedExpression,
        outerRange: FormulaSourceRange,
        start: Int,
        end: Int
    ) -> ParsedExpression {
        let sources = [FormulaSemanticSource(semanticPath: [], range: outerRange)] +
            lhs.sources.map {
                FormulaSemanticSource(semanticPath: [.leftOperand] + $0.semanticPath, range: $0.range)
            } + rhs.sources.map {
                FormulaSemanticSource(semanticPath: [.rightOperand] + $0.semanticPath, range: $0.range)
            }
        return ParsedExpression(
            expression: .binary(operation, lhs.expression, rhs.expression),
            start: start,
            end: end,
            sources: sources
        )
    }

    private func sourceRange(start: Int, end: Int) throws -> FormulaSourceRange {
        let lower = try formula.position(at: FormulaAddress(
            path: sequencePath,
            location: .sequenceGap(sequenceOffset + start)
        ))
        let upper = try formula.position(at: FormulaAddress(
            path: sequencePath,
            location: .sequenceGap(sequenceOffset + end)
        ))
        let selection = try formula.normalize(FormulaSelection(anchor: lower, focus: upper))
        return FormulaSourceRange(basis: formula.basis, selection: selection)
    }

    private func nestedEmptyRange(suffix: FormulaPathComponent) throws -> FormulaSourceRange {
        let nestedPath = sequencePath + [.item(sequenceOffset + index - 1), suffix]
        let position = try formula.position(at: FormulaAddress(
            path: nestedPath,
            location: .sequenceGap(0)
        ))
        let selection = try formula.normalize(FormulaSelection(anchor: position, focus: position))
        return FormulaSourceRange(basis: formula.basis, selection: selection)
    }

    private func makeNumber(_ lexeme: String, source: FormulaSourceRange) throws -> ExactNumber {
        let semanticBudget = MathSemanticsResourceBudget.firstStage
        if let observed = Self.firstExcessScalarCount(
            in: lexeme,
            maximum: Int(semanticBudget.maximumNumericLexemeLength)
        ) {
            throw InterpretationAbort(
                category: .resourceLimitExceeded,
                reason: .semanticResourceLimitExceeded(
                    limit: .numericLexemeLength,
                    maximum: semanticBudget.maximumNumericLexemeLength,
                    observedAtLeast: UInt(observed)
                ),
                source: source
            )
        }

        switch Self.numberLexemeState(lexeme) {
        case .valid:
            do {
                return try ExactNumber(decimalLexeme: lexeme, using: semanticBudget)
            } catch let error as MathSemanticsConstructionError {
                switch error {
                case .resourceLimitExceeded(let limit):
                    throw InterpretationAbort(
                        category: .resourceLimitExceeded,
                        reason: .semanticResourceLimitExceeded(
                            limit: limit.limit,
                            maximum: limit.maximum,
                            observedAtLeast: limit.observedAtLeast
                        ),
                        source: source
                    )
                case .numberOutOfRange:
                    throw InterpretationAbort(
                        category: .constructionFailure,
                        reason: .numberOutOfRange,
                        source: source
                    )
                default:
                    throw InterpretationAbort(
                        category: .constructionFailure,
                        reason: .semanticValidationFailure,
                        source: source
                    )
                }
            } catch {
                throw InterpretationAbort(
                    category: .constructionFailure,
                    reason: .numberOutOfRange,
                    source: source
                )
            }
        case .incomplete:
            throw InterpretationAbort(category: .incomplete, reason: .incompleteNumber, source: source)
        case .invalid:
            throw InterpretationAbort(category: .invalidSyntax, reason: .malformedNumber, source: source)
        }
    }

    private static func firstExcessScalarCount(in value: String, maximum: Int) -> Int? {
        var count = 0
        for _ in value.unicodeScalars {
            guard count < maximum else { return maximum + 1 }
            count += 1
        }
        return nil
    }

    private enum NumberLexemeState {
        case valid
        case incomplete
        case invalid
    }

    private static func numberLexemeState(_ lexeme: String) -> NumberLexemeState {
        let parts = lexeme.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let whole = parts.first,
              !whole.isEmpty, whole.utf8.allSatisfy({ (48...57).contains($0) }) else {
            return .invalid
        }
        guard parts.count == 2 else { return .valid }
        guard !parts[1].isEmpty else { return .incomplete }
        return parts[1].utf8.allSatisfy { (48...57).contains($0) } ? .valid : .invalid
    }

    private static func isNamedOperator(_ token: String) -> Bool {
        token == "sin" || token == "cos"
    }

    private func abort(
        _ category: FormulaInterpretationCategory,
        _ reason: FormulaInterpretationReason,
        start: Int,
        end: Int
    ) throws -> Never {
        throw InterpretationAbort(category: category, reason: reason, source: try sourceRange(start: start, end: end))
    }
}

private struct ParsedCondition {
    let condition: Condition
    var sources: [FormulaSemanticSource]
}

private struct FormulaConditionParser {
    let formula: Formula
    let scope: SymbolScope

    func parse() throws -> ParsedCondition {
        guard !formula.content.isEmpty else {
            throw InterpretationAbort(
                category: .incomplete,
                reason: .emptyFormula,
                source: try sourceRange(sequencePath: [], start: 0, end: 0)
            )
        }
        let relations = formula.content.enumerated().compactMap { index, node -> (Int, FormulaComparisonOperator)? in
            guard case .typedOperation(let op) = node, let comparison = op.comparison else { return nil }
            return (index, comparison)
        }
        if let (index, relation) = relations.first {
            switch relations.count {
            case 1:
                return try parseLinearComparison(index: index, relation: relation)
            case 2:
                return try parseLinearInequalityChain(first: (index, relation), second: relations[1])
            default:
                throw InterpretationAbort(category: .unsupported, reason: .unsupportedOperation("chained comparison"),
                                          source: try sourceRange(sequencePath: [], start: 0, end: formula.content.count))
            }
        }
        guard formula.content.count == 1,
              case .condition(let notation) = formula.content[0] else {
            throw InterpretationAbort(
                category: .typeMismatch,
                reason: .expectedCondition,
                source: try sourceRange(sequencePath: [], start: 0, end: formula.content.count)
            )
        }

        let rootPath: [FormulaPathComponent] = [.item(0)]
        let rootRange = try sourceRange(sequencePath: [], start: 0, end: 1)
        return try parse(notation, nodePath: rootPath, wrapperRange: rootRange)
    }

    /// A bounded monotone pair such as 0 < x ≤ 1 is a conjunction, not an expression.
    /// Parse the shared operand once, then copy its source links to both semantic uses.
    private func parseLinearInequalityChain(
        first: (index: Int, relation: FormulaComparisonOperator),
        second: (index: Int, relation: FormulaComparisonOperator)
    ) throws -> ParsedCondition {
        let count = formula.content.count
        let bounds = [0..<first.index, (first.index + 1)..<second.index, (second.index + 1)..<count]
        for operand in bounds where operand.isEmpty {
            throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                source: try sourceRange(sequencePath: [], start: operand.lowerBound, end: operand.lowerBound))
        }

        func direction(_ relation: FormulaComparisonOperator) -> Bool? {
            switch relation {
            case .lessThan, .lessThanOrEqual: return true
            case .greaterThan, .greaterThanOrEqual: return false
            case .equal, .notEqual: return nil
            }
        }
        guard let directionOfFirst = direction(first.relation),
              direction(second.relation) == directionOfFirst else {
            throw InterpretationAbort(category: .unsupported, reason: .unsupportedOperation("chained comparison"),
                source: try sourceRange(sequencePath: [], start: 0, end: count))
        }

        let operands = try bounds.map { range in
            var parser = FormulaExpressionParser(formula: formula, scope: scope,
                nodes: Array(formula.content[range]), sequencePath: [], sequenceOffset: range.lowerBound)
            return try parser.parse()
        }
        var sources = [FormulaSemanticSource(semanticPath: [],
            range: try sourceRange(sequencePath: [], start: 0, end: count))]
        var conditions: [Condition] = []
        for (i, comparison) in [first, second].enumerated() {
            let path: [FormulaSemanticPathComponent] = [.allOfCondition(i)]
            conditions.append(.comparison(comparison.relation.semanticRelation, operands[i].expression, operands[i + 1].expression))
            sources.append(FormulaSemanticSource(semanticPath: path,
                range: try sourceRange(sequencePath: [], start: bounds[i].lowerBound, end: bounds[i + 1].upperBound)))
            sources.append(FormulaSemanticSource(semanticPath: path + [.comparisonOperator],
                range: try sourceRange(sequencePath: [], start: comparison.index, end: comparison.index + 1)))
            for (operand, side) in [(operands[i], FormulaSemanticPathComponent.comparisonLeftExpression),
                                    (operands[i + 1], .comparisonRightExpression)] {
                sources.append(contentsOf: operand.sources.map {
                    FormulaSemanticSource(semanticPath: path + [side] + $0.semanticPath, range: $0.range)
                })
            }
        }
        return ParsedCondition(condition: .allOf(conditions), sources: sources)
    }

    private func parseLinearComparison(index: Int, relation: FormulaComparisonOperator) throws -> ParsedCondition {
        let count = formula.content.count
        for missing in [index == 0 ? 0 : nil, index + 1 == count ? count : nil].compactMap({ $0 }) {
            throw InterpretationAbort(category: .incomplete, reason: .missingOperand,
                                      source: try sourceRange(sequencePath: [], start: missing, end: missing))
        }
        var lhs = FormulaExpressionParser(formula: formula, scope: scope, nodes: Array(formula.content[..<index]), sequencePath: [])
        var rhs = FormulaExpressionParser(formula: formula, scope: scope, nodes: Array(formula.content[(index + 1)...]),
                                          sequencePath: [], sequenceOffset: index + 1)
        let left = try lhs.parse(), right = try rhs.parse()
        let sources = [
            FormulaSemanticSource(semanticPath: [], range: try sourceRange(sequencePath: [], start: 0, end: count)),
            FormulaSemanticSource(semanticPath: [.comparisonOperator],
                                  range: try sourceRange(sequencePath: [], start: index, end: index + 1))
        ] + left.sources.map {
            FormulaSemanticSource(semanticPath: [.comparisonLeftExpression] + $0.semanticPath, range: $0.range)
        } + right.sources.map {
            FormulaSemanticSource(semanticPath: [.comparisonRightExpression] + $0.semanticPath, range: $0.range)
        }
        return ParsedCondition(condition: .comparison(relation.semanticRelation, left.expression, right.expression), sources: sources)
    }

    private func parse(
        _ notation: FormulaConditionNode,
        nodePath: [FormulaPathComponent],
        wrapperRange: FormulaSourceRange
    ) throws -> ParsedCondition {
        switch notation {
        case .comparison(let relation, let lhsNodes, let rhsNodes):
            let lhsPath = nodePath + [.conditionLeft]
            let rhsPath = nodePath + [.conditionRight]
            let lhs = try parseExpression(lhsNodes, sequencePath: lhsPath, emptySourcePath: lhsPath)
            let rhs = try parseExpression(rhsNodes, sequencePath: rhsPath, emptySourcePath: rhsPath)
            let sources = [
                FormulaSemanticSource(semanticPath: [], range: wrapperRange),
                // The typed comparison operator is part of the Formula condition node, so its
                // source is that structural node's range rather than a text/glyph offset.
                FormulaSemanticSource(semanticPath: [.comparisonOperator], range: wrapperRange),
            ] + lhs.sources.map {
                FormulaSemanticSource(semanticPath: [.comparisonLeftExpression] + $0.semanticPath, range: $0.range)
            } + rhs.sources.map {
                FormulaSemanticSource(semanticPath: [.comparisonRightExpression] + $0.semanticPath, range: $0.range)
            }
            return ParsedCondition(
                condition: .comparison(relation.semanticRelation, lhs.expression, rhs.expression),
                sources: sources
            )

        case .allOf(let children):
            let childrenPath = nodePath + [.conditionItems]
            var conditions: [Condition] = []
            var sources = [FormulaSemanticSource(semanticPath: [], range: wrapperRange)]
            for (index, child) in children.enumerated() {
                guard case .condition(let childNotation) = child else {
                    throw InterpretationAbort(
                        category: .invalidSyntax,
                        reason: .expectedCondition,
                        source: try sourceRange(sequencePath: childrenPath, start: index, end: index + 1)
                    )
                }
                let childPath = childrenPath + [.item(index)]
                let childRange = try sourceRange(sequencePath: childrenPath, start: index, end: index + 1)
                let parsed = try parse(childNotation, nodePath: childPath, wrapperRange: childRange)
                conditions.append(parsed.condition)
                sources.append(contentsOf: parsed.sources.map {
                    FormulaSemanticSource(
                        semanticPath: [.allOfCondition(index)] + $0.semanticPath,
                        range: $0.range
                    )
                })
            }
            return ParsedCondition(condition: .allOf(conditions), sources: sources)

        case .isDefined(let expressionNodes):
            let expressionPath = nodePath + [.conditionExpression]
            let parsed = try parseExpression(
                expressionNodes,
                sequencePath: expressionPath,
                emptySourcePath: expressionPath
            )
            let sources = [FormulaSemanticSource(semanticPath: [], range: wrapperRange)] +
                parsed.sources.map {
                    FormulaSemanticSource(semanticPath: [.isDefinedExpression] + $0.semanticPath, range: $0.range)
                }
            return ParsedCondition(condition: .isDefined(parsed.expression), sources: sources)
        }
    }

    private func parseExpression(
        _ nodes: [FormulaNode],
        sequencePath: [FormulaPathComponent],
        emptySourcePath: [FormulaPathComponent]
    ) throws -> ParsedExpression {
        guard !nodes.isEmpty else {
            let position = try formula.position(at: FormulaAddress(path: emptySourcePath, location: .sequenceGap(0)))
            let selection = try formula.normalize(FormulaSelection(anchor: position, focus: position))
            throw InterpretationAbort(
                category: .incomplete,
                reason: .missingOperand,
                source: FormulaSourceRange(basis: formula.basis, selection: selection)
            )
        }
        var parser = FormulaExpressionParser(
            formula: formula,
            scope: scope,
            nodes: nodes,
            sequencePath: sequencePath
        )
        return try parser.parse()
    }

    private func sourceRange(
        sequencePath: [FormulaPathComponent],
        start: Int,
        end: Int
    ) throws -> FormulaSourceRange {
        let lower = try formula.position(at: FormulaAddress(path: sequencePath, location: .sequenceGap(start)))
        let upper = try formula.position(at: FormulaAddress(path: sequencePath, location: .sequenceGap(end)))
        return FormulaSourceRange(
            basis: formula.basis,
            selection: try formula.normalize(FormulaSelection(anchor: lower, focus: upper))
        )
    }
}

private extension FormulaComparisonOperator {
    var semanticRelation: ComparisonRelation {
        switch self {
        case .equal: .equal
        case .notEqual: .notEqual
        case .lessThan: .lessThan
        case .lessThanOrEqual: .lessThanOrEqual
        case .greaterThan: .greaterThan
        case .greaterThanOrEqual: .greaterThanOrEqual
        }
    }
}

public extension Formula {
    /// Interprets Formula under an explicit expected semantic kind and uniquely resolved scope.
    ///
    /// This does not create declarations, infer implicit multiplication, evaluate, simplify,
    /// coerce Expr to Condition, or infer a generic function call.
    func interpret(as kind: FormulaInterpretationKind, in scope: SymbolScope) -> FormulaInterpretationOutcome {
        do {
            switch kind {
            case .expression:
                if let index = content.firstIndex(where: {
                    if case .typedOperation(let op) = $0 { return op.comparison != nil }
                    return false
                }) {
                    let start = try position(at: .init(location: .sequenceGap(index)))
                    let end = try position(at: .init(location: .sequenceGap(index + 1)))
                    throw InterpretationAbort(category: .typeMismatch, reason: .expectedExpression,
                                              source: .init(basis: basis, selection: try normalize(.init(anchor: start, focus: end))))
                }
                var parser = FormulaExpressionParser(formula: self, scope: scope, nodes: content, sequencePath: [])
                let parsed = try parser.parse()
                try scope.validate(parsed.expression, using: .firstStage)
                let sourceMap = FormulaSourceMap(basis: basis, scopeBasis: scope.basis, entries: parsed.sources)
                return .expression(FormulaExpressionInterpretationResult(
                    expression: parsed.expression,
                    basis: basis,
                    scopeBasis: scope.basis,
                    sourceMap: sourceMap
                ))

            case .condition:
                let parsed = try FormulaConditionParser(formula: self, scope: scope).parse()
                try scope.validate(parsed.condition, using: .firstStage)
                let sourceMap = FormulaSourceMap(basis: basis, scopeBasis: scope.basis, entries: parsed.sources)
                return .condition(FormulaConditionInterpretationResult(
                    condition: parsed.condition,
                    basis: basis,
                    scopeBasis: scope.basis,
                    sourceMap: sourceMap
                ))
            }
        } catch let abort as InterpretationAbort {
            return .failure(FormulaInterpretationDiagnostic(
                category: abort.category,
                reason: abort.reason,
                source: abort.source,
                scopeBasis: scope.basis
            ))
        } catch let error as MathSemanticsValidationError {
            let fallback = fallbackSourceRange()
            let category: FormulaInterpretationCategory
            let reason: FormulaInterpretationReason
            switch error {
            case .resourceLimitExceeded(let limit):
                category = .resourceLimitExceeded
                reason = .semanticResourceLimitExceeded(
                    limit: limit.limit,
                    maximum: limit.maximum,
                    observedAtLeast: limit.observedAtLeast
                )
            case .invalidReference:
                category = .constructionFailure
                reason = .semanticValidationFailure
            }
            return .failure(FormulaInterpretationDiagnostic(
                category: category,
                reason: reason,
                source: fallback,
                scopeBasis: scope.basis
            ))
        } catch {
            let fallback = fallbackSourceRange()
            return .failure(FormulaInterpretationDiagnostic(
                category: .constructionFailure,
                reason: .sourcePositionUnavailable,
                source: fallback,
                scopeBasis: scope.basis
            ))
        }
    }

    private func fallbackSourceRange() -> FormulaSourceRange {
        guard let start = try? position(at: FormulaAddress(location: .sequenceGap(0))),
              let end = try? position(at: FormulaAddress(location: .sequenceGap(content.count))),
              let selection = try? normalize(FormulaSelection(anchor: start, focus: end)) else {
            preconditionFailure("Formula must expose canonical root boundary stops")
        }
        return FormulaSourceRange(basis: basis, selection: selection)
    }
}
