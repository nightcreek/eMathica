import Foundation

/// One real Fourier harmonic: `cosine * cos(kθ) + sine * sin(kθ)`.
public struct FourierHarmonic: Hashable, Codable, Sendable {
    public let order: Int
    public var cosine: Double
    public var sine: Double

    public init(order: Int, cosine: Double, sine: Double) throws {
        guard order > 0 else { throw FourierError.invalidHarmonicOrder(order) }
        guard cosine.isFinite, sine.isFinite else { throw FourierError.nonFiniteCoefficient }
        self.order = order
        self.cosine = cosine
        self.sine = sine
    }

    /// Equivalent form `amplitude * cos(kθ - phase)`.
    public var amplitudePhase: (amplitude: Double, phase: Double) {
        (hypot(cosine, sine), atan2(sine, cosine))
    }

    public static func fromAmplitudePhase(order: Int, amplitude: Double, phase: Double) throws -> Self {
        guard amplitude.isFinite, amplitude >= 0, phase.isFinite else {
            throw FourierError.invalidAmplitudePhase
        }
        return try Self(order: order, cosine: amplitude * cos(phase), sine: amplitude * sin(phase))
    }

    private enum CodingKeys: String, CodingKey { case order, cosine, sine }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(order: values.decode(Int.self, forKey: .order),
                      cosine: values.decode(Double.self, forKey: .cosine),
                      sine: values.decode(Double.self, forKey: .sine))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(order, forKey: .order)
        try values.encode(cosine, forKey: .cosine)
        try values.encode(sine, forKey: .sine)
    }
}

/// Finite real Fourier series. The DC term is the one-period mean; harmonic
/// coefficients use the `1/π` integral convention (and the matching DFT scale).
public struct FourierSeries: Hashable, Codable, Sendable {
    public let dc: Double
    public let harmonics: [FourierHarmonic]

    public init(dc: Double = 0, harmonics: [FourierHarmonic]) throws {
        guard dc.isFinite else { throw FourierError.nonFiniteCoefficient }
        let ordered = harmonics.sorted { $0.order < $1.order }
        guard Set(ordered.map(\.order)).count == ordered.count else { throw FourierError.duplicateHarmonic }
        self.dc = dc
        self.harmonics = ordered
    }

    public var order: Int { harmonics.last?.order ?? 0 }

    public func value(at phase: Double) -> Double {
        dc + harmonics.reduce(0) { partial, harmonic in
            let angle = Double(harmonic.order) * phase
            return partial + harmonic.cosine * cos(angle) + harmonic.sine * sin(angle)
        }
    }

    /// Scales AC coefficients so their sampled peak does not exceed `peak`.
    /// DC is retained because it is part of the analyzed signal; callers may
    /// explicitly remove it when converting the series into an audio tone.
    public func normalized(acPeak peak: Double, evaluationCount: Int = 4096) throws -> Self {
        guard peak.isFinite, peak >= 0, evaluationCount >= 2 else { throw FourierError.invalidNormalization }
        let current = (0..<evaluationCount).map { value(at: 2 * .pi * Double($0) / Double(evaluationCount)) - dc }
            .map(abs).max() ?? 0
        guard current > 0 else { return self }
        let scale = peak / current
        return try Self(dc: dc, harmonics: harmonics.map {
            try FourierHarmonic(order: $0.order, cosine: $0.cosine * scale, sine: $0.sine * scale)
        })
    }

    private enum CodingKeys: String, CodingKey { case dc, harmonics }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(dc: values.decode(Double.self, forKey: .dc),
                      harmonics: values.decode([FourierHarmonic].self, forKey: .harmonics))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(dc, forKey: .dc)
        try values.encode(harmonics, forKey: .harmonics)
    }
}

public struct FourierAnalysis: Sendable {
    public let series: FourierSeries
    public let reconstructedSamples: [Double]
    public let rmsError: Double
    public let maximumAbsoluteError: Double
}

