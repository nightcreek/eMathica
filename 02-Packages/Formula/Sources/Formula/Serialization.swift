import Foundation

public extension Formula {
    /// Exports this Formula's written notation as LaTeX.
    func toLaTeX() -> String {
        Self.latexSequence(content)
    }

    /// Exports this Formula's written notation as Presentation MathML.
    func toMathML() -> String {
        "<math xmlns=\"http://www.w3.org/1998/Math/MathML\">\(Self.mathMLSequence(content))</math>"
    }

    // MARK: - LaTeX

    private static func latexSequence(_ nodes: [FormulaNode]) -> String {
        nodes.map(latexNode).joined(separator: " ")
    }

    private static func latexNode(_ node: FormulaNode) -> String {
        switch node {
        case .symbol(let text):
            return latexSymbol(text)
        case .operation(let text):
            return latexOperation(text)
        case .typedOperation(let op):
            return latexTypedOperation(op)
        case .number(let lexeme):
            return lexeme
        case .pi:
            return "\\pi"
        case .incomplete:
            return "\\square"
        case .sine(let argument):
            return "\\sin\\left(\(latexSequence(argument))\\right)"
        case .cosine(let argument):
            return "\\cos\\left(\(latexSequence(argument))\\right)"
        case .fraction(let numerator, let denominator):
            return "\\frac{\(latexSequence(numerator))}{\(latexSequence(denominator))}"
        case .squareRoot(let radicand):
            return "\\sqrt{\(latexSequence(radicand))}"
        case .group(let delimiter, let content):
            let inner = latexSequence(content)
            switch delimiter {
            case .parentheses: return "\\left(\(inner)\\right)"
            case .brackets: return "\\left[\(inner)\\right]"
            case .braces: return "\\left\\{\(inner)\\right\\}"
            }
        case .superscript(let base, let script):
            return "{\(latexSequence(base))}^{\(latexSequence(script))}"
        case .subscripted(let base, let script):
            return "{\(latexSequence(base))}_{\(latexSequence(script))}"
        case .scripts(let base, let subScript, let supScript):
            var out = "{\(latexSequence(base))}"
            if let subScript { out += "_{\(latexSequence(subScript))}" }
            if let supScript { out += "^{\(latexSequence(supScript))}" }
            return out
        case .slot(_, let content):
            return content.isEmpty ? "\\square" : latexSequence(content)
        case .condition(let condition):
            return latexCondition(condition)
        case .template(let template):
            return latexTemplate(template)
        }
    }

    private static func latexSymbol(_ text: String) -> String {
        switch text {
        case "α": "\\alpha"
        case "β": "\\beta"
        case "γ": "\\gamma"
        case "δ": "\\delta"
        case "ε", "ϵ": "\\epsilon"
        case "θ": "\\theta"
        case "λ": "\\lambda"
        case "μ": "\\mu"
        case "π": "\\pi"
        case "σ": "\\sigma"
        case "φ", "ϕ": "\\phi"
        case "ω": "\\omega"
        default: text
        }
    }

    private static func latexOperation(_ text: String) -> String {
        switch text {
        case "−": "-"
        case "×": "\\times"
        case "·": "\\cdot"
        case "÷": "\\div"
        case "≠": "\\neq"
        case "≤": "\\leq"
        case "≥": "\\geq"
        case "≈": "\\approx"
        case "≡": "\\equiv"
        case "→": "\\to"
        default: text
        }
    }

