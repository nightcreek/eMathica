import Foundation
import MathSemantics
import NumericalComputation
import PluginSystem
import PluginSystemTransport
import PluginSystemWire
import SymbolicComputation

/// The iPad host owns these adapters. PluginSystem stays independent of the math packages.
enum PluginMathCapabilityOffers {
    static let differentiate = PluginWireOperationDescriptor(
        identifier: "org.emathica.symbolic.differentiate",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )
    static let evaluateReal = PluginWireOperationDescriptor(
        identifier: "org.emathica.numerical.evaluate-real",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    static func make() -> [PluginWorkflowCapabilityOffer] {
        let differentiateCapability = PluginCapability<PluginDifferentiateRequest, PluginDifferentiateResponse>(
            descriptor: PluginCapabilityDescriptor(
                identifier: differentiate.identifier,
                contractVersion: differentiate.contractVersion,
                requirement: .required
            )
        ) { request, _ in
            try await PluginMathOperations.differentiate(request)
        }
        let evaluateCapability = PluginCapability<PluginRealEvaluationRequest, PluginRealEvaluationResponse>(
            descriptor: PluginCapabilityDescriptor(
                identifier: evaluateReal.identifier,
                contractVersion: evaluateReal.contractVersion,
                requirement: .required
            )
        ) { request, _ in
            try await PluginMathOperations.evaluate(request)
        }

        guard let differentiateBinding = try? PluginWireCapabilityBinding(
            operation: differentiate,
            capability: differentiateCapability
        ), let evaluateBinding = try? PluginWireCapabilityBinding(
            operation: evaluateReal,
            capability: evaluateCapability
        ) else {
            return []
        }

        return [
            PluginWorkflowCapabilityOffer(
                binding: differentiateBinding,
                displayName: "符号求导",
                authorizationDescription: "将插件提供的结构化公式交给 SymbolicComputation 求导，并返回候选式、条件与状态。"
            ),
            PluginWorkflowCapabilityOffer(
                binding: evaluateBinding,
                displayName: "实数数值求值",
                authorizationDescription: "将结构化公式和有限实数绑定交给 NumericalComputation 求值，并保留未定义、不支持和预算状态。"
            )
        ]
    }
}

private nonisolated enum PluginMathOperations {
    static func differentiate(_ request: PluginDifferentiateRequest) async throws -> PluginDifferentiateResponse {
        try Task.checkCancellation()
        guard request.variable.utf8.count <= 128 else { throw PluginMathAdapterError.invalidSymbol }
        let symbolNames = try request.expression.symbolNames()
        let symbols = try makeSymbols(symbolNames.union([request.variable]))
        var nodeVisits = 0
        let expression = try request.expression.makeExpr(
            symbols: symbols,
            depth: 0,
            nodeVisits: &nodeVisits
        )
        guard let variable = symbols[request.variable] else { throw PluginMathAdapterError.invalidSymbol }

        let cancellation = SymbolicCancellation()
        return try await withTaskCancellationHandler {
            let result = SymbolicComputationEngine().differentiate(
                expression,
                withRespectTo: variable,
                context: SymbolicComputationContext(
                    budget: SymbolicComputationBudget(
                        maximumNodeVisits: 5_000,
                        maximumSteps: 5_000,
                        maximumExpandedTerms: 256,
                        maximumPolynomialDegree: 32
                    ),
                    cancellation: cancellation
                )
            )
            try Task.checkCancellation()
            return try PluginDifferentiateResponse(result)
        } onCancel: {
            cancellation.cancel()
        }
    }

    static func evaluate(_ request: PluginRealEvaluationRequest) async throws -> PluginRealEvaluationResponse {
        try Task.checkCancellation()
        guard request.bindings.count <= 64,
              request.bindings.keys.allSatisfy({ $0.utf8.count <= 128 }),
              request.bindings.values.allSatisfy(\.isFinite) else {
            throw PluginMathAdapterError.invalidBindings
        }
        let symbolNames = try request.expression.symbolNames().union(request.bindings.keys)
        let symbols = try makeSymbols(symbolNames)
        var nodeVisits = 0
        let expression = try request.expression.makeExpr(
            symbols: symbols,
            depth: 0,
            nodeVisits: &nodeVisits
        )
        let bindings = Dictionary(uniqueKeysWithValues: request.bindings.compactMap { name, value in
            symbols[name].map { ($0, value) }
        })
        let result = RealScalarEvaluator(
            budget: RealScalarEvaluationBudget(maximumNodeVisits: 5_000, maximumDepth: 64)
        ).evaluate(expression, bindings: bindings)
        try Task.checkCancellation()
        return PluginRealEvaluationResponse(result)
    }

    private static func makeSymbols(_ names: Set<String>) throws -> [String: Symbol] {
        guard names.count <= 64, names.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 128 }) else {
            throw PluginMathAdapterError.invalidSymbol
        }
        var scope = SymbolScope()
        var symbols: [String: Symbol] = [:]
        for name in names.sorted() {
            scope = try scope.addingDeclaration(named: name).scope
            guard case .unique(let symbol) = scope.lookup(named: name) else {
                throw PluginMathAdapterError.invalidSymbol
            }
            symbols[name] = symbol
        }
        return symbols
    }
}

