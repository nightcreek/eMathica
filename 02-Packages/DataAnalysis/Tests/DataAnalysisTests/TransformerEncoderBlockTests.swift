import DataAnalysis
import Foundation
import Testing

struct TransformerEncoderBlockTests {
    private let vectors = [[1.0, 0.0], [0.0, 1.0]]
    private let labels = ["A", "B"]
    private let heads = [
        AttentionHeadWeights(query: [[1], [0]], key: [[1], [0]], value: [[1], [0]]),
        AttentionHeadWeights(query: [[0], [1]], key: [[0], [1]], value: [[0], [1]])
    ]
    private let outputWeights = [[1.0, 0.0], [0.0, 1.0]]

    @Test func multiHeadSequenceMatchesIndependentQueriesAndRetainsOneTrace() throws {
        let sequence = try MultiHeadAttention.evaluateSequence(
            tokenVectors: vectors,
            heads: heads,
            outputWeights: outputWeights,
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesCausalVisibility: false
        )

        let separateOutputs = try vectors.indices.map { row in
            try MultiHeadAttention.evaluate(
                tokenVectors: vectors,
                heads: heads,
                outputWeights: outputWeights,
                tokenLabels: labels,
                selectedQueryRow: row
            ).output
        }
        #expect(sequence.outputs == separateOutputs)
        #expect(sequence.selectedQuery.output == separateOutputs[1])
        #expect(sequence.selectedQuery.heads.count == 2)
        #expect(sequence.selectedQuery.heads.allSatisfy { $0.attention.weights.count == vectors.count })
    }

    @Test func fullSequenceAttentionMatchesHandComputedTwoPositionReference() throws {
        let sequence = try MultiHeadAttention.evaluateSequence(
            tokenVectors: vectors,
            heads: heads,
            outputWeights: outputWeights,
            tokenLabels: labels,
            selectedQueryRow: 0,
            usesCausalVisibility: false
        )
        let one = exp(1.0)
        let p = one / (one + 1)

        #expect(abs(sequence.outputs[0][0] - p) < 1e-12)
        #expect(abs(sequence.outputs[0][1] - 0.5) < 1e-12)
        #expect(abs(sequence.outputs[1][0] - 0.5) < 1e-12)
        #expect(abs(sequence.outputs[1][1] - p) < 1e-12)
        #expect(sequence.selectedQueryRow == 0)
        #expect(sequence.selectedQuery.heads[0].attention.rawDotProducts == [1, 0])
        #expect(sequence.selectedQuery.heads[0].attention.scores == [1, 0])
        #expect(abs(sequence.selectedQuery.heads[0].attention.weights[0] - p) < 1e-12)
        #expect(abs(sequence.selectedQuery.heads[0].attention.weights[1] - (1 / (one + 1))) < 1e-12)
        #expect(sequence.selectedQuery.heads[1].attention.weights == [0.5, 0.5])

        let causal = try MultiHeadAttention.evaluateSequence(
            tokenVectors: vectors,
            heads: heads,
            outputWeights: outputWeights,
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesCausalVisibility: true
        )
        #expect(causal.outputs[0] == [1, 0])
        #expect(abs(causal.outputs[1][0] - 0.5) < 1e-12)
        #expect(abs(causal.outputs[1][1] - p) < 1e-12)
    }

    @Test func causalSequenceUsesOnlyCurrentAndEarlierKeysForEachQuery() throws {
        let sequence = try MultiHeadAttention.evaluateSequence(
            tokenVectors: vectors,
            heads: heads,
            outputWeights: outputWeights,
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesCausalVisibility: true
        )

        let firstQuery = try MultiHeadAttention.evaluate(
            tokenVectors: vectors,
            heads: heads,
            outputWeights: outputWeights,
            tokenLabels: labels,
            selectedQueryRow: 0,
            visibleKeys: [true, false]
        )
        let secondQuery = try MultiHeadAttention.evaluate(
            tokenVectors: vectors,
            heads: heads,
            outputWeights: outputWeights,
            tokenLabels: labels,
            selectedQueryRow: 1,
            visibleKeys: [true, true]
        )

        #expect(sequence.outputs == [firstQuery.output, secondQuery.output])
        #expect(sequence.selectedQuery.heads.allSatisfy { $0.attention.visibleKeys == [true, true] })
    }