    private static func latexTypedOperation(_ op: FormulaOperator) -> String {
        switch op {
        case .add: "+"
        case .subtract: "-"
        case .multiply, .cartesianProduct: "\\times"
        case .divide: "/"
        case .decimalPoint: "."
        case .dot: "\\cdot"
        case .equal, .lessThan, .greaterThan: op.glyph
        case .notEqual, .lessThanOrEqual, .greaterThanOrEqual: latexOperation(op.glyph)
        case .approximatelyEqual: "\\approx"
        case .equivalent: "\\equiv"
        case .proportional: "\\propto"
        case .plusMinus: "\\pm"
        case .minusPlus: "\\mp"
        case .composition: "\\circ"
        case .factorial: "!"
        case .modulo: "\\bmod"
        case .tensorProduct: "\\otimes"
        case .gradient: "\\nabla"
        case .infinity: "\\infty"
        case .perpendicular: "\\perp"
        case .parallel: "\\parallel"
        case .angle: "\\angle"
        case .degree: "^\\circ"
        case .membership: "\\in"
        case .notMembership: "\\notin"
        case .contains: "\\ni"
        case .subset: "\\subseteq"
        case .strictSubset: "\\subset"
        case .notSubset: "\\nsubseteq"
        case .superset: "\\supseteq"
        case .strictSuperset: "\\supset"
        case .notSuperset: "\\nsupseteq"
        case .union: "\\cup"
        case .intersection: "\\cap"
        case .setDifference: "\\setminus"
        case .logicalNot: "\\neg"
        case .logicalAnd: "\\land"
        case .logicalOr: "\\lor"
        case .implies: "\\Rightarrow"
        case .iff: "\\Leftrightarrow"
        case .therefore: "\\therefore"
        case .because: "\\because"
        case .turnstile: "\\vdash"
        case .models: "\\models"
        case .muchLess: "\\ll"
        case .muchGreater: "\\gg"
        }
    }

    private static func latexCondition(_ condition: FormulaConditionNode) -> String {
        switch condition {
        case .comparison(let relation, let lhs, let rhs):
            let op: String = switch relation {
            case .equal: "="
            case .notEqual: "\\neq"
            case .lessThan: "<"
            case .lessThanOrEqual: "\\leq"
            case .greaterThan: ">"
            case .greaterThanOrEqual: "\\geq"
            }
            return "\(latexSequence(lhs)) \(op) \(latexSequence(rhs))"
        case .allOf(let children):
            return children.map(latexNode).joined(separator: " \\land ")
        case .isDefined(let expression):
            return "\\operatorname{isDefined}\\left(\(latexSequence(expression))\\right)"
        }
    }

