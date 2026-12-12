import Formula
import FormulaUI

/// User-level keyboard intent. It describes requested actions, never Formula nodes or edits.
public enum MathKeyboardIntent: Equatable, Sendable {
    case insertNumber(Character)
    case insertSymbol(String)
    case insertOperator(MathKeyboardOperator)
    case insertNamedOperation(MathKeyboardNamedOperation)
    case insertQuantifier(FormulaQuantifier)
    case insertComparison(FormulaComparisonOperator)
    case insertPi
    case insertFraction
    case insertSquareRoot
    case insertSuperscript
    case insertSquare
    case insertSubscript
    case insertFunction(MathKeyboardFunction)
    case insertGroup(FormulaGroupDelimiter)
    case navigate(MathKeyboardDirection)
    case deleteBackward
    case undo
    case redo
    case confirm
    case switchLayer(MathKeyboardLayer)
    case switchAlphabet(MathKeyboardAlphabet)
    case setShiftState(MathKeyboardShiftState)
    case setHandedness(MathKeyboardHandedness)
    case beginHandwriting
    case handwriting(MathKeyboardHandwritingAction)
}

public enum MathKeyboardOperator: Equatable, Sendable {
    case add
    case subtract
    case multiply
    case divide
    case decimalPoint
    case dot
    case approximatelyEqual
    case equivalent
    case proportional
    case plusMinus
    case minusPlus
    case composition
    case factorial
    case modulo
    case tensorProduct
    case cartesianProduct
    case integral
    case summation
    case product
    case limit
    case derivative
    case gradient
    case membership
    case subset
    case superset
    case union
    case intersection
    case setDifference
    case logicalNot
    case logicalAnd
    case logicalOr
    case implies
    case iff
    case therefore
    case turnstile
    case models
    case muchLess
    case muchGreater
    case infinity
    case perpendicular
    case parallel
    case angle
    case degree
    case partialDerivative
    case partialSecondDerivative
    case notMembership
    case contains
    case strictSubset
    case notSubset
    case strictSuperset
    case notSuperset
    case because
}

/// Named constructs shown by the keyboard. The adapter maps them to typed Formula templates;
/// this enables authoring without claiming that the current interpreter/evaluator supports them.
public enum MathKeyboardNamedOperation: String, Equatable, Sendable {
    case tangent = "tan"
    case naturalLog = "ln"
    case logarithm = "log"
    case exponential = "exp"
    case absoluteValue
    case floor
    case ceiling
    case minimum = "min"
    case maximum = "max"
    case sign = "sgn"
    case binomial
    case matrix
    case cases
    case parametric
    case vector
    case nthRoot
    case cubeRoot
    case cube
    case reciprocal
    case logarithmWithBase
    case arctangent = "arctan"
    case hyperbolicTangent = "tanh"
    case arcsine = "arcsin"
    case hyperbolicSine = "sinh"
    case arccosine = "arccos"
    case hyperbolicCosine = "cosh"
    case matrixThreeByThree = "matrix3x3"
    case parenthesizedMatrix = "pmatrix"
    case determinant = "determinant"
    case threeCases = "cases3"
    case parametricThreeDimensional = "parametric3d"
    case overline
    case boundedIntegral = "integral-bounded"
    case doubleIntegral = "double-integral"
    case tripleIntegral = "triple-integral"
    case contourIntegral = "contour-integral"
    case unboundedSum = "sum"
    case singleLimitSum = "sum-single-limit"
    case unboundedProduct = "product"
    case singleLimitProduct = "product-single-limit"
    case secondDerivative = "derivative-second"
    case nthDerivative = "derivative-nth"
    case powerSet
    case setBuilder


}

public enum MathKeyboardFunction: Equatable, Sendable {
    case sine
    case cosine
    case tangent
    case naturalLog
    case logarithm
    case exponential
}

public enum MathKeyboardDirection: Equatable, Sendable {
    case left
    case right
    case up
    case down
}

public enum MathKeyboardLayer: String, CaseIterable, Equatable, Sendable {
    case functions
    case alphabet
    case operators
    case setLogic
    case handwriting
}

public enum MathKeyboardAlphabet: Equatable, Sendable {
    case latin
    case greek
}

public enum MathKeyboardShiftState: Equatable, Sendable {
    case off
    case oneShot
    case capsLock
}

public enum MathKeyboardHandedness: Equatable, Sendable {
    case left
    case right
}

public enum MathKeyboardHandwritingAction: Equatable, Sendable {
    case clear
    case cancel
    case confirm
}

public enum MathKeyboardHostAction: Equatable, Sendable {
    case undo
    case redo
    case confirm
}

