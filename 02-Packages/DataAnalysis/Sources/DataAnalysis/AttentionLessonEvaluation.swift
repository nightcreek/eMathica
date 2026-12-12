import Foundation

/// Typed inputs submitted by an Attention lesson component for backend evaluation.
/// The request is transient execution data; author persistence remains in `ProjectedAttentionStudy`.
public enum AttentionLessonRequest: Equatable, Sendable {
    case singleQuery(query: [Double], keys: [[Double]], values: [[Double]], tokenLabels: [String])
    case selectedQuery(
        queries: [[Double]], selectedQueryRow: Int,
        keys: [[Double]], values: [[Double]], tokenLabels: [String]
    )
    case projectedStudy(ProjectedAttentionStudy)
    case multiHeadStudy(ProjectedAttentionStudy)
    case crossAttentionStudy(CrossAttentionStudy)
}

/// Mathematical values produced by one Attention lesson calculation.
public struct AttentionLessonEvaluationResult: Equatable, Sendable {
    public let attention: ScaledDotProductAttentionResult
    public let positionEncoding: SinusoidalPositionEncodingResult?
    public let projection: AttentionProjectionResult?
    public let multiHead: MultiHeadAttentionResult?
    public let encoderBlock: TransformerEncoderBlockResult?
    public let crossAttention: CrossAttentionResult?

    public init(
        attention: ScaledDotProductAttentionResult,
        positionEncoding: SinusoidalPositionEncodingResult? = nil,
        projection: AttentionProjectionResult? = nil,
        multiHead: MultiHeadAttentionResult? = nil,
        encoderBlock: TransformerEncoderBlockResult? = nil,
        crossAttention: CrossAttentionResult? = nil
    ) {
        self.attention = attention
        self.positionEncoding = positionEncoding
        self.projection = projection
        self.multiHead = multiHead
        self.encoderBlock = encoderBlock
        self.crossAttention = crossAttention
    }
}

/// Failures that the DataFeature lesson can translate into learner-facing diagnostics.
public enum AttentionLessonEvaluationError: Error, Equatable {
    case invalidSelectedQueryRow
    case missingMultiHeadConfiguration
    case positionEncoding(SinusoidalPositionEncodingError)
    case projection(AttentionProjectionError)
    case attention(ScaledDotProductAttentionError)
    case multiHead(MultiHeadAttentionError)
    case encoderBlock(TransformerEncoderBlockError)
    case crossAttention(CrossAttentionError)
    case cancelled
    case unexpected(String)
}

