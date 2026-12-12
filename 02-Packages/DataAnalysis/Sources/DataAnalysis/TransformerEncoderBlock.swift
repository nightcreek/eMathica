import Foundation

public enum TransformerFeedForwardActivation: String, CaseIterable, Codable, Equatable, Sendable {
    case relu
    case gelu
}

public enum TransformerEncoderBlockStage: String, Equatable, Sendable {
    case attentionResidual
    case firstLayerNormalization
    case feedForwardInput
    case feedForwardActivation
    case feedForwardOutput
    case feedForwardResidual
    case secondLayerNormalization
}

public enum TransformerEncoderBlockError: Error, Equatable {
    case emptyInput
    case inputWidthMismatch(expected: Int, actual: Int)
    case attentionOutputWidthMismatch(expected: Int, actual: Int)
    case invalidConfiguration
    case invalidNormalizationEpsilon
    case nonFiniteIntermediate(stage: TransformerEncoderBlockStage)
}

public struct LayerNormalizationResult: Equatable, Sendable {
    public let mean: Double
    public let variance: Double
    public let centered: [Double]
    public let normalized: [Double]
    public let output: [Double]

    public init(mean: Double, variance: Double, centered: [Double], normalized: [Double], output: [Double]) {
        self.mean = mean
        self.variance = variance
        self.centered = centered
        self.normalized = normalized
        self.output = output
    }
}

/// Editable parameters for one post-norm Transformer encoder block.
public struct TransformerEncoderBlockConfiguration: Codable, Equatable, Sendable {
    public let firstNormalizationScale: [Double]
    public let firstNormalizationBias: [Double]
    public let feedForwardInputWeights: [[Double]]
    public let feedForwardHiddenBias: [Double]
    public let feedForwardOutputWeights: [[Double]]
    public let feedForwardOutputBias: [Double]
    public let secondNormalizationScale: [Double]
    public let secondNormalizationBias: [Double]
    public let normalizationEpsilon: Double
    public let feedForwardActivation: TransformerFeedForwardActivation

    public init(
        firstNormalizationScale: [Double],
        firstNormalizationBias: [Double],
        feedForwardInputWeights: [[Double]],
        feedForwardHiddenBias: [Double],
        feedForwardOutputWeights: [[Double]],
        feedForwardOutputBias: [Double],
        secondNormalizationScale: [Double],
        secondNormalizationBias: [Double],
        normalizationEpsilon: Double = 1e-5,
        feedForwardActivation: TransformerFeedForwardActivation = .relu
    ) {
        self.firstNormalizationScale = firstNormalizationScale
        self.firstNormalizationBias = firstNormalizationBias
        self.feedForwardInputWeights = feedForwardInputWeights
        self.feedForwardHiddenBias = feedForwardHiddenBias
        self.feedForwardOutputWeights = feedForwardOutputWeights
        self.feedForwardOutputBias = feedForwardOutputBias
        self.secondNormalizationScale = secondNormalizationScale
        self.secondNormalizationBias = secondNormalizationBias
        self.normalizationEpsilon = normalizationEpsilon
        self.feedForwardActivation = feedForwardActivation
    }

