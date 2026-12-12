import Foundation

public enum FourierAnalysisPhase: String, Equatable, Sendable {
    case validatingSamples
    case calculatingCoefficients
    case reconstructing
    case measuringError
}

public enum FourierAnalysisJobState: String, Sendable {
    case running
    case completed
    case cancelled
    case failed
}

public struct FourierAnalysisUpdate: Equatable, Sendable {
    public let state: FourierAnalysisJobState
    public let phase: FourierAnalysisPhase
    public let completedWorkUnits: Int
    public let totalWorkUnits: Int

    public var completedFraction: Double {
        guard totalWorkUnits > 0 else { return state == .completed ? 1 : 0 }
        return Double(completedWorkUnits) / Double(totalWorkUnits)
    }
}

public enum FourierAnalysisTaskError: Error, Equatable, Sendable {
    case cancelled(phase: FourierAnalysisPhase, completedWorkUnits: Int, totalWorkUnits: Int)
    case failed(FourierError, phase: FourierAnalysisPhase, completedWorkUnits: Int, totalWorkUnits: Int)
}

/// Cancellable one-period Fourier analysis. The returned value is complete or
/// the task throws; partially analyzed coefficients are never returned.
public struct FourierAnalysisJob: Sendable {
    public let id: UUID
    public let updates: AsyncStream<FourierAnalysisUpdate>
    private let task: Task<FourierAnalysis, Error>

    private init(id: UUID, updates: AsyncStream<FourierAnalysisUpdate>, task: Task<FourierAnalysis, Error>) {
        self.id = id
        self.updates = updates
        self.task = task
    }

    public func value() async throws -> FourierAnalysis {
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    public func cancel() {
        task.cancel()
    }

    public static func start(
        onePeriod samples: [Double],
        through order: Int,
        maximumMultiplyAccumulates: Int,
        progressIntervalWork: Int = 2_048
    ) throws -> FourierAnalysisJob {
        guard progressIntervalWork > 0 else { throw FourierError.analysisBudgetExceeded }
        try FourierAnalyzer.validateRequest(
            sampleCount: samples.count, order: order,
            maximumMultiplyAccumulates: maximumMultiplyAccumulates
        )
        return makeJob(samples: samples, order: order,
                       maximumMultiplyAccumulates: maximumMultiplyAccumulates,
                       progressIntervalWork: progressIntervalWork)
    }

    private static func makeJob(
        samples: [Double],
        order: Int,
        maximumMultiplyAccumulates: Int,
        progressIntervalWork: Int
    ) -> FourierAnalysisJob {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: FourierAnalysisUpdate.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let totalSamples = samples.count
        let task = Task {
            continuation.yield(FourierAnalysisUpdate(
                state: .running, phase: .validatingSamples,
                completedWorkUnits: 0, totalWorkUnits: totalSamples
            ))
            do {
                let result = try await FourierAnalyzer.analyzeCancellable(
                    onePeriod: samples,
                    through: order,
                    maximumMultiplyAccumulates: maximumMultiplyAccumulates,
                    progressIntervalWork: progressIntervalWork,
                    reportProgress: { continuation.yield($0) }
                )
                continuation.finish()
                return result
            } catch let error as FourierAnalysisTaskError {
                switch error {
                case .cancelled(let phase, let completed, let total):
                    continuation.yield(FourierAnalysisUpdate(
                        state: .cancelled, phase: phase,
                        completedWorkUnits: completed, totalWorkUnits: total
                    ))
                case .failed(_, let phase, let completed, let total):
                    continuation.yield(FourierAnalysisUpdate(
                        state: .failed, phase: phase,
                        completedWorkUnits: completed, totalWorkUnits: total
                    ))
                }
                continuation.finish()
                throw error
            } catch {
                continuation.yield(FourierAnalysisUpdate(
                    state: .failed, phase: .validatingSamples,
                    completedWorkUnits: 0, totalWorkUnits: totalSamples
                ))
                continuation.finish()
                throw error
            }
        }
        return FourierAnalysisJob(id: id, updates: stream, task: task)
    }
}
