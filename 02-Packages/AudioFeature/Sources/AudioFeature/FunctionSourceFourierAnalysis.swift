import AudioCreation
import Foundation
import FunctionDefinitions
import MathSemantics
import NumericalComputation

/// A bounded request to analyze a function over a caller-designated one-period interval.
public struct FunctionSourceFourierRequest: Sendable {
    public let function: FunctionDefinition
    public let lowerBound: Double
    public let upperBound: Double
    public let sampleCount: Int
    public let maximumSampleCount: Int
    public let maximumHarmonicOrder: Int
    public let maximumMultiplyAccumulates: Int
    public let scalarEvaluationBudget: RealScalarEvaluationBudget
    public let maximumConditionNodes: UInt

    /// Creates a bounded, uniformly sampled one-period analysis request.
    public init(
        function: FunctionDefinition,
        lowerBound: Double,
        upperBound: Double,
        sampleCount: Int,
        maximumSampleCount: Int,
        maximumHarmonicOrder: Int,
        maximumMultiplyAccumulates: Int,
        scalarEvaluationBudget: RealScalarEvaluationBudget = RealScalarEvaluationBudget(),
        maximumConditionNodes: UInt = 10_000
    ) throws {
        guard lowerBound.isFinite, upperBound.isFinite, upperBound > lowerBound else {
            throw FunctionSourceFourierError.invalidPeriodInterval
        }
        guard sampleCount >= 2, maximumSampleCount >= sampleCount,
              maximumHarmonicOrder >= 0,
              scalarEvaluationBudget.maximumNodeVisits > 0,
              scalarEvaluationBudget.maximumDepth > 0,
              maximumConditionNodes > 0 else {
            throw FunctionSourceFourierError.invalidBudget
        }
        do {
            try FourierAnalyzer.validateRequest(
                sampleCount: sampleCount,
                order: maximumHarmonicOrder,
                maximumMultiplyAccumulates: maximumMultiplyAccumulates
            )
        } catch let error as FourierError {
            throw FunctionSourceFourierError.fourierAnalysisFailed(error)
        }
        self.function = function
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.sampleCount = sampleCount
        self.maximumSampleCount = maximumSampleCount
        self.maximumHarmonicOrder = maximumHarmonicOrder
        self.maximumMultiplyAccumulates = maximumMultiplyAccumulates
        self.scalarEvaluationBudget = scalarEvaluationBudget
        self.maximumConditionNodes = maximumConditionNodes
    }
}

/// Discrete evidence about whether a function definition supplied a domain condition.
public enum FunctionSourceDomainEvidence: Equatable, Sendable {
    case noCondition
    case observedTrueAtEverySample(count: Int)
}

/// Fourier-series analysis and the exact samples used to produce it.
public struct FunctionSourceFourierResult: Sendable {
    public let functionIdentity: FunctionDefinitionIdentity
    public let lowerBound: Double
    public let upperBound: Double
    public let inputSamples: [Double]
    public let domainEvidence: FunctionSourceDomainEvidence
    public let analysis: FourierAnalysis
}

/// A typed failure while evaluating a bounded function-source Fourier request.
public enum FunctionSourceFourierError: Error, Equatable, Sendable {
    case invalidFunctionDefinition
    case invalidPeriodInterval
    case invalidBudget
    case periodNotRepresentableAtRequestedSampleCount
    case conditionObservedFalse(sampleIndex: Int, input: Double)
    case conditionUnresolved(sampleIndex: Int, input: Double, result: RealConditionEvaluation)
    case functionEvaluationFailed(sampleIndex: Int, input: Double, result: RealScalarEvaluation)
    case fourierAnalysisFailed(FourierError)
    case unexpectedFailure
}

private struct FunctionSourceFourierSamplingContext: Sendable {
    let request: FunctionSourceFourierRequest
    let parameter: Symbol
    let step: Double

    init(request: FunctionSourceFourierRequest) throws {
        guard request.sampleCount <= request.maximumSampleCount else {
            throw FunctionSourceFourierError.invalidBudget
        }
        guard request.function.parameters.count == 1,
              let parameter = request.function.parameters.first?.symbol else {
            throw FunctionSourceFourierError.invalidFunctionDefinition
        }
        let width = request.upperBound - request.lowerBound
        let step = width / Double(request.sampleCount)
        guard width.isFinite, step.isFinite, step > 0 else {
            throw FunctionSourceFourierError.invalidPeriodInterval
        }
        self.request = request
        self.parameter = parameter
        self.step = step
    }