public enum FourierError: Error, Equatable, Sendable {
    case invalidHarmonicOrder(Int)
    case duplicateHarmonic
    case nonFiniteCoefficient
    case invalidAmplitudePhase
    case invalidSampleCount
    case invalidOrder
    case orderExceedsResolvableRange
    case nonFiniteSample(Int)
    case invalidNormalization
    case analysisBudgetExceeded
    case renderBudgetExceeded
    case invalidAudioFormat
    case harmonicAtOrAboveNyquist(order: Int)
}

/// Analyzes one period of uniformly spaced samples. This is Fourier-series
/// analysis of a periodic waveform, not a general-window audio spectrum.
public enum FourierAnalyzer {
    /// Validates sample count, resolvable order, and coefficient work before computation.
    public static func validateRequest(
        sampleCount: Int,
        order: Int,
        maximumMultiplyAccumulates: Int
    ) throws {
        guard sampleCount >= 2 else { throw FourierError.invalidSampleCount }
        guard order >= 0 else { throw FourierError.invalidOrder }
        guard order <= (sampleCount - 1) / 2 else { throw FourierError.orderExceedsResolvableRange }
        guard maximumMultiplyAccumulates >= 0 else { throw FourierError.analysisBudgetExceeded }
        if order > 0 {
            guard order < Int.max else { throw FourierError.analysisBudgetExceeded }
            var left = order
            var right = order + 1
            if left.isMultiple(of: 2) { left /= 2 } else { right /= 2 }
            guard left == 0 || right <= Int.max / left else { throw FourierError.analysisBudgetExceeded }
            let harmonicCountSum = left * right
            guard harmonicCountSum <= Int.max / 2 else { throw FourierError.analysisBudgetExceeded }
            let harmonicWorkPerSample = harmonicCountSum * 2
            guard sampleCount <= maximumMultiplyAccumulates / harmonicWorkPerSample else {
                throw FourierError.analysisBudgetExceeded
            }
        }
    }

    public static func analyze(
        onePeriod samples: [Double],
        through order: Int,
        maximumMultiplyAccumulates: Int
    ) throws -> FourierAnalysis {
        try validateRequest(
            sampleCount: samples.count, order: order,
            maximumMultiplyAccumulates: maximumMultiplyAccumulates
        )
        let count = samples.count
        for (index, sample) in samples.enumerated() where !sample.isFinite {
            throw FourierError.nonFiniteSample(index)
        }
        let n = Double(count)
        let dc = samples.reduce(0, +) / n
        var harmonics: [FourierHarmonic] = []
        if order > 0 {
            for k in 1...order {
                var cosine = 0.0
                var sine = 0.0
                for index in samples.indices {
                    let phase = 2 * Double.pi * Double(k) * Double(index) / n
                    cosine += samples[index] * cos(phase)
                    sine += samples[index] * sin(phase)
                }
                harmonics.append(try FourierHarmonic(order: k, cosine: 2 * cosine / n, sine: 2 * sine / n))
            }
        }
        let series = try FourierSeries(dc: dc, harmonics: harmonics)
        let reconstructed = samples.indices.map { series.value(at: 2 * Double.pi * Double($0) / n) }
        let errors = zip(samples, reconstructed).map { abs($0 - $1) }
        return FourierAnalysis(
            series: series,
            reconstructedSamples: reconstructed,
            rmsError: sqrt(errors.reduce(0) { $0 + $1 * $1 } / n),
            maximumAbsoluteError: errors.max() ?? 0
        )
    }

