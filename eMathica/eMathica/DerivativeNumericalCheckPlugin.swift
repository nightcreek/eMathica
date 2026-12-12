import Foundation
import MathSemantics
import NumericalComputation
import PluginSystem
import SymbolicComputation

struct DerivativeNumericalCheckRequest: Sendable {
    let expression: Expr
    let variable: Symbol
    let points: [Double]
    let relativeStep: Double

    init(
        expression: Expr,
        variable: Symbol,
        points: [Double],
        relativeStep: Double = 1e-5
    ) {
        self.expression = expression
        self.variable = variable
        self.points = points
        self.relativeStep = relativeStep
    }
}

struct DerivativeSymbolicRequest: Sendable {
    let expression: Expr
    let variable: Symbol
}

enum DerivativeNumericalEvaluationRequest: Sendable {
    case expression(Expr, bindings: [Symbol: Double])
    case condition(Condition, bindings: [Symbol: Double])
}

enum DerivativeNumericalEvaluationResponse: Sendable {
    case scalar(RealScalarEvaluation)
    case condition(RealConditionEvaluation)
    case adapterFailure(String)
}

struct DerivativeNumericalCheckAdapters: Sendable {
    let differentiate: @Sendable (DerivativeSymbolicRequest) async throws -> SymbolicTransformationResult
    let evaluate: @Sendable (DerivativeNumericalEvaluationRequest) async throws -> DerivativeNumericalEvaluationResponse

    init(
        differentiate: @escaping @Sendable (DerivativeSymbolicRequest) async throws -> SymbolicTransformationResult,
        evaluate: @escaping @Sendable (DerivativeNumericalEvaluationRequest) async throws -> DerivativeNumericalEvaluationResponse
    ) {
        self.differentiate = differentiate
        self.evaluate = evaluate
    }

    static func production(
        symbolicEngine: SymbolicComputationEngine = SymbolicComputationEngine(),
        scalarEvaluator: RealScalarEvaluator = RealScalarEvaluator(),
        conditionEvaluator: RealConditionEvaluator = RealConditionEvaluator()
    ) -> Self {
        Self(
            differentiate: { request in
                symbolicEngine.differentiate(request.expression, withRespectTo: request.variable)
            },
            evaluate: { request in
                switch request {
                case .expression(let expression, let bindings):
                    .scalar(scalarEvaluator.evaluate(expression, bindings: bindings))
                case .condition(let condition, let bindings):
                    .condition(conditionEvaluator.evaluate(condition, bindings: bindings))
                }
            }
        )
    }
}

enum DerivativeNumericalCheckCompletion: Sendable, Equatable {
    case completed
    case partial
    case invalidRequest
    case symbolicUnavailable(SymbolicComputationStatus)
    case symbolicCapabilityFailed(String)
}

struct DerivativeNumericalConditionObservation: Sendable {
    enum Outcome: Sendable {
        case evaluated(RealConditionEvaluation)
        case adapterFailure(String)
        case responseMismatch
    }

    let condition: SymbolicCondition
    let outcome: Outcome
}

struct DerivativeNumericalComparison: Sendable, Equatable {
    let point: Double
    let step: Double
    let symbolicDerivative: Double
    let finiteDifferenceDerivative: Double
    let absoluteError: Double
    let relativeError: Double
}

enum DerivativeNumericalPointOutcome: Sendable {
    case compared
    case conditionRejected
    case conditionUnknown
    case conditionEvaluationFailed
    case derivativeEvaluationUnavailable(RealScalarEvaluation)
    case originalAtLowerUnavailable(RealScalarEvaluation)
    case originalAtUpperUnavailable(RealScalarEvaluation)
    case stepNotRepresentable
    case finiteDifferenceOverflow
    case capabilityFailure(operation: String, message: String)
    case responseMismatch(operation: String)
}

struct DerivativeNumericalCheckPoint: Sendable {
    let parameter: Double
    let conditions: [DerivativeNumericalConditionObservation]
    let derivativeValue: Double?
    let originalValueAtLower: Double?
    let originalValueAtUpper: Double?
    let comparison: DerivativeNumericalComparison?
    let outcome: DerivativeNumericalPointOutcome
}

struct DerivativeNumericalTraceEntry: Sendable {
    let ordinal: Int
    let capabilityIdentifier: String
    let callID: UUID
    let parameter: Double?
    let outcome: String
}