    private enum CodingKeys: String, CodingKey {
        case firstNormalizationScale, firstNormalizationBias
        case feedForwardInputWeights, feedForwardHiddenBias
        case feedForwardOutputWeights, feedForwardOutputBias
        case secondNormalizationScale, secondNormalizationBias
        case normalizationEpsilon, feedForwardActivation
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            firstNormalizationScale: try values.decode([Double].self, forKey: .firstNormalizationScale),
            firstNormalizationBias: try values.decode([Double].self, forKey: .firstNormalizationBias),
            feedForwardInputWeights: try values.decode([[Double]].self, forKey: .feedForwardInputWeights),
            feedForwardHiddenBias: try values.decode([Double].self, forKey: .feedForwardHiddenBias),
            feedForwardOutputWeights: try values.decode([[Double]].self, forKey: .feedForwardOutputWeights),
            feedForwardOutputBias: try values.decode([Double].self, forKey: .feedForwardOutputBias),
            secondNormalizationScale: try values.decode([Double].self, forKey: .secondNormalizationScale),
            secondNormalizationBias: try values.decode([Double].self, forKey: .secondNormalizationBias),
            normalizationEpsilon: try values.decodeIfPresent(Double.self, forKey: .normalizationEpsilon) ?? 1e-5,
            feedForwardActivation: try values.decodeIfPresent(
                TransformerFeedForwardActivation.self,
                forKey: .feedForwardActivation
            ) ?? .relu
        )
    }

    /// Creates a deterministic identity-shaped teaching setup with hidden width equal to input width.
    public static func identity(inputWidth: Int) throws -> Self {
        guard inputWidth > 0 else { throw TransformerEncoderBlockError.emptyInput }
        let identity = (0 ..< inputWidth).map { row in
            (0 ..< inputWidth).map { $0 == row ? 1.0 : 0.0 }
        }
        let zeros = Array(repeating: 0.0, count: inputWidth)
        let ones = Array(repeating: 1.0, count: inputWidth)
        return Self(
            firstNormalizationScale: ones,
            firstNormalizationBias: zeros,
            feedForwardInputWeights: identity,
            feedForwardHiddenBias: zeros,
            feedForwardOutputWeights: identity,
            feedForwardOutputBias: zeros,
            secondNormalizationScale: ones,
            secondNormalizationBias: zeros
        )
    }

    func isValid(inputWidth: Int) -> Bool {
        guard inputWidth > 0,
              let hiddenWidth = feedForwardInputWeights.first?.count,
              hiddenWidth > 0,
              feedForwardInputWeights.count == inputWidth,
              feedForwardInputWeights.allSatisfy({ $0.count == hiddenWidth && $0.allSatisfy(\.isFinite) }),
              feedForwardHiddenBias.count == hiddenWidth,
              feedForwardHiddenBias.allSatisfy(\.isFinite),
              feedForwardOutputWeights.count == hiddenWidth,
              feedForwardOutputWeights.allSatisfy({ $0.count == inputWidth && $0.allSatisfy(\.isFinite) }),
              feedForwardOutputBias.count == inputWidth,
              feedForwardOutputBias.allSatisfy(\.isFinite),
              firstNormalizationScale.count == inputWidth,
              firstNormalizationBias.count == inputWidth,
              secondNormalizationScale.count == inputWidth,
              secondNormalizationBias.count == inputWidth,
              firstNormalizationScale.allSatisfy(\.isFinite),
              firstNormalizationBias.allSatisfy(\.isFinite),
              secondNormalizationScale.allSatisfy(\.isFinite),
              secondNormalizationBias.allSatisfy(\.isFinite),
              normalizationEpsilon.isFinite,
              normalizationEpsilon > 0 else { return false }
        return true
    }

    func isValidForEvaluation(inputWidth: Int) throws -> Bool {
        guard inputWidth > 0,
              let hiddenWidth = feedForwardInputWeights.first?.count,
              hiddenWidth > 0,
              feedForwardInputWeights.count == inputWidth,
              feedForwardHiddenBias.count == hiddenWidth,
              feedForwardOutputWeights.count == hiddenWidth,
              feedForwardOutputBias.count == inputWidth,
              firstNormalizationScale.count == inputWidth,
              firstNormalizationBias.count == inputWidth,
              secondNormalizationScale.count == inputWidth,
              secondNormalizationBias.count == inputWidth,
              normalizationEpsilon.isFinite,
              normalizationEpsilon > 0 else { return false }

        var inspectedValueCount = 0
        func valuesAreFinite(_ values: [Double]) throws -> Bool {
            for value in values {
                if inspectedValueCount.isMultiple(of: 1024) { try Task.checkCancellation() }
                inspectedValueCount += 1
                guard value.isFinite else { return false }
            }
            return true
        }
        func matrixIsFinite(_ matrix: [[Double]], width: Int) throws -> Bool {
            for row in matrix {
                try Task.checkCancellation()
                guard row.count == width, try valuesAreFinite(row) else { return false }
            }
            return true
        }

        return try matrixIsFinite(feedForwardInputWeights, width: hiddenWidth)
            && valuesAreFinite(feedForwardHiddenBias)
            && matrixIsFinite(feedForwardOutputWeights, width: inputWidth)
            && valuesAreFinite(feedForwardOutputBias)
            && valuesAreFinite(firstNormalizationScale)
            && valuesAreFinite(firstNormalizationBias)
            && valuesAreFinite(secondNormalizationScale)
            && valuesAreFinite(secondNormalizationBias)
    }
}