    @concurrent
    static func analyzeCancellable(
        onePeriod samples: [Double],
        through order: Int,
        maximumMultiplyAccumulates: Int,
        progressIntervalWork: Int,
        reportProgress: @Sendable (FourierAnalysisUpdate) -> Void
    ) async throws -> FourierAnalysis {
        try validateRequest(
            sampleCount: samples.count, order: order,
            maximumMultiplyAccumulates: maximumMultiplyAccumulates
        )
        guard progressIntervalWork > 0 else { throw FourierError.analysisBudgetExceeded }

        let count = samples.count
        let totalCoefficientWork = order * count
        var phase = FourierAnalysisPhase.validatingSamples
        var completedWork = 0
        var totalWork = count
        func report(_ state: FourierAnalysisJobState = .running) {
            reportProgress(FourierAnalysisUpdate(
                state: state, phase: phase,
                completedWorkUnits: completedWork, totalWorkUnits: totalWork
            ))
        }
        func checkCancellation() throws {
            do {
                try Task.checkCancellation()
            } catch is CancellationError {
                throw FourierAnalysisTaskError.cancelled(
                    phase: phase, completedWorkUnits: completedWork, totalWorkUnits: totalWork
                )
            }
        }

        do {
            try checkCancellation()
            var dcSum = 0.0
            var sampleIndex = 0
            while sampleIndex < count {
                let end = sampleIndex + min(min(1_024, progressIntervalWork), count - sampleIndex)
                for index in sampleIndex..<end {
                    let sample = samples[index]
                    guard sample.isFinite else {
                        completedWork = index
                        throw FourierError.nonFiniteSample(index)
                    }
                    dcSum += sample
                }
                completedWork = end
                report()
                sampleIndex = end
                await Task.yield()
                try checkCancellation()
            }

            let n = Double(count)
            let dc = dcSum / n
            phase = .calculatingCoefficients
            totalWork = totalCoefficientWork
            completedWork = 0
            report()
            var harmonics: [FourierHarmonic] = []
            if order > 0 {
                for harmonicOrder in 1...order {
                    var cosine = 0.0
                    var sine = 0.0
                    var start = 0
                    while start < count {
                        let end = start + min(min(1_024, progressIntervalWork), count - start)
                        for index in start..<end {
                            let angle = 2 * Double.pi * Double(harmonicOrder) * Double(index) / n
                            cosine += samples[index] * cos(angle)
                            sine += samples[index] * sin(angle)
                        }
                        start = end
                        completedWork = (harmonicOrder - 1) * count + end
                        report()
                        await Task.yield()
                        try checkCancellation()
                    }
                    harmonics.append(try FourierHarmonic(
                        order: harmonicOrder, cosine: 2 * cosine / n, sine: 2 * sine / n
                    ))
                }
            }
            let series = try FourierSeries(dc: dc, harmonics: harmonics)

            phase = .reconstructing
            totalWork = count
            completedWork = 0
            var reconstructed = [Double](repeating: 0, count: count)
            sampleIndex = 0
            while sampleIndex < count {
                let end = sampleIndex + min(min(1_024, progressIntervalWork), count - sampleIndex)
                for index in sampleIndex..<end {
                    let samplePhase = 2 * Double.pi * Double(index) / n
                    reconstructed[index] = series.value(at: samplePhase)
                }
                completedWork = end
                report()
                sampleIndex = end
                await Task.yield()
                try checkCancellation()
            }

            phase = .measuringError
            completedWork = 0
            var squaredErrorSum = 0.0
            var maximumAbsoluteError = 0.0
            sampleIndex = 0
            while sampleIndex < count {
                let end = sampleIndex + min(min(1_024, progressIntervalWork), count - sampleIndex)
                for index in sampleIndex..<end {
                    let absoluteError = abs(samples[index] - reconstructed[index])
                    squaredErrorSum += absoluteError * absoluteError
                    maximumAbsoluteError = max(maximumAbsoluteError, absoluteError)
                }
                completedWork = end
                report()
                sampleIndex = end
                await Task.yield()
                try checkCancellation()
            }
            let analysis = FourierAnalysis(
                series: series,
                reconstructedSamples: reconstructed,
                rmsError: sqrt(squaredErrorSum / n),
                maximumAbsoluteError: maximumAbsoluteError
            )
            report(.completed)
            return analysis
        } catch let error as FourierAnalysisTaskError {
            throw error
        } catch let error as FourierError {
            throw FourierAnalysisTaskError.failed(
                error, phase: phase, completedWorkUnits: completedWork, totalWorkUnits: totalWork
            )
        }
    }
}
