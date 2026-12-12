import AudioCreation
import Foundation

public enum AudioPCMQualityAssessmentError: Error, Equatable, Sendable {
    case noCriteriaRequested
    case invalidExpectedSampleRate
    case invalidExpectedFrameCount
    case invalidMaximumSampleMagnitude
    case invalidMaximumAbsoluteMean
    case invalidMaximumAdjacentSampleStep
}

public enum AudioPCMQualityCriterionStatus: String, Equatable, Sendable {
    case notChecked
    case unknown
    case passed
    case failed
}

/// Explicit caller-declared finite-window PCM acceptance criteria.
/// This is not a complete playback or export quality policy.
public struct AudioPCMQualityTarget: Equatable, Sendable {
    public let expectedSampleRate: Int?
    public let expectedFrameCount: Int?
    public let maximumSampleMagnitude: Double?
    public let maximumAbsoluteMean: Double?
    public let maximumAdjacentSampleStep: Double?

    public init(
        expectedSampleRate: Int? = nil,
        expectedFrameCount: Int? = nil,
        maximumSampleMagnitude: Double? = nil,
        maximumAbsoluteMean: Double? = nil,
        maximumAdjacentSampleStep: Double? = nil
    ) throws {
        guard expectedSampleRate != nil || expectedFrameCount != nil
                || maximumSampleMagnitude != nil || maximumAbsoluteMean != nil
                || maximumAdjacentSampleStep != nil else {
            throw AudioPCMQualityAssessmentError.noCriteriaRequested
        }
        if let expectedSampleRate, expectedSampleRate <= 0 {
            throw AudioPCMQualityAssessmentError.invalidExpectedSampleRate
        }
        if let expectedFrameCount, expectedFrameCount < 0 {
            throw AudioPCMQualityAssessmentError.invalidExpectedFrameCount
        }
        if let maximumSampleMagnitude,
           (!maximumSampleMagnitude.isFinite || maximumSampleMagnitude < 0) {
            throw AudioPCMQualityAssessmentError.invalidMaximumSampleMagnitude
        }
        if let maximumAbsoluteMean,
           (!maximumAbsoluteMean.isFinite || maximumAbsoluteMean < 0) {
            throw AudioPCMQualityAssessmentError.invalidMaximumAbsoluteMean
        }
        if let maximumAdjacentSampleStep,
           (!maximumAdjacentSampleStep.isFinite || maximumAdjacentSampleStep < 0) {
            throw AudioPCMQualityAssessmentError.invalidMaximumAdjacentSampleStep
        }
        self.expectedSampleRate = expectedSampleRate
        self.expectedFrameCount = expectedFrameCount
        self.maximumSampleMagnitude = maximumSampleMagnitude
        self.maximumAbsoluteMean = maximumAbsoluteMean
        self.maximumAdjacentSampleStep = maximumAdjacentSampleStep
    }
}

/// Results for requested finite-window criteria. Unrequested criteria are `notChecked`.
public struct AudioPCMQualityAssessment: Equatable, Sendable {
    public let samplePeak: Double?
    public let arithmeticMean: Double?
    public let rootMeanSquare: Double?
    public let maximumAdjacentSampleStep: Double?
    public let sampleCountAboveMagnitudeLimit: Int?
    public let sampleRate: AudioPCMQualityCriterionStatus
    public let frameCount: AudioPCMQualityCriterionStatus
    public let sampleMagnitude: AudioPCMQualityCriterionStatus
    public let absoluteMean: AudioPCMQualityCriterionStatus
    public let adjacentSampleStep: AudioPCMQualityCriterionStatus

    fileprivate init(
        measurements: PCMLevelMeasurements,
        sampleRate: AudioPCMQualityCriterionStatus,
        frameCount: AudioPCMQualityCriterionStatus,
        sampleMagnitude: AudioPCMQualityCriterionStatus,
        absoluteMean: AudioPCMQualityCriterionStatus,
        adjacentSampleStep: AudioPCMQualityCriterionStatus
    ) {
        self.sampleRate = sampleRate
        self.frameCount = frameCount
        samplePeak = measurements.samplePeak
        arithmeticMean = measurements.arithmeticMean
        rootMeanSquare = measurements.rootMeanSquare
        maximumAdjacentSampleStep = measurements.maximumAdjacentSampleStep
        sampleCountAboveMagnitudeLimit = sampleMagnitude == .passed || sampleMagnitude == .failed
            ? measurements.sampleCountAboveMagnitudeLimit
            : nil
        self.sampleMagnitude = sampleMagnitude
        self.absoluteMean = absoluteMean
        self.adjacentSampleStep = adjacentSampleStep
    }

    public var allRequestedCriteriaPassed: Bool {
        (sampleRate == .passed || sampleRate == .notChecked)
            && (frameCount == .passed || frameCount == .notChecked)
            && (sampleMagnitude == .passed || sampleMagnitude == .notChecked)
            && (absoluteMean == .passed || absoluteMean == .notChecked)
            && (adjacentSampleStep == .passed || adjacentSampleStep == .notChecked)
    }
}

public extension AudioPCMQualityTarget {
    /// Assesses only the requested finite-window sample and frame criteria.
    /// Adjacent-step evidence does not establish continuous-time continuity,
    /// continuous peak, loudness, spectral quality, or audible output.
    func assess(_ pcm: PCMBuffer) throws -> AudioPCMQualityAssessment {
        let measurementLimit = maximumSampleMagnitude ?? Double.greatestFiniteMagnitude
        let measurements = try pcm.levelMeasurements(maximumSampleMagnitude: measurementLimit)
        let sampleRateStatus = expectedSampleRate.map {
            pcm.sampleRate == $0 ? AudioPCMQualityCriterionStatus.passed : .failed
        } ?? .notChecked
        let frameCountStatus = expectedFrameCount.map {
            pcm.frameCount == $0 ? AudioPCMQualityCriterionStatus.passed : .failed
        } ?? .notChecked
        let sampleStatus: AudioPCMQualityCriterionStatus
        if maximumSampleMagnitude != nil {
            sampleStatus = measurements.samplePeak == nil
                ? .unknown
                : measurements.exceedsMagnitudeLimit ? .failed : .passed
        } else {
            sampleStatus = .notChecked
        }

        let meanStatus: AudioPCMQualityCriterionStatus
        if let maximumAbsoluteMean {
            meanStatus = measurements.arithmeticMean.map {
                abs($0) <= maximumAbsoluteMean ? AudioPCMQualityCriterionStatus.passed : .failed
            } ?? .unknown
        } else {
            meanStatus = .notChecked
        }
        let adjacentStepStatus: AudioPCMQualityCriterionStatus
        if let maximumAdjacentSampleStep {
            adjacentStepStatus = measurements.maximumAdjacentSampleStep.map {
                $0 <= maximumAdjacentSampleStep ? AudioPCMQualityCriterionStatus.passed : .failed
            } ?? .unknown
        } else {
            adjacentStepStatus = .notChecked
        }

        return AudioPCMQualityAssessment(
            measurements: measurements,
            sampleRate: sampleRateStatus,
            frameCount: frameCountStatus,
            sampleMagnitude: sampleStatus,
            absoluteMean: meanStatus,
            adjacentSampleStep: adjacentStepStatus
        )
    }
}
