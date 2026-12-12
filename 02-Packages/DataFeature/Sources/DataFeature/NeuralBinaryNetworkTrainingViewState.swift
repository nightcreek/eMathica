import DataAnalysis

/// Host-owned neural training state supplied to the controlled DataFeature panel.
public struct NeuralBinaryNetworkTrainingViewState: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        case running
        case paused
        case completed
        case failed
    }

    public let phase: Phase
    public let progress: NeuralBinaryNetworkProgress?
    public let lossTrace: [NeuralBinaryNetworkProgress]
    public let result: NeuralBinaryNetworkExperimentRecord?
    public let float32Result: NeuralBinaryNetworkFloat32ExperimentRecord?
    public let executionProfile: NeuralBinaryNetworkTrainingProfile?
    public let gpuResourceObservation: NeuralBinaryNetworkGPUResourceObservation?
    public let memoryEstimate: NeuralBinaryNetworkMemoryEstimate?
    public let diagnostic: String?
    public let isCancelling: Bool
    /// The in-memory pause checkpoint can be discarded, but is not durable and cannot resume.
    public let canDiscardUnpublishedCheckpoint: Bool
    public let resumeConfiguration: NeuralBinaryNetworkConfiguration?
    public let resumeFeatureColumnIDs: [ColumnID]
    public let resumeTargetColumnID: ColumnID?
    public let resumeNegativeLabel: String?
    public let resumePositiveLabel: String?

    public init(
        phase: Phase = .idle,
        progress: NeuralBinaryNetworkProgress? = nil,
        lossTrace: [NeuralBinaryNetworkProgress] = [],
        result: NeuralBinaryNetworkExperimentRecord? = nil,
        float32Result: NeuralBinaryNetworkFloat32ExperimentRecord? = nil,
        executionProfile: NeuralBinaryNetworkTrainingProfile? = nil,
        gpuResourceObservation: NeuralBinaryNetworkGPUResourceObservation? = nil,
        memoryEstimate: NeuralBinaryNetworkMemoryEstimate? = nil,
        diagnostic: String? = nil,
        isCancelling: Bool = false,
        canDiscardUnpublishedCheckpoint: Bool = false,
        resumeConfiguration: NeuralBinaryNetworkConfiguration? = nil,
        resumeFeatureColumnIDs: [ColumnID] = [],
        resumeTargetColumnID: ColumnID? = nil,
        resumeNegativeLabel: String? = nil,
        resumePositiveLabel: String? = nil
    ) {
        self.phase = phase
        self.progress = progress
        self.lossTrace = lossTrace
        self.result = result
        self.float32Result = float32Result
        self.executionProfile = executionProfile
        self.gpuResourceObservation = gpuResourceObservation
        self.memoryEstimate = memoryEstimate
        self.diagnostic = diagnostic
        self.isCancelling = isCancelling
        self.canDiscardUnpublishedCheckpoint = canDiscardUnpublishedCheckpoint
        self.resumeConfiguration = resumeConfiguration
        self.resumeFeatureColumnIDs = resumeFeatureColumnIDs
        self.resumeTargetColumnID = resumeTargetColumnID
        self.resumeNegativeLabel = resumeNegativeLabel
        self.resumePositiveLabel = resumePositiveLabel
    }

    public var isRunning: Bool { phase == .running }
    public var canResume: Bool { phase == .paused && !isCancelling && resumeConfiguration != nil }
}
