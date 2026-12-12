import Foundation

/// Query, key, and value projections for one decoder cross-attention head.
public struct TransformerCrossAttentionHeadWeights: Codable, Equatable, Sendable {
    public let query: [[Double]]
    public let key: [[Double]]
    public let value: [[Double]]

    public init(query: [[Double]], key: [[Double]], value: [[Double]]) {
        self.query = query
        self.key = key
        self.value = value
    }
}

/// The independently editable attention and post-norm parameters for one decoder layer.
public struct TransformerDecoderLayerConfiguration: Codable, Equatable, Sendable {
    public let selfAttentionHeads: [AttentionHeadWeights]
    public let selfAttentionOutputWeights: [[Double]]
    public let crossAttentionHeads: [TransformerCrossAttentionHeadWeights]
    public let crossAttentionOutputWeights: [[Double]]
    public let postSelfAttentionScale: [Double]
    public let postSelfAttentionBias: [Double]
    public let postCrossAttentionScale: [Double]
    public let postCrossAttentionBias: [Double]
    public let feedForwardInputWeights: [[Double]]
    public let feedForwardHiddenBias: [Double]
    public let feedForwardOutputWeights: [[Double]]
    public let feedForwardOutputBias: [Double]
    public let postFeedForwardScale: [Double]
    public let postFeedForwardBias: [Double]
    public let normalizationEpsilon: Double
    public let feedForwardActivation: TransformerFeedForwardActivation

    public init(
        selfAttentionHeads: [AttentionHeadWeights],
        selfAttentionOutputWeights: [[Double]],
        crossAttentionHeads: [TransformerCrossAttentionHeadWeights],
        crossAttentionOutputWeights: [[Double]],
        postSelfAttentionScale: [Double],
        postSelfAttentionBias: [Double],
        postCrossAttentionScale: [Double],
        postCrossAttentionBias: [Double],
        feedForwardInputWeights: [[Double]],
        feedForwardHiddenBias: [Double],
        feedForwardOutputWeights: [[Double]],
        feedForwardOutputBias: [Double],
        postFeedForwardScale: [Double],
        postFeedForwardBias: [Double],
        normalizationEpsilon: Double = 1e-5,
        feedForwardActivation: TransformerFeedForwardActivation = .relu
    ) {
        self.selfAttentionHeads = selfAttentionHeads
        self.selfAttentionOutputWeights = selfAttentionOutputWeights
        self.crossAttentionHeads = crossAttentionHeads
        self.crossAttentionOutputWeights = crossAttentionOutputWeights
        self.postSelfAttentionScale = postSelfAttentionScale
        self.postSelfAttentionBias = postSelfAttentionBias
        self.postCrossAttentionScale = postCrossAttentionScale
        self.postCrossAttentionBias = postCrossAttentionBias
        self.feedForwardInputWeights = feedForwardInputWeights
        self.feedForwardHiddenBias = feedForwardHiddenBias
        self.feedForwardOutputWeights = feedForwardOutputWeights
        self.feedForwardOutputBias = feedForwardOutputBias
        self.postFeedForwardScale = postFeedForwardScale
        self.postFeedForwardBias = postFeedForwardBias
        self.normalizationEpsilon = normalizationEpsilon
        self.feedForwardActivation = feedForwardActivation
    }

    /// Reports whether every decoder parameter is finite and compatible with the residual width.
    public func isValid(modelWidth: Int) -> Bool {
        guard modelWidth > 0,
              MultiHeadAttentionConfiguration(
                heads: selfAttentionHeads,
                outputWeights: selfAttentionOutputWeights
              ).isValid(inputWidth: modelWidth),
              isValidCrossAttention(modelWidth: modelWidth),
              postSelfAttentionScale.count == modelWidth,
              postSelfAttentionBias.count == modelWidth,
              postCrossAttentionScale.count == modelWidth,
              postCrossAttentionBias.count == modelWidth,
              postFeedForwardScale.count == modelWidth,
              postFeedForwardBias.count == modelWidth,
              postSelfAttentionScale.allSatisfy(\.isFinite),
              postSelfAttentionBias.allSatisfy(\.isFinite),
              postCrossAttentionScale.allSatisfy(\.isFinite),
              postCrossAttentionBias.allSatisfy(\.isFinite),
              postFeedForwardScale.allSatisfy(\.isFinite),
              postFeedForwardBias.allSatisfy(\.isFinite),
              let hiddenWidth = feedForwardInputWeights.first?.count,
              hiddenWidth > 0,
              Self.isFiniteMatrix(feedForwardInputWeights, rows: modelWidth, columns: hiddenWidth),
              feedForwardHiddenBias.count == hiddenWidth,
              feedForwardHiddenBias.allSatisfy(\.isFinite),
              Self.isFiniteMatrix(feedForwardOutputWeights, rows: hiddenWidth, columns: modelWidth),
              feedForwardOutputBias.count == modelWidth,
              feedForwardOutputBias.allSatisfy(\.isFinite),
              normalizationEpsilon.isFinite,
              normalizationEpsilon > 0 else { return false }
        return true
    }