public struct TransformerEncoderBlockResult: Equatable, Sendable {
    public let attentionResidual: [Double]
    public let firstLayerNormalization: LayerNormalizationResult
    public let feedForwardPreActivation: [Double]
    public let feedForwardActivation: [Double]
    public let feedForwardOutput: [Double]
    public let feedForwardResidual: [Double]
    public let secondLayerNormalization: LayerNormalizationResult

    public init(
        attentionResidual: [Double],
        firstLayerNormalization: LayerNormalizationResult,
        feedForwardPreActivation: [Double],
        feedForwardActivation: [Double],
        feedForwardOutput: [Double],
        feedForwardResidual: [Double],
        secondLayerNormalization: LayerNormalizationResult
    ) {
        self.attentionResidual = attentionResidual
        self.firstLayerNormalization = firstLayerNormalization
        self.feedForwardPreActivation = feedForwardPreActivation
        self.feedForwardActivation = feedForwardActivation
        self.feedForwardOutput = feedForwardOutput
        self.feedForwardResidual = feedForwardResidual
        self.secondLayerNormalization = secondLayerNormalization
    }
}

/// Full sequence values from one encoder block, with detailed Attention trace for one selected query.
public struct TransformerEncoderSequenceResult: Equatable, Sendable {
    public let positionEncodings: [[Double]]?
    public let positionedTokenVectors: [[Double]]
    public let attention: MultiHeadAttentionSequenceResult
    public let blockResults: [TransformerEncoderBlockResult]

    /// Returns the same encoder values with a detailed Attention trace for another query row.
    /// Only that row's per-head Attention trace is recalculated from cached projections.
    /// - Parameter queryRow: The zero-based query row to trace.
    /// - Returns: A copy with the requested trace and unchanged encoded sequence values.
    /// - Throws: `MultiHeadAttentionError.invalidQueryIndex` when the row is outside the sequence.
    public func selecting(queryRow: Int) throws -> Self {
        let updatedAttention = try attention.selecting(queryRow: queryRow)
        return Self(
            positionEncodings: positionEncodings,
            positionedTokenVectors: positionedTokenVectors,
            attention: updatedAttention,
            blockResults: blockResults
        )
    }

    init(
        positionEncodings: [[Double]]?,
        positionedTokenVectors: [[Double]],
        attention: MultiHeadAttentionSequenceResult,
        blockResults: [TransformerEncoderBlockResult]
    ) {
        self.positionEncodings = positionEncodings
        self.positionedTokenVectors = positionedTokenVectors
        self.attention = attention
        self.blockResults = blockResults
    }
}

public enum TransformerEncoderSequenceError: Error, Equatable {
    case positionEncodingFailed(SinusoidalPositionEncodingError)
    case attentionFailed(MultiHeadAttentionError)
    case blockFailed(row: Int, error: TransformerEncoderBlockError)
}