public enum MathKeyboardUnavailableReason: Equatable, Sendable {
    case formulaCapabilityMissing(String)
    case structuralSelectionPolicyMissing(String)
    case navigationCapabilityMissing(String)
    case handwritingRecognitionNotConnected
}

public enum MathKeyboardRoute: Sendable {
    case formula(FormulaAuthoringInputEvent)
    case verticalNavigation(FormulaVerticalDirection)
    case host(MathKeyboardHostAction)
    case unavailable(MathKeyboardUnavailableReason)
    case keyboardState
}

/// Narrow adapter from keyboard vocabulary into the existing FormulaUI contract.
public enum MathKeyboardFormulaUIAdapter {
    public static func route(
        _ intent: MathKeyboardIntent,
        selection: AuthoringSelectionState? = nil
    ) -> MathKeyboardRoute {
        let normalizedIntent: MathKeyboardIntent
        switch intent {
        case .insertOperator(.divide), .insertSymbol("/"):
            normalizedIntent = .insertFraction
        default:
            normalizedIntent = intent
        }

        if case .range? = selection, requiresNonWrappingSelectionPolicy(normalizedIntent) {
            return .unavailable(.structuralSelectionPolicyMissing(
                "FormulaUI does not define replacing a selection with a condition operator; selection was left unchanged"
            ))
        }
        switch normalizedIntent {
        case .insertNumber(let character):
            return .formula(.typedGrapheme(character))
        case .insertSymbol(let symbol):
            return .formula(.explicitVirtualKey(.insertSymbol(symbol)))
        case .insertOperator(let operation):
            if operation == .decimalPoint { return .formula(.typedGrapheme(".")) }
            switch operation {
            case .integral: return .formula(.explicitVirtualKey(.insertTemplate(.integral(.simple))))
            case .summation: return .formula(.explicitVirtualKey(.insertTemplate(.summation(bounded: true))))
            case .product: return .formula(.explicitVirtualKey(.insertTemplate(.product(bounded: true))))
            case .limit: return .formula(.explicitVirtualKey(.insertTemplate(.limit)))
            case .derivative: return .formula(.explicitVirtualKey(.insertTemplate(.derivative(order: 1, partial: false))))
            case .partialDerivative: return .formula(.explicitVirtualKey(.insertTemplate(.derivative(order: 1, partial: true))))
            case .partialSecondDerivative: return .formula(.explicitVirtualKey(.insertTemplate(.derivative(order: 2, partial: true))))
            case .gradient: return .formula(.explicitVirtualKey(.insertTemplate(.gradientApplication)))
            default:
                guard let typed = operation.formulaOperator else {
                    return .unavailable(.formulaCapabilityMissing("No Formula notation mapping for this key"))
                }
                return .formula(.explicitVirtualKey(.insertTypedOperation(typed)))
            }
        case .insertNamedOperation(let operation):
            return .formula(.explicitVirtualKey(.insertTemplate(operation.templateKind)))
        case .insertQuantifier(let quantifier):
            return .formula(.explicitVirtualKey(.insertTemplate(.quantifier(quantifier))))
        case .insertComparison(let comparison):
            return .formula(.explicitVirtualKey(.comparisonTemplate(comparison)))
        case .insertPi:
            return .formula(.explicitVirtualKey(.insertPi))
        case .insertFraction:
            return .formula(.explicitVirtualKey(.fractionTemplate))
        case .insertSquareRoot:
            return .formula(.explicitVirtualKey(.squareRoot))
        case .insertSuperscript:
            return .formula(.explicitVirtualKey(.superscriptTemplate))
        case .insertSquare:
            return .formula(.explicitVirtualKey(.squareTemplate))
        case .insertSubscript:
            return .formula(.explicitVirtualKey(.subscriptTemplate))
        case .insertFunction(.sine):
            return .formula(.explicitVirtualKey(.insertTemplate(.application(.sine))))
        case .insertFunction(.cosine):
            return .formula(.explicitVirtualKey(.insertTemplate(.application(.cosine))))
        case .insertFunction(.tangent):
            return .formula(.explicitVirtualKey(.insertTemplate(.application(.tangent))))
        case .insertFunction(.naturalLog):
            return .formula(.explicitVirtualKey(.insertTemplate(.application(.naturalLog))))
        case .insertFunction(.logarithm):
            return .formula(.explicitVirtualKey(.insertTemplate(.application(.logarithm))))
        case .insertFunction(.exponential):
            return .formula(.explicitVirtualKey(.insertTemplate(.application(.exponential))))
        case .insertGroup(let delimiter):
            return .formula(.explicitVirtualKey(.groupTemplate(delimiter)))
        case .navigate(.left):
            return .formula(.moveHorizontal(.left))
        case .navigate(.right):
            return .formula(.moveHorizontal(.right))
        case .navigate(.up):
            return .verticalNavigation(.up)
        case .navigate(.down):
            return .verticalNavigation(.down)
        case .deleteBackward:
            return .formula(.backspace)
        case .undo:
            return .host(.undo)
        case .redo:
            return .host(.redo)
        case .confirm:
            return .host(.confirm)
        case .switchLayer, .switchAlphabet, .setShiftState, .setHandedness, .beginHandwriting, .handwriting:
            return .keyboardState
        }
    }

