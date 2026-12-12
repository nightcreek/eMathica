import Foundation

/// The independent attention and post-norm block parameters for one encoder layer.
public struct TransformerEncoderLayerConfiguration: Codable, Equatable, Sendable {
    public let heads: [AttentionHeadWeights]
    public let attentionOutputWeights: [[Double]]
    public let block: TransformerEncoderBlockConfiguration

    public init(
        heads: [AttentionHeadWeights],
        attentionOutputWeights: [[Double]],
        block: TransformerEncoderBlockConfiguration
    ) {
        self.heads = heads
        self.attentionOutputWeights = attentionOutputWeights
        self.block = block
    }

    /// Reports whether every attention and encoder-block parameter satisfies the residual width.
    /// - Parameter inputWidth: The width of each input sequence vector.
    public func isValid(inputWidth: Int) -> Bool {
        MultiHeadAttentionConfiguration(
            heads: heads,
            outputWeights: attentionOutputWeights
        ).isValid(inputWidth: inputWidth)
            && attentionOutputWeights.first?.count == inputWidth
            && block.isValid(inputWidth: inputWidth)
    }
}

/// Per-layer full-sequence values and the final representation from an encoder stack.
public struct TransformerEncoderStackResult: Equatable, Sendable {
    public let positionEncodings: [[Double]]?
    public let layers: [TransformerEncoderSequenceResult]
    public let output: [[Double]]

    /// Recalculates each layer's selected-query trace while preserving all layer outputs.
    /// - Parameter queryRow: The zero-based query row to trace in every layer.
    /// - Returns: A copy with the requested trace and unchanged encoded representations.
    /// - Throws: `TransformerEncoderStackError.layerFailed` when the row is invalid.
    public func selecting(queryRow: Int) throws -> Self {
        var selectedLayers: [TransformerEncoderSequenceResult] = []
        selectedLayers.reserveCapacity(layers.count)
        for (layerIndex, layer) in layers.enumerated() {
            do {
                selectedLayers.append(try layer.selecting(queryRow: queryRow))
            } catch let error as MultiHeadAttentionError {
                throw TransformerEncoderStackError.layerFailed(
                    index: layerIndex,
                    error: .attentionFailed(error)
                )
            }
        }
        return Self(positionEncodings: positionEncodings, layers: selectedLayers, output: output)
    }

    init(positionEncodings: [[Double]]?, layers: [TransformerEncoderSequenceResult], output: [[Double]]) {
        self.positionEncodings = positionEncodings
        self.layers = layers
        self.output = output
    }
}

public enum TransformerEncoderStackError: Error, Equatable {
    case missingConfiguration
    case emptyStack
    case cancelled
    case layerFailed(index: Int, error: TransformerEncoderSequenceError)
}

/// Evaluates a sequence through an ordered stack of independently configured post-norm encoder blocks.
public enum TransformerEncoderStack {
    /// Evaluates the stack configuration captured in a saved projected-attention study.
    ///
    /// The study supplies the input vectors, labels, selected query, position encoding, and
    /// visibility policy. Only the optional stack author configuration is required; the
    /// single-layer and multi-head lesson settings are not substituted for a missing stack.
    /// - Parameter study: A validated, persisted study definition.
    /// - Returns: The full sequence result for every configured layer.
    /// - Throws: `TransformerEncoderStackError.missingConfiguration` when the study has no stack.
    public static func evaluate(study: ProjectedAttentionStudy) throws -> TransformerEncoderStackResult {
        guard let configurations = study.encoderStackConfiguration else {
            throw TransformerEncoderStackError.missingConfiguration
        }

        return try evaluate(
            tokenVectors: study.tokenVectors,
            layers: configurations,
            tokenLabels: study.tokenLabels,
            selectedQueryRow: study.selectedQueryRow,
            usesSinusoidalPositionEncoding: study.usesSinusoidalPositionEncoding,
            usesCausalVisibility: study.usesCausalVisibility
        )
    }

    /// Evaluates every layer in order, applying optional sinusoidal position encoding once at the input.
    /// - Parameters:
    ///   - tokenVectors: The initial sequence of row-vector representations.
    ///   - layers: Independent Attention and encoder-block parameters in execution order.
    ///   - tokenLabels: Labels aligned with the input rows for diagnostics.
    ///   - selectedQueryRow: The zero-based query whose detailed trace is retained at every layer.
    ///   - usesSinusoidalPositionEncoding: Whether to add fixed sinusoidal positions before the first layer.
    ///   - usesCausalVisibility: Whether each layer restricts a query to itself and earlier rows.
    /// - Returns: Full intermediate results for every layer and the final sequence representation.
    /// - Throws: `TransformerEncoderStackError` when the stack is empty or a layer evaluation fails.
    public static func evaluate(
        tokenVectors: [[Double]],
        layers configurations: [TransformerEncoderLayerConfiguration],
        tokenLabels: [String],
        selectedQueryRow: Int,
        usesSinusoidalPositionEncoding: Bool,
        usesCausalVisibility: Bool
    ) throws -> TransformerEncoderStackResult {
        guard !configurations.isEmpty else { throw TransformerEncoderStackError.emptyStack }

        var currentVectors = tokenVectors
        var positionEncodings: [[Double]]?
        var layerResults: [TransformerEncoderSequenceResult] = []
        layerResults.reserveCapacity(configurations.count)

        for (index, configuration) in configurations.enumerated() {
            do {
                try Task.checkCancellation()
            } catch {
                throw TransformerEncoderStackError.cancelled
            }
            do {
                let result = try TransformerEncoderSequence.evaluate(
                    tokenVectors: currentVectors,
                    heads: configuration.heads,
                    outputWeights: configuration.attentionOutputWeights,
                    tokenLabels: tokenLabels,
                    selectedQueryRow: selectedQueryRow,
                    usesSinusoidalPositionEncoding: index == 0 && usesSinusoidalPositionEncoding,
                    usesCausalVisibility: usesCausalVisibility,
                    configuration: configuration.block
                )
                if index == 0 { positionEncodings = result.positionEncodings }
                layerResults.append(result)
                currentVectors = result.blockResults.map(\.secondLayerNormalization.output)
            } catch is CancellationError {
                throw TransformerEncoderStackError.cancelled
            } catch let error as TransformerEncoderSequenceError {
                throw TransformerEncoderStackError.layerFailed(index: index, error: error)
            }
        }

        return TransformerEncoderStackResult(
            positionEncodings: positionEncodings,
            layers: layerResults,
            output: currentVectors
        )
    }
}