    @Test func selectingAnotherQueryReusesSequenceAndEncoderOutputs() throws {
        let configuration = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        for usesCausalVisibility in [false, true] {
            let initial = try TransformerEncoderSequence.evaluate(
                tokenVectors: vectors,
                heads: heads,
                outputWeights: outputWeights,
                tokenLabels: labels,
                selectedQueryRow: 0,
                usesSinusoidalPositionEncoding: true,
                usesCausalVisibility: usesCausalVisibility,
                configuration: configuration
            )
            let selected = try initial.selecting(queryRow: 1)
            let returnedToInitialRow = try selected.selecting(queryRow: 0)
            let independentlyEvaluated = try TransformerEncoderSequence.evaluate(
                tokenVectors: vectors,
                heads: heads,
                outputWeights: outputWeights,
                tokenLabels: labels,
                selectedQueryRow: 1,
                usesSinusoidalPositionEncoding: true,
                usesCausalVisibility: usesCausalVisibility,
                configuration: configuration
            )

            #expect(selected.attention.selectedQueryRow == 1)
            #expect(selected.attention.selectedQuery == independentlyEvaluated.attention.selectedQuery)
            #expect(selected.attention.outputs == initial.attention.outputs)
            #expect(selected.positionEncodings == initial.positionEncodings)
            #expect(selected.positionedTokenVectors == initial.positionedTokenVectors)
            #expect(selected.blockResults == initial.blockResults)
            #expect(returnedToInitialRow.attention.selectedQuery == initial.attention.selectedQuery)
        }
    }