private nonisolated enum PluginMathAdapterError: Error {
    case invalidSymbol
    case invalidBindings
    case expressionLimitExceeded
    case invalidExpression
}

private nonisolated struct PluginDifferentiateRequest: Codable, Sendable {
    let expression: PluginMathExpression
    let variable: String
}

private nonisolated struct PluginDifferentiateResponse: Codable, Sendable {
    let candidate: PluginMathExpression?
    let conditions: [PluginSymbolicCondition]
    let status: String
    let diagnostics: [String]

    init(_ result: SymbolicTransformationResult) throws {
        candidate = result.candidate.map(PluginMathExpression.init)
        conditions = try result.conditions.map(PluginSymbolicCondition.init)
        status = result.status.pluginWireName
        diagnostics = result.diagnostics.map(\.pluginWireName)
    }
}

private nonisolated struct PluginRealEvaluationRequest: Codable, Sendable {
    let expression: PluginMathExpression
    let bindings: [String: Double]
}

private nonisolated struct PluginRealEvaluationResponse: Codable, Sendable {
    let result: PluginRealEvaluationResult

    init(_ result: RealScalarEvaluation) {
        self.result = PluginRealEvaluationResult(result)
    }
}

private nonisolated enum PluginRealEvaluationResult: Codable, Sendable {
    case value(Double)
    case undefined(String)
    case unsupported(reason: String, symbol: String?)
    case numericalFailure
    case budgetExceeded

    private enum CodingKeys: String, CodingKey { case kind, value, reason, symbol }
    private enum Kind: String, Codable { case value, undefined, unsupported, numericalFailure, budgetExceeded }

    init(_ result: RealScalarEvaluation) {
        switch result {
        case .value(let value): self = .value(value)
        case .undefined(let reason): self = .undefined(reason.pluginWireName)
        case .unsupported(.missingSymbolBinding(let symbol)):
            self = .unsupported(reason: "missing_symbol_binding", symbol: symbol.name)
        case .unsupported(.zeroToZeroPowerSemanticsUnresolved):
            self = .unsupported(reason: "zero_to_zero_power_semantics_unresolved", symbol: nil)
        case .numericalFailure: self = .numericalFailure
        case .budgetExceeded: self = .budgetExceeded
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .value: self = .value(try container.decode(Double.self, forKey: .value))
        case .undefined: self = .undefined(try container.decode(String.self, forKey: .reason))
        case .unsupported:
            self = .unsupported(
                reason: try container.decode(String.self, forKey: .reason),
                symbol: try container.decodeIfPresent(String.self, forKey: .symbol)
            )
        case .numericalFailure: self = .numericalFailure
        case .budgetExceeded: self = .budgetExceeded
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .value(let value):
            try container.encode(Kind.value, forKey: .kind)
            try container.encode(value, forKey: .value)
        case .undefined(let reason):
            try container.encode(Kind.undefined, forKey: .kind)
            try container.encode(reason, forKey: .reason)
        case .unsupported(let reason, let symbol):
            try container.encode(Kind.unsupported, forKey: .kind)
            try container.encode(reason, forKey: .reason)
            try container.encodeIfPresent(symbol, forKey: .symbol)
        case .numericalFailure:
            try container.encode(Kind.numericalFailure, forKey: .kind)
        case .budgetExceeded:
            try container.encode(Kind.budgetExceeded, forKey: .kind)
        }
    }
}