    private func isValidCrossAttention(modelWidth: Int) -> Bool {
        guard crossAttentionHeads.count >= 2,
              let first = crossAttentionHeads.first,
              Self.isFiniteMatrix(first.query, rows: modelWidth),
              Self.isFiniteMatrix(first.key, rows: modelWidth),
              Self.isFiniteMatrix(first.value, rows: modelWidth),
              let queryWidth = first.query.first?.count,
              first.key.first?.count == queryWidth,
              let valueWidth = first.value.first?.count else {
            return false
        }
        let outputRows = crossAttentionHeads.count.multipliedReportingOverflow(by: valueWidth)
        guard !outputRows.overflow,
              Self.isFiniteMatrix(crossAttentionOutputWeights, rows: outputRows.partialValue, columns: modelWidth) else {
            return false
        }
        return crossAttentionHeads.allSatisfy { head in
            Self.isFiniteMatrix(head.query, rows: modelWidth, columns: queryWidth)
                && Self.isFiniteMatrix(head.key, rows: modelWidth, columns: queryWidth)
                && Self.isFiniteMatrix(head.value, rows: modelWidth, columns: valueWidth)
        }
    }

    private static func isFiniteMatrix(_ matrix: [[Double]], rows: Int, columns: Int? = nil) -> Bool {
        guard matrix.count == rows, let first = matrix.first,
              !first.isEmpty, first.allSatisfy(\.isFinite) else { return false }
        let width = columns ?? first.count
        return first.count == width
            && matrix.allSatisfy { $0.count == width && $0.allSatisfy(\.isFinite) }
    }
}

/// Editable source encoder and decoder-prefix configuration for one forward lesson.
public struct TransformerEncoderDecoderStudy: Codable, Equatable, Sendable {
    public let encoderStudy: ProjectedAttentionStudy
    public let decoderInputVectors: [[Double]]
    public let decoderLabels: [String]
    public let usesDecoderSinusoidalPositionEncoding: Bool
    public let selectedDecoderRow: Int
    public let decoderLayers: [TransformerDecoderLayerConfiguration]
    public let outputProjection: TransformerOutputProjectionConfiguration?

    public init(
        encoderStudy: ProjectedAttentionStudy,
        decoderInputVectors: [[Double]],
        decoderLabels: [String],
        usesDecoderSinusoidalPositionEncoding: Bool,
        selectedDecoderRow: Int,
        decoderLayers: [TransformerDecoderLayerConfiguration],
        outputProjection: TransformerOutputProjectionConfiguration? = nil
    ) throws {
        guard let encoderLayers = encoderStudy.encoderStackConfiguration, !encoderLayers.isEmpty,
              let modelWidth = encoderStudy.tokenVectors.first?.count,
              !decoderInputVectors.isEmpty,
              let decoderWidth = decoderInputVectors.first?.count,
              decoderWidth == modelWidth,
              decoderInputVectors.allSatisfy({ $0.count == modelWidth && $0.allSatisfy(\.isFinite) }),
              decoderLabels.count == decoderInputVectors.count,
              decoderLabels.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              decoderInputVectors.indices.contains(selectedDecoderRow),
              !decoderLayers.isEmpty,
              decoderLayers.allSatisfy({ $0.isValid(modelWidth: modelWidth) }),
              outputProjection.map({ $0.isValid(inputWidth: modelWidth) }) ?? true else {
            throw TransformerEncoderDecoderError.invalidStudyConfiguration
        }
        self.encoderStudy = encoderStudy
        self.decoderInputVectors = decoderInputVectors
        self.decoderLabels = decoderLabels
        self.usesDecoderSinusoidalPositionEncoding = usesDecoderSinusoidalPositionEncoding
        self.selectedDecoderRow = selectedDecoderRow
        self.decoderLayers = decoderLayers
        self.outputProjection = outputProjection
    }

