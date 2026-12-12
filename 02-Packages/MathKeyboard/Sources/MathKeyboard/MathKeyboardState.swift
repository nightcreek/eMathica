public struct MathKeyboardState: Equatable, Sendable {
    public private(set) var layer: MathKeyboardLayer
    public private(set) var handedness: MathKeyboardHandedness
    public private(set) var shiftState: MathKeyboardShiftState
    public private(set) var alphabet: MathKeyboardAlphabet
    public private(set) var handwritingHasInk: Bool

    public init(
        layer: MathKeyboardLayer = .functions,
        handedness: MathKeyboardHandedness = .right,
        shiftState: MathKeyboardShiftState = .off,
        alphabet: MathKeyboardAlphabet = .latin
    ) {
        self.layer = layer
        self.handedness = handedness
        self.shiftState = shiftState
        self.alphabet = alphabet
        handwritingHasInk = false
    }

    public mutating func apply(_ intent: MathKeyboardIntent) {
        switch intent {
        case .switchLayer(let layer): self.layer = layer
        case .switchAlphabet(let alphabet): self.alphabet = alphabet
        case .setShiftState(let shiftState): self.shiftState = shiftState
        case .setHandedness(let handedness): self.handedness = handedness
        case .beginHandwriting: layer = .handwriting
        case .handwriting(.clear): handwritingHasInk = false
        case .handwriting(.cancel):
            handwritingHasInk = false
            layer = .functions
        case .handwriting(.confirm):
            // Recognition is deliberately not part of this frontend slice.
            break
        default: break
        }
    }

    public mutating func setHandwritingHasInk(_ hasInk: Bool) {
        handwritingHasInk = hasInk
    }
}

public enum MathKeyboardKeyAvailability: Equatable, Sendable {
    case supported
    case unavailable(MathKeyboardUnavailableReason)
}

public struct MathKeyboardVariant: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let intent: MathKeyboardIntent?
    public let availability: MathKeyboardKeyAvailability

    public init(id: String, title: String, intent: MathKeyboardIntent?, availability: MathKeyboardKeyAvailability = .supported) {
        self.id = id
        self.title = title
        self.intent = intent
        self.availability = availability
    }
}

public struct MathKeyboardKey: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let intent: MathKeyboardIntent?
    public let availability: MathKeyboardKeyAvailability
    public let variants: [MathKeyboardVariant]

    public init(
        id: String,
        title: String,
        intent: MathKeyboardIntent?,
        availability: MathKeyboardKeyAvailability = .supported,
        variants: [MathKeyboardVariant] = []
    ) {
        self.id = id
        self.title = title
        self.intent = intent
        self.availability = availability
        self.variants = variants
    }
}

public enum MathKeyboardKeyCatalog {
    public static let fixed: [MathKeyboardKey] = [
        ("7", .insertNumber("7")), ("8", .insertNumber("8")), ("9", .insertNumber("9")),
        ("÷", .insertFraction), ("x", .insertSymbol("x")),
        ("4", .insertNumber("4")), ("5", .insertNumber("5")), ("6", .insertNumber("6")),
        ("×", .insertOperator(.multiply)), ("y", .insertSymbol("y")),
        ("1", .insertNumber("1")), ("2", .insertNumber("2")), ("3", .insertNumber("3")),
        ("−", .insertOperator(.subtract)), ("π", .insertPi),
        ("0", .insertNumber("0")), (".", .insertOperator(.decimalPoint)),
        ("()", .insertGroup(.parentheses)), ("+", .insertOperator(.add)), ("=", .insertComparison(.equal)),
    ].map { title, intent in
        MathKeyboardKey(
            id: "fixed-\(title)", title: title, intent: intent,
            availability: .supported
        )
    }

