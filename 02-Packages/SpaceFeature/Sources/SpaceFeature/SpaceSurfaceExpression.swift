import Foundation
import Formula
import MathSemantics
import NumericalComputation

/// A parsed scalar surface expression tied to its Formula and symbol-scope snapshot.
public struct SpaceSurfaceExpression: Sendable {
    /// The Formula notation produced from the user's infix input.
    public let formula: Formula
    /// The interpreted mathematical expression used for numerical evaluation.
    public let expression: Expr
    /// The declaration identity used for x-coordinate evaluations.
    public let x: Symbol
    /// The declaration identity used for y-coordinate evaluations.
    public let y: Symbol
    /// The original infix text shown alongside the rendered surface.
    public let sourceText: String

    /// Evaluates this accepted surface at one finite mathematical coordinate pair.
    public func evaluate(xValue: Double, yValue: Double) -> RealScalarEvaluation {
        guard xValue.isFinite, yValue.isFinite else { return .numericalFailure }
        return RealScalarEvaluator().evaluate(
            expression,
            bindings: [x: xValue, y: yValue]
        )
    }

    fileprivate init(formula: Formula, expression: Expr, x: Symbol, y: Symbol, sourceText: String) {
        self.formula = formula
        self.expression = expression
        self.x = x
        self.y = y
        self.sourceText = sourceText
    }
}

/// A source or Formula interpretation error from the initial infix surface editor.
public enum SpaceSurfaceExpressionError: Error, Equatable, Sendable, CustomStringConvertible {
    case unexpectedCharacter(Character, position: Int)
    case expectedExpression(position: Int)
    case expectedClosingParenthesis(position: Int)
    case expectedArgumentSeparator(position: Int)
    case unexpectedTrailingInput(position: Int)
    case unsupportedFormula(String)

    public var description: String {
        switch self {
        case .unexpectedCharacter(let character, let position):
            "Unexpected character ‘\(character)’ at position \(position + 1)."
        case .expectedExpression(let position):
            "Expected a number, x, y, pi, sin(...), cos(...), tan(...), sinh(...), cosh(...), tanh(...), arctan(...), exp(...), ln(...), abs(...), floor(...), ceil(...), sgn(...), min(a, b), max(a, b), log(base, argument), sqrt(...), or a parenthesized expression at position \(position + 1)."
        case .expectedClosingParenthesis(let position):
            "Expected ‘)’ at position \(position + 1)."
        case .expectedArgumentSeparator(let position):
            "Expected ‘,’ between the logarithm base and argument at position \(position + 1)."
        case .unexpectedTrailingInput(let position):
            "Unexpected input at position \(position + 1)."
        case .unsupportedFormula(let message):
            "The expression could not be interpreted: \(message)"
        }
    }
}