struct DerivativeNumericalCheckReport: Sendable {
    let invocation: PluginCallContext
    let input: DerivativeNumericalCheckRequest
    let completion: DerivativeNumericalCheckCompletion
    let symbolicStatus: SymbolicComputationStatus?
    let derivativeCandidate: Expr?
    let symbolicConditions: [SymbolicCondition]
    let symbolicDiagnostics: [SymbolicDiagnosticCode]
    let points: [DerivativeNumericalCheckPoint]
    let trace: [DerivativeNumericalTraceEntry]
}

struct DerivativeNumericalCheckPlugin: PluginEndpoint {
    static let pluginDescriptor = PluginDescriptor(
        identifier: "emathica.symbolic.numerical-derivative-check",
        version: "1.0.0",
        displayName: "导数数值核查"
    )
    static let differentiationCapability = PluginCapabilityDescriptor(
        identifier: "emathica.symbolic.differentiate",
        contractVersion: "1",
        requirement: .required
    )
    static let numericalCapability = PluginCapabilityDescriptor(
        identifier: "emathica.numerical.evaluate-real",
        contractVersion: "1",
        requirement: .required
    )
    static let requiredCapabilities = [differentiationCapability, numericalCapability]

    private let differentiate: PluginCapability<DerivativeSymbolicRequest, SymbolicTransformationResult>
    private let evaluate: PluginCapability<DerivativeNumericalEvaluationRequest, DerivativeNumericalEvaluationResponse>

    init(
        differentiate: PluginCapability<DerivativeSymbolicRequest, SymbolicTransformationResult>,
        evaluate: PluginCapability<DerivativeNumericalEvaluationRequest, DerivativeNumericalEvaluationResponse>
    ) {
        self.differentiate = differentiate
        self.evaluate = evaluate
    }

    var descriptor: PluginDescriptor { Self.pluginDescriptor }

    func handle(
        _ request: DerivativeNumericalCheckRequest,
        context: PluginCallContext
    ) async throws -> DerivativeNumericalCheckReport {
        guard !request.points.isEmpty,
              request.points.count <= 32,
              request.points.allSatisfy(\.isFinite),
              request.relativeStep.isFinite,
              request.relativeStep > 0 else {
            return DerivativeNumericalCheckReport(
                invocation: context,
                input: request,
                completion: .invalidRequest,
                symbolicStatus: nil,
                derivativeCandidate: nil,
                symbolicConditions: [],
                symbolicDiagnostics: [],
                points: [],
                trace: []
            )
        }

        var trace: [DerivativeNumericalTraceEntry] = []
        let symbolicResult: SymbolicTransformationResult
        do {
            symbolicResult = try await differentiate.call(
                DerivativeSymbolicRequest(expression: request.expression, variable: request.variable),
                context: context
            )
            Self.appendTrace(
                &trace,
                capabilityIdentifier: Self.differentiationCapability.identifier,
                context: context,
                parameter: nil,
                outcome: "returned.\(symbolicResult.status)"
            )
        } catch {
            Self.appendTrace(
                &trace,
                capabilityIdentifier: Self.differentiationCapability.identifier,
                context: context,
                parameter: nil,
                outcome: "failed.\(Self.bounded(String(describing: error)))"
            )
            return DerivativeNumericalCheckReport(
                invocation: context,
                input: request,
                completion: .symbolicCapabilityFailed(Self.bounded(String(describing: error))),
                symbolicStatus: nil,
                derivativeCandidate: nil,
                symbolicConditions: [],
                symbolicDiagnostics: [],
                points: [],
                trace: trace
            )
        }

        guard let derivative = symbolicResult.candidate else {
            return DerivativeNumericalCheckReport(
                invocation: context,
                input: request,
                completion: .symbolicUnavailable(symbolicResult.status),
                symbolicStatus: symbolicResult.status,
                derivativeCandidate: nil,
                symbolicConditions: symbolicResult.conditions,
                symbolicDiagnostics: symbolicResult.diagnostics,
                points: [],
                trace: trace
            )
        }

        var pointResults: [DerivativeNumericalCheckPoint] = []
        for parameter in request.points {
            pointResults.append(await checkPoint(
                parameter,
                request: request,
                derivative: derivative,
                conditions: symbolicResult.conditions,
                context: context,
                trace: &trace
            ))
        }
        let completion: DerivativeNumericalCheckCompletion = pointResults.allSatisfy {
            if case .compared = $0.outcome { return true }
            return false
        } ? .completed : .partial

        return DerivativeNumericalCheckReport(
            invocation: context,
            input: request,
            completion: completion,
            symbolicStatus: symbolicResult.status,
            derivativeCandidate: derivative,
            symbolicConditions: symbolicResult.conditions,
            symbolicDiagnostics: symbolicResult.diagnostics,
            points: pointResults,
            trace: trace
        )
    }