/// Executes one of the existing Attention algorithms as a single backend request.
/// Existing lower-level APIs remain available and retain their current mathematical semantics.
public enum AttentionLessonEvaluator {
    public static func evaluate(_ request: AttentionLessonRequest) throws -> AttentionLessonEvaluationResult {
        do {
            try Task.checkCancellation()
            switch request {
            case let .singleQuery(query, keys, values, tokenLabels):
                let attention = try ScaledDotProductAttention.evaluate(
                    query: query, keys: keys, values: values, tokenLabels: tokenLabels
                )
                return AttentionLessonEvaluationResult(attention: attention)

            case let .selectedQuery(queries, selectedQueryRow, keys, values, tokenLabels):
                guard queries.indices.contains(selectedQueryRow) else {
                    throw AttentionLessonEvaluationError.invalidSelectedQueryRow
                }
                let attention = try ScaledDotProductAttention.evaluate(
                    query: queries[selectedQueryRow], keys: keys, values: values, tokenLabels: tokenLabels
                )
                return AttentionLessonEvaluationResult(attention: attention)

            case let .projectedStudy(study):
                let positionEncoding = try evaluatePositionEncoding(for: study)
                let input = positionEncoding?.positionedTokenVectors ?? study.tokenVectors
                let projection: AttentionProjectionResult
                do {
                    projection = try AttentionProjection.evaluate(
                        tokenVectors: input,
                        queryWeights: study.queryWeights,
                        keyWeights: study.keyWeights,
                        valueWeights: study.valueWeights
                    )
                } catch let error as AttentionProjectionError {
                    throw AttentionLessonEvaluationError.projection(error)
                }
                let visibleKeys = study.usesCausalVisibility
                    ? study.tokenVectors.indices.map { $0 <= study.selectedQueryRow }
                    : nil
                let attention: ScaledDotProductAttentionResult
                do {
                    attention = try ScaledDotProductAttention.evaluate(
                        query: projection.queries[study.selectedQueryRow],
                        keys: projection.keys,
                        values: projection.values,
                        tokenLabels: study.tokenLabels,
                        visibleKeys: visibleKeys
                    )
                } catch let error as ScaledDotProductAttentionError {
                    throw AttentionLessonEvaluationError.attention(error)
                }
                return AttentionLessonEvaluationResult(
                    attention: attention,
                    positionEncoding: positionEncoding,
                    projection: projection
                )

            case let .multiHeadStudy(study):
                guard let configuration = study.multiHeadConfiguration else {
                    throw AttentionLessonEvaluationError.missingMultiHeadConfiguration
                }
                let positionEncoding = try evaluatePositionEncoding(for: study)
                let input = positionEncoding?.positionedTokenVectors ?? study.tokenVectors
                let visibleKeys = study.usesCausalVisibility
                    ? study.tokenVectors.indices.map { $0 <= study.selectedQueryRow }
                    : nil
                let multiHead: MultiHeadAttentionResult
                do {
                    multiHead = try MultiHeadAttention.evaluate(
                        tokenVectors: input,
                        heads: configuration.heads,
                        outputWeights: configuration.outputWeights,
                        tokenLabels: study.tokenLabels,
                        selectedQueryRow: study.selectedQueryRow,
                        visibleKeys: visibleKeys
                    )
                } catch let error as MultiHeadAttentionError {
                    throw AttentionLessonEvaluationError.multiHead(error)
                }
                let selectedHead = multiHead.heads[configuration.selectedHeadIndex]
                let encoderBlock: TransformerEncoderBlockResult?
                if let blockConfiguration = study.encoderBlockConfiguration {
                    do {
                        encoderBlock = try TransformerEncoderBlock.evaluate(
                            residualInput: input[study.selectedQueryRow],
                            attentionOutput: multiHead.output,
                            configuration: blockConfiguration
                        )
                    } catch let error as TransformerEncoderBlockError {
                        throw AttentionLessonEvaluationError.encoderBlock(error)
                    }
                } else {
                    encoderBlock = nil
                }
                return AttentionLessonEvaluationResult(
                    attention: selectedHead.attention,
                    positionEncoding: positionEncoding,
                    projection: selectedHead.projection,
                    multiHead: multiHead,
                    encoderBlock: encoderBlock
                )

            case let .crossAttentionStudy(study):
                do {
                    let result = try CrossAttention.evaluate(study)
                    return AttentionLessonEvaluationResult(
                        attention: result.selectedQueryTrace,
                        crossAttention: result
                    )
                } catch let error as CrossAttentionError {
                    throw AttentionLessonEvaluationError.crossAttention(error)
                }
            }
        } catch is CancellationError {
            throw AttentionLessonEvaluationError.cancelled
        } catch let error as AttentionLessonEvaluationError {
            throw error
        }
    }

    private static func evaluatePositionEncoding(
        for study: ProjectedAttentionStudy
    ) throws -> SinusoidalPositionEncodingResult? {
        guard study.usesSinusoidalPositionEncoding else { return nil }
        do {
            return try SinusoidalPositionEncoding.evaluate(tokenVectors: study.tokenVectors)
        } catch let error as SinusoidalPositionEncodingError {
            throw AttentionLessonEvaluationError.positionEncoding(error)
        } catch is CancellationError {
            throw AttentionLessonEvaluationError.cancelled
        }
    }
}