/// Converts the initial textual infix surface syntax into the existing Formula contract.
public enum SpaceSurfaceExpressionParser {
    /// Parses supported infix notation and interprets it as a MathSemantics `Expr`.
    ///
    /// Supported inputs include numbers, `x`, `y`, `pi`, `sin`, `cos`, `tan`, `exp`, `ln`, `abs`, `log(base, argument)`, `sqrt`, parentheses, and
    /// `+`, `-`, `*`, `/`, and `^`. Multiplication must be explicit.
    public static func parse(_ source: String) throws -> SpaceSurfaceExpression {
        var parser = InfixFormulaParser(source: source)
        let notation = try parser.parse()
        let formula = try SpaceFormulaDiagnosticDescription.makeFormula(content: notation)

        return try parse(formula, sourceText: source.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Interprets an already-authored Formula without converting its structure to infix text.
    /// `sourceText` is display metadata for the current host, not an input to mathematical meaning.
    public static func parse(_ formula: Formula, sourceText: String = "Structured Formula") throws -> SpaceSurfaceExpression {

        var scope = SymbolScope()
        let xDeclaration = try scope.addingDeclaration(named: "x")
        scope = xDeclaration.scope
        let yDeclaration = try scope.addingDeclaration(named: "y")
        scope = yDeclaration.scope
        let x = try scope.symbol(for: xDeclaration.declaration)
        let y = try scope.symbol(for: yDeclaration.declaration)

        let interpretation = formula.interpret(as: .expression, in: scope)
        let result: FormulaExpressionInterpretationResult
        switch interpretation {
        case .expression(let interpreted) where interpreted.isCurrent(for: formula, in: scope):
            result = interpreted
        case .failure(let diagnostic):
            throw SpaceSurfaceExpressionError.unsupportedFormula(
                SpaceFormulaDiagnosticDescription.message(for: diagnostic.reason)
            )
        case .expression, .condition:
            throw SpaceSurfaceExpressionError.unsupportedFormula("Expected a scalar expression.")
        }

        return SpaceSurfaceExpression(
            formula: formula,
            expression: result.expression,
            x: x,
            y: y,
            sourceText: sourceText
        )
    }
}

/// A saved explicit-surface author definition. The sampled grid is derived and omitted.
public struct SpaceExplicitSurfaceDocument: Equatable, Sendable, Codable {
    public let id: UUID
    public let formula: Formula
    public let xLowerFormula: Formula
    public let xUpperFormula: Formula
    public let yLowerFormula: Formula
    public let yUpperFormula: Formula
    public let subdivisions: Int

    public init(
        id: UUID = UUID(), formula: Formula,
        xLowerFormula: Formula, xUpperFormula: Formula,
        yLowerFormula: Formula, yUpperFormula: Formula,
        subdivisions: Int
    ) throws {
        guard (2...256).contains(subdivisions) else {
            throw SpaceExplicitSurfaceDocumentError.invalidResolution
        }
        _ = try SpaceSurfaceExpressionParser.parse(formula)
        let xLower = try SpaceFormulaRealParser.parseFiniteConstant(xLowerFormula)
        let xUpper = try SpaceFormulaRealParser.parseFiniteConstant(xUpperFormula)
        let yLower = try SpaceFormulaRealParser.parseFiniteConstant(yLowerFormula)
        let yUpper = try SpaceFormulaRealParser.parseFiniteConstant(yUpperFormula)
        guard xLower < xUpper, yLower < yUpper else {
            throw SpaceExplicitSurfaceDocumentError.invalidDomain
        }
        guard SpaceSamplingCoordinateSequence.make(for: xLower...xUpper, subdivisions: subdivisions) != nil,
              SpaceSamplingCoordinateSequence.make(for: yLower...yUpper, subdivisions: subdivisions) != nil else {
            throw SpaceExplicitSurfaceDocumentError.invalidDomain
        }
        self.id = id
        self.formula = formula
        self.xLowerFormula = xLowerFormula
        self.xUpperFormula = xUpperFormula
        self.yLowerFormula = yLowerFormula
        self.yUpperFormula = yUpperFormula
        self.subdivisions = subdivisions
    }

    private enum CodingKeys: String, CodingKey {
        case id, formula, xLowerFormula, xUpperFormula, yLowerFormula, yUpperFormula, subdivisions
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: values.decode(UUID.self, forKey: .id),
                formula: values.decode(Formula.self, forKey: .formula),
                xLowerFormula: values.decode(Formula.self, forKey: .xLowerFormula),
                xUpperFormula: values.decode(Formula.self, forKey: .xUpperFormula),
                yLowerFormula: values.decode(Formula.self, forKey: .yLowerFormula),
                yUpperFormula: values.decode(Formula.self, forKey: .yUpperFormula),
                subdivisions: values.decode(Int.self, forKey: .subdivisions)
            )
        } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid explicit surface definition"))
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.formula.content == rhs.formula.content
            && lhs.xLowerFormula.content == rhs.xLowerFormula.content
            && lhs.xUpperFormula.content == rhs.xUpperFormula.content
            && lhs.yLowerFormula.content == rhs.yLowerFormula.content
            && lhs.yUpperFormula.content == rhs.yUpperFormula.content
            && lhs.subdivisions == rhs.subdivisions
    }
}

public enum SpaceExplicitSurfaceDocumentError: Error, Equatable, Sendable {
    case invalidDomain
    case invalidResolution
}

enum SpaceFormulaDiagnosticDescription {
    static func makeFormula(content: [FormulaNode]) throws -> Formula {
        do {
            return try Formula(content: content)
        } catch let error as FormulaError {
            throw SpaceSurfaceExpressionError.unsupportedFormula(message(for: error))
        }
    }

    static func message(for reason: FormulaInterpretationReason) -> String {
        switch reason {
        case .emptyFormula, .emptySlot, .missingOperand, .expectedExpression:
            "Enter a complete mathematical expression."
        case .incompleteNotation, .incompleteNumber, .adjacentExpressions:
            "The expression is incomplete or contains adjacent values."
        case .namedOperatorNeedsApplication(let name):
            "Apply the operator ‘\(name)’ to an argument."
        case .unresolvedSymbol(let name):
            "Unknown symbol ‘\(name)’ in this expression."
        case .ambiguousSymbol(let name):
            "The symbol ‘\(name)’ is ambiguous."
        case .unsupportedOperation(let operation):
            "The operation ‘\(operation)’ is not supported here."
        case .unsupportedSubscript, .unsupportedSlot:
            "This Formula structure is not supported in a Space coordinate."
        case .malformedNumber:
            "The expression contains a malformed number."
        case .unexpectedOperator(let operation):
            "The operator ‘\(operation)’ is not valid here."
        case .numberOutOfRange:
            "A number in the expression is outside the supported range."
        case .sourcePositionUnavailable:
            "The expression source position could not be determined."
        case .expectedCondition:
            "A condition cannot be used as a coordinate expression."
        case .semanticValidationFailure:
            "The expression could not be validated."
        case .semanticResourceLimitExceeded:
            "The expression is too complex to interpret. Simplify it and try again."
        }
    }