    private static func requiresNonWrappingSelectionPolicy(_ intent: MathKeyboardIntent) -> Bool {
        switch intent {
        case .insertComparison:
            true
        default:
            false
        }
    }
}

private extension MathKeyboardOperator {
    var formulaOperator: FormulaOperator? {
        switch self {
        case .add: .add; case .subtract: .subtract; case .multiply: .multiply; case .divide: .divide
        case .decimalPoint: .decimalPoint; case .dot: .dot; case .approximatelyEqual: .approximatelyEqual
        case .equivalent: .equivalent; case .proportional: .proportional; case .plusMinus: .plusMinus; case .minusPlus: .minusPlus
        case .composition: .composition; case .factorial: .factorial; case .modulo: .modulo
        case .tensorProduct: .tensorProduct; case .cartesianProduct: .cartesianProduct
        case .integral, .summation, .product, .limit, .derivative, .gradient,
             .partialDerivative, .partialSecondDerivative: nil
        case .membership: .membership; case .subset: .subset; case .superset: .superset
        case .union: .union; case .intersection: .intersection; case .setDifference: .setDifference
        case .logicalNot: .logicalNot; case .logicalAnd: .logicalAnd; case .logicalOr: .logicalOr
        case .implies: .implies; case .iff: .iff; case .therefore: .therefore; case .turnstile: .turnstile
        case .models: .models; case .muchLess: .muchLess; case .muchGreater: .muchGreater; case .infinity: .infinity
        case .perpendicular: .perpendicular; case .parallel: .parallel; case .angle: .angle; case .degree: .degree
        case .notMembership: .notMembership; case .contains: .contains; case .strictSubset: .strictSubset
        case .notSubset: .notSubset; case .strictSuperset: .strictSuperset; case .notSuperset: .notSuperset
        case .because: .because
        }
    }
}

private extension MathKeyboardNamedOperation {
    var templateKind: FormulaTemplateKind {
        switch self {
        case .tangent: .application(.tangent)
        case .naturalLog: .application(.naturalLog)
        case .logarithm: .application(.logarithm)
        case .exponential: .application(.exponential)
        case .absoluteValue: .application(.absoluteValue)
        case .floor: .application(.floor)
        case .ceiling: .application(.ceiling)
        case .minimum: .application(.minimum)
        case .maximum: .application(.maximum)
        case .sign: .application(.sign)
        case .binomial: .binomial
        case .matrix: .matrix(rows: 2, columns: 2, determinant: false)
        case .cases: .piecewise(caseCount: 2)
        case .parametric: .parametric(dimensions: 2)
        case .vector: .vector
        case .nthRoot: .indexedRoot
        case .cubeRoot: .cubeRoot
        case .cube: .power(.cube)
        case .reciprocal: .power(.reciprocal)
        case .logarithmWithBase: .logarithmWithBase
        case .arctangent: .application(.arctangent)
        case .hyperbolicTangent: .application(.hyperbolicTangent)
        case .arcsine: .application(.arcsine)
        case .hyperbolicSine: .application(.hyperbolicSine)
        case .arccosine: .application(.arccosine)
        case .hyperbolicCosine: .application(.hyperbolicCosine)
        case .matrixThreeByThree: .matrix(rows: 3, columns: 3, determinant: false)
        case .parenthesizedMatrix: .parenthesizedMatrix(rows: 2, columns: 2)
        case .determinant: .matrix(rows: 2, columns: 2, determinant: true)
        case .threeCases: .piecewise(caseCount: 3)
        case .parametricThreeDimensional: .parametric(dimensions: 3)
        case .overline: .overline
        case .boundedIntegral: .integral(.bounded)
        case .doubleIntegral: .integral(.double)
        case .tripleIntegral: .integral(.triple)
        case .contourIntegral: .integral(.contour)
        case .unboundedSum: .summation(bounded: false)
        case .singleLimitSum: .summation(bounded: true)
        case .unboundedProduct: .product(bounded: false)
        case .singleLimitProduct: .product(bounded: true)
        case .secondDerivative: .derivative(order: 2, partial: false)
        case .nthDerivative: .derivative(order: 0, partial: false)
        case .powerSet: .powerSet
        case .setBuilder: .setBuilder
        }
    }
}