    private static func latexTemplate(_ template: FormulaTemplate) -> String {
        func branch(_ role: FormulaTemplateBranch) -> String {
            latexSequence(template.content(for: role) ?? [])
        }
        switch template.kind {
        case .application(let fn):
            if fn == .minimum || fn == .maximum {
                return "\\\(fn.name)\\left(\(branch(.component(0))), \(branch(.component(1)))\\right)"
            }
            return "\\operatorname{\(fn.name)}\\left(\(branch(.argument))\\right)"
        case .logarithmWithBase:
            return "\\log_{\(branch(.lower))}\\left(\(branch(.argument))\\right)"
        case .indexedRoot:
            return "\\sqrt[\(branch(.rootIndex))]{\(branch(.radicand))}"
        case .cubeRoot:
            return "\\sqrt[3]{\(branch(.radicand))}"
        case .binomial:
            return "\\binom{\(branch(.upper))}{\(branch(.lower))}"
        case .matrix(let rows, let columns, let determinant):
            let env = determinant ? "vmatrix" : "bmatrix"
            let body = (0..<rows).map { r in
                (0..<columns).map { c in branch(.matrixCell(row: r, column: c)) }.joined(separator: " & ")
            }.joined(separator: " \\\\ ")
            return "\\begin{\(env)}\(body)\\end{\(env)}"
        case .parenthesizedMatrix(let rows, let columns):
            let body = (0..<rows).map { r in
                (0..<columns).map { c in branch(.matrixCell(row: r, column: c)) }.joined(separator: " & ")
            }.joined(separator: " \\\\ ")
            return "\\begin{pmatrix}\(body)\\end{pmatrix}"
        case .piecewise(let count):
            let body = (0..<count).map { i in
                "\(branch(.caseValue(i))) & \(branch(.caseCondition(i)))"
            }.joined(separator: " \\\\ ")
            return "\\begin{cases}\(body)\\end{cases}"
        case .quantifier(let q):
            let cmd: String = switch q {
            case .universal: "\\forall"
            case .existential: "\\exists"
            case .uniqueExistential: "\\exists!"
            case .notExists: "\\nexists"
            }
            return "\(cmd) \(branch(.variable))\\, \(branch(.body))"
        case .parametric(let dimensions):
            let coords = (0..<dimensions).map { branch(.component($0)) }.joined(separator: ", ")
            return "\\left(\(coords)\\right)"
        case .vector:
            return "\\vec{\(branch(.value))}"
        case .overline:
            return "\\overline{\(branch(.value))}"
        case .setBuilder:
            return "\\left\\{\(branch(.variable)) \\mid \(branch(.predicate))\\right\\}"
        case .powerSet:
            return "\\mathcal{P}\\left(\(branch(.base))\\right)"
        case .integral(let form):
            let cmd: String = switch form {
            case .simple, .bounded: "\\int"
            case .double: "\\iint"
            case .triple: "\\iiint"
            case .contour: "\\oint"
            }
            let bounds = form == .bounded ? "_{\(branch(.lowerBound))}^{\(branch(.upperBound))}" : ""
            return "\(cmd)\(bounds) \(branch(.body))\\, d\(branch(.variable))"
        case .summation(let bounded):
            let bounds = bounded ? "_{\(branch(.variable))=\(branch(.lowerBound))}^{\(branch(.upperBound))}" : "_{\(branch(.variable))}"
            return "\\sum\(bounds) \(branch(.body))"
        case .product(let bounded):
            let bounds = bounded ? "_{\(branch(.variable))=\(branch(.lowerBound))}^{\(branch(.upperBound))}" : "_{\(branch(.variable))}"
            return "\\prod\(bounds) \(branch(.body))"
        case .limit:
            return "\\lim_{\(branch(.variable)) \\to \(branch(.approach))} \(branch(.body))"
        case .derivative(let order, let partial):
            let d = partial ? "\\partial" : "d"
            let num = order == 1 ? d : "\(d)^{\(branch(.exponent))}"
            return "\\frac{\(num)}{\(d)\(branch(.variable))} \(branch(.body))"
        case .gradientApplication:
            return "\\nabla \(branch(.body))"
        case .power(let form):
            let exp: String = switch form {
            case .square: "2"
            case .cube: "3"
            case .reciprocal: "-1"
            case .general: branch(.exponent)
            }
            return "{\(branch(.base))}^{\(exp)}"
        }
    }

    // MARK: - Presentation MathML

    private static func mathMLSequence(_ nodes: [FormulaNode]) -> String {
        if nodes.isEmpty { return "<mrow></mrow>" }
        if nodes.count == 1 { return mathMLNode(nodes[0]) }
        return "<mrow>\(nodes.map(mathMLNode).joined())</mrow>"
    }