    static func message(for error: FormulaError) -> String {
        switch error {
        case .staleBasis:
            "The Formula changed while it was being interpreted."
        case .invalidNotation:
            "The Formula notation is invalid."
        case .invalidPosition:
            "The Formula source positions are invalid."
        case .unsupported:
            "This Formula feature is not supported for Space coordinates."
        case .resourceLimitExceeded:
            "The expression is too complex to interpret. Simplify it and try again."
        }
    }
}

struct InfixFormulaParser {
    private static let maximumInputScalarCount = FormulaResourceBudget.firstStage.maximumTotalNodeCount * 4
    private static let maximumExpressionNestingDepth = 32

    private enum Token: Equatable {
        case number(String, position: Int)
        case identifier(String, position: Int)
        case operation(Character, position: Int)
        case leftParenthesis(position: Int)
        case rightParenthesis(position: Int)
        case comma(position: Int)
        case end(position: Int)

        var position: Int {
            switch self {
            case .number(_, let position), .identifier(_, let position), .operation(_, let position),
                 .leftParenthesis(let position), .rightParenthesis(let position), .comma(let position), .end(let position): position
            }
        }
    }

    private let source: String
    private var characters: [Character] = []
    private var tokens: [Token] = []
    private var cursor = 0
    private var expressionNestingDepth = 0

    init(source: String) {
        self.source = source
    }

    mutating func parse() throws -> [FormulaNode] {
        guard source.unicodeScalars.count <= Self.maximumInputScalarCount else {
            throw SpaceSurfaceExpressionError.unsupportedFormula("The expression is too complex to interpret.")
        }
        characters = Array(source)
        try tokenize()
        guard !tokens.isEmpty else { throw SpaceSurfaceExpressionError.expectedExpression(position: 0) }
        let expression = try parseExpression(minimumPrecedence: 0)
        if case .end = current { return expression }
        throw SpaceSurfaceExpressionError.unexpectedTrailingInput(position: current.position)
    }

    private var current: Token { tokens[cursor] }

