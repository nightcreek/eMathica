import DataAnalysis
import Foundation

/// Controlled request from the SVM panel to the App host. The host resolves the
/// current analysis sample and builds the immutable training snapshots.
public enum LinearSVMExecutionRequest: Sendable {
    case fit(
        featureColumnIDs: [ColumnID],
        targetColumnID: ColumnID,
        negativeLabel: String,
        positiveLabel: String,
        testFraction: Double,
        seed: UInt64,
        configuration: LinearSVMConfiguration,
        analysisBasisRevision: UInt64?
    )
    case retrain(LinearSVMExperimentRecord)
}

public enum LinearSVMExecutionPhase: Equatable, Sendable {
    case idle
    case running
    case completed
    case cancelled
    case failed
}

/// Host-owned task status projected into the controlled DataFeature component.
public struct LinearSVMExecutionState: Equatable, Sendable {
    public let phase: LinearSVMExecutionPhase
    public let progress: LinearSVMTrainingProgress?
    public let experiment: LinearSVMExperimentRecord?
    public let diagnostic: String?

    public init(
        phase: LinearSVMExecutionPhase = .idle,
        progress: LinearSVMTrainingProgress? = nil,
        experiment: LinearSVMExperimentRecord? = nil,
        diagnostic: String? = nil
    ) {
        self.phase = phase
        self.progress = progress
        self.experiment = experiment
        self.diagnostic = diagnostic
    }
}
