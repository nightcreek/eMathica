import AudioCreation
import AudioFeature
import Testing

@Suite("Explicit PCM quality criteria")
struct AudioPCMQualityAssessmentTests {
    @Test func reportsRequestedPeakAndDCCriteriaIndependently() throws {
        let pcm = try PCMBuffer(sampleRate: 8_000, samples: [0.25, -0.5, 1.25])
        let target = try AudioPCMQualityTarget(
            expectedSampleRate: 8_000,
            expectedFrameCount: 3,
            maximumSampleMagnitude: 1,
            maximumAbsoluteMean: 0.5,
            maximumAdjacentSampleStep: 1
        )

        let result = try target.assess(pcm)

        #expect(result.sampleMagnitude == .failed)
        #expect(result.absoluteMean == .passed)
        #expect(result.sampleRate == .passed)
        #expect(result.frameCount == .passed)
        #expect(result.adjacentSampleStep == .failed)
        #expect(!result.allRequestedCriteriaPassed)
        #expect(result.samplePeak == 1.25)
        #expect(pcm.samples == [0.25, -0.5, 1.25])
    }

    @Test func mismatchedOutputDimensionsFailOnlyTheirRequestedCriteria() throws {
        let target = try AudioPCMQualityTarget(expectedSampleRate: 48_000, expectedFrameCount: 4)
        let result = try target.assess(PCMBuffer(sampleRate: 44_100, samples: [0.1, 0.2, 0.3]))

        #expect(result.sampleRate == .failed)
        #expect(result.frameCount == .failed)
        #expect(result.sampleMagnitude == .notChecked)
        #expect(result.absoluteMean == .notChecked)
        #expect(result.adjacentSampleStep == .notChecked)
        #expect(!result.allRequestedCriteriaPassed)
    }

    @Test func unrequestedCriteriaRemainNotCheckedAndEmptyWindowStaysUnknown() throws {
        let peakOnly = try AudioPCMQualityTarget(maximumSampleMagnitude: 1)
        let passing = try peakOnly.assess(PCMBuffer(sampleRate: 8_000, samples: [0.5, -0.5]))
        #expect(passing.sampleMagnitude == .passed)
        #expect(passing.absoluteMean == .notChecked)
        #expect(passing.adjacentSampleStep == .notChecked)
        #expect(passing.allRequestedCriteriaPassed)
        #expect(passing.sampleCountAboveMagnitudeLimit == 0)

        let dcAndPeak = try AudioPCMQualityTarget(maximumSampleMagnitude: 1, maximumAbsoluteMean: 0.1)
        let empty = try dcAndPeak.assess(PCMBuffer(sampleRate: 8_000, samples: []))
        #expect(empty.sampleMagnitude == .unknown)
        #expect(empty.absoluteMean == .unknown)
        #expect(empty.adjacentSampleStep == .notChecked)
        #expect(empty.sampleCountAboveMagnitudeLimit == nil)
        #expect(!empty.allRequestedCriteriaPassed)

        let dcOnly = try AudioPCMQualityTarget(maximumAbsoluteMean: 0.1)
        let dcResult = try dcOnly.assess(PCMBuffer(sampleRate: 8_000, samples: [0.05, -0.05]))
        #expect(dcResult.sampleMagnitude == .notChecked)
        #expect(dcResult.sampleCountAboveMagnitudeLimit == nil)

        let stepTarget = try AudioPCMQualityTarget(maximumAdjacentSampleStep: 0.5)
        #expect(try stepTarget.assess(PCMBuffer(sampleRate: 8_000, samples: [0, 0.2, 0.4])).adjacentSampleStep == .passed)
        #expect(try stepTarget.assess(PCMBuffer(sampleRate: 8_000, samples: [0, 0.8, 0.4])).adjacentSampleStep == .failed)
        #expect(try stepTarget.assess(PCMBuffer(sampleRate: 8_000, samples: [0])).adjacentSampleStep == .unknown)
        #expect(try stepTarget.assess(PCMBuffer(sampleRate: 8_000, samples: [])).adjacentSampleStep == .unknown)
    }

    @Test func rejectsTargetsWithoutValidExplicitCriteria() throws {
        #expect(throws: AudioPCMQualityAssessmentError.noCriteriaRequested) {
            try AudioPCMQualityTarget()
        }
        #expect(throws: AudioPCMQualityAssessmentError.invalidExpectedSampleRate) {
            try AudioPCMQualityTarget(expectedSampleRate: 0)
        }
        #expect(throws: AudioPCMQualityAssessmentError.invalidExpectedFrameCount) {
            try AudioPCMQualityTarget(expectedFrameCount: -1)
        }
        #expect(throws: AudioPCMQualityAssessmentError.invalidMaximumSampleMagnitude) {
            try AudioPCMQualityTarget(maximumSampleMagnitude: -1)
        }
        #expect(throws: AudioPCMQualityAssessmentError.invalidMaximumAbsoluteMean) {
            try AudioPCMQualityTarget(maximumAbsoluteMean: -.infinity)
        }
        #expect(throws: AudioPCMQualityAssessmentError.invalidMaximumAbsoluteMean) {
            try AudioPCMQualityTarget(maximumAbsoluteMean: .nan)
        }
        #expect(throws: AudioPCMQualityAssessmentError.invalidMaximumSampleMagnitude) {
            try AudioPCMQualityTarget(maximumSampleMagnitude: .infinity)
        }
        for invalidStep in [-1.0, .infinity, .nan] {
            #expect(throws: AudioPCMQualityAssessmentError.invalidMaximumAdjacentSampleStep) {
                try AudioPCMQualityTarget(maximumAdjacentSampleStep: invalidStep)
            }
        }
    }

    @Test func zeroPeakTargetAcceptsOnlyDigitalSilence() throws {
        let target = try AudioPCMQualityTarget(maximumSampleMagnitude: 0)
        let silence = try target.assess(PCMBuffer(sampleRate: 8_000, samples: [0, -0.0, 0]))
        let signal = try target.assess(PCMBuffer(sampleRate: 8_000, samples: [0, 0.000_001, 0]))

        #expect(silence.sampleMagnitude == .passed)
        #expect(silence.sampleCountAboveMagnitudeLimit == 0)
        #expect(signal.sampleMagnitude == .failed)
        #expect(signal.sampleCountAboveMagnitudeLimit == 1)
    }
}