    private mutating func tokenize() throws {
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace {
                index += 1
                continue
            }
            if character.isNumber || character == "." {
                let start = index
                var decimalSeen = false
                while index < characters.count {
                    let next = characters[index]
                    if next.isNumber {
                        index += 1
                    } else if next == ".", !decimalSeen {
                        decimalSeen = true
                        index += 1
                    } else {
                        break
                    }
                }
                let lexeme = String(characters[start..<index])
                guard lexeme != ".", !lexeme.hasSuffix(".") else {
                    throw SpaceSurfaceExpressionError.unexpectedCharacter(".", position: start)
                }
                tokens.append(.number(lexeme, position: start))
                continue
            }
            if character.isLetter {
                let start = index
                while index < characters.count, characters[index].isLetter {
                    index += 1
                }
                tokens.append(.identifier(String(characters[start..<index]), position: start))
                continue
            }
            switch character {
            case "+", "-", "*", "/", "^": tokens.append(.operation(character, position: index))
            case "(": tokens.append(.leftParenthesis(position: index))
            case ")": tokens.append(.rightParenthesis(position: index))
            case ",": tokens.append(.comma(position: index))
            default: throw SpaceSurfaceExpressionError.unexpectedCharacter(character, position: index)
            }
            index += 1
        }
        tokens.append(.end(position: characters.count))
    }

    private mutating func parseExpression(minimumPrecedence: Int) throws -> [FormulaNode] {
        guard expressionNestingDepth < Self.maximumExpressionNestingDepth else {
            throw SpaceSurfaceExpressionError.unsupportedFormula("The expression is too complex to interpret.")
        }
        expressionNestingDepth += 1
        defer { expressionNestingDepth -= 1 }

        var lhs = try parsePrefix()
        while case .operation(let operation, _) = current,
              let precedence = precedence(of: operation), precedence >= minimumPrecedence {
            advance()
            let nextMinimum = operation == "^" ? precedence : precedence + 1
            let rhs = try parseExpression(minimumPrecedence: nextMinimum)
            if operation == "^" {
                lhs = [.superscript(base: lhs, script: rhs)]
            } else {
                let formulaOperator: FormulaOperator = switch operation {
                case "+": .add
                case "-": .subtract
                case "*": .multiply
                default: .divide
                }
                lhs += [.typedOperation(formulaOperator)] + rhs
            }
        }
        return lhs
    }

    private mutating func parsePrefix() throws -> [FormulaNode] {
        switch current {
        case .operation(let operation, _) where operation == "+" || operation == "-":
            advance()
            return [.typedOperation(operation == "+" ? .add : .subtract)] +
                (try parseExpression(minimumPrecedence: 30))
        case .number(let lexeme, _):
            advance()
            return [.number(lexeme)]
        case .identifier(let name, position: _):
            advance()
            if name == "pi" { return [.pi] }
            if name == "log" {
                guard case .leftParenthesis = current else {
                    throw SpaceSurfaceExpressionError.expectedExpression(position: current.position)
                }
                advance()
                let base = try parseExpression(minimumPrecedence: 0)
                guard case .comma = current else {
                    throw SpaceSurfaceExpressionError.expectedArgumentSeparator(position: current.position)
                }
                advance()
                let argument = try parseExpression(minimumPrecedence: 0)
                guard case .rightParenthesis = current else {
                    throw SpaceSurfaceExpressionError.expectedClosingParenthesis(position: current.position)
                }
                advance()
                return [.template(try FormulaTemplate(kind: .logarithmWithBase, branches: [
                    .init(.lower, content: base),
                    .init(.argument, content: argument),
                ]))]
            }
            if name == "min" || name == "max" {
                guard case .leftParenthesis = current else {
                    throw SpaceSurfaceExpressionError.expectedExpression(position: current.position)
                }
                advance()
                let first = try parseExpression(minimumPrecedence: 0)
                guard case .comma = current else {
                    throw SpaceSurfaceExpressionError.expectedArgumentSeparator(position: current.position)
                }
                advance()
                let second = try parseExpression(minimumPrecedence: 0)
                guard case .rightParenthesis = current else {
                    throw SpaceSurfaceExpressionError.expectedClosingParenthesis(position: current.position)
                }
                advance()
                let function: FormulaFunction = name == "min" ? .minimum : .maximum
                return [.template(try FormulaTemplate(kind: .application(function), branches: [
                    .init(.component(0), content: first),
                    .init(.component(1), content: second),
                ]))]
            }
            if name == "sin" || name == "cos" || name == "tan" || name == "sinh" || name == "cosh" || name == "tanh" || name == "arctan" || name == "exp" || name == "ln" || name == "abs" || name == "floor" || name == "ceil" || name == "sgn" || name == "sqrt" {
                guard case .leftParenthesis = current else {
                    throw SpaceSurfaceExpressionError.expectedExpression(position: current.position)
                }
                advance()
                let argument = try parseExpression(minimumPrecedence: 0)
                guard case .rightParenthesis = current else {
                    throw SpaceSurfaceExpressionError.expectedClosingParenthesis(position: current.position)
                }
                advance()
                switch name {
                case "sin": return [.sine(argument: argument)]
                case "cos": return [.cosine(argument: argument)]
                case "tan":
                    return [.template(try FormulaTemplate(kind: .application(.tangent), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "sinh":
                    return [.template(try FormulaTemplate(kind: .application(.hyperbolicSine), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "cosh":
                    return [.template(try FormulaTemplate(kind: .application(.hyperbolicCosine), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "tanh":
                    return [.template(try FormulaTemplate(kind: .application(.hyperbolicTangent), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "arctan":
                    return [.template(try FormulaTemplate(kind: .application(.arctangent), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "exp":
                    return [.template(try FormulaTemplate(kind: .application(.exponential), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "ln":
                    return [.template(try FormulaTemplate(kind: .application(.naturalLog), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "abs":
                    return [.template(try FormulaTemplate(kind: .application(.absoluteValue), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "floor":
                    return [.template(try FormulaTemplate(kind: .application(.floor), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "ceil":
                    return [.template(try FormulaTemplate(kind: .application(.ceiling), branches: [
                        .init(.argument, content: argument),
                    ]))]
                case "sgn":
                    return [.template(try FormulaTemplate(kind: .application(.sign), branches: [
                        .init(.argument, content: argument),
                    ]))]
                default: return [.squareRoot(radicand: argument)]
                }
            }
            return [.symbol(name)]
        case .leftParenthesis:
            advance()
            let content = try parseExpression(minimumPrecedence: 0)
            guard case .rightParenthesis = current else {
                throw SpaceSurfaceExpressionError.expectedClosingParenthesis(position: current.position)
            }
            advance()
            return [.group(delimiter: .parentheses, content: content)]
        case .comma, .rightParenthesis, .operation(_, _), .end:
            throw SpaceSurfaceExpressionError.expectedExpression(position: current.position)
        }
    }

    private func precedence(of operation: Character) -> Int? {
        switch operation {
        case "+", "-": 10
        case "*", "/": 20
        case "^": 40
        default: nil
        }
    }

    private mutating func advance() {
        cursor += 1
    }
}