    /// Creates a deterministic two-position, two-head example using editable numeric representations.
    public static func makeTeachingExample() throws -> Self {
        let identity = [[1.0, 0.0], [0.0, 1.0]]
        let heads = [
            AttentionHeadWeights(query: [[1], [0]], key: [[1], [0]], value: [[1], [0]]),
            AttentionHeadWeights(query: [[0], [1]], key: [[0], [1]], value: [[0], [1]])
        ]
        let encoderLayer = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: identity,
            block: try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        )
        let encoderStudy = try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1], [1, 1]],
            queryWeights: identity, keyWeights: identity, valueWeights: identity,
            tokenLabels: ["源位置 1", "源位置 2", "源位置 3"], selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: true, usesCausalVisibility: false,
            encoderStackConfiguration: [encoderLayer]
        )
        let crossHeads = [
            TransformerCrossAttentionHeadWeights(query: [[1], [0]], key: [[1], [0]], value: [[1], [0]]),
            TransformerCrossAttentionHeadWeights(query: [[0], [1]], key: [[0], [1]], value: [[0], [1]])
        ]
        let decoderLayer = TransformerDecoderLayerConfiguration(
            selfAttentionHeads: heads, selfAttentionOutputWeights: identity,
            crossAttentionHeads: crossHeads, crossAttentionOutputWeights: identity,
            postSelfAttentionScale: [1, 1], postSelfAttentionBias: [0, 0],
            postCrossAttentionScale: [1, 1], postCrossAttentionBias: [0, 0],
            feedForwardInputWeights: identity, feedForwardHiddenBias: [0, 0],
            feedForwardOutputWeights: identity, feedForwardOutputBias: [0, 0],
            postFeedForwardScale: [1, 1], postFeedForwardBias: [0, 0]
        )
        return try Self(
            encoderStudy: encoderStudy,
            decoderInputVectors: [[0, 1], [1, 0]],
            decoderLabels: ["目标前缀位置 1", "目标前缀位置 2"],
            usesDecoderSinusoidalPositionEncoding: true,
            selectedDecoderRow: 0,
            decoderLayers: [decoderLayer],
            outputProjection: TransformerOutputProjectionConfiguration(
                candidateLabels: ["候选 A", "候选 B"],
                weights: identity,
                bias: [0, 0]
            )
        )
    }

    private enum CodingKeys: String, CodingKey {
        case encoderStudy, decoderInputVectors, decoderLabels, usesDecoderSinusoidalPositionEncoding
        case selectedDecoderRow, decoderLayers, outputProjection
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            encoderStudy: values.decode(ProjectedAttentionStudy.self, forKey: .encoderStudy),
            decoderInputVectors: values.decode([[Double]].self, forKey: .decoderInputVectors),
            decoderLabels: values.decode([String].self, forKey: .decoderLabels),
            usesDecoderSinusoidalPositionEncoding: values.decode(Bool.self, forKey: .usesDecoderSinusoidalPositionEncoding),
            selectedDecoderRow: values.decode(Int.self, forKey: .selectedDecoderRow),
            decoderLayers: values.decode([TransformerDecoderLayerConfiguration].self, forKey: .decoderLayers),
            outputProjection: values.decodeIfPresent(TransformerOutputProjectionConfiguration.self, forKey: .outputProjection)
        )
    }
}

/// A manually authored linear readout from one decoder hidden state to named candidates.
public struct TransformerOutputProjectionConfiguration: Codable, Equatable, Sendable {
    public let candidateLabels: [String]
    public let weights: [[Double]]
    public let bias: [Double]

    public init(candidateLabels: [String], weights: [[Double]], bias: [Double]) {
        self.candidateLabels = candidateLabels
        self.weights = weights
        self.bias = bias
    }

    public func isValid(inputWidth: Int) -> Bool {
        guard inputWidth > 0,
              candidateLabels.count >= 2,
              candidateLabels.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(candidateLabels.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }).count == candidateLabels.count,
              weights.count == inputWidth,
              let candidateCount = weights.first?.count,
              candidateCount >= 2,
              bias.count == candidateCount,
              bias.allSatisfy(\.isFinite) else { return false }
        return weights.allSatisfy { $0.count == candidateCount && $0.allSatisfy(\.isFinite) }
    }
}

/// The selected decoder position's logits and stable softmax values for named candidates.
public struct TransformerOutputProjectionResult: Equatable, Sendable {
    public let candidateLabels: [String]
    public let logits: [Double]
    public let probabilities: [Double]

    fileprivate init(candidateLabels: [String], logits: [Double], probabilities: [Double]) {
        self.candidateLabels = candidateLabels
        self.logits = logits
        self.probabilities = probabilities
    }
}

public enum TransformerOutputProjectionError: Error, Equatable, Sendable {
    case invalidConfiguration
    case projectionOverflow(candidate: Int)
    case softmaxFailure
    case cancelled
}