    func evaluateSample(at index: Int, previousInput: Double?) throws -> (input: Double, value: Double) {
        let input = request.lowerBound + Double(index) * step
        guard input.isFinite, input < request.upperBound,
              previousInput.map({ input > $0 }) ?? true else {
            throw FunctionSourceFourierError.periodNotRepresentableAtRequestedSampleCount
        }

        let scalarEvaluator = RealScalarEvaluator(budget: request.scalarEvaluationBudget)
        if let condition = request.function.condition {
            let conditionEvaluator = RealConditionEvaluator(
                scalarEvaluator: scalarEvaluator,
                maximumConditionNodes: request.maximumConditionNodes
            )
            let result = conditionEvaluator.evaluate(condition, bindings: [parameter: input])
            switch result {
            case .observed(true):
                break
            case .observed(false):
                throw FunctionSourceFourierError.conditionObservedFalse(sampleIndex: index, input: input)
            default:
                throw FunctionSourceFourierError.conditionUnresolved(
                    sampleIndex: index, input: input, result: result
                )
            }
        }

        let evaluation = scalarEvaluator.evaluate(request.function.output, bindings: [parameter: input])
        guard case .value(let value) = evaluation else {
            throw FunctionSourceFourierError.functionEvaluationFailed(
                sampleIndex: index, input: input, result: evaluation
            )
        }
        return (input, value)
    }
}

/// Evaluates a scalar function on a bounded interval and passes its samples to AudioCreation.
public enum FunctionSourceFourierAnalyzer {
    /// Samples `[lowerBound, upperBound)` uniformly as one caller-designated period.
    ///
    /// This operation verifies a declared condition only at sample points. It does not prove
    /// the condition across the interval or prove that the function repeats outside it.
    public static func analyze(_ request: FunctionSourceFourierRequest) throws -> FunctionSourceFourierResult {
        let context = try FunctionSourceFourierSamplingContext(request: request)
        var samples: [Double] = []
        samples.reserveCapacity(request.sampleCount)
        var previousInput: Double?
        for index in 0..<request.sampleCount {
            let sample = try context.evaluateSample(at: index, previousInput: previousInput)
            samples.append(sample.value)
            previousInput = sample.input
        }

        let analysis: FourierAnalysis
        do {
            analysis = try FourierAnalyzer.analyze(
                onePeriod: samples,
                through: request.maximumHarmonicOrder,
                maximumMultiplyAccumulates: request.maximumMultiplyAccumulates
            )
        } catch let error as FourierError {
            throw FunctionSourceFourierError.fourierAnalysisFailed(error)
        }
        return makeResult(request: request, samples: samples, analysis: analysis)
    }

    fileprivate static func makeResult(
        request: FunctionSourceFourierRequest,
        samples: [Double],
        analysis: FourierAnalysis
    ) -> FunctionSourceFourierResult {
        FunctionSourceFourierResult(
            functionIdentity: request.function.identity,
            lowerBound: request.lowerBound,
            upperBound: request.upperBound,
            inputSamples: samples,
            domainEvidence: request.function.condition.map { _ in
                .observedTrueAtEverySample(count: samples.count)
            } ?? .noCondition,
            analysis: analysis
        )
    }
}

/// The active stage of a cancellable function-source Fourier job.
public enum FunctionSourceFourierJobPhase: Equatable, Sendable {
    case sampling
    case fourier(FourierAnalysisPhase)
}

/// The lifecycle state reported by a cancellable function-source Fourier job.
public enum FunctionSourceFourierJobState: String, Equatable, Sendable {
    case running
    case completed
    case cancelled
    case failed
}

/// Coalescible progress for function sampling or Fourier-series analysis.
public struct FunctionSourceFourierUpdate: Equatable, Sendable {
    public let state: FunctionSourceFourierJobState
    public let phase: FunctionSourceFourierJobPhase
    public let completedWorkUnits: Int
    public let totalWorkUnits: Int

    /// Fraction completed within the current phase.
    public var completedFraction: Double {
        guard totalWorkUnits > 0 else { return state == .completed ? 1 : 0 }
        return Double(completedWorkUnits) / Double(totalWorkUnits)
    }
}