    public static let functionLayer: [MathKeyboardKey] = [
        MathKeyboardKey(id: "fraction", title: "a/b", intent: .insertFraction),
        MathKeyboardKey(id: "sqrt", title: "√", intent: .insertSquareRoot, variants: [
            MathKeyboardVariant(id: "nth-root", title: "ⁿ√", intent: .insertNamedOperation(.nthRoot)),
            MathKeyboardVariant(id: "cube-root", title: "∛", intent: .insertNamedOperation(.cubeRoot)),
        ]),
        MathKeyboardKey(id: "square", title: "□²", intent: .insertSquare, variants: [
            MathKeyboardVariant(id: "cube", title: "□³", intent: .insertNamedOperation(.cube)),
            MathKeyboardVariant(id: "reciprocal", title: "□⁻¹", intent: .insertNamedOperation(.reciprocal)),
        ]),
        MathKeyboardKey(id: "power", title: "□ⁿ", intent: .insertSuperscript),
        MathKeyboardKey(id: "subscript", title: "□ₙ", intent: .insertSubscript),
        MathKeyboardKey(id: "binomial", title: "(ⁿₖ)", intent: .insertNamedOperation(.binomial)),
        MathKeyboardKey(id: "sin", title: "sin", intent: .insertFunction(.sine), variants: [
            MathKeyboardVariant(id: "arcsin", title: "arcsin", intent: .insertNamedOperation(.arcsine)),
            MathKeyboardVariant(id: "sinh", title: "sinh", intent: .insertNamedOperation(.hyperbolicSine)),
        ]),
        MathKeyboardKey(id: "cos", title: "cos", intent: .insertFunction(.cosine), variants: [
            MathKeyboardVariant(id: "arccos", title: "arccos", intent: .insertNamedOperation(.arccosine)),
            MathKeyboardVariant(id: "cosh", title: "cosh", intent: .insertNamedOperation(.hyperbolicCosine)),
        ]),
        MathKeyboardKey(id: "tan", title: "tan", intent: .insertFunction(.tangent), variants: [
            MathKeyboardVariant(id: "arctan", title: "arctan", intent: .insertNamedOperation(.arctangent)),
            MathKeyboardVariant(id: "tanh", title: "tanh", intent: .insertNamedOperation(.hyperbolicTangent)),
        ]),
        MathKeyboardKey(id: "ln", title: "ln", intent: .insertFunction(.naturalLog)),
        MathKeyboardKey(id: "log", title: "log", intent: .insertFunction(.logarithm), variants: [
            MathKeyboardVariant(id: "log-base", title: "logₐ□", intent: .insertNamedOperation(.logarithmWithBase)),
        ]),
        MathKeyboardKey(id: "exp", title: "exp", intent: .insertFunction(.exponential)),
        MathKeyboardKey(id: "abs", title: "|x|", intent: .insertNamedOperation(.absoluteValue)),
        MathKeyboardKey(id: "floor", title: "⌊x⌋", intent: .insertNamedOperation(.floor)),
        MathKeyboardKey(id: "ceil", title: "⌈x⌉", intent: .insertNamedOperation(.ceiling)),
        MathKeyboardKey(id: "min", title: "min", intent: .insertNamedOperation(.minimum)),
        MathKeyboardKey(id: "max", title: "max", intent: .insertNamedOperation(.maximum)),
        MathKeyboardKey(id: "sgn", title: "sgn", intent: .insertNamedOperation(.sign)),
        MathKeyboardKey(id: "group-parentheses", title: "( □ )", intent: .insertGroup(.parentheses), variants: [
            MathKeyboardVariant(id: "group-brackets", title: "[ □ ]", intent: .insertGroup(.brackets)),
            MathKeyboardVariant(id: "group-braces", title: "{ □ }", intent: .insertGroup(.braces)),
        ]),
        MathKeyboardKey(id: "matrix", title: "matrix", intent: .insertNamedOperation(.matrix), variants: [
            MathKeyboardVariant(id: "matrix-3x3", title: "3×3 matrix", intent: .insertNamedOperation(.matrixThreeByThree)),
            MathKeyboardVariant(id: "matrix-parenthesized", title: "( ) matrix", intent: .insertNamedOperation(.parenthesizedMatrix)),
            MathKeyboardVariant(id: "determinant", title: "determinant", intent: .insertNamedOperation(.determinant)),
        ]),
        MathKeyboardKey(id: "cases", title: "cases", intent: .insertNamedOperation(.cases), variants: [
            MathKeyboardVariant(id: "cases-3", title: "3 cases", intent: .insertNamedOperation(.threeCases)),
        ]),
        MathKeyboardKey(id: "parametric", title: "x=□, y=□", intent: .insertNamedOperation(.parametric), variants: [
            MathKeyboardVariant(id: "parametric-3d", title: "x=□, y=□, z=□", intent: .insertNamedOperation(.parametricThreeDimensional)),
        ]),
        MathKeyboardKey(id: "vector", title: "→x", intent: .insertNamedOperation(.vector)),
        MathKeyboardKey(id: "overline", title: "□̅", intent: .insertNamedOperation(.overline)),
    ]