/// Computes a manually specified linear candidate readout and numerically stable softmax.
public enum TransformerOutputProjection {
    public static func evaluate(
        hiddenState: [Double],
        configuration: TransformerOutputProjectionConfiguration
    ) throws -> TransformerOutputProjectionResult {
        do {
            return try evaluateValidated(hiddenState: hiddenState, configuration: configuration)
        } catch is CancellationError {
            throw TransformerOutputProjectionError.cancelled
        }
    }

    private static func evaluateValidated(
        hiddenState: [Double],
        configuration: TransformerOutputProjectionConfiguration
    ) throws -> TransformerOutputProjectionResult {
        try Task.checkCancellation()
        guard configuration.isValid(inputWidth: hiddenState.count),
              hiddenState.allSatisfy(\.isFinite),
              let candidateCount = configuration.weights.first?.count else {
            throw TransformerOutputProjectionError.invalidConfiguration
        }

        var logits = Array(repeating: 0.0, count: candidateCount)
        for candidate in 0 ..< candidateCount {
            var value = configuration.bias[candidate]
            for index in hiddenState.indices {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                value += hiddenState[index] * configuration.weights[index][candidate]
                guard value.isFinite else {
                    throw TransformerOutputProjectionError.projectionOverflow(candidate: candidate)
                }
            }
            logits[candidate] = value
        }

        guard let maximumLogit = logits.max(), maximumLogit.isFinite else {
            throw TransformerOutputProjectionError.softmaxFailure
        }
        var exponentials: [Double] = []
        exponentials.reserveCapacity(candidateCount)
        var total = 0.0
        for (index, logit) in logits.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            let value = exp(logit - maximumLogit)
            guard value.isFinite, value >= 0 else { throw TransformerOutputProjectionError.softmaxFailure }
            exponentials.append(value)
            total += value
            guard total.isFinite else { throw TransformerOutputProjectionError.softmaxFailure }
        }
        guard total > 0 else { throw TransformerOutputProjectionError.softmaxFailure }
        let probabilities = exponentials.map { $0 / total }
        try Task.checkCancellation()
        return TransformerOutputProjectionResult(
            candidateLabels: configuration.candidateLabels,
            logits: logits,
            probabilities: probabilities
        )
    }
}

/// Errors from decoder configuration, layer evaluation, or cooperative cancellation.
public enum TransformerEncoderDecoderError: Error, Equatable, Sendable {
    case invalidStudyConfiguration
    case encoderFailed(TransformerEncoderStackError)
    case decoderPositionEncodingFailed(SinusoidalPositionEncodingError)
    case selfAttentionFailed(layer: Int, MultiHeadAttentionError)
    case crossAttentionFailed(layer: Int, TransformerCrossAttentionError)
    case outputProjectionFailed(TransformerOutputProjectionError)
    case invalidIntermediate(layer: Int, stage: TransformerDecoderLayerStage)
    case cancelled
}

/// Identifies a decoder layer's residual/normalization/feed-forward stage.
public enum TransformerDecoderLayerStage: Equatable, Sendable {
    case selfAttentionResidual
    case crossAttentionResidual
    case feedForwardInput
    case feedForwardActivation
    case feedForwardOutput
    case feedForwardResidual
    case layerNormalization(index: Int)
}

/// Per-layer self-attention, cross-attention, and feed-forward values.
public struct TransformerDecoderLayerResult: Equatable, Sendable {
    public let selfAttention: MultiHeadAttentionSequenceResult
    public let selfResiduals: [[Double]]
    public let postSelfAttentionNormalization: [LayerNormalizationResult]
    public let crossAttention: TransformerCrossAttentionSequenceResult
    public let crossResiduals: [[Double]]
    public let postCrossAttentionNormalization: [LayerNormalizationResult]
    public let feedForwardPreActivations: [[Double]]
    public let feedForwardActivations: [[Double]]
    public let feedForwardOutputs: [[Double]]
    public let feedForwardResiduals: [[Double]]
    public let postFeedForwardNormalization: [LayerNormalizationResult]
    public let output: [[Double]]

    fileprivate init(
        selfAttention: MultiHeadAttentionSequenceResult,
        selfResiduals: [[Double]], postSelfAttentionNormalization: [LayerNormalizationResult],
        crossAttention: TransformerCrossAttentionSequenceResult, crossResiduals: [[Double]],
        postCrossAttentionNormalization: [LayerNormalizationResult], feedForwardPreActivations: [[Double]],
        feedForwardActivations: [[Double]], feedForwardOutputs: [[Double]], feedForwardResiduals: [[Double]],
        postFeedForwardNormalization: [LayerNormalizationResult]
    ) {
        self.selfAttention = selfAttention
        self.selfResiduals = selfResiduals
        self.postSelfAttentionNormalization = postSelfAttentionNormalization
        self.crossAttention = crossAttention
        self.crossResiduals = crossResiduals
        self.postCrossAttentionNormalization = postCrossAttentionNormalization
        self.feedForwardPreActivations = feedForwardPreActivations
        self.feedForwardActivations = feedForwardActivations
        self.feedForwardOutputs = feedForwardOutputs
        self.feedForwardResiduals = feedForwardResiduals
        self.postFeedForwardNormalization = postFeedForwardNormalization
        self.output = postFeedForwardNormalization.map(\.output)
    }
}