private nonisolated struct PluginSymbolicCondition: Codable, Sendable {
    let origin: String
    let condition: PluginMathCondition

    init(_ condition: SymbolicCondition) throws {
        origin = condition.origin.pluginWireName
        self.condition = try PluginMathCondition(condition.condition, depth: 0)
    }
}

private nonisolated struct PluginMathCondition: Codable, Sendable {
    enum Kind: String, Codable { case comparison, allOf, isDefined }

    let kind: Kind
    let relation: String?
    let left: PluginMathExpression?
    let right: PluginMathExpression?
    let conditions: [PluginMathCondition]?
    let expression: PluginMathExpression?

    init(_ condition: Condition, depth: Int) throws {
        guard depth <= 64 else { throw PluginMathAdapterError.expressionLimitExceeded }
        switch condition {
        case .comparison(let relation, let left, let right):
            kind = .comparison
            self.relation = relation.pluginWireName
            self.left = PluginMathExpression(left)
            self.right = PluginMathExpression(right)
            conditions = nil
            expression = nil
        case .allOf(let conditions):
            kind = .allOf
            relation = nil
            left = nil
            right = nil
            self.conditions = try conditions.map { try PluginMathCondition($0, depth: depth + 1) }
            expression = nil
        case .isDefined(let expression):
            kind = .isDefined
            relation = nil
            left = nil
            right = nil
            conditions = nil
            self.expression = PluginMathExpression(expression)
        }
    }
}