    private func checkPoint(
        _ parameter: Double,
        request: DerivativeNumericalCheckRequest,
        derivative: Expr,
        conditions: [SymbolicCondition],
        context: PluginCallContext,
        trace: inout [DerivativeNumericalTraceEntry]
    ) async -> DerivativeNumericalCheckPoint {
        var conditionObservations: [DerivativeNumericalConditionObservation] = []
        var conditionRejected = false
        var conditionUnknown = false
        var conditionCallFailed = false
        for condition in conditions {
            let response: DerivativeNumericalEvaluationResponse
            do {
                response = try await evaluate.call(
                    .condition(condition.condition, bindings: [request.variable: parameter]),
                    context: context
                )
            } catch {
                let message = Self.bounded(String(describing: error))
                conditionObservations.append(.init(condition: condition, outcome: .adapterFailure(message)))
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "condition.failed.\(message)"
                )
                conditionCallFailed = true
                continue
            }
            switch response {
            case .condition(let observation):
                conditionObservations.append(.init(condition: condition, outcome: .evaluated(observation)))
                switch observation {
                case .observed(true): break
                case .observed(false): conditionRejected = true
                case .undefined, .unsupported, .numericalFailure, .budgetExceeded: conditionUnknown = true
                }
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "condition.\(Self.conditionOutcomeName(observation))"
                )
            case .scalar:
                conditionObservations.append(.init(condition: condition, outcome: .responseMismatch))
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "condition.responseMismatch"
                )
                conditionUnknown = true
            case .adapterFailure(let message):
                conditionObservations.append(.init(condition: condition, outcome: .adapterFailure(Self.bounded(message))))
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "condition.adapterFailure.\(Self.bounded(message))"
                )
                conditionCallFailed = true
            }
        }

        if conditionRejected {
            return point(parameter, conditions: conditionObservations, outcome: .conditionRejected)
        }
        if conditionCallFailed {
            return point(parameter, conditions: conditionObservations, outcome: .conditionEvaluationFailed)
        }
        if conditionUnknown {
            return point(parameter, conditions: conditionObservations, outcome: .conditionUnknown)
        }

        let step = request.relativeStep * max(1, abs(parameter))
        let lower = parameter - step
        let upper = parameter + step
        guard step.isFinite, step > 0,
              lower.isFinite, upper.isFinite,
              lower < parameter, parameter < upper else {
            return point(parameter, conditions: conditionObservations, outcome: .stepNotRepresentable)
        }

        let derivativeValue: Double
        do {
            let response = try await evaluate.call(
                .expression(derivative, bindings: [request.variable: parameter]),
                context: context
            )
            switch response {
            case .scalar(.value(let value)):
                derivativeValue = value
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "derivative.success"
                )
            case .scalar(let failure):
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "derivative.\(Self.scalarOutcomeName(failure))"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    outcome: .derivativeEvaluationUnavailable(failure)
                )
            case .condition:
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "derivative.responseMismatch"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    outcome: .responseMismatch(operation: "derivative expression")
                )
            case .adapterFailure(let message):
                let bounded = Self.bounded(message)
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "derivative.adapterFailure.\(bounded)"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    outcome: .capabilityFailure(operation: "derivative expression", message: bounded)
                )
            }
        } catch {
            let message = Self.bounded(String(describing: error))
            Self.appendTrace(
                &trace,
                capabilityIdentifier: Self.numericalCapability.identifier,
                context: context,
                parameter: parameter,
                outcome: "derivative.failed.\(message)"
            )
            return point(
                parameter,
                conditions: conditionObservations,
                outcome: .capabilityFailure(operation: "derivative expression", message: message)
            )
        }

        let lowerValue: Double
        do {
            let response = try await evaluate.call(
                .expression(request.expression, bindings: [request.variable: lower]),
                context: context
            )
            switch response {
            case .scalar(.value(let value)):
                lowerValue = value
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "original.lower.success"
                )
            case .scalar(let failure):
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "original.lower.\(Self.scalarOutcomeName(failure))"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    derivativeValue: derivativeValue,
                    outcome: .originalAtLowerUnavailable(failure)
                )
            case .condition:
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "original.lower.responseMismatch"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    derivativeValue: derivativeValue,
                    outcome: .responseMismatch(operation: "lower function value")
                )
            case .adapterFailure(let message):
                let bounded = Self.bounded(message)
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "original.lower.adapterFailure.\(bounded)"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    derivativeValue: derivativeValue,
                    outcome: .capabilityFailure(operation: "lower function value", message: bounded)
                )
            }
        } catch {
            let message = Self.bounded(String(describing: error))
            Self.appendTrace(
                &trace,
                capabilityIdentifier: Self.numericalCapability.identifier,
                context: context,
                parameter: parameter,
                outcome: "original.lower.failed.\(message)"
            )
            return point(
                parameter,
                conditions: conditionObservations,
                derivativeValue: derivativeValue,
                outcome: .capabilityFailure(
                    operation: "lower function value",
                    message: message
                )
            )
        }

        let upperValue: Double
        do {
            let response = try await evaluate.call(
                .expression(request.expression, bindings: [request.variable: upper]),
                context: context
            )
            switch response {
            case .scalar(.value(let value)):
                upperValue = value
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "original.upper.success"
                )
            case .scalar(let failure):
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "original.upper.\(Self.scalarOutcomeName(failure))"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    derivativeValue: derivativeValue,
                    originalValueAtLower: lowerValue,
                    outcome: .originalAtUpperUnavailable(failure)
                )
            case .condition:
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "original.upper.responseMismatch"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    derivativeValue: derivativeValue,
                    originalValueAtLower: lowerValue,
                    outcome: .responseMismatch(operation: "upper function value")
                )
            case .adapterFailure(let message):
                let bounded = Self.bounded(message)
                Self.appendTrace(
                    &trace,
                    capabilityIdentifier: Self.numericalCapability.identifier,
                    context: context,
                    parameter: parameter,
                    outcome: "original.upper.adapterFailure.\(bounded)"
                )
                return point(
                    parameter,
                    conditions: conditionObservations,
                    derivativeValue: derivativeValue,
                    originalValueAtLower: lowerValue,
                    outcome: .capabilityFailure(operation: "upper function value", message: bounded)
                )
            }
        } catch {
            let message = Self.bounded(String(describing: error))
            Self.appendTrace(
                &trace,
                capabilityIdentifier: Self.numericalCapability.identifier,
                context: context,
                parameter: parameter,
                outcome: "original.upper.failed.\(message)"
            )
            return point(
                parameter,
                conditions: conditionObservations,
                derivativeValue: derivativeValue,
                originalValueAtLower: lowerValue,
                outcome: .capabilityFailure(
                    operation: "upper function value",
                    message: message
                )
            )
        }

        let numerator = upperValue - lowerValue
        let denominator = upper - lower
        guard denominator.isFinite, denominator > 0 else {
            return point(
                parameter,
                conditions: conditionObservations,
                derivativeValue: derivativeValue,
                originalValueAtLower: lowerValue,
                originalValueAtUpper: upperValue,
                outcome: .finiteDifferenceOverflow
            )
        }
        let finiteDifference = numerator / denominator
        guard finiteDifference.isFinite else {
            return point(
                parameter,
                conditions: conditionObservations,
                derivativeValue: derivativeValue,
                originalValueAtLower: lowerValue,
                originalValueAtUpper: upperValue,
                outcome: .finiteDifferenceOverflow
            )
        }
        let absoluteError = abs(derivativeValue - finiteDifference)
        guard absoluteError.isFinite else {
            return point(
                parameter,
                conditions: conditionObservations,
                derivativeValue: derivativeValue,
                originalValueAtLower: lowerValue,
                originalValueAtUpper: upperValue,
                outcome: .finiteDifferenceOverflow
            )
        }
        let errorScale = max(abs(derivativeValue), abs(finiteDifference))
        let relativeError = errorScale == 0 ? 0 : absoluteError / errorScale
        guard relativeError.isFinite else {
            return point(
                parameter,
                conditions: conditionObservations,
                derivativeValue: derivativeValue,
                originalValueAtLower: lowerValue,
                originalValueAtUpper: upperValue,
                outcome: .finiteDifferenceOverflow
            )
        }
        let comparison = DerivativeNumericalComparison(
            point: parameter,
            step: step,
            symbolicDerivative: derivativeValue,
            finiteDifferenceDerivative: finiteDifference,
            absoluteError: absoluteError,
            relativeError: relativeError
        )
        Self.appendTrace(
            &trace,
            capabilityIdentifier: Self.numericalCapability.identifier,
            context: context,
            parameter: parameter,
            outcome: "comparison.completed"
        )
        return DerivativeNumericalCheckPoint(
            parameter: parameter,
            conditions: conditionObservations,
            derivativeValue: derivativeValue,
            originalValueAtLower: lowerValue,
            originalValueAtUpper: upperValue,
            comparison: comparison,
            outcome: .compared
        )
    }

    private func point(
        _ parameter: Double,
        conditions: [DerivativeNumericalConditionObservation],
        derivativeValue: Double? = nil,
        originalValueAtLower: Double? = nil,
        originalValueAtUpper: Double? = nil,
        outcome: DerivativeNumericalPointOutcome
    ) -> DerivativeNumericalCheckPoint {
        DerivativeNumericalCheckPoint(
            parameter: parameter,
            conditions: conditions,
            derivativeValue: derivativeValue,
            originalValueAtLower: originalValueAtLower,
            originalValueAtUpper: originalValueAtUpper,
            comparison: nil,
            outcome: outcome
        )
    }

    private static func appendTrace(
        _ trace: inout [DerivativeNumericalTraceEntry],
        capabilityIdentifier: String,
        context: PluginCallContext,
        parameter: Double?,
        outcome: String
    ) {
        trace.append(DerivativeNumericalTraceEntry(
            ordinal: trace.count,
            capabilityIdentifier: capabilityIdentifier,
            callID: context.callID,
            parameter: parameter,
            outcome: outcome
        ))
    }

    private static func conditionOutcomeName(_ outcome: RealConditionEvaluation) -> String {
        switch outcome {
        case .observed(true): "observedTrue"
        case .observed(false): "observedFalse"
        case .undefined: "undefined"
        case .unsupported: "unsupported"
        case .numericalFailure: "numericalFailure"
        case .budgetExceeded: "budgetExceeded"
        }
    }

    private static func scalarOutcomeName(_ outcome: RealScalarEvaluation) -> String {
        switch outcome {
        case .value: "value"
        case .undefined: "undefined"
        case .unsupported: "unsupported"
        case .numericalFailure: "numericalFailure"
        case .budgetExceeded: "budgetExceeded"
        }
    }

    private static func bounded(_ value: String, limit: Int = 256) -> String {
        guard value.count > limit else { return value }
        return String(value.prefix(limit)) + "…[truncated]"
    }
}

