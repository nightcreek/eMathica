/// Bounded import of written math only. This is not a TeX engine: no macro expansion,
/// document commands, filesystem access, or partial interpretation of unknown syntax.
public extension Formula {
    init(latexMath source: String) throws {
        guard source.utf8.count <= 16_384 else { throw LaTeXMathImportError.limitExceeded }
        var reader = LaTeXMathReader(input: Array(source))
        let content = try reader.sequence()
        guard !content.isEmpty else { throw LaTeXMathImportError.invalidSyntax }
        try self.init(content: content)
    }
}

public enum LaTeXMathImportError: Error, Equatable, Sendable {
    case invalidSyntax
    case unsupported(String)
    case limitExceeded
}

private struct LaTeXMathReader {
    let input: [Character]
    var index = 0

    private var current: Character? { index < input.count ? input[index] : nil }

    private mutating func skipSpace() {
        while current?.isWhitespace == true { index += 1 }
    }

    mutating func sequence(ending: Character? = nil, depth: Int = 0) throws -> [FormulaNode] {
        guard depth < 24 else { throw LaTeXMathImportError.limitExceeded }
        var result: [FormulaNode] = []
        while true {
            skipSpace()
            guard let ch = current else {
                if ending != nil { throw LaTeXMathImportError.invalidSyntax }
                return result
            }
            if ch == ending { index += 1; return result }
            var base = try atom(depth: depth)
            var sub: [FormulaNode]?
            var sup: [FormulaNode]?
            while true {
                skipSpace()
                if current == "_" && sub == nil {
                    index += 1
                    sub = try argument(depth: depth + 1)
                } else if current == "^" && sup == nil {
                    index += 1
                    sup = try argument(depth: depth + 1)
                } else { break }
            }
            if sub != nil || sup != nil {
                base = [.scripts(base: base, subscriptScript: sub, superscriptScript: sup)]
            }
            result.append(contentsOf: base)
        }
    }

    private mutating func argument(depth: Int, requireBraces: Bool = false) throws -> [FormulaNode] {
        skipSpace()
        guard depth < 24 else { throw LaTeXMathImportError.limitExceeded }
        if current == "{" {
            index += 1
            let nodes = try sequence(ending: "}", depth: depth)
            guard !nodes.isEmpty else { throw LaTeXMathImportError.invalidSyntax }
            return nodes
        }
        guard !requireBraces else { throw LaTeXMathImportError.invalidSyntax }
        return try atom(depth: depth, singleDigit: true)
    }

    private mutating func atom(depth: Int, singleDigit: Bool = false) throws -> [FormulaNode] {
        guard let ch = current else { throw LaTeXMathImportError.invalidSyntax }
        if ch == "{" { return try argument(depth: depth + 1, requireBraces: true) }
        index += 1
        if ch == "\\" {
            let start = index
            while let char = current, char.isASCII && char.isLetter { index += 1 }
            guard start < index else { throw LaTeXMathImportError.invalidSyntax }
            let command = String(input[start..<index])
            switch command {
            case "frac", "dfrac", "tfrac":
                let numerator = try argument(depth: depth + 1, requireBraces: true)
                let denominator = try argument(depth: depth + 1, requireBraces: true)
                return [.fraction(numerator: numerator, denominator: denominator)]
            case "sqrt":
                return [.squareRoot(radicand: try argument(depth: depth + 1, requireBraces: true))]
            case "pi": return [.pi]
            case "sin", "cos":
                skipSpace()
                guard current == "(" else { throw LaTeXMathImportError.unsupported(command) }
                index += 1
                let contents = try sequence(ending: ")", depth: depth + 1)
                guard !contents.isEmpty else { throw LaTeXMathImportError.invalidSyntax }
                return command == "sin" ? [.sine(argument: contents)] : [.cosine(argument: contents)]
            default:
                if let symbol = Self.symbols[command] { return [.symbol(symbol)] }
                if let op = Self.operations[command] { return [.typedOperation(op)] }
                throw LaTeXMathImportError.unsupported(command)
            }
        }
        if ch == "(" || ch == "[" {
            let nodes = try sequence(ending: ch == "(" ? ")" : "]", depth: depth + 1)
            guard !nodes.isEmpty else { throw LaTeXMathImportError.invalidSyntax }
            return [.group(delimiter: ch == "(" ? .parentheses : .brackets, content: nodes)]
        }
        if let op = Self.operations[String(ch)] { return [.typedOperation(op)] }
        if ch.isASCII && ch.isNumber {
            let start = index - 1
            if !singleDigit {
                while let c = current, c.isASCII && c.isNumber { index += 1 }
                if current == ".", index + 1 < input.count, input[index + 1].isASCII, input[index + 1].isNumber {
                    index += 1
                    while let c = current, c.isASCII && c.isNumber { index += 1 }
                }
            }
            return [.number(String(input[start..<index]))]
        }
        if ch.isLetter { return [.symbol(String(ch))] }
        throw LaTeXMathImportError.unsupported(String(ch))
    }

    private static let symbols = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "theta": "θ",
        "lambda": "λ", "mu": "μ", "sigma": "σ", "phi": "φ", "omega": "ω"
    ]
    private static let operations: [String: FormulaOperator] = [
        "+": .add, "-": .subtract, "=": .equal, "<": .lessThan, ">": .greaterThan, "/": .divide,
        "times": .multiply, "cdot": .dot, "le": .lessThanOrEqual, "leq": .lessThanOrEqual,
        "ge": .greaterThanOrEqual, "geq": .greaterThanOrEqual, "neq": .notEqual, "pm": .plusMinus
    ]
}