    public static let operatorLayer: [MathKeyboardKey] = [
        MathKeyboardKey(id: "lt", title: "<", intent: .insertComparison(.lessThan), variants: [
            MathKeyboardVariant(id: "le", title: "≤", intent: .insertComparison(.lessThanOrEqual)),
            MathKeyboardVariant(id: "ll", title: "≪", intent: .insertOperator(.muchLess)),
        ]),
        MathKeyboardKey(id: "gt", title: ">", intent: .insertComparison(.greaterThan), variants: [
            MathKeyboardVariant(id: "ge", title: "≥", intent: .insertComparison(.greaterThanOrEqual)),
            MathKeyboardVariant(id: "gg", title: "≫", intent: .insertOperator(.muchGreater)),
        ]),
        MathKeyboardKey(id: "ne", title: "≠", intent: .insertComparison(.notEqual)),
        MathKeyboardKey(id: "approx", title: "≈", intent: .insertOperator(.approximatelyEqual)),
        MathKeyboardKey(id: "equiv", title: "≡", intent: .insertOperator(.equivalent)),
        MathKeyboardKey(id: "propto", title: "∝", intent: .insertOperator(.proportional)),
        MathKeyboardKey(id: "pm", title: "±", intent: .insertOperator(.plusMinus), variants: [
            MathKeyboardVariant(id: "mp", title: "∓", intent: .insertOperator(.minusPlus)),
        ]),
        MathKeyboardKey(id: "dot", title: "·", intent: .insertOperator(.dot)),
        MathKeyboardKey(id: "circ", title: "∘", intent: .insertOperator(.composition)),
        MathKeyboardKey(id: "factorial", title: "!", intent: .insertOperator(.factorial)),
        MathKeyboardKey(id: "mod", title: "mod", intent: .insertOperator(.modulo)),
        MathKeyboardKey(id: "tensor", title: "⊗", intent: .insertOperator(.tensorProduct)),
        MathKeyboardKey(id: "integral", title: "∫", intent: .insertOperator(.integral), variants: [
            MathKeyboardVariant(id: "integral-bounded", title: "∫ᵇₐ", intent: .insertNamedOperation(.boundedIntegral)),
            MathKeyboardVariant(id: "double-integral", title: "∬", intent: .insertNamedOperation(.doubleIntegral)),
            MathKeyboardVariant(id: "triple-integral", title: "∭", intent: .insertNamedOperation(.tripleIntegral)),
            MathKeyboardVariant(id: "contour-integral", title: "∮", intent: .insertNamedOperation(.contourIntegral)),
        ]),
        MathKeyboardKey(id: "sum", title: "∑□", intent: .insertOperator(.summation), variants: [
            MathKeyboardVariant(id: "sum-bare", title: "∑", intent: .insertNamedOperation(.unboundedSum)),
            MathKeyboardVariant(id: "sum-single-limit", title: "∑ₐ", intent: .insertNamedOperation(.singleLimitSum)),
        ]),
        MathKeyboardKey(id: "product", title: "∏□", intent: .insertOperator(.product), variants: [
            MathKeyboardVariant(id: "product-bare", title: "∏", intent: .insertNamedOperation(.unboundedProduct)),
            MathKeyboardVariant(id: "product-single-limit", title: "∏ₐ", intent: .insertNamedOperation(.singleLimitProduct)),
        ]),
        MathKeyboardKey(id: "limit", title: "lim", intent: .insertOperator(.limit)),
        MathKeyboardKey(id: "derivative", title: "d/dx", intent: .insertOperator(.derivative), variants: [
            MathKeyboardVariant(id: "derivative-second", title: "d²/dx²", intent: .insertNamedOperation(.secondDerivative)),
            MathKeyboardVariant(id: "derivative-nth", title: "dⁿ/dxⁿ", intent: .insertNamedOperation(.nthDerivative)),
        ]),
        MathKeyboardKey(id: "partial-derivative", title: "∂/∂x", intent: .insertOperator(.partialDerivative), variants: [
            MathKeyboardVariant(id: "partial-derivative-second", title: "∂²/∂x²", intent: .insertOperator(.partialSecondDerivative)),
        ]),
        MathKeyboardKey(id: "gradient", title: "∇", intent: .insertOperator(.gradient)),
        MathKeyboardKey(id: "infinity", title: "∞", intent: .insertOperator(.infinity)),
        MathKeyboardKey(id: "perpendicular", title: "⊥", intent: .insertOperator(.perpendicular)),
        MathKeyboardKey(id: "parallel", title: "∥", intent: .insertOperator(.parallel)),
        MathKeyboardKey(id: "angle", title: "∠", intent: .insertOperator(.angle)),
        MathKeyboardKey(id: "degree", title: "°", intent: .insertOperator(.degree)),
    ]