/// A cancellation or failure with the phase-local work prefix retained.
public enum FunctionSourceFourierJobError: Error, Equatable, Sendable {
    case invalidProgressInterval
    case cancelled(phase: FunctionSourceFourierJobPhase, completedWorkUnits: Int, totalWorkUnits: Int)
    case sourceFailed(FunctionSourceFourierError, completedWorkUnits: Int, totalWorkUnits: Int)
    case fourierFailed(FourierError, phase: FourierAnalysisPhase, completedWorkUnits: Int, totalWorkUnits: Int)
}

/// A bounded, cancellable function-source sampling and Fourier-analysis operation.
///
/// The progress stream coalesces intermediate updates. Ending or dropping an iterator does not
/// cancel the operation; call `cancel()` or cancel a task awaiting `value()` to stop the work.
public struct FunctionSourceFourierAnalysisJob: Sendable {
    public let id: UUID
    public let updates: AsyncStream<FunctionSourceFourierUpdate>
    private let task: Task<FunctionSourceFourierResult, Error>

    private init(
        id: UUID,
        updates: AsyncStream<FunctionSourceFourierUpdate>,
        task: Task<FunctionSourceFourierResult, Error>
    ) {
        self.id = id
        self.updates = updates
        self.task = task
    }

    /// Starts source sampling followed by the existing cancellable Fourier analyzer.
    public static func start(
        _ request: FunctionSourceFourierRequest,
        progressIntervalSamples: Int = 128,
        progressIntervalFourierWork: Int = 2_048
    ) throws -> FunctionSourceFourierAnalysisJob {
        guard progressIntervalSamples > 0, progressIntervalFourierWork > 0 else {
            throw FunctionSourceFourierJobError.invalidProgressInterval
        }
        _ = try FunctionSourceFourierSamplingContext(request: request)
        return makeJob(
            request: request,
            progressIntervalSamples: progressIntervalSamples,
            progressIntervalFourierWork: progressIntervalFourierWork
        )
    }