    private static func mathMLNode(_ node: FormulaNode) -> String {
        switch node {
        case .symbol(let text):
            return "<mi>\(xmlEscape(text))</mi>"
        case .operation(let text):
            return "<mo>\(xmlEscape(text))</mo>"
        case .typedOperation(let op):
            return "<mo>\(xmlEscape(op.glyph))</mo>"
        case .number(let lexeme):
            return "<mn>\(xmlEscape(lexeme))</mn>"
        case .pi:
            return "<mi>π</mi>"
        case .incomplete:
            return "<mi>□</mi>"
        case .sine(let argument):
            return "<mrow><mi>sin</mi><mo>(</mo>\(mathMLSequence(argument))<mo>)</mo></mrow>"
        case .cosine(let argument):
            return "<mrow><mi>cos</mi><mo>(</mo>\(mathMLSequence(argument))<mo>)</mo></mrow>"
        case .fraction(let numerator, let denominator):
            return "<mfrac>\(mathMLSequence(numerator))\(mathMLSequence(denominator))</mfrac>"
        case .squareRoot(let radicand):
            return "<msqrt>\(mathMLSequence(radicand))</msqrt>"
        case .group(let delimiter, let content):
            let (open, close): (String, String) = switch delimiter {
            case .parentheses: ("(", ")")
            case .brackets: ("[", "]")
            case .braces: ("{", "}")
            }
            return "<mrow><mo>\(open)</mo>\(mathMLSequence(content))<mo>\(close)</mo></mrow>"
        case .superscript(let base, let script):
            return "<msup>\(mathMLSequence(base))\(mathMLSequence(script))</msup>"
        case .subscripted(let base, let script):
            return "<msub>\(mathMLSequence(base))\(mathMLSequence(script))</msub>"
        case .scripts(let base, let subScript, let supScript):
            switch (subScript, supScript) {
            case (let sub?, let sup?):
                return "<msubsup>\(mathMLSequence(base))\(mathMLSequence(sub))\(mathMLSequence(sup))</msubsup>"
            case (let sub?, nil):
                return "<msub>\(mathMLSequence(base))\(mathMLSequence(sub))</msub>"
            case (nil, let sup?):
                return "<msup>\(mathMLSequence(base))\(mathMLSequence(sup))</msup>"
            case (nil, nil):
                return mathMLSequence(base)
            }
        case .slot(_, let content):
            return content.isEmpty ? "<mi>□</mi>" : mathMLSequence(content)
        case .condition(let condition):
            switch condition {
            case .comparison(let relation, let lhs, let rhs):
                let op: String = switch relation {
                case .equal: "="
                case .notEqual: "≠"
                case .lessThan: "<"
                case .lessThanOrEqual: "≤"
                case .greaterThan: ">"
                case .greaterThanOrEqual: "≥"
                }
                return "<mrow>\(mathMLSequence(lhs))<mo>\(xmlEscape(op))</mo>\(mathMLSequence(rhs))</mrow>"
            case .allOf(let children):
                return "<mrow>\(children.map(mathMLNode).joined(separator: "<mo>∧</mo>"))</mrow>"
            case .isDefined(let expression):
                return "<mrow><mi>isDefined</mi><mo>(</mo>\(mathMLSequence(expression))<mo>)</mo></mrow>"
            }
        case .template(let template):
            return mathMLTemplate(template)
        }
    }