    public static let setLogicLayer: [MathKeyboardKey] = [
        MathKeyboardKey(id: "logic-∈", title: "∈", intent: .insertOperator(.membership), variants: [
            MathKeyboardVariant(id: "not-in", title: "∉", intent: .insertOperator(.notMembership)),
            MathKeyboardVariant(id: "contains", title: "∋", intent: .insertOperator(.contains)),
        ]),
        MathKeyboardKey(id: "logic-⊆", title: "⊆", intent: .insertOperator(.subset), variants: [
            MathKeyboardVariant(id: "strict-subset", title: "⊂", intent: .insertOperator(.strictSubset)),
            MathKeyboardVariant(id: "not-subset", title: "⊈", intent: .insertOperator(.notSubset)),
        ]),
        MathKeyboardKey(id: "logic-⊇", title: "⊇", intent: .insertOperator(.superset), variants: [
            MathKeyboardVariant(id: "strict-superset", title: "⊃", intent: .insertOperator(.strictSuperset)),
            MathKeyboardVariant(id: "not-superset", title: "⊉", intent: .insertOperator(.notSuperset)),
        ]),
        logicKey("∪"), logicKey("∩"), logicKey("∖"), logicKey("∅"),
        MathKeyboardKey(id: "logic-ℝ", title: "ℝ", intent: .insertSymbol("ℝ"), variants: [
            MathKeyboardVariant(id: "natural-numbers", title: "ℕ", intent: .insertSymbol("ℕ")),
            MathKeyboardVariant(id: "integers", title: "ℤ", intent: .insertSymbol("ℤ")),
            MathKeyboardVariant(id: "rationals", title: "ℚ", intent: .insertSymbol("ℚ")),
            MathKeyboardVariant(id: "complex", title: "ℂ", intent: .insertSymbol("ℂ")),
        ]),
        logicKey("℘"), logicKey("{x | P(x)}"), logicKey("□̅"), logicKey("×"),
        logicKey("¬"), logicKey("∧"), logicKey("∨"), logicKey("⇒"), logicKey("⇔"),
        MathKeyboardKey(id: "logic-∴", title: "∴", intent: .insertOperator(.therefore), variants: [
            MathKeyboardVariant(id: "because", title: "∵", intent: .insertOperator(.because)),
        ]),
        MathKeyboardKey(id: "logic-∀", title: "∀", intent: .insertQuantifier(.universal)),
        MathKeyboardKey(id: "logic-∃", title: "∃", intent: .insertQuantifier(.existential), variants: [
            MathKeyboardVariant(id: "not-exists", title: "∄", intent: .insertQuantifier(.notExists)),
            MathKeyboardVariant(id: "exists-unique", title: "∃!", intent: .insertQuantifier(.uniqueExistential)),
        ]),
        logicKey("⊤"), logicKey("⊥"), logicKey("⊢"), logicKey("⊨"),
    ]

    private static func logicKey(_ title: String) -> MathKeyboardKey {
        MathKeyboardKey(id: "logic-\(title)", title: title, intent: setLogicIntent(for: title))
    }