/// Version 1 wire expression tree. It carries exact rational constants and symbol names;
/// it never reparses a display string or serializes a floating-point approximation as exact.
private nonisolated indirect enum PluginMathExpression: Codable, Sendable {
    case number(numerator: Int64, denominator: Int64)
    case pi
    case symbol(String)
    case unary(PluginMathUnaryOperation, PluginMathExpression)
    case binary(PluginMathBinaryOperation, PluginMathExpression, PluginMathExpression)
    case function(PluginMathFunction, PluginMathExpression)
    case logarithm(PluginMathExpression, PluginMathExpression)
    case minimum(PluginMathExpression, PluginMathExpression)
    case maximum(PluginMathExpression, PluginMathExpression)

    private enum CodingKeys: String, CodingKey {
        case kind, numerator, denominator, name, operation, operand, left, right, base, argument
    }
    private enum Kind: String, Codable {
        case number, pi, symbol, unary, binary, function, logarithm, minimum, maximum
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        switch kind {
        case .number:
            try Self.requireKeys(container, [.kind, .numerator, .denominator])
            self = .number(
                numerator: try container.decode(Int64.self, forKey: .numerator),
                denominator: try container.decode(Int64.self, forKey: .denominator)
            )
        case .pi:
            try Self.requireKeys(container, [.kind])
            self = .pi
        case .symbol:
            try Self.requireKeys(container, [.kind, .name])
            self = .symbol(try container.decode(String.self, forKey: .name))
        case .unary:
            try Self.requireKeys(container, [.kind, .operation, .operand])
            self = .unary(
                try container.decode(PluginMathUnaryOperation.self, forKey: .operation),
                try container.decode(PluginMathExpression.self, forKey: .operand)
            )
        case .binary:
            try Self.requireKeys(container, [.kind, .operation, .left, .right])
            self = .binary(
                try container.decode(PluginMathBinaryOperation.self, forKey: .operation),
                try container.decode(PluginMathExpression.self, forKey: .left),
                try container.decode(PluginMathExpression.self, forKey: .right)
            )
        case .function:
            try Self.requireKeys(container, [.kind, .operation, .argument])
            self = .function(
                try container.decode(PluginMathFunction.self, forKey: .operation),
                try container.decode(PluginMathExpression.self, forKey: .argument)
            )
        case .logarithm:
            try Self.requireKeys(container, [.kind, .base, .argument])
            self = .logarithm(
                try container.decode(PluginMathExpression.self, forKey: .base),
                try container.decode(PluginMathExpression.self, forKey: .argument)
            )
        case .minimum, .maximum:
            try Self.requireKeys(container, [.kind, .left, .right])
            let left = try container.decode(PluginMathExpression.self, forKey: .left)
            let right = try container.decode(PluginMathExpression.self, forKey: .right)
            self = kind == .minimum ? .minimum(left, right) : .maximum(left, right)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .number(let numerator, let denominator):
            try container.encode(Kind.number, forKey: .kind)
            try container.encode(numerator, forKey: .numerator)
            try container.encode(denominator, forKey: .denominator)
        case .pi:
            try container.encode(Kind.pi, forKey: .kind)
        case .symbol(let name):
            try container.encode(Kind.symbol, forKey: .kind)
            try container.encode(name, forKey: .name)
        case .unary(let operation, let operand):
            try container.encode(Kind.unary, forKey: .kind)
            try container.encode(operation, forKey: .operation)
            try container.encode(operand, forKey: .operand)
        case .binary(let operation, let left, let right):
            try container.encode(Kind.binary, forKey: .kind)
            try container.encode(operation, forKey: .operation)
            try container.encode(left, forKey: .left)
            try container.encode(right, forKey: .right)
        case .function(let operation, let argument):
            try container.encode(Kind.function, forKey: .kind)
            try container.encode(operation, forKey: .operation)
            try container.encode(argument, forKey: .argument)
        case .logarithm(let base, let argument):
            try container.encode(Kind.logarithm, forKey: .kind)
            try container.encode(base, forKey: .base)
            try container.encode(argument, forKey: .argument)
        case .minimum(let left, let right):
            try container.encode(Kind.minimum, forKey: .kind)
            try container.encode(left, forKey: .left)
            try container.encode(right, forKey: .right)
        case .maximum(let left, let right):
            try container.encode(Kind.maximum, forKey: .kind)
            try container.encode(left, forKey: .left)
            try container.encode(right, forKey: .right)
        }
    }

    init(_ expression: Expr) {
        switch expression {
        case .number(let number): self = .number(numerator: number.numerator, denominator: number.denominator)
        case .pi: self = .pi
        case .symbol(let symbol): self = .symbol(symbol.name)
        case .unary(let operation, let operand):
            self = .unary(PluginMathUnaryOperation(operation), PluginMathExpression(operand))
        case .binary(let operation, let left, let right):
            self = .binary(PluginMathBinaryOperation(operation), PluginMathExpression(left), PluginMathExpression(right))
        case .sine(let value): self = .function(.sine, PluginMathExpression(value))
        case .cosine(let value): self = .function(.cosine, PluginMathExpression(value))
        case .tangent(let value): self = .function(.tangent, PluginMathExpression(value))
        case .hyperbolicSine(let value): self = .function(.hyperbolicSine, PluginMathExpression(value))
        case .hyperbolicCosine(let value): self = .function(.hyperbolicCosine, PluginMathExpression(value))
        case .hyperbolicTangent(let value): self = .function(.hyperbolicTangent, PluginMathExpression(value))
        case .arctangent(let value): self = .function(.arctangent, PluginMathExpression(value))
        case .exponential(let value): self = .function(.exponential, PluginMathExpression(value))
        case .naturalLogarithm(let value): self = .function(.naturalLogarithm, PluginMathExpression(value))
        case .absoluteValue(let value): self = .function(.absoluteValue, PluginMathExpression(value))
        case .floor(let value): self = .function(.floor, PluginMathExpression(value))
        case .ceiling(let value): self = .function(.ceiling, PluginMathExpression(value))
        case .sign(let value): self = .function(.sign, PluginMathExpression(value))
        case .logarithm(let base, let argument):
            self = .logarithm(PluginMathExpression(base), PluginMathExpression(argument))
        case .minimum(let left, let right):
            self = .minimum(PluginMathExpression(left), PluginMathExpression(right))
        case .maximum(let left, let right):
            self = .maximum(PluginMathExpression(left), PluginMathExpression(right))
        }
    }

    func symbolNames() throws -> Set<String> {
        var names: Set<String> = []
        var nodeVisits = 0
        try collectSymbols(into: &names, depth: 0, nodeVisits: &nodeVisits)
        return names
    }

    func makeExpr(symbols: [String: Symbol], depth: Int, nodeVisits: inout Int) throws -> Expr {
        guard depth <= 64, nodeVisits < 512 else { throw PluginMathAdapterError.expressionLimitExceeded }
        nodeVisits += 1
        switch self {
        case .number(let numerator, let denominator):
            guard denominator != 0 else { throw PluginMathAdapterError.invalidExpression }
            return .number(try ExactNumber(numerator: numerator, denominator: denominator))
        case .pi: return .pi
        case .symbol(let name):
            guard let symbol = symbols[name] else { throw PluginMathAdapterError.invalidSymbol }
            return .symbol(symbol)
        case .unary(let operation, let operand):
            return .unary(operation.mathSemanticsOperation, try operand.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits))
        case .binary(let operation, let left, let right):
            return .binary(
                operation.mathSemanticsOperation,
                try left.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits),
                try right.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits)
            )
        case .function(let function, let argument):
            let expression = try argument.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits)
            return function.makeExpr(expression)
        case .logarithm(let base, let argument):
            return .logarithm(
                base: try base.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits),
                argument: try argument.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits)
            )
        case .minimum(let left, let right):
            return .minimum(
                try left.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits),
                try right.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits)
            )
        case .maximum(let left, let right):
            return .maximum(
                try left.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits),
                try right.makeExpr(symbols: symbols, depth: depth + 1, nodeVisits: &nodeVisits)
            )
        }
    }

    private func collectSymbols(into names: inout Set<String>, depth: Int, nodeVisits: inout Int) throws {
        guard depth <= 64, nodeVisits < 512 else { throw PluginMathAdapterError.expressionLimitExceeded }
        nodeVisits += 1
        switch self {
        case .symbol(let name):
            guard !name.isEmpty, name.utf8.count <= 128 else { throw PluginMathAdapterError.invalidSymbol }
            names.insert(name)
        case .unary(_, let operand), .function(_, let operand):
            try operand.collectSymbols(into: &names, depth: depth + 1, nodeVisits: &nodeVisits)
        case .binary(_, let left, let right), .minimum(let left, let right), .maximum(let left, let right):
            try left.collectSymbols(into: &names, depth: depth + 1, nodeVisits: &nodeVisits)
            try right.collectSymbols(into: &names, depth: depth + 1, nodeVisits: &nodeVisits)
        case .logarithm(let base, let argument):
            try base.collectSymbols(into: &names, depth: depth + 1, nodeVisits: &nodeVisits)
            try argument.collectSymbols(into: &names, depth: depth + 1, nodeVisits: &nodeVisits)
        case .number, .pi: break
        }
        guard names.count <= 64 else { throw PluginMathAdapterError.expressionLimitExceeded }
    }

    private static func requireKeys(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ expected: [CodingKeys]
    ) throws {
        guard Set(container.allKeys) == Set(expected) else {
            throw DecodingError.dataCorrupted(.init(codingPath: container.codingPath, debugDescription: "Invalid expression node fields."))
        }
    }
}