/// Full decoder sequence outputs plus detailed attention traces for the selected row.
public struct TransformerEncoderDecoderResult: Equatable, Sendable {
    public let encoder: TransformerEncoderStackResult
    public let decoderPositionEncodings: [[Double]]?
    public let decoderLayers: [TransformerDecoderLayerResult]
    public let output: [[Double]]
    public let outputProjection: TransformerOutputProjectionResult?

    fileprivate init(
        encoder: TransformerEncoderStackResult,
        decoderPositionEncodings: [[Double]]?,
        decoderLayers: [TransformerDecoderLayerResult],
        outputProjection: TransformerOutputProjectionResult?
    ) {
        self.encoder = encoder
        self.decoderPositionEncodings = decoderPositionEncodings
        self.decoderLayers = decoderLayers
        self.output = decoderLayers.last?.output ?? []
        self.outputProjection = outputProjection
    }
}

/// Per-head cross-attention projection and the selected query's trace.
public struct TransformerCrossAttentionHeadResult: Equatable, Sendable {
    public let projection: AttentionProjectionResult
    public let attention: ScaledDotProductAttentionResult

    fileprivate init(projection: AttentionProjectionResult, attention: ScaledDotProductAttentionResult) {
        self.projection = projection
        self.attention = attention
    }
}

/// Selected multi-head cross-attention details for one decoder position.
public struct TransformerCrossAttentionResult: Equatable, Sendable {
    public let heads: [TransformerCrossAttentionHeadResult]
    public let concatenatedOutput: [Double]
    public let output: [Double]
}

/// Multi-head cross-attention outputs for every decoder row and one detailed trace.
public struct TransformerCrossAttentionSequenceResult: Equatable, Sendable {
    public let outputs: [[Double]]
    public let selectedQueryRow: Int
    public let selectedQuery: TransformerCrossAttentionResult
    private let projections: [AttentionProjectionResult]
    private let outputWeights: [[Double]]
    private let contextLabels: [String]

    fileprivate init(
        outputs: [[Double]], selectedQueryRow: Int, selectedQuery: TransformerCrossAttentionResult,
        projections: [AttentionProjectionResult], outputWeights: [[Double]], contextLabels: [String]
    ) {
        self.outputs = outputs
        self.selectedQueryRow = selectedQueryRow
        self.selectedQuery = selectedQuery
        self.projections = projections
        self.outputWeights = outputWeights
        self.contextLabels = contextLabels
    }

    /// Returns identical sequence outputs with a detailed attention trace for another decoder row.
    public func selecting(queryRow: Int) throws -> Self {
        guard outputs.indices.contains(queryRow) else { throw TransformerCrossAttentionError.invalidQueryIndex }
        let trace = try TransformerCrossAttention.evaluateTrace(
            projections: projections, outputWeights: outputWeights, contextLabels: contextLabels,
            queryRow: queryRow, output: outputs[queryRow]
        )
        return Self(
            outputs: outputs, selectedQueryRow: queryRow, selectedQuery: trace,
            projections: projections, outputWeights: outputWeights, contextLabels: contextLabels
        )
    }
}

/// Errors raised by decoder cross-attention projections or attention calculations.
public enum TransformerCrossAttentionError: Error, Equatable, Sendable {
    case invalidConfiguration
    case invalidQueryIndex
    case headProjectionFailed(index: Int, AttentionProjectionError)
    case headAttentionFailed(index: Int, ScaledDotProductAttentionError)
    case outputProjectionOverflow(row: Int, column: Int)
}

