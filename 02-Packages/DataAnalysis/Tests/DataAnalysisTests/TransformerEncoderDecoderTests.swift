import DataAnalysis
import Foundation
import Testing

struct TransformerEncoderDecoderTests {
    private let heads = [
        AttentionHeadWeights(query: [[1], [0]], key: [[1], [0]], value: [[1], [0]]),
        AttentionHeadWeights(query: [[0], [1]], key: [[0], [1]], value: [[0], [1]])
    ]
    private let identity = [[1.0, 0.0], [0.0, 1.0]]
    private let zero = [0.0, 0.0]

    @Test func decoderUsesEncoderOutputAsCrossAttentionContextAndPreservesCausalPrefix() throws {
        let study = try makeStudy(decoderVectors: [[1, 0], [0, 1]])
        let result = try TransformerEncoderDecoder.evaluate(study)

        #expect(result.encoder.output.count == 2)
        #expect(result.decoderLayers.count == 1)
        #expect(result.output.count == 2)
        #expect(result.decoderLayers[0].selfAttention.usesCausalVisibility)
        #expect(result.decoderLayers[0].selfAttention.selectedQuery.heads.count == 2)
        #expect(result.decoderLayers[0].crossAttention.selectedQuery.heads[0].projection.keys
            == result.encoder.output.map { [$0[0]] })
        #expect(result.decoderLayers[0].crossAttention.selectedQuery.heads[0].attention.weights.count == 2)
        #expect(result.output.flatMap { $0 }.allSatisfy { $0.isFinite })