private nonisolated enum PluginMathUnaryOperation: String, Codable, Sendable {
    case positive, negate, squareRoot
    init(_ operation: UnaryOperation) {
        switch operation { case .positive: self = .positive; case .negate: self = .negate; case .squareRoot: self = .squareRoot }
    }
    var mathSemanticsOperation: UnaryOperation {
        switch self { case .positive: .positive; case .negate: .negate; case .squareRoot: .squareRoot }
    }
}

private nonisolated enum PluginMathBinaryOperation: String, Codable, Sendable {
    case add, subtract, multiply, divide, power
    init(_ operation: BinaryOperation) {
        switch operation { case .add: self = .add; case .subtract: self = .subtract; case .multiply: self = .multiply; case .divide: self = .divide; case .power: self = .power }
    }
    var mathSemanticsOperation: BinaryOperation {
        switch self { case .add: .add; case .subtract: .subtract; case .multiply: .multiply; case .divide: .divide; case .power: .power }
    }
}

private nonisolated enum PluginMathFunction: String, Codable, Sendable {
    case sine, cosine, tangent, hyperbolicSine, hyperbolicCosine, hyperbolicTangent
    case arctangent, exponential, naturalLogarithm, absoluteValue, floor, ceiling, sign

    func makeExpr(_ value: Expr) -> Expr {
        switch self {
        case .sine: .sine(value)
        case .cosine: .cosine(value)
        case .tangent: .tangent(value)
        case .hyperbolicSine: .hyperbolicSine(value)
        case .hyperbolicCosine: .hyperbolicCosine(value)
        case .hyperbolicTangent: .hyperbolicTangent(value)
        case .arctangent: .arctangent(value)
        case .exponential: .exponential(value)
        case .naturalLogarithm: .naturalLogarithm(value)
        case .absoluteValue: .absoluteValue(value)
        case .floor: .floor(value)
        case .ceiling: .ceiling(value)
        case .sign: .sign(value)
        }
    }
}