private enum TransformerCrossAttention {
    static func evaluate(
        queries: [[Double]], context: [[Double]], contextLabels: [String], heads: [TransformerCrossAttentionHeadWeights],
        outputWeights: [[Double]], selectedQueryRow: Int
    ) throws -> TransformerCrossAttentionSequenceResult {
        guard !queries.isEmpty, !context.isEmpty,
              queries.indices.contains(selectedQueryRow), heads.count >= 2,
              let modelWidth = queries.first?.count,
              queries.allSatisfy({ $0.count == modelWidth && $0.allSatisfy(\.isFinite) }),
              context.allSatisfy({ $0.count == modelWidth && $0.allSatisfy(\.isFinite) }),
              contextLabels.count == context.count else { throw TransformerCrossAttentionError.invalidConfiguration }
        var projections: [AttentionProjectionResult] = []
        projections.reserveCapacity(heads.count)
        for (index, head) in heads.enumerated() {
            do {
                projections.append(AttentionProjectionResult(
                    queries: try AttentionProjection.project(queries, using: head.query, kind: .query),
                    keys: try AttentionProjection.project(context, using: head.key, kind: .key),
                    values: try AttentionProjection.project(context, using: head.value, kind: .value)
                ))
            } catch let error as AttentionProjectionError {
                throw TransformerCrossAttentionError.headProjectionFailed(index: index, error)
            }
        }
        var outputs: [[Double]] = []
        outputs.reserveCapacity(queries.count)
        for row in queries.indices {
            try Task.checkCancellation()
            let concatenated = try projections.enumerated().map { index, projection -> [Double] in
                do {
                    return try ScaledDotProductAttention.evaluate(
                        query: projection.queries[row], keys: projection.keys, values: projection.values,
                        tokenLabels: contextLabels
                    ).output
                } catch let error as ScaledDotProductAttentionError {
                    throw TransformerCrossAttentionError.headAttentionFailed(index: index, error)
                }
            }.flatMap { $0 }
            outputs.append(try project(concatenated, weights: outputWeights, row: row))
        }
        let trace = try evaluateTrace(
            projections: projections, outputWeights: outputWeights, contextLabels: contextLabels,
            queryRow: selectedQueryRow, output: outputs[selectedQueryRow]
        )
        return TransformerCrossAttentionSequenceResult(
            outputs: outputs, selectedQueryRow: selectedQueryRow, selectedQuery: trace,
            projections: projections, outputWeights: outputWeights, contextLabels: contextLabels
        )
    }

    fileprivate static func evaluateTrace(
        projections: [AttentionProjectionResult], outputWeights: [[Double]], contextLabels: [String],
        queryRow: Int, output: [Double]
    ) throws -> TransformerCrossAttentionResult {
        var results: [TransformerCrossAttentionHeadResult] = []
        var concatenated: [Double] = []
        for (index, projection) in projections.enumerated() {
            do {
                let attention = try ScaledDotProductAttention.evaluate(
                    query: projection.queries[queryRow], keys: projection.keys, values: projection.values,
                    tokenLabels: contextLabels
                )
                results.append(TransformerCrossAttentionHeadResult(projection: projection, attention: attention))
                concatenated.append(contentsOf: attention.output)
            } catch let error as ScaledDotProductAttentionError {
                throw TransformerCrossAttentionError.headAttentionFailed(index: index, error)
            }
        }
        return TransformerCrossAttentionResult(heads: results, concatenatedOutput: concatenated, output: output)
    }

    private static func project(_ input: [Double], weights: [[Double]], row: Int) throws -> [Double] {
        guard !weights.isEmpty, let width = weights.first?.count,
              weights.count == input.count,
              weights.allSatisfy({ $0.count == width && $0.allSatisfy(\.isFinite) }) else {
            throw TransformerCrossAttentionError.invalidConfiguration
        }
        var result = Array(repeating: 0.0, count: width)
        for column in 0 ..< width {
            for index in input.indices {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                result[column] += input[index] * weights[index][column]
            }
            guard result[column].isFinite else {
                throw TransformerCrossAttentionError.outputProjectionOverflow(row: row, column: column)
            }
        }
        return result
    }
}

/// Evaluates a validated encoder study followed by an ordered post-norm decoder stack.
public enum TransformerEncoderDecoder {
    /// Evaluates the encoder, then feeds its final sequence directly to each decoder layer's cross-attention.
    public static func evaluate(_ study: TransformerEncoderDecoderStudy) throws -> TransformerEncoderDecoderResult {
        do {
            return try evaluateValidated(study)
        } catch is CancellationError {
            throw TransformerEncoderDecoderError.cancelled
        }
    }