        let changedFuture = try makeStudy(decoderVectors: [[1, 0], [20, -10]])
        let changedResult = try TransformerEncoderDecoder.evaluate(changedFuture)
        #expect(changedResult.output[0] == result.output[0])
    }

    @Test func studyCodableRoundTripRevalidatesNestedConfigurations() throws {
        let study = try makeStudy(decoderVectors: [[1, 0], [0, 1]])
        let data = try JSONEncoder().encode(study)
        #expect(try JSONDecoder().decode(TransformerEncoderDecoderStudy.self, from: data) == study)
    }

    @Test func legacyStudyWithoutOutputProjectionDecodesAndKeepsPriorResultShape() throws {
        let study = try makeStudy(
            decoderVectors: [[1, 0], [0, 1]],
            outputProjection: TransformerOutputProjectionConfiguration(
                candidateLabels: ["A", "B"], weights: identity, bias: zero
            )
        )
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(study)) as? [String: Any])
        object.removeValue(forKey: "outputProjection")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(TransformerEncoderDecoderStudy.self, from: legacyData)

        #expect(decoded.outputProjection == nil)
        #expect(try TransformerEncoderDecoder.evaluate(decoded).outputProjection == nil)
    }

    @Test func outputProjectionMatchesHandCalculationAndShiftInvariantSoftmax() throws {
        let configuration = TransformerOutputProjectionConfiguration(
            candidateLabels: ["候选 A", "候选 B"],
            weights: [[1, 2], [3, 4]],
            bias: [0.5, -0.5]
        )
        let result = try TransformerOutputProjection.evaluate(hiddenState: [1, 2], configuration: configuration)

        #expect(result.logits == [7.5, 9.5])
        #expect(abs(result.probabilities[0] - 0.11920292202211755) < 1e-14)
        #expect(abs(result.probabilities[1] - 0.8807970779778823) < 1e-14)
        #expect(abs(result.probabilities.reduce(0, +) - 1) < 1e-15)

        let shifted = try TransformerOutputProjection.evaluate(
            hiddenState: [1, 2],
            configuration: TransformerOutputProjectionConfiguration(
                candidateLabels: configuration.candidateLabels,
                weights: configuration.weights,
                bias: [100.5, 99.5]
            )
        )
        #expect(shifted.probabilities == result.probabilities)
    }

    @Test func outputProjectionHandlesExtremeLogitsAndRejectsInvalidOrOverflowingValues() throws {
        let extreme = try TransformerOutputProjection.evaluate(
            hiddenState: [1],
            configuration: TransformerOutputProjectionConfiguration(
                candidateLabels: ["高", "低"], weights: [[1e308, -1e308]], bias: [0, 0]
            )
        )
        #expect(extreme.probabilities == [1, 0])

        #expect(throws: TransformerOutputProjectionError.invalidConfiguration) {
            try TransformerOutputProjection.evaluate(
                hiddenState: [1, 2],
                configuration: TransformerOutputProjectionConfiguration(
                    candidateLabels: ["重复", " 重复 "], weights: identity, bias: zero
                )
            )
        }
        #expect(throws: TransformerOutputProjectionError.invalidConfiguration) {
            try TransformerOutputProjection.evaluate(
                hiddenState: [1, 2],
                configuration: TransformerOutputProjectionConfiguration(
                    candidateLabels: ["A", "B"], weights: [[1], [1]], bias: [0, 0]
                )
            )
        }
        #expect(throws: TransformerOutputProjectionError.projectionOverflow(candidate: 0)) {
            try TransformerOutputProjection.evaluate(
                hiddenState: [1e308],
                configuration: TransformerOutputProjectionConfiguration(
                    candidateLabels: ["A", "B"], weights: [[2, 0]], bias: [0, 0]
                )
            )
        }
    }

    @Test func decoderOutputProjectionReadsOnlyTheSelectedFinalHiddenState() throws {
        let configuration = TransformerOutputProjectionConfiguration(
            candidateLabels: ["候选 A", "候选 B"], weights: identity, bias: zero
        )
        let withoutHead = try makeStudy(decoderVectors: [[1, 0], [0, 1]])
        let withHead = try makeStudy(decoderVectors: [[1, 0], [0, 1]], outputProjection: configuration)
        let baseResult = try TransformerEncoderDecoder.evaluate(withoutHead)
        let result = try TransformerEncoderDecoder.evaluate(withHead)
        let expectedProjection = try TransformerOutputProjection.evaluate(
            hiddenState: result.output[withHead.selectedDecoderRow], configuration: configuration
        )

        #expect(result.output == baseResult.output)
        #expect(result.outputProjection == expectedProjection)

        let otherRow = try TransformerEncoderDecoderStudy(
            encoderStudy: withHead.encoderStudy,
            decoderInputVectors: withHead.decoderInputVectors,
            decoderLabels: withHead.decoderLabels,
            usesDecoderSinusoidalPositionEncoding: withHead.usesDecoderSinusoidalPositionEncoding,
            selectedDecoderRow: 1,
            decoderLayers: withHead.decoderLayers,
            outputProjection: configuration
        )
        let otherResult = try TransformerEncoderDecoder.evaluate(otherRow)
        let otherExpectedProjection = try TransformerOutputProjection.evaluate(
            hiddenState: otherResult.output[1], configuration: configuration
        )
        #expect(otherResult.output == result.output)
        #expect(otherResult.outputProjection == otherExpectedProjection)
    }

    @Test func multipleDecoderLayersCascadeSequentiallyPreserveCausalPrefixAndProjectFinalState() throws {
        let decoderVectors = [[1.0, 0.0], [0.0, 1.0], [1.0, 1.0]]
        let outputProjection = TransformerOutputProjectionConfiguration(
            candidateLabels: ["候选 A", "候选 B"],
            weights: [[1.0, 0.5], [-0.25, 1.0]],
            bias: [0.1, -0.2]
        )
        let singleLayerStudy = try makeStudy(
            decoderVectors: decoderVectors,
            outputProjection: outputProjection,
            selectedDecoderRow: 1
        )
        let firstLayer = try #require(singleLayerStudy.decoderLayers.first)
        let secondLayer = TransformerDecoderLayerConfiguration(
            selfAttentionHeads: firstLayer.selfAttentionHeads,
            selfAttentionOutputWeights: firstLayer.selfAttentionOutputWeights,
            crossAttentionHeads: firstLayer.crossAttentionHeads,
            crossAttentionOutputWeights: firstLayer.crossAttentionOutputWeights,
            postSelfAttentionScale: firstLayer.postSelfAttentionScale,
            postSelfAttentionBias: firstLayer.postSelfAttentionBias,
            postCrossAttentionScale: firstLayer.postCrossAttentionScale,
            postCrossAttentionBias: firstLayer.postCrossAttentionBias,
            feedForwardInputWeights: firstLayer.feedForwardInputWeights,
            feedForwardHiddenBias: firstLayer.feedForwardHiddenBias,
            feedForwardOutputWeights: firstLayer.feedForwardOutputWeights,
            feedForwardOutputBias: [0.25, -0.15],
            postFeedForwardScale: firstLayer.postFeedForwardScale,
            postFeedForwardBias: firstLayer.postFeedForwardBias,
            normalizationEpsilon: firstLayer.normalizationEpsilon,
            feedForwardActivation: firstLayer.feedForwardActivation
        )
        let twoLayerStudy = try makeStudy(
            decoderVectors: decoderVectors,
            outputProjection: outputProjection,
            selectedDecoderRow: 1,
            decoderLayers: [firstLayer, secondLayer]
        )

        let firstLayerResult = try TransformerEncoderDecoder.evaluate(singleLayerStudy)
        let secondLayerStudy = try makeStudy(
            decoderVectors: firstLayerResult.output,
            outputProjection: outputProjection,
            selectedDecoderRow: 1,
            decoderLayers: [secondLayer]
        )
        let expectedSecondLayerResult = try TransformerEncoderDecoder.evaluate(secondLayerStudy)
        let twoLayerResult = try TransformerEncoderDecoder.evaluate(twoLayerStudy)

        #expect(twoLayerResult.decoderLayers.count == 2)
        #expect(twoLayerResult.decoderLayers[0].output == firstLayerResult.output)
        #expect(twoLayerResult.decoderLayers[1].output == expectedSecondLayerResult.output)
        #expect(twoLayerResult.output == expectedSecondLayerResult.output)
        #expect(twoLayerResult.outputProjection == expectedSecondLayerResult.outputProjection)
        #expect(twoLayerResult.outputProjection != firstLayerResult.outputProjection)

        var changedFuture = decoderVectors
        changedFuture[2] = [20, -10]
        let changedFutureStudy = try makeStudy(
            decoderVectors: changedFuture,
            outputProjection: outputProjection,
            selectedDecoderRow: 1,
            decoderLayers: [firstLayer, secondLayer]
        )
        let changedFutureResult = try TransformerEncoderDecoder.evaluate(changedFutureStudy)
        #expect(changedFutureResult.output[1] == twoLayerResult.output[1])
        #expect(changedFutureResult.outputProjection == twoLayerResult.outputProjection)
    }

    @Test func studyRejectsDecoderWidthMismatchAndMalformedLayer() throws {
        let base = try makeStudy(decoderVectors: [[1, 0], [0, 1]])
        #expect(throws: TransformerEncoderDecoderError.invalidStudyConfiguration) {
            try TransformerEncoderDecoderStudy(
                encoderStudy: base.encoderStudy,
                decoderInputVectors: [[1, 0, 1]], decoderLabels: ["位置 1"],
                usesDecoderSinusoidalPositionEncoding: false, selectedDecoderRow: 0,
                decoderLayers: base.decoderLayers
            )
        }

        let malformed = TransformerDecoderLayerConfiguration(
            selfAttentionHeads: heads, selfAttentionOutputWeights: identity,
            crossAttentionHeads: [TransformerCrossAttentionHeadWeights(query: [[1]], key: [[1]], value: [[1]])],
            crossAttentionOutputWeights: [[1, 0]],
            postSelfAttentionScale: [1, 1], postSelfAttentionBias: zero,
            postCrossAttentionScale: [1, 1], postCrossAttentionBias: zero,
            feedForwardInputWeights: identity, feedForwardHiddenBias: zero,
            feedForwardOutputWeights: identity, feedForwardOutputBias: zero,
            postFeedForwardScale: [1, 1], postFeedForwardBias: zero
        )
        #expect(!malformed.isValid(modelWidth: 2))
    }

    @Test func crossAttentionCanReselectTraceWithoutChangingOutputs() throws {
        let result = try TransformerEncoderDecoder.evaluate(makeStudy(decoderVectors: [[1, 0], [0, 1]]))
        let originalOutputs = result.decoderLayers[0].crossAttention.outputs
        let selected = try result.decoderLayers[0].crossAttention.selecting(queryRow: 1)

        #expect(selected.outputs == originalOutputs)
        #expect(selected.selectedQueryRow == 1)
        #expect(selected.selectedQuery.heads[0].attention.weights.count == 2)
    }

    @Test func causalAttentionWeightsMatchHandCalculation() throws {
        let result = try TransformerEncoderDecoder.evaluate(makeStudy(decoderVectors: [[1, 0], [0, 1]]))
        let selected = try result.decoderLayers[0].selfAttention.selecting(queryRow: 1)
        let secondHeadWeights = selected.selectedQuery.heads[1].attention.weights
        let logistic = Foundation.exp(1.0) / (1 + Foundation.exp(1.0))
        #expect(selected.selectedQuery.heads[0].attention.weights == [0.5, 0.5])
        #expect(abs(secondHeadWeights[0] - (1 - logistic)) < 1e-12)
        #expect(abs(secondHeadWeights[1] - logistic) < 1e-12)
        #expect(selected.selectedQuery.heads[0].attention.weights.reduce(0, +) == 1)
    }

    private func makeStudy(
        decoderVectors: [[Double]],
        outputProjection: TransformerOutputProjectionConfiguration? = nil,
        selectedDecoderRow: Int = 0,
        decoderLayers: [TransformerDecoderLayerConfiguration]? = nil
    ) throws -> TransformerEncoderDecoderStudy {
        let encoderLayer = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: identity,
            block: try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        )
        let encoderStudy = try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1]], queryWeights: identity, keyWeights: identity, valueWeights: identity,
            tokenLabels: ["源位置 1", "源位置 2"], selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false, usesCausalVisibility: false,
            encoderStackConfiguration: [encoderLayer]
        )
        let crossHeads = [
            TransformerCrossAttentionHeadWeights(query: [[1], [0]], key: [[1], [0]], value: [[1], [0]]),
            TransformerCrossAttentionHeadWeights(query: [[0], [1]], key: [[0], [1]], value: [[0], [1]])
        ]
        let decoderLayer = TransformerDecoderLayerConfiguration(
            selfAttentionHeads: heads,
            selfAttentionOutputWeights: identity,
            crossAttentionHeads: crossHeads,
            crossAttentionOutputWeights: identity,
            postSelfAttentionScale: [1, 1], postSelfAttentionBias: zero,
            postCrossAttentionScale: [1, 1], postCrossAttentionBias: zero,
            feedForwardInputWeights: identity, feedForwardHiddenBias: zero,
            feedForwardOutputWeights: identity, feedForwardOutputBias: zero,
            postFeedForwardScale: [1, 1], postFeedForwardBias: zero
        )
        return try TransformerEncoderDecoderStudy(
            encoderStudy: encoderStudy,
            decoderInputVectors: decoderVectors,
            decoderLabels: decoderVectors.indices.map { "目标前缀位置 \($0 + 1)" },
            usesDecoderSinusoidalPositionEncoding: false,
            selectedDecoderRow: selectedDecoderRow,
            decoderLayers: decoderLayers ?? [decoderLayer],
            outputProjection: outputProjection
        )
    }
}