private extension ComparisonRelation {
    nonisolated var pluginWireName: String {
        switch self {
        case .equal: "equal"
        case .notEqual: "notEqual"
        case .lessThan: "lessThan"
        case .lessThanOrEqual: "lessThanOrEqual"
        case .greaterThan: "greaterThan"
        case .greaterThanOrEqual: "greaterThanOrEqual"
        }
    }
}

private extension SymbolicComputationStatus {
    nonisolated var pluginWireName: String {
        switch self {
        case .completed: "completed"
        case .conditional: "conditional"
        case .partial: "partial"
        case .unresolved: "unresolved"
        case .unsupported: "unsupported"
        case .undefined: "undefined"
        case .budgetExceeded: "budgetExceeded"
        case .cancelled: "cancelled"
        case .numericalFailure: "numericalFailure"
        case .failed: "failed"
        }
    }
}

private extension SymbolicConditionOrigin {
    nonisolated var pluginWireName: String {
        switch self {
        case .inputDomain: "inputDomain"
        case .functionDomain: "functionDomain"
        case .explicitAssumption: "explicitAssumption"
        case .transformationPrecondition: "transformationPrecondition"
        case .derivativeDomain: "derivativeDomain"
        case .solutionDomain: "solutionDomain"
        }
    }
}

private extension SymbolicDiagnosticCode {
    nonisolated var pluginWireName: String {
        switch self {
        case .unsupportedExpression: "unsupportedExpression"
        case .unsupportedEquation: "unsupportedEquation"
        case .unsupportedExponent: "unsupportedExponent"
        case .unsupportedPolynomialShape: "unsupportedPolynomialShape"
        case .zeroPolynomialFactorization: "zeroPolynomialFactorization"
        case .factorizationIncomplete: "factorizationIncomplete"
        case .exactArithmeticOverflow: "exactArithmeticOverflow"
        case .divisionByZero: "divisionByZero"
        case .negativeSquareRoot: "negativeSquareRoot"
        case .nonPositiveLogarithmArgument: "nonPositiveLogarithmArgument"
        case .invalidRealPower: "invalidRealPower"
        case .undefinedAfterSubstitution: "undefinedAfterSubstitution"
        case .missingExactBinding: "missingExactBinding"
        case .missingApproximateBinding: "missingApproximateBinding"
        case .nonFiniteApproximation: "nonFiniteApproximation"
        case .nodeBudgetExceeded: "nodeBudgetExceeded"
        case .stepBudgetExceeded: "stepBudgetExceeded"
        case .expansionBudgetExceeded: "expansionBudgetExceeded"
        case .polynomialDegreeExceeded: "polynomialDegreeExceeded"
        case .conditionCouldNotBeResolved: "conditionCouldNotBeResolved"
        case .conditionUndefined: "conditionUndefined"
        case .conditionNotSatisfied: "conditionNotSatisfied"
        case .rationalExpressionUnsupported: "rationalExpressionUnsupported"
        case .integrationUnresolved: "integrationUnresolved"
        case .emptyDomainForEquivalence: "emptyDomainForEquivalence"
        case .equivalenceUnresolvedUnderAssumptions: "equivalenceUnresolvedUnderAssumptions"
        case .rationalDomainWitnessUnavailable: "rationalDomainWitnessUnavailable"
        case .cancelled: "cancelled"
        case .computationFailed: "computationFailed"
        }
    }
}

private extension RealScalarUndefinedReason {
    nonisolated var pluginWireName: String {
        switch self {
        case .divisionByZero: "divisionByZero"
        case .negativeSquareRoot: "negativeSquareRoot"
        case .nonRealPower: "nonRealPower"
        case .nonPositiveNaturalLogarithm: "nonPositiveNaturalLogarithm"
        case .invalidRealLogarithmBase: "invalidRealLogarithmBase"
        case .nonPositiveLogarithmArgument: "nonPositiveLogarithmArgument"
        }
    }
}
