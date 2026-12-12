import DataAnalysis
import Foundation

public enum DataSamplingKind: String, Equatable, Sendable {
    case bernoulli
    case binomial
    case continuousUniform
    case normal
    case exponential
    case poisson
}

/// A definition saved by the workbench before the host starts sampling.
public enum DataSamplingExecutionRequest: Sendable {
    case bernoulli(BernoulliStudy)
    case binomial(BinomialSamplingStudy)
    case continuousUniform(ContinuousUniformStudy)
    case normal(NormalStudy)
    case exponential(ExponentialStudy)
    case poisson(PoissonSamplingStudy)

    public var kind: DataSamplingKind {
        switch self {
        case .bernoulli: .bernoulli
        case .binomial: .binomial
        case .continuousUniform: .continuousUniform
        case .normal: .normal
        case .exponential: .exponential
        case .poisson: .poisson
        }
    }
}

public enum DataSamplingExecutionProgress: Equatable, Sendable {
    case sampleCount(Int)
    case binomial(BinomialSamplingProgress)
    case poisson(PoissonSamplingProgress)
}

public enum DataSamplingExecutionResult: Equatable, Sendable {
    case bernoulli(BernoulliSampleResult)
    case binomial(BinomialSampleResult)
    case continuousUniform(ContinuousUniformSampleResult)
    case normal(NormalSampleResult)
    case exponential(ExponentialSampleResult)
    case poisson(PoissonSampleResult)
}

public enum DataSamplingExecutionPhase: Equatable, Sendable {
    case idle
    case running
    case completed
    case cancelled
    case failed
}

/// Single host-owned sampling task state projected into the existing panels.
public struct DataSamplingExecutionState: Equatable, Sendable {
    public let requestID: UUID?
    public let kind: DataSamplingKind?
    public let phase: DataSamplingExecutionPhase
    public let progress: DataSamplingExecutionProgress?
    public let result: DataSamplingExecutionResult?
    public let diagnostic: String?

    public init(
        requestID: UUID? = nil,
        kind: DataSamplingKind? = nil,
        phase: DataSamplingExecutionPhase = .idle,
        progress: DataSamplingExecutionProgress? = nil,
        result: DataSamplingExecutionResult? = nil,
        diagnostic: String? = nil
    ) {
        self.requestID = requestID
        self.kind = kind
        self.phase = phase
        self.progress = progress
        self.result = result
        self.diagnostic = diagnostic
    }
}