    @Test func selectingQueryOutsideSequenceThrows() throws {
        let sequence = try MultiHeadAttention.evaluateSequence(
            tokenVectors: vectors,
            heads: heads,
            outputWeights: outputWeights,
            tokenLabels: labels,
            selectedQueryRow: 0,
            usesCausalVisibility: false
        )

        #expect(throws: MultiHeadAttentionError.invalidQueryIndex) {
            try sequence.selecting(queryRow: vectors.count)
        }
    }

    @Test(arguments: [false, true])
    func encoderStackMatchesSequentialBlocksAndCanReselectAllLayerTraces(usesCausalVisibility: Bool) throws {
        let block = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let layer = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: outputWeights,
            block: block
        )
        let configurations = [layer, layer]
        let firstLayer = try TransformerEncoderSequence.evaluate(
            tokenVectors: vectors,
            heads: layer.heads,
            outputWeights: layer.attentionOutputWeights,
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: true,
            usesCausalVisibility: usesCausalVisibility,
            configuration: layer.block
        )
        let secondInput = firstLayer.blockResults.map(\.secondLayerNormalization.output)
        let secondLayer = try TransformerEncoderSequence.evaluate(
            tokenVectors: secondInput,
            heads: layer.heads,
            outputWeights: layer.attentionOutputWeights,
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: false,
            usesCausalVisibility: usesCausalVisibility,
            configuration: layer.block
        )

        let stack = try TransformerEncoderStack.evaluate(
            tokenVectors: vectors,
            layers: configurations,
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: true,
            usesCausalVisibility: usesCausalVisibility
        )
        #expect(stack.layers == [firstLayer, secondLayer])
        #expect(stack.positionEncodings == firstLayer.positionEncodings)
        #expect(stack.output == secondLayer.blockResults.map(\.secondLayerNormalization.output))

        let reselected = try stack.selecting(queryRow: 0)
        #expect(reselected.layers.map(\.attention.selectedQueryRow) == [0, 0])
        #expect(reselected.output == stack.output)
        #expect(reselected.layers.map(\.blockResults) == stack.layers.map(\.blockResults))
        for (index, result) in reselected.layers.enumerated() {
            let independent = try TransformerEncoderSequence.evaluate(
                tokenVectors: index == 0 ? vectors : stack.layers[index - 1].blockResults.map(\.secondLayerNormalization.output),
                heads: layer.heads,
                outputWeights: layer.attentionOutputWeights,
                tokenLabels: labels,
                selectedQueryRow: 0,
                usesSinusoidalPositionEncoding: index == 0,
                usesCausalVisibility: usesCausalVisibility,
                configuration: layer.block
            )
            #expect(result.attention.selectedQuery == independent.attention.selectedQuery)
        }
    }

    @Test func encoderStackRejectsEmptyDefinitionAndIdentifiesFailingLayer() throws {
        let block = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let validLayer = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: outputWeights,
            block: block
        )
        let invalidLayer = TransformerEncoderLayerConfiguration(
            heads: [],
            attentionOutputWeights: outputWeights,
            block: block
        )

        #expect(throws: TransformerEncoderStackError.emptyStack) {
            try TransformerEncoderStack.evaluate(
                tokenVectors: vectors,
                layers: [],
                tokenLabels: labels,
                selectedQueryRow: 0,
                usesSinusoidalPositionEncoding: false,
                usesCausalVisibility: false
            )
        }
        #expect(throws: TransformerEncoderStackError.layerFailed(
            index: 1,
            error: .attentionFailed(.tooFewHeads)
        )) {
            try TransformerEncoderStack.evaluate(
                tokenVectors: vectors,
                layers: [validLayer, invalidLayer],
                tokenLabels: labels,
                selectedQueryRow: 0,
                usesSinusoidalPositionEncoding: false,
                usesCausalVisibility: false
            )
        }
    }

    @Test func sequenceEncoderAppliesPositionAndBlockToEveryRow() throws {
        let configuration = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let sequence = try TransformerEncoderSequence.evaluate(
            tokenVectors: vectors,
            heads: heads,
            outputWeights: outputWeights,
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: true,
            usesCausalVisibility: true,
            configuration: configuration
        )

        let positioned = try SinusoidalPositionEncoding.evaluate(tokenVectors: vectors)
        #expect(sequence.positionEncodings == positioned.encodings)
        #expect(sequence.positionedTokenVectors == positioned.positionedTokenVectors)
        #expect(sequence.blockResults.count == vectors.count)
        for row in vectors.indices {
            let expected = try TransformerEncoderBlock.evaluate(
                residualInput: positioned.positionedTokenVectors[row],
                attentionOutput: sequence.attention.outputs[row],
                configuration: configuration
            )
            #expect(sequence.blockResults[row] == expected)
        }
        #expect(sequence.attention.selectedQuery.output == sequence.attention.outputs[1])
    }

    @Test func encoderStackEvaluatesPersistedStudyConfigurationAndRequiresItExplicitly() throws {
        let block = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let firstLayer = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: outputWeights,
            block: block
        )
        let secondLayer = TransformerEncoderLayerConfiguration(
            heads: Array(heads.reversed()).map { head in
                AttentionHeadWeights(query: head.key, key: head.query, value: head.value)
            },
            attentionOutputWeights: outputWeights,
            block: block
        )
        let study = try ProjectedAttentionStudy(
            tokenVectors: vectors,
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0], [0, 1]],
            valueWeights: [[1, 0], [0, 1]],
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: true,
            usesCausalVisibility: true,
            encoderStackConfiguration: [firstLayer, secondLayer]
        )

        let fromStudy = try TransformerEncoderStack.evaluate(study: study)
        let directly = try TransformerEncoderStack.evaluate(
            tokenVectors: study.tokenVectors,
            layers: [firstLayer, secondLayer],
            tokenLabels: study.tokenLabels,
            selectedQueryRow: study.selectedQueryRow,
            usesSinusoidalPositionEncoding: study.usesSinusoidalPositionEncoding,
            usesCausalVisibility: study.usesCausalVisibility
        )
        #expect(fromStudy == directly)

        let studyWithoutStack = try ProjectedAttentionStudy(
            tokenVectors: vectors,
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0], [0, 1]],
            valueWeights: [[1, 0], [0, 1]],
            tokenLabels: labels,
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: true,
            usesCausalVisibility: true
        )
        #expect(throws: TransformerEncoderStackError.missingConfiguration) {
            try TransformerEncoderStack.evaluate(study: studyWithoutStack)
        }
    }

    @Test func encoderStackMapsTaskCancellationToItsOwnError() async throws {
        let block = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let layer = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: outputWeights,
            block: block
        )
        let study = try ProjectedAttentionStudy(
            tokenVectors: vectors,
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0], [0, 1]],
            valueWeights: [[1, 0], [0, 1]],
            tokenLabels: labels,
            selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false,
            usesCausalVisibility: false,
            encoderStackConfiguration: [layer]
        )

        let task = Task {
            withUnsafeCurrentTask { currentTask in currentTask?.cancel() }
            return try TransformerEncoderStack.evaluate(study: study)
        }
        await #expect(throws: TransformerEncoderStackError.cancelled) {
            try await task.value
        }
    }

    @Test func attentionProjectionAndPositionEncodingPropagateTaskCancellation() async throws {
        let projectionTask = Task {
            withUnsafeCurrentTask { currentTask in currentTask?.cancel() }
            _ = try AttentionProjection.evaluate(
                tokenVectors: vectors,
                queryWeights: [[1, 0], [0, 1]],
                keyWeights: [[1, 0], [0, 1]],
                valueWeights: [[1, 0], [0, 1]]
            )
        }
        await #expect(throws: CancellationError.self) { try await projectionTask.value }

        let positionEncodingTask = Task {
            withUnsafeCurrentTask { currentTask in currentTask?.cancel() }
            _ = try SinusoidalPositionEncoding.evaluate(tokenVectors: vectors)
        }
        await #expect(throws: CancellationError.self) { try await positionEncodingTask.value }

        let blockConfiguration = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let blockTask = Task {
            withUnsafeCurrentTask { currentTask in currentTask?.cancel() }
            return try TransformerEncoderBlock.evaluate(
                residualInput: [1, 2],
                attentionOutput: [0, 0],
                configuration: blockConfiguration
            )
        }
        await #expect(throws: CancellationError.self) { try await blockTask.value }
    }

    @Test func postNormBlockMatchesHandComputedIntermediateValues() throws {
        let configuration = TransformerEncoderBlockConfiguration(
            firstNormalizationScale: [1, 1],
            firstNormalizationBias: [0, 0],
            feedForwardInputWeights: [[1, 0], [0, 1]],
            feedForwardHiddenBias: [0, 0],
            feedForwardOutputWeights: [[1, 0], [0, 1]],
            feedForwardOutputBias: [0, 0],
            secondNormalizationScale: [2, 0.5],
            secondNormalizationBias: [1, -1],
            normalizationEpsilon: 1
        )

        let result = try TransformerEncoderBlock.evaluate(
            residualInput: [1, 3],
            attentionOutput: [1, 1],
            configuration: configuration
        )

        let inverseSquareRootTwo = 1 / sqrt(2.0)
        let expectedNormalized = 3 / sqrt(17.0)
        #expect(result.attentionResidual == [2, 4])
        #expect(abs(result.firstLayerNormalization.mean - 3) < 1e-12)
        #expect(abs(result.firstLayerNormalization.variance - 1) < 1e-12)
        #expect(abs(result.firstLayerNormalization.normalized[0] + inverseSquareRootTwo) < 1e-12)
        #expect(abs(result.firstLayerNormalization.normalized[1] - inverseSquareRootTwo) < 1e-12)
        #expect(result.feedForwardPreActivation == [-inverseSquareRootTwo, inverseSquareRootTwo])
        #expect(result.feedForwardActivation == [0, inverseSquareRootTwo])
        #expect(result.feedForwardOutput == [0, inverseSquareRootTwo])
        #expect(abs(result.feedForwardResidual[0] + inverseSquareRootTwo) < 1e-12)
        #expect(abs(result.feedForwardResidual[1] - 2 * inverseSquareRootTwo) < 1e-12)
        #expect(abs(result.secondLayerNormalization.mean - inverseSquareRootTwo / 2) < 1e-12)
        #expect(abs(result.secondLayerNormalization.variance - 1.125) < 1e-12)
        #expect(abs(result.secondLayerNormalization.normalized[0] + expectedNormalized) < 1e-12)
        #expect(abs(result.secondLayerNormalization.normalized[1] - expectedNormalized) < 1e-12)
        #expect(abs(result.secondLayerNormalization.output[0] - (1 - 2 * expectedNormalized)) < 1e-12)
        #expect(abs(result.secondLayerNormalization.output[1] - (0.5 * expectedNormalized - 1)) < 1e-12)
    }

    @Test func geluUsesExactGaussianCDFAndPreservesNegativeHiddenValues() throws {
        let epsilon = 1e-5
        let scale = sqrt(1 + epsilon)
        let configuration = TransformerEncoderBlockConfiguration(
            firstNormalizationScale: [scale, scale],
            firstNormalizationBias: [0, 0],
            feedForwardInputWeights: [[1, 0], [0, 1]],
            feedForwardHiddenBias: [0, 0],
            feedForwardOutputWeights: [[1, 0], [0, 1]],
            feedForwardOutputBias: [0, 0],
            secondNormalizationScale: [1, 1],
            secondNormalizationBias: [0, 0],
            normalizationEpsilon: epsilon,
            feedForwardActivation: .gelu
        )

        let result = try TransformerEncoderBlock.evaluate(
            residualInput: [1, 3],
            attentionOutput: [1, 1],
            configuration: configuration
        )

        #expect(result.feedForwardPreActivation == [-1, 1])
        #expect(abs(result.feedForwardActivation[0] - -0.15865525393145707) < 1e-12)
        #expect(abs(result.feedForwardActivation[1] - 0.8413447460685429) < 1e-12)
        #expect(result.feedForwardOutput == result.feedForwardActivation)
    }

    @Test func encoderActivationConfigurationRoundTripsAndLegacyPayloadDefaultsToRelu() throws {
        let configuration = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let encoded = try JSONEncoder().encode(configuration)
        let decoded = try JSONDecoder().decode(TransformerEncoderBlockConfiguration.self, from: encoded)
        #expect(decoded == configuration)

        var legacyPayload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyPayload.removeValue(forKey: "feedForwardActivation")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyPayload)
        let legacyDecoded = try JSONDecoder().decode(TransformerEncoderBlockConfiguration.self, from: legacyData)
        #expect(legacyDecoded.feedForwardActivation == .relu)
    }

    @Test(arguments: [1, 3])
    func identityConfigurationIsDeterministicAndValidAtSmallAndOddWidths(width: Int) throws {
        let configuration = try TransformerEncoderBlockConfiguration.identity(inputWidth: width)
        let input = Array(1 ... width).map(Double.init)
        let attention = Array(repeating: 0.25, count: width)

        let first = try TransformerEncoderBlock.evaluate(
            residualInput: input,
            attentionOutput: attention,
            configuration: configuration
        )
        let second = try TransformerEncoderBlock.evaluate(
            residualInput: input,
            attentionOutput: attention,
            configuration: configuration
        )

        #expect(first == second)
        #expect(first.secondLayerNormalization.output.count == width)
        #expect(first.secondLayerNormalization.output.allSatisfy { $0.isFinite })
        let encoded = try JSONEncoder().encode(configuration)
        #expect(try JSONDecoder().decode(TransformerEncoderBlockConfiguration.self, from: encoded) == configuration)
    }

    @Test func rejectsShapeErrorsInvalidEpsilonAndNonFiniteIntermediates() throws {
        let valid = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)

        #expect(throws: TransformerEncoderBlockError.attentionOutputWidthMismatch(expected: 2, actual: 1)) {
            try TransformerEncoderBlock.evaluate(
                residualInput: [1, 2], attentionOutput: [1], configuration: valid
            )
        }

        let invalidEpsilon = TransformerEncoderBlockConfiguration(
            firstNormalizationScale: [1, 1], firstNormalizationBias: [0, 0],
            feedForwardInputWeights: [[1, 0], [0, 1]], feedForwardHiddenBias: [0, 0],
            feedForwardOutputWeights: [[1, 0], [0, 1]], feedForwardOutputBias: [0, 0],
            secondNormalizationScale: [1, 1], secondNormalizationBias: [0, 0], normalizationEpsilon: 0
        )
        #expect(throws: TransformerEncoderBlockError.invalidConfiguration) {
            try TransformerEncoderBlock.evaluate(
                residualInput: [1, 2], attentionOutput: [0, 0], configuration: invalidEpsilon
            )
        }

        #expect(throws: TransformerEncoderBlockError.nonFiniteIntermediate(stage: .firstLayerNormalization)) {
            try TransformerEncoderBlock.evaluate(
                residualInput: [1e308, -1e308], attentionOutput: [0, 0], configuration: valid
            )
        }
    }

    @Test func projectedStudyRejectsEncoderBlockWhenAttentionOutputCannotMeetResidualWidth() throws {
        let head = AttentionHeadWeights(
            query: [[1], [0]],
            key: [[1], [0]],
            value: [[1], [0]]
        )
        let multiHead = MultiHeadAttentionConfiguration(
            heads: [head, head],
            outputWeights: [[1], [1]],
            selectedHeadIndex: 0
        )
        let encoderConfiguration = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)

        #expect(throws: ScaledDotProductAttentionError.invalidStudyConfiguration) {
            try ProjectedAttentionStudy(
                tokenVectors: [[1, 0], [0, 1]],
                queryWeights: [[1, 0], [0, 1]],
                keyWeights: [[1, 0], [0, 1]],
                valueWeights: [[1, 0], [0, 1]],
                tokenLabels: ["A", "B"],
                selectedQueryRow: 0,
                usesSinusoidalPositionEncoding: false,
                usesCausalVisibility: false,
                multiHeadConfiguration: multiHead,
                encoderBlockConfiguration: encoderConfiguration
            )
        }
    }
}