/// Evaluates one complete sequence through a single post-norm encoder block.
public enum TransformerEncoderSequence {
    public static func evaluate(
        tokenVectors: [[Double]],
        heads: [AttentionHeadWeights],
        outputWeights: [[Double]],
        tokenLabels: [String],
        selectedQueryRow: Int,
        usesSinusoidalPositionEncoding: Bool,
        usesCausalVisibility: Bool,
        configuration: TransformerEncoderBlockConfiguration
    ) throws -> TransformerEncoderSequenceResult {
        let positionEncodings: [[Double]]?
        let positionedTokenVectors: [[Double]]
        if usesSinusoidalPositionEncoding {
            do {
                let positioned = try SinusoidalPositionEncoding.evaluate(tokenVectors: tokenVectors)
                positionEncodings = positioned.encodings
                positionedTokenVectors = positioned.positionedTokenVectors
            } catch let error as SinusoidalPositionEncodingError {
                throw TransformerEncoderSequenceError.positionEncodingFailed(error)
            }
        } else {
            positionEncodings = nil
            positionedTokenVectors = tokenVectors
        }

        let attention: MultiHeadAttentionSequenceResult
        do {
            attention = try MultiHeadAttention.evaluateSequence(
                tokenVectors: positionedTokenVectors,
                heads: heads,
                outputWeights: outputWeights,
                tokenLabels: tokenLabels,
                selectedQueryRow: selectedQueryRow,
                usesCausalVisibility: usesCausalVisibility
            )
        } catch let error as MultiHeadAttentionError {
            throw TransformerEncoderSequenceError.attentionFailed(error)
        }

        var blockResults: [TransformerEncoderBlockResult] = []
        blockResults.reserveCapacity(positionedTokenVectors.count)
        for row in positionedTokenVectors.indices {
            try Task.checkCancellation()
            do {
                blockResults.append(try TransformerEncoderBlock.evaluate(
                    residualInput: positionedTokenVectors[row],
                    attentionOutput: attention.outputs[row],
                    configuration: configuration
                ))
            } catch let error as TransformerEncoderBlockError {
                throw TransformerEncoderSequenceError.blockFailed(row: row, error: error)
            }
        }
        return TransformerEncoderSequenceResult(
            positionEncodings: positionEncodings,
            positionedTokenVectors: positionedTokenVectors,
            attention: attention,
            blockResults: blockResults
        )
    }
}

/// Evaluates the residual, normalization, and pointwise feed-forward stages after one selected attention row.
public enum TransformerEncoderBlock {
    public static func evaluate(
        residualInput: [Double],
        attentionOutput: [Double],
        configuration: TransformerEncoderBlockConfiguration
    ) throws -> TransformerEncoderBlockResult {
        guard !residualInput.isEmpty else { throw TransformerEncoderBlockError.emptyInput }
        try requireFinite(residualInput, stage: .attentionResidual)
        guard attentionOutput.count == residualInput.count else {
            throw TransformerEncoderBlockError.attentionOutputWidthMismatch(
                expected: residualInput.count,
                actual: attentionOutput.count
            )
        }
        guard try configuration.isValidForEvaluation(inputWidth: residualInput.count) else {
            throw TransformerEncoderBlockError.invalidConfiguration
        }
        try requireFinite(attentionOutput, stage: .attentionResidual)

        var attentionResidual: [Double] = []
        attentionResidual.reserveCapacity(residualInput.count)
        for index in residualInput.indices {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            attentionResidual.append(residualInput[index] + attentionOutput[index])
        }
        try requireFinite(attentionResidual, stage: .attentionResidual)
        let firstNorm = try layerNormalize(
            attentionResidual,
            scale: configuration.firstNormalizationScale,
            bias: configuration.firstNormalizationBias,
            epsilon: configuration.normalizationEpsilon,
            stage: .firstLayerNormalization
        )

        let preActivation = try affine(
            firstNorm.output,
            weights: configuration.feedForwardInputWeights,
            bias: configuration.feedForwardHiddenBias,
            stage: .feedForwardInput
        )
        var activation: [Double] = []
        activation.reserveCapacity(preActivation.count)
        for (index, value) in preActivation.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            switch configuration.feedForwardActivation {
            case .relu:
                activation.append(max(0, value))
            case .gelu:
                activation.append(0.5 * value * (1 + erf(value / sqrt(2))))
            }
        }
        try requireFinite(activation, stage: .feedForwardActivation)
        let feedForwardOutput = try affine(
            activation,
            weights: configuration.feedForwardOutputWeights,
            bias: configuration.feedForwardOutputBias,
            stage: .feedForwardOutput
        )

