import AudioCreation
import Testing

@Suite("PCM finite-window level measurements")
struct PCMLevelMeasurementsTests {
    @Test func reportsPeakDCRMSAdjacentStepAndOverLimitSamplesWithoutChangingPCM() throws {
        let pcm = try PCMBuffer(sampleRate: 8_000, samples: [0.25, -0.5, 1.25])
        let original = pcm.samples

        let measurements = try pcm.levelMeasurements(maximumSampleMagnitude: 1)

        #expect(measurements.sampleRate == 8_000)
        #expect(measurements.frameCount == 3)
        #expect(measurements.samplePeak == 1.25)
        #expect(abs(try #require(measurements.arithmeticMean) - 1.0 / 3.0) < 1e-12)
        #expect(abs(try #require(measurements.rootMeanSquare) - 0.625.squareRoot()) < 1e-12)
        #expect(measurements.maximumAdjacentSampleStep == 1.75)
        #expect(measurements.sampleCountAboveMagnitudeLimit == 1)
        #expect(measurements.exceedsMagnitudeLimit)
        #expect(pcm.samples == original)
    }

    @Test func emptyAndSingleSampleWindowsPreserveUnknownMetrics() throws {
        let empty = try PCMBuffer(sampleRate: 48_000, samples: [])
        let emptyMeasurements = try empty.levelMeasurements(maximumSampleMagnitude: 1)
        #expect(emptyMeasurements.frameCount == 0)
        #expect(emptyMeasurements.samplePeak == nil)
        #expect(emptyMeasurements.arithmeticMean == nil)
        #expect(emptyMeasurements.rootMeanSquare == nil)
        #expect(emptyMeasurements.maximumAdjacentSampleStep == nil)
        #expect(!emptyMeasurements.exceedsMagnitudeLimit)

        let single = try PCMBuffer(sampleRate: 48_000, samples: [-0.75])
        let singleMeasurements = try single.levelMeasurements(maximumSampleMagnitude: 1)
        #expect(singleMeasurements.samplePeak == 0.75)
        #expect(singleMeasurements.maximumAdjacentSampleStep == nil)
        #expect(singleMeasurements.sampleCountAboveMagnitudeLimit == 0)
    }

    @Test func invalidMagnitudeLimitsAreRejected() throws {
        let pcm = try PCMBuffer(sampleRate: 8_000, samples: [0, 1])
        for limit in [-1.0, .infinity, .nan] {
            #expect(throws: PCMLevelMeasurementError.invalidMaximumSampleMagnitude) {
                try pcm.levelMeasurements(maximumSampleMagnitude: limit)
            }
        }
    }

    @Test func zeroMagnitudeLimitMeasuresExactDigitalSilence() throws {
        let silent = try PCMBuffer(sampleRate: 8_000, samples: [0, -0.0, 0])
        let nonSilent = try PCMBuffer(sampleRate: 8_000, samples: [0, 0.000_001, 0])

        #expect(try silent.levelMeasurements(maximumSampleMagnitude: 0).sampleCountAboveMagnitudeLimit == 0)
        #expect(try nonSilent.levelMeasurements(maximumSampleMagnitude: 0).sampleCountAboveMagnitudeLimit == 1)
    }
}