    /// Awaits a complete result; cancelling this waiting task cancels the underlying job.
    public func value() async throws -> FunctionSourceFourierResult {
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Cancels sampling or the Fourier-analysis phase.
    public func cancel() {
        task.cancel()
    }

    private static func makeJob(
        request: FunctionSourceFourierRequest,
        progressIntervalSamples: Int,
        progressIntervalFourierWork: Int
    ) -> FunctionSourceFourierAnalysisJob {
        let jobID = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: FunctionSourceFourierUpdate.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let task = Task {
            do {
                continuation.yield(FunctionSourceFourierUpdate(
                    state: .running,
                    phase: .sampling,
                    completedWorkUnits: 0,
                    totalWorkUnits: request.sampleCount
                ))
                let result = try await perform(
                    request,
                    progressIntervalSamples: progressIntervalSamples,
                    progressIntervalFourierWork: progressIntervalFourierWork,
                    continuation: continuation
                )
                continuation.yield(FunctionSourceFourierUpdate(
                    state: .completed,
                    phase: .fourier(.measuringError),
                    completedWorkUnits: 1,
                    totalWorkUnits: 1
                ))
                continuation.finish()
                return result
            } catch let error as FunctionSourceFourierJobError {
                continuation.yield(Self.terminalUpdate(for: error))
                continuation.finish()
                throw error
            } catch {
                let wrapped = FunctionSourceFourierJobError.sourceFailed(
                    .unexpectedFailure,
                    completedWorkUnits: 0,
                    totalWorkUnits: request.sampleCount
                )
                continuation.yield(Self.terminalUpdate(for: wrapped))
                continuation.finish()
                throw wrapped
            }
        }
        return FunctionSourceFourierAnalysisJob(id: jobID, updates: stream, task: task)
    }

    @concurrent
    private static func perform(
        _ request: FunctionSourceFourierRequest,
        progressIntervalSamples: Int,
        progressIntervalFourierWork: Int,
        continuation: AsyncStream<FunctionSourceFourierUpdate>.Continuation
    ) async throws -> FunctionSourceFourierResult {
        let context: FunctionSourceFourierSamplingContext
        do {
            context = try FunctionSourceFourierSamplingContext(request: request)
        } catch let error as FunctionSourceFourierError {
            throw FunctionSourceFourierJobError.sourceFailed(
                error, completedWorkUnits: 0, totalWorkUnits: request.sampleCount
            )
        }

        var samples: [Double] = []
        samples.reserveCapacity(request.sampleCount)
        var previousInput: Double?
        var lastReportedSampleCount = 0
        do {
            for index in 0..<request.sampleCount {
                do {
                    try Task.checkCancellation()
                } catch is CancellationError {
                    throw FunctionSourceFourierJobError.cancelled(
                        phase: .sampling,
                        completedWorkUnits: samples.count,
                        totalWorkUnits: request.sampleCount
                    )
                }
                do {
                    let sample = try context.evaluateSample(at: index, previousInput: previousInput)
                    samples.append(sample.value)
                    previousInput = sample.input
                } catch let error as FunctionSourceFourierError {
                    throw FunctionSourceFourierJobError.sourceFailed(
                        error, completedWorkUnits: index, totalWorkUnits: request.sampleCount
                    )
                }
                if samples.count - lastReportedSampleCount >= progressIntervalSamples
                    || samples.count == request.sampleCount {
                    continuation.yield(FunctionSourceFourierUpdate(
                        state: .running,
                        phase: .sampling,
                        completedWorkUnits: samples.count,
                        totalWorkUnits: request.sampleCount
                    ))
                    lastReportedSampleCount = samples.count
                    await Task.yield()
                }
            }
        } catch let error as FunctionSourceFourierJobError {
            throw error
        }

        if Task.isCancelled {
            throw FunctionSourceFourierJobError.cancelled(
                phase: .sampling,
                completedWorkUnits: samples.count,
                totalWorkUnits: request.sampleCount
            )
        }

        let analysisJob: FourierAnalysisJob
        do {
            analysisJob = try FourierAnalysisJob.start(
                onePeriod: samples,
                through: request.maximumHarmonicOrder,
                maximumMultiplyAccumulates: request.maximumMultiplyAccumulates,
                progressIntervalWork: progressIntervalFourierWork
            )
        } catch let error as FourierError {
            throw FunctionSourceFourierJobError.fourierFailed(
                error, phase: .validatingSamples,
                completedWorkUnits: 0, totalWorkUnits: request.sampleCount
            )
        }

        for await update in analysisJob.updates {
            if Task.isCancelled {
                analysisJob.cancel()
                throw FunctionSourceFourierJobError.cancelled(
                    phase: .fourier(update.phase),
                    completedWorkUnits: update.completedWorkUnits,
                    totalWorkUnits: update.totalWorkUnits
                )
            }
            continuation.yield(FunctionSourceFourierUpdate(
                state: .running,
                phase: .fourier(update.phase),
                completedWorkUnits: update.completedWorkUnits,
                totalWorkUnits: update.totalWorkUnits
            ))
        }

        let analysis: FourierAnalysis
        do {
            analysis = try await analysisJob.value()
        } catch let error as FourierAnalysisTaskError {
            switch error {
            case .cancelled(let phase, let completed, let total):
                throw FunctionSourceFourierJobError.cancelled(
                    phase: .fourier(phase), completedWorkUnits: completed, totalWorkUnits: total
                )
            case .failed(let failure, let phase, let completed, let total):
                throw FunctionSourceFourierJobError.fourierFailed(
                    failure, phase: phase, completedWorkUnits: completed, totalWorkUnits: total
                )
            }
        }
        return FunctionSourceFourierAnalyzer.makeResult(request: request, samples: samples, analysis: analysis)
    }

    private static func terminalUpdate(for error: FunctionSourceFourierJobError) -> FunctionSourceFourierUpdate {
        switch error {
        case .invalidProgressInterval:
            FunctionSourceFourierUpdate(
                state: .failed, phase: .sampling, completedWorkUnits: 0, totalWorkUnits: 0
            )
        case .cancelled(let phase, let completed, let total):
            FunctionSourceFourierUpdate(
                state: .cancelled, phase: phase, completedWorkUnits: completed, totalWorkUnits: total
            )
        case .sourceFailed(_, let completed, let total):
            FunctionSourceFourierUpdate(
                state: .failed, phase: .sampling, completedWorkUnits: completed, totalWorkUnits: total
            )
        case .fourierFailed(_, let phase, let completed, let total):
            FunctionSourceFourierUpdate(
                state: .failed, phase: .fourier(phase), completedWorkUnits: completed, totalWorkUnits: total
            )
        }
    }
}