    private static func evaluateValidated(_ study: TransformerEncoderDecoderStudy) throws -> TransformerEncoderDecoderResult {
        try Task.checkCancellation()
        let encoder: TransformerEncoderStackResult
        do {
            encoder = try TransformerEncoderStack.evaluate(study: study.encoderStudy)
        } catch let error as TransformerEncoderStackError {
            if error == .cancelled { throw TransformerEncoderDecoderError.cancelled }
            throw TransformerEncoderDecoderError.encoderFailed(error)
        }
        var current = study.decoderInputVectors
        let decoderPositionEncodings: [[Double]]?
        if study.usesDecoderSinusoidalPositionEncoding {
            do {
                let positioned = try SinusoidalPositionEncoding.evaluate(tokenVectors: current)
                decoderPositionEncodings = positioned.encodings
                current = positioned.positionedTokenVectors
            } catch let error as SinusoidalPositionEncodingError {
                throw TransformerEncoderDecoderError.decoderPositionEncodingFailed(error)
            }
        } else {
            decoderPositionEncodings = nil
        }
        var results: [TransformerDecoderLayerResult] = []
        results.reserveCapacity(study.decoderLayers.count)
        for (layerIndex, layer) in study.decoderLayers.enumerated() {
            try Task.checkCancellation()
            let selfAttention: MultiHeadAttentionSequenceResult
            do {
                selfAttention = try MultiHeadAttention.evaluateSequence(
                    tokenVectors: current, heads: layer.selfAttentionHeads,
                    outputWeights: layer.selfAttentionOutputWeights, tokenLabels: study.decoderLabels,
                    selectedQueryRow: study.selectedDecoderRow, usesCausalVisibility: true
                )
            } catch let error as MultiHeadAttentionError {
                throw TransformerEncoderDecoderError.selfAttentionFailed(layer: layerIndex, error)
            }
            let selfResiduals = try zip(current, selfAttention.outputs).enumerated().map { row, pair in
                try residual(pair.0, pair.1, layer: layerIndex, stage: .selfAttentionResidual)
            }
            let selfNorm = try normalize(
                selfResiduals, scale: layer.postSelfAttentionScale, bias: layer.postSelfAttentionBias,
                epsilon: layer.normalizationEpsilon, layer: layerIndex, stageIndex: 0
            )
            let crossAttention: TransformerCrossAttentionSequenceResult
            do {
                crossAttention = try TransformerCrossAttention.evaluate(
                    queries: selfNorm.map(\.output), context: encoder.output,
                    contextLabels: study.encoderStudy.tokenLabels,
                    heads: layer.crossAttentionHeads, outputWeights: layer.crossAttentionOutputWeights,
                    selectedQueryRow: study.selectedDecoderRow
                )
            } catch let error as TransformerCrossAttentionError {
                throw TransformerEncoderDecoderError.crossAttentionFailed(layer: layerIndex, error)
            }
            let crossResiduals = try zip(selfNorm.map(\.output), crossAttention.outputs).enumerated().map { row, pair in
                try residual(pair.0, pair.1, layer: layerIndex, stage: .crossAttentionResidual)
            }
            let crossNorm = try normalize(
                crossResiduals, scale: layer.postCrossAttentionScale, bias: layer.postCrossAttentionBias,
                epsilon: layer.normalizationEpsilon, layer: layerIndex, stageIndex: 1
            )
            let feedForwardPre = try crossNorm.map {
                try affine($0.output, weights: layer.feedForwardInputWeights, bias: layer.feedForwardHiddenBias,
                           layer: layerIndex, stage: .feedForwardInput)
            }
            var activations: [[Double]] = []
            activations.reserveCapacity(feedForwardPre.count)
            for row in feedForwardPre {
                var activation: [Double] = []
                activation.reserveCapacity(row.count)
                for (index, value) in row.enumerated() {
                    if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                    switch layer.feedForwardActivation {
                    case .relu: activation.append(max(0, value))
                    case .gelu: activation.append(0.5 * value * (1 + erf(value / sqrt(2))))
                    }
                }
                activations.append(activation)
            }
            guard activations.flatMap({ $0 }).allSatisfy(\.isFinite) else {
                throw TransformerEncoderDecoderError.invalidIntermediate(layer: layerIndex, stage: .feedForwardActivation)
            }
            let feedForwardOutputs = try activations.map {
                try affine($0, weights: layer.feedForwardOutputWeights, bias: layer.feedForwardOutputBias,
                           layer: layerIndex, stage: .feedForwardOutput)
            }
            let feedForwardResiduals = try zip(crossNorm.map(\.output), feedForwardOutputs).enumerated().map { row, pair in
                try residual(pair.0, pair.1, layer: layerIndex, stage: .feedForwardResidual)
            }
            let feedForwardNorm = try normalize(
                feedForwardResiduals, scale: layer.postFeedForwardScale, bias: layer.postFeedForwardBias,
                epsilon: layer.normalizationEpsilon, layer: layerIndex, stageIndex: 2
            )
            results.append(TransformerDecoderLayerResult(
                selfAttention: selfAttention, selfResiduals: selfResiduals, postSelfAttentionNormalization: selfNorm,
                crossAttention: crossAttention, crossResiduals: crossResiduals,
                postCrossAttentionNormalization: crossNorm, feedForwardPreActivations: feedForwardPre,
                feedForwardActivations: activations, feedForwardOutputs: feedForwardOutputs,
                feedForwardResiduals: feedForwardResiduals, postFeedForwardNormalization: feedForwardNorm
            ))
            current = feedForwardNorm.map(\.output)
        }
        let outputProjection: TransformerOutputProjectionResult?
        if let configuration = study.outputProjection {
            do {
                outputProjection = try TransformerOutputProjection.evaluate(
                    hiddenState: current[study.selectedDecoderRow],
                    configuration: configuration
                )
            } catch let error as TransformerOutputProjectionError {
                if error == .cancelled { throw TransformerEncoderDecoderError.cancelled }
                throw TransformerEncoderDecoderError.outputProjectionFailed(error)
            }
        } else {
            outputProjection = nil
        }
        return TransformerEncoderDecoderResult(
            encoder: encoder,
            decoderPositionEncodings: decoderPositionEncodings,
            decoderLayers: results,
            outputProjection: outputProjection
        )
    }