    private static func mathMLTemplate(_ template: FormulaTemplate) -> String {
        func branch(_ role: FormulaTemplateBranch) -> String {
            mathMLSequence(template.content(for: role) ?? [])
        }
        switch template.kind {
        case .application(let fn):
            if fn == .minimum || fn == .maximum {
                return "<mrow><mi>\(xmlEscape(fn.name))</mi><mo>(</mo>\(branch(.component(0)))<mo>,</mo>\(branch(.component(1)))<mo>)</mo></mrow>"
            }
            return "<mrow><mi>\(xmlEscape(fn.name))</mi><mo>(</mo>\(branch(.argument))<mo>)</mo></mrow>"
        case .logarithmWithBase:
            return "<mrow><msub><mi>log</mi>\(branch(.lower))</msub><mo>(</mo>\(branch(.argument))<mo>)</mo></mrow>"
        case .indexedRoot:
            return "<mroot>\(branch(.radicand))\(branch(.rootIndex))</mroot>"
        case .cubeRoot:
            return "<mroot>\(branch(.radicand))<mn>3</mn></mroot>"
        case .binomial:
            return "<mrow><mo>(</mo><mfrac linethickness=\"0\">\(branch(.upper))\(branch(.lower))</mfrac><mo>)</mo></mrow>"
        case .matrix(let rows, let columns, _),
             .parenthesizedMatrix(let rows, let columns):
            let (open, close): (String, String) = switch template.kind {
            case .matrix(_, _, true): ("|", "|")
            case .matrix(_, _, false): ("[", "]")
            default: ("(", ")")
            }
            let body = (0..<rows).map { r in
                "<mtr>\((0..<columns).map { c in "<mtd>\(branch(.matrixCell(row: r, column: c)))</mtd>" }.joined())</mtr>"
            }.joined()
            return "<mrow><mo>\(open)</mo><mtable>\(body)</mtable><mo>\(close)</mo></mrow>"
        case .piecewise(let count):
            let body = (0..<count).map { i in
                "<mtr><mtd>\(branch(.caseValue(i)))</mtd><mtd>\(branch(.caseCondition(i)))</mtd></mtr>"
            }.joined()
            return "<mrow><mo>{</mo><mtable>\(body)</mtable></mrow>"
        case .quantifier(let q):
            return "<mrow><mo>\(xmlEscape(q.glyph))</mo>\(branch(.variable))\(branch(.body))</mrow>"
        case .parametric(let dimensions):
            let coords = (0..<dimensions).map { branch(.component($0)) }.joined(separator: "<mo>,</mo>")
            return "<mrow><mo>(</mo>\(coords)<mo>)</mo></mrow>"
        case .vector:
            return "<mover accent=\"true\">\(branch(.value))<mo>→</mo></mover>"
        case .overline:
            return "<mover accent=\"true\">\(branch(.value))<mo>¯</mo></mover>"
        case .setBuilder:
            return "<mrow><mo>{</mo>\(branch(.variable))<mo>|</mo>\(branch(.predicate))<mo>}</mo></mrow>"
        case .powerSet:
            return "<mrow><mi>P</mi><mo>(</mo>\(branch(.base))<mo>)</mo></mrow>"
        case .integral(let form):
            let glyph = switch form { case .simple, .bounded: "∫"; case .double: "∬"; case .triple: "∭"; case .contour: "∮" }
            let op = form == .bounded
                ? "<msubsup><mo>\(glyph)</mo>\(branch(.lowerBound))\(branch(.upperBound))</msubsup>"
                : "<mo>\(glyph)</mo>"
            return "<mrow>\(op)\(branch(.body))<mi>d</mi>\(branch(.variable))</mrow>"
        case .summation(let bounded), .product(let bounded):
            let glyph = { if case .summation = template.kind { "∑" } else { "∏" } }()
            let op = bounded
                ? "<munderover><mo>\(glyph)</mo><mrow>\(branch(.variable))<mo>=</mo>\(branch(.lowerBound))</mrow>\(branch(.upperBound))</munderover>"
                : "<munder><mo>\(glyph)</mo>\(branch(.variable))</munder>"
            return "<mrow>\(op)\(branch(.body))</mrow>"
        case .limit:
            return "<mrow><munder><mi>lim</mi><mrow>\(branch(.variable))<mo>→</mo>\(branch(.approach))</mrow></munder>\(branch(.body))</mrow>"
        case .derivative(let order, let partial):
            let d = partial ? "∂" : "d"
            let num = order == 1 ? "<mi>\(d)</mi>" : "<msup><mi>\(d)</mi>\(branch(.exponent))</msup>"
            return "<mrow><mfrac>\(num)<mrow><mi>\(d)</mi>\(branch(.variable))</mrow></mfrac>\(branch(.body))</mrow>"
        case .gradientApplication:
            return "<mrow><mo>∇</mo>\(branch(.body))</mrow>"
        case .power(let form):
            let exp: String = switch form {
            case .square: "<mn>2</mn>"
            case .cube: "<mn>3</mn>"
            case .reciprocal: "<mrow><mo>-</mo><mn>1</mn></mrow>"
            case .general: branch(.exponent)
            }
            return "<msup>\(branch(.base))\(exp)</msup>"
        }
    }

    private static func xmlEscape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