        var feedForwardResidual: [Double] = []
        feedForwardResidual.reserveCapacity(firstNorm.output.count)
        for index in firstNorm.output.indices {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            feedForwardResidual.append(firstNorm.output[index] + feedForwardOutput[index])
        }
        try requireFinite(feedForwardResidual, stage: .feedForwardResidual)
        let secondNorm = try layerNormalize(
            feedForwardResidual,
            scale: configuration.secondNormalizationScale,
            bias: configuration.secondNormalizationBias,
            epsilon: configuration.normalizationEpsilon,
            stage: .secondLayerNormalization
        )

        return TransformerEncoderBlockResult(
            attentionResidual: attentionResidual,
            firstLayerNormalization: firstNorm,
            feedForwardPreActivation: preActivation,
            feedForwardActivation: activation,
            feedForwardOutput: feedForwardOutput,
            feedForwardResidual: feedForwardResidual,
            secondLayerNormalization: secondNorm
        )
    }

    private static func affine(
        _ input: [Double],
        weights: [[Double]],
        bias: [Double],
        stage: TransformerEncoderBlockStage
    ) throws -> [Double] {
        guard weights.count == input.count,
              let outputWidth = weights.first?.count,
              outputWidth == bias.count else {
            throw TransformerEncoderBlockError.invalidConfiguration
        }
        for row in weights {
            try Task.checkCancellation()
            guard row.count == outputWidth else { throw TransformerEncoderBlockError.invalidConfiguration }
        }
        var output: [Double] = []
        output.reserveCapacity(outputWidth)
        for column in 0 ..< outputWidth {
            var sum = bias[column]
            for row in input.indices {
                if row.isMultiple(of: 1024) { try Task.checkCancellation() }
                sum += input[row] * weights[row][column]
            }
            output.append(sum)
        }
        try requireFinite(output, stage: stage)
        return output
    }

    private static func layerNormalize(
        _ input: [Double],
        scale: [Double],
        bias: [Double],
        epsilon: Double,
        stage: TransformerEncoderBlockStage
    ) throws -> LayerNormalizationResult {
        guard !input.isEmpty, scale.count == input.count, bias.count == input.count else {
            throw TransformerEncoderBlockError.invalidConfiguration
        }
        var mean = 0.0
        for (index, value) in input.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            mean += value / Double(input.count)
        }
        guard mean.isFinite else { throw TransformerEncoderBlockError.nonFiniteIntermediate(stage: stage) }
        var centered: [Double] = []
        centered.reserveCapacity(input.count)
        for (index, value) in input.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            centered.append(value - mean)
        }
        try requireFinite(centered, stage: stage)
        var variance = 0.0
        for (index, value) in centered.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            variance += (value * value) / Double(input.count)
        }
        guard variance.isFinite else { throw TransformerEncoderBlockError.nonFiniteIntermediate(stage: stage) }
        let denominatorSquared = variance + epsilon
        guard denominatorSquared.isFinite, denominatorSquared > 0 else {
            throw TransformerEncoderBlockError.nonFiniteIntermediate(stage: stage)
        }
        var normalized: [Double] = []
        normalized.reserveCapacity(centered.count)
        let denominator = denominatorSquared.squareRoot()
        for (index, value) in centered.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            normalized.append(value / denominator)
        }
        try requireFinite(normalized, stage: stage)
        var output: [Double] = []
        output.reserveCapacity(normalized.count)
        for index in normalized.indices {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            output.append(normalized[index] * scale[index] + bias[index])
        }
        try requireFinite(output, stage: stage)
        return LayerNormalizationResult(
            mean: mean,
            variance: variance,
            centered: centered,
            normalized: normalized,
            output: output
        )
    }

    private static func requireFinite(_ values: [Double], stage: TransformerEncoderBlockStage) throws {
        for (index, value) in values.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            guard value.isFinite else {
                throw TransformerEncoderBlockError.nonFiniteIntermediate(stage: stage)
            }
        }
    }
}