    private static func residual(
        _ input: [Double], _ output: [Double], layer: Int, stage: TransformerDecoderLayerStage
    ) throws -> [Double] {
        guard input.count == output.count else {
            throw TransformerEncoderDecoderError.invalidIntermediate(layer: layer, stage: stage)
        }
        var values: [Double] = []
        values.reserveCapacity(input.count)
        for index in input.indices {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            values.append(input[index] + output[index])
        }
        guard values.allSatisfy(\.isFinite) else {
            throw TransformerEncoderDecoderError.invalidIntermediate(layer: layer, stage: stage)
        }
        return values
    }

    private static func affine(
        _ input: [Double], weights: [[Double]], bias: [Double], layer: Int, stage: TransformerDecoderLayerStage
    ) throws -> [Double] {
        guard weights.count == input.count, let width = weights.first?.count, bias.count == width,
              weights.allSatisfy({ $0.count == width && $0.allSatisfy(\.isFinite) }) else {
            throw TransformerEncoderDecoderError.invalidIntermediate(layer: layer, stage: stage)
        }
        var output = bias
        for column in 0 ..< width {
            for row in input.indices {
                if row.isMultiple(of: 1024) { try Task.checkCancellation() }
                output[column] += input[row] * weights[row][column]
            }
        }
        guard output.allSatisfy(\.isFinite) else {
            throw TransformerEncoderDecoderError.invalidIntermediate(layer: layer, stage: stage)
        }
        return output
    }

    private static func normalize(
        _ rows: [[Double]], scale: [Double], bias: [Double], epsilon: Double, layer: Int, stageIndex: Int
    ) throws -> [LayerNormalizationResult] {
        try rows.enumerated().map { rowIndex, input in
            guard !input.isEmpty, input.count == scale.count, input.count == bias.count else {
                throw TransformerEncoderDecoderError.invalidIntermediate(
                    layer: layer, stage: .layerNormalization(index: stageIndex)
                )
            }
            try Task.checkCancellation()
            var sum = 0.0
            for (index, value) in input.enumerated() {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                sum += value
            }
            let mean = sum / Double(input.count)
            var squaredDifferenceSum = 0.0
            for (index, value) in input.enumerated() {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                let difference = value - mean
                squaredDifferenceSum += difference * difference
            }
            let variance = squaredDifferenceSum / Double(input.count)
            let denominator = (variance + epsilon).squareRoot()
            guard mean.isFinite, variance.isFinite, denominator.isFinite, denominator > 0 else {
                throw TransformerEncoderDecoderError.invalidIntermediate(
                    layer: layer, stage: .layerNormalization(index: stageIndex)
                )
            }
            var centered: [Double] = []
            var normalized: [Double] = []
            var output: [Double] = []
            centered.reserveCapacity(input.count)
            normalized.reserveCapacity(input.count)
            output.reserveCapacity(input.count)
            for index in input.indices {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                let center = input[index] - mean
                let normal = center / denominator
                centered.append(center)
                normalized.append(normal)
                output.append(normal * scale[index] + bias[index])
            }
            guard (centered + normalized + output).allSatisfy(\.isFinite) else {
                throw TransformerEncoderDecoderError.invalidIntermediate(
                    layer: layer, stage: .layerNormalization(index: stageIndex)
                )
            }
            return LayerNormalizationResult(
                mean: mean, variance: variance, centered: centered,
                normalized: normalized, output: output
            )
        }
    }
}