enum DerivativeNumericalCheckHostAdapter {
    static func activate(
        on host: PluginHost,
        adapters suppliedAdapters: DerivativeNumericalCheckAdapters? = nil,
        availableCapabilities: [PluginCapabilityDescriptor]? = nil
    ) async throws -> PluginActivation<DerivativeNumericalCheckPlugin> {
        let adapters = suppliedAdapters ?? .production()
        return try await host.activate(
            descriptor: DerivativeNumericalCheckPlugin.pluginDescriptor,
            requiredCapabilities: DerivativeNumericalCheckPlugin.requiredCapabilities,
            availableCapabilities: availableCapabilities ?? DerivativeNumericalCheckPlugin.requiredCapabilities
        ) { authority in
            let rawDifferentiation = PluginCapability<DerivativeSymbolicRequest, SymbolicTransformationResult>(
                descriptor: DerivativeNumericalCheckPlugin.differentiationCapability
            ) { request, _ in
                try await adapters.differentiate(request)
            }
            let rawNumerical = PluginCapability<DerivativeNumericalEvaluationRequest, DerivativeNumericalEvaluationResponse>(
                descriptor: DerivativeNumericalCheckPlugin.numericalCapability
            ) { request, _ in
                try await adapters.evaluate(request)
            }
            return DerivativeNumericalCheckPlugin(
                differentiate: await authority.bind(rawDifferentiation),
                evaluate: await authority.bind(rawNumerical)
            )
        }
    }
}