    private static func setLogicIntent(for title: String) -> MathKeyboardIntent {
        switch title {
        case "∈": .insertOperator(.membership)
        case "⊆": .insertOperator(.subset)
        case "⊇": .insertOperator(.superset)
        case "∪": .insertOperator(.union)
        case "∩": .insertOperator(.intersection)
        case "∖": .insertOperator(.setDifference)
        case "×": .insertOperator(.cartesianProduct)
        case "¬": .insertOperator(.logicalNot)
        case "∧": .insertOperator(.logicalAnd)
        case "∨": .insertOperator(.logicalOr)
        case "⇒": .insertOperator(.implies)
        case "⇔": .insertOperator(.iff)
        case "∴": .insertOperator(.therefore)
        case "□̅": .insertNamedOperation(.overline)
        case "⊢": .insertOperator(.turnstile)
        case "⊨": .insertOperator(.models)
        case "℘": .insertNamedOperation(.powerSet)
        case "{x | P(x)}": .insertNamedOperation(.setBuilder)
        case "∅", "ℝ", "∃", "⊤", "⊥": .insertSymbol(title)
        default: .insertSymbol(title)
        }
    }

    public static func keys(for layer: MathKeyboardLayer) -> [MathKeyboardKey] {
        switch layer {
        case .functions: functionLayer
        case .alphabet: alphabetLayer
        case .operators: operatorLayer
        case .setLogic: setLogicLayer
        case .handwriting: []
        }
    }

    public static var alphabetLayer: [MathKeyboardKey] {
        let latin = Array("qwertyuiopasdfghjklzxcvbnm").map {
            MathKeyboardKey(id: "letter-\($0)", title: String($0), intent: .insertSymbol(String($0)))
        }
        let greekPairs: [(Character, Character)] = [
            ("q", ";"), ("w", "ς"), ("e", "ε"), ("r", "ρ"), ("t", "τ"), ("y", "υ"), ("u", "θ"), ("i", "ι"), ("o", "ο"), ("p", "π"),
            ("a", "α"), ("s", "σ"), ("d", "δ"), ("f", "φ"), ("g", "γ"), ("h", "η"), ("j", "ξ"), ("k", "κ"), ("l", "λ"),
            ("z", "ζ"), ("x", "χ"), ("c", "ψ"), ("v", "ω"), ("b", "β"), ("n", "ν"), ("m", "μ"),
        ]
        let greekKeys: [MathKeyboardKey] = greekPairs.map { pair in
            let physical = String(pair.0)
            let title = String(pair.1)
            return MathKeyboardKey(id: "greek-\(physical)", title: title, intent: .insertSymbol(title))
        }
        let digits = Array("1234567890").map {
            MathKeyboardKey(id: "alphabet-digit-\($0)", title: String($0), intent: .insertNumber($0))
        }
        return latin + greekKeys + digits + [
            MathKeyboardKey(id: "alpha-plus", title: "+", intent: .insertOperator(.add)),
            MathKeyboardKey(id: "alpha-minus", title: "−", intent: .insertOperator(.subtract)),
            MathKeyboardKey(id: "alpha-equal", title: "=", intent: .insertComparison(.equal)),
            MathKeyboardKey(id: "alpha-power", title: "□ⁿ", intent: .insertSuperscript),
            MathKeyboardKey(id: "alpha-sqrt", title: "√", intent: .insertSquareRoot),
            MathKeyboardKey(id: "alpha-fraction", title: "a/b", intent: .insertFraction),
            MathKeyboardKey(id: "alpha-group", title: "( )", intent: .insertGroup(.parentheses)),
            MathKeyboardKey(id: "alpha-subscript", title: "□ₙ", intent: .insertSubscript),
        ]
    }

    public static func alphabetKeys(_ alphabet: MathKeyboardAlphabet) -> [MathKeyboardKey] {
        alphabetLayer.filter {
            $0.id.hasPrefix(alphabet == .latin ? "letter-" : "greek-")
                || $0.id.hasPrefix("alphabet-digit-")
                || $0.id.hasPrefix("alpha-")
        }
    }

    public static func intent(for key: MathKeyboardKey, in state: MathKeyboardState) -> MathKeyboardIntent? {
        guard case .supported = key.availability, let intent = key.intent else { return nil }
        guard state.layer == .alphabet, state.shiftState != .off,
              key.id.hasPrefix("letter-") || key.id.hasPrefix("greek-"),
              case .insertSymbol(let symbol) = intent else { return intent }
        return .insertSymbol(symbol.uppercased())
    }

    /// The legend follows the same resolved symbol that a shifted key dispatches.
    public static func title(for key: MathKeyboardKey, in state: MathKeyboardState) -> String {
        guard case .insertSymbol(let symbol)? = intent(for: key, in: state) else { return key.title }
        return symbol
    }
}
