import Foundation
import Metal

public enum NeuralBinaryNetworkTrainingProfile: String, Codable, Equatable, Sendable {
    case highPrecisionCPUFloat64
    case singlePrecisionGPUFloat32
}

public struct NeuralBinaryNetworkGPUResourceObservation: Equatable, Sendable {
    public let deviceIdentifier: String
    public let currentAllocatedSize: UInt64
    public let recommendedMaxWorkingSetSize: UInt64

    public init(deviceIdentifier: String, currentAllocatedSize: UInt64, recommendedMaxWorkingSetSize: UInt64) {
        self.deviceIdentifier = deviceIdentifier
        self.currentAllocatedSize = currentAllocatedSize
        self.recommendedMaxWorkingSetSize = recommendedMaxWorkingSetSize
    }

    /// This is an advisory pause signal, not a claim about available VRAM or a safe capacity limit.
    public var shouldRequestSafePause: Bool {
        recommendedMaxWorkingSetSize > 0 && currentAllocatedSize >= recommendedMaxWorkingSetSize
    }
}

public enum NeuralBinaryNetworkTrainingCheckpointRecord: Codable, Equatable, Sendable {
    case cpuFloat64(NeuralBinaryNetworkTrainingCheckpoint)
    case gpuFloat32(NeuralBinaryNetworkFloat32Checkpoint)

    public var trainingData: NeuralBinaryNetworkData {
        switch self { case let .cpuFloat64(value): value.trainingData; case let .gpuFloat32(value): value.trainingData }
    }

    public var configuration: NeuralBinaryNetworkConfiguration {
        switch self { case let .cpuFloat64(value): value.configuration; case let .gpuFloat32(value): value.configuration }
    }

    public var completedEpochs: Int {
        switch self { case let .cpuFloat64(value): value.completedEpochs; case let .gpuFloat32(value): value.completedEpochs }
    }

    public var finalTrainingLoss: Double {
        switch self { case let .cpuFloat64(value): value.finalTrainingLoss; case let .gpuFloat32(value): Double(value.finalTrainingLoss) }
    }

    private enum CodingKeys: String, CodingKey { case kind, payload }

    public init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: CodingKeys.self), let kind = try? c.decode(String.self, forKey: .kind) {
            switch kind {
            case "cpuFloat64":
                self = .cpuFloat64(try NeuralBinaryNetworkTrainingCheckpoint(
                    from: c.superDecoder(forKey: .payload), requiringExplicitSchema: true
                ))
            case "gpuFloat32": self = .gpuFloat32(try c.decode(NeuralBinaryNetworkFloat32Checkpoint.self, forKey: .payload))
            default: throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "Unknown neural-network checkpoint kind.")
            }
        } else {
            // The original checkpoint partition encoded the Float64 value directly without an envelope.
            self = .cpuFloat64(try NeuralBinaryNetworkTrainingCheckpoint(from: decoder))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .cpuFloat64(value):
            try c.encode("cpuFloat64", forKey: .kind)
            try c.encode(value, forKey: .payload)
        case let .gpuFloat32(value):
            try c.encode("gpuFloat32", forKey: .kind)
            try c.encode(value, forKey: .payload)
        }
    }
}

public struct NeuralBinaryNetworkFloat32Checkpoint: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let execution: NeuralBinaryNetworkExecutionDescriptor
    public let optimizer: NeuralBinaryNetworkOptimizerCheckpoint
    public let trainingData: NeuralBinaryNetworkData
    public let configuration: NeuralBinaryNetworkConfiguration
    public let featureMagnitudes: [Float]
    public let featureMeansInMagnitudeUnits: [Float]
    public let featureScalesInMagnitudeUnits: [Float]
    public let inputWeights: [[Float]]
    public let hiddenBiases: [Float]
    public let outputWeights: [Float]
    public let outputBias: Float
    public let epochIndex: Int
    public let shuffledRowOrder: [Int]
    public let nextBatchOffset: Int
    public let randomGeneratorState: UInt64
    public let completedEpochs: Int
    public let finalTrainingLoss: Float

    init(
        execution: NeuralBinaryNetworkExecutionDescriptor, optimizer: NeuralBinaryNetworkOptimizerCheckpoint,
        trainingData: NeuralBinaryNetworkData, configuration: NeuralBinaryNetworkConfiguration,
        featureMagnitudes: [Float], featureMeansInMagnitudeUnits: [Float], featureScalesInMagnitudeUnits: [Float],
        inputWeights: [[Float]], hiddenBiases: [Float], outputWeights: [Float], outputBias: Float,
        epochIndex: Int, shuffledRowOrder: [Int], nextBatchOffset: Int, randomGeneratorState: UInt64,
        completedEpochs: Int, finalTrainingLoss: Float
    ) throws {
        guard execution.backend == .mpsGraphGPU, execution.numericType == .float32,
              execution.implementationVersion == NeuralBinaryNetworkMPSGraph.implementationVersion,
              execution.modelAlgorithmVersion == NeuralBinaryNetworkTrainer.algorithmVersion,
              execution.optimizerVersion == "DataAnalysis.NeuralBinaryNetwork.StatelessMiniBatchSGD.Float32.v1",
              execution.deviceIdentifier != nil,
              optimizer.implementationVersion == execution.optimizerVersion,
              optimizer.completedUpdates == Self.expectedUpdates(epochIndex: epochIndex, offset: nextBatchOffset,
                                                                  rowCount: shuffledRowOrder.count, batchSize: configuration.batchSize),
              epochIndex >= 0, epochIndex < configuration.epochCount,
              nextBatchOffset >= 0, nextBatchOffset <= shuffledRowOrder.count,
              nextBatchOffset == shuffledRowOrder.count || nextBatchOffset.isMultiple(of: configuration.batchSize),
              shuffledRowOrder.count == trainingData.featureRows.count,
              Set(shuffledRowOrder) == Set(trainingData.featureRows.indices), completedEpochs == epochIndex,
              featureMagnitudes.count == trainingData.featureNames.count,
              featureMeansInMagnitudeUnits.count == trainingData.featureNames.count,
              featureScalesInMagnitudeUnits.count == trainingData.featureNames.count,
              inputWeights.count == configuration.hiddenUnitCount,
              inputWeights.allSatisfy({ $0.count == trainingData.featureNames.count }),
              hiddenBiases.count == configuration.hiddenUnitCount,
              outputWeights.count == configuration.hiddenUnitCount,
              (featureMagnitudes + featureMeansInMagnitudeUnits + featureScalesInMagnitudeUnits
                + inputWeights.flatMap { $0 } + hiddenBiases + outputWeights + [outputBias, finalTrainingLoss]).allSatisfy(\.isFinite),
              featureMagnitudes.allSatisfy({ $0 > 0 }), featureScalesInMagnitudeUnits.allSatisfy({ $0 > 0 }),
              finalTrainingLoss >= 0 else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        schemaVersion = 1
        self.execution = execution
        self.optimizer = optimizer
        self.trainingData = trainingData
        self.configuration = configuration
        self.featureMagnitudes = featureMagnitudes
        self.featureMeansInMagnitudeUnits = featureMeansInMagnitudeUnits
        self.featureScalesInMagnitudeUnits = featureScalesInMagnitudeUnits
        self.inputWeights = inputWeights
        self.hiddenBiases = hiddenBiases
        self.outputWeights = outputWeights
        self.outputBias = outputBias
        self.epochIndex = epochIndex
        self.shuffledRowOrder = shuffledRowOrder
        self.nextBatchOffset = nextBatchOffset
        self.randomGeneratorState = randomGeneratorState
        self.completedEpochs = completedEpochs
        self.finalTrainingLoss = finalTrainingLoss
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, execution, optimizer, trainingData, configuration, featureMagnitudes,
             featureMeansInMagnitudeUnits, featureScalesInMagnitudeUnits, inputWeights, hiddenBiases,
             outputWeights, outputBias, epochIndex, shuffledRowOrder, nextBatchOffset,
             randomGeneratorState, completedEpochs, finalTrainingLoss
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        do {
            guard try c.decode(Int.self, forKey: .schemaVersion) == 1 else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            try self.init(
                execution: c.decode(NeuralBinaryNetworkExecutionDescriptor.self, forKey: .execution),
                optimizer: c.decode(NeuralBinaryNetworkOptimizerCheckpoint.self, forKey: .optimizer),
                trainingData: c.decode(NeuralBinaryNetworkData.self, forKey: .trainingData),
                configuration: c.decode(NeuralBinaryNetworkConfiguration.self, forKey: .configuration),
                featureMagnitudes: c.decode([Float].self, forKey: .featureMagnitudes),
                featureMeansInMagnitudeUnits: c.decode([Float].self, forKey: .featureMeansInMagnitudeUnits),
                featureScalesInMagnitudeUnits: c.decode([Float].self, forKey: .featureScalesInMagnitudeUnits),
                inputWeights: c.decode([[Float]].self, forKey: .inputWeights),
                hiddenBiases: c.decode([Float].self, forKey: .hiddenBiases),
                outputWeights: c.decode([Float].self, forKey: .outputWeights),
                outputBias: c.decode(Float.self, forKey: .outputBias),
                epochIndex: c.decode(Int.self, forKey: .epochIndex),
                shuffledRowOrder: c.decode([Int].self, forKey: .shuffledRowOrder),
                nextBatchOffset: c.decode(Int.self, forKey: .nextBatchOffset),
                randomGeneratorState: c.decode(UInt64.self, forKey: .randomGeneratorState),
                completedEpochs: c.decode(Int.self, forKey: .completedEpochs),
                finalTrainingLoss: c.decode(Float.self, forKey: .finalTrainingLoss)
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .schemaVersion, in: c, debugDescription: "Invalid Float32 training checkpoint.")
        }
    }

    private static func expectedUpdates(epochIndex: Int, offset: Int, rowCount: Int, batchSize: Int) -> Int {
        let batchesPerEpoch = rowCount / batchSize + (rowCount.isMultiple(of: batchSize) ? 0 : 1)
        let currentBatches = offset / batchSize + (offset.isMultiple(of: batchSize) ? 0 : 1)
        let (before, overflow) = epochIndex.multipliedReportingOverflow(by: batchesPerEpoch)
        let (total, additionOverflow) = before.addingReportingOverflow(currentBatches)
        return overflow || additionOverflow ? -1 : total
    }
}

public struct NeuralBinaryNetworkFloat32Model: Codable, Equatable, Sendable {
    public let execution: NeuralBinaryNetworkExecutionDescriptor
    public let featureColumnIDs: [ColumnID]
    public let featureNames: [String]
    public let targetColumnID: ColumnID
    public let negativeLabel: String
    public let positiveLabel: String
    public let hiddenUnitCount: Int
    public let seed: UInt64
    public let featureMagnitudes: [Float]
    public let featureMeansInMagnitudeUnits: [Float]
    public let featureScalesInMagnitudeUnits: [Float]
    public let inputWeights: [[Float]]
    public let hiddenBiases: [Float]
    public let outputWeights: [Float]
    public let outputBias: Float
    public let completedEpochs: Int
    public let finalTrainingLoss: Float

    private enum CodingKeys: String, CodingKey {
        case execution, featureColumnIDs, featureNames, targetColumnID, negativeLabel, positiveLabel,
             hiddenUnitCount, seed, featureMagnitudes, featureMeansInMagnitudeUnits,
             featureScalesInMagnitudeUnits, inputWeights, hiddenBiases, outputWeights,
             outputBias, completedEpochs, finalTrainingLoss
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let execution = try c.decode(NeuralBinaryNetworkExecutionDescriptor.self, forKey: .execution)
        let featureIDs = try c.decode([ColumnID].self, forKey: .featureColumnIDs)
        let names = try c.decode([String].self, forKey: .featureNames)
        let targetID = try c.decode(ColumnID.self, forKey: .targetColumnID)
        let negative = try c.decode(String.self, forKey: .negativeLabel)
        let positive = try c.decode(String.self, forKey: .positiveLabel)
        let hiddenCount = try c.decode(Int.self, forKey: .hiddenUnitCount)
        let magnitudes = try c.decode([Float].self, forKey: .featureMagnitudes)
        let means = try c.decode([Float].self, forKey: .featureMeansInMagnitudeUnits)
        let scales = try c.decode([Float].self, forKey: .featureScalesInMagnitudeUnits)
        let weights = try c.decode([[Float]].self, forKey: .inputWeights)
        let biases = try c.decode([Float].self, forKey: .hiddenBiases)
        let outputWeights = try c.decode([Float].self, forKey: .outputWeights)
        let outputBias = try c.decode(Float.self, forKey: .outputBias)
        let epochs = try c.decode(Int.self, forKey: .completedEpochs)
        let loss = try c.decode(Float.self, forKey: .finalTrainingLoss)
        guard execution.backend == .mpsGraphGPU, execution.numericType == .float32,
              execution.implementationVersion == NeuralBinaryNetworkMPSGraph.implementationVersion,
              execution.modelAlgorithmVersion == NeuralBinaryNetworkTrainer.algorithmVersion,
              execution.deviceIdentifier != nil,
              hiddenCount > 0, epochs > 0, !featureIDs.isEmpty, featureIDs.count == names.count,
              Set(featureIDs).count == featureIDs.count,
              magnitudes.count == names.count, means.count == names.count, scales.count == names.count,
              weights.count == hiddenCount, weights.allSatisfy({ $0.count == names.count }),
              biases.count == hiddenCount, outputWeights.count == hiddenCount,
              !negative.isEmpty, !positive.isEmpty, negative != positive,
              (magnitudes + means + scales + weights.flatMap { $0 } + biases + outputWeights + [outputBias, loss]).allSatisfy(\.isFinite),
              magnitudes.allSatisfy({ $0 > 0 }), scales.allSatisfy({ $0 > 0 }), loss >= 0 else {
            throw DecodingError.dataCorruptedError(forKey: .inputWeights, in: c, debugDescription: "Invalid Float32 neural-network model.")
        }
        self.execution = execution
        self.featureColumnIDs = featureIDs
        featureNames = names
        targetColumnID = targetID
        negativeLabel = negative
        positiveLabel = positive
        hiddenUnitCount = hiddenCount
        seed = try c.decode(UInt64.self, forKey: .seed)
        featureMagnitudes = magnitudes
        featureMeansInMagnitudeUnits = means
        featureScalesInMagnitudeUnits = scales
        inputWeights = weights
        hiddenBiases = biases
        self.outputWeights = outputWeights
        self.outputBias = outputBias
        completedEpochs = epochs
        finalTrainingLoss = loss
    }

    fileprivate init(checkpoint: NeuralBinaryNetworkFloat32Checkpoint) {
        execution = checkpoint.execution
        featureColumnIDs = checkpoint.trainingData.featureColumnIDs
        featureNames = checkpoint.trainingData.featureNames
        targetColumnID = checkpoint.trainingData.targetColumnID
        negativeLabel = checkpoint.trainingData.negativeLabel
        positiveLabel = checkpoint.trainingData.positiveLabel
        hiddenUnitCount = checkpoint.configuration.hiddenUnitCount
        seed = checkpoint.configuration.seed
        featureMagnitudes = checkpoint.featureMagnitudes
        featureMeansInMagnitudeUnits = checkpoint.featureMeansInMagnitudeUnits
        featureScalesInMagnitudeUnits = checkpoint.featureScalesInMagnitudeUnits
        inputWeights = checkpoint.inputWeights
        hiddenBiases = checkpoint.hiddenBiases
        outputWeights = checkpoint.outputWeights
        outputBias = checkpoint.outputBias
        completedEpochs = checkpoint.configuration.epochCount
        finalTrainingLoss = checkpoint.finalTrainingLoss
    }

    fileprivate init(
        execution: NeuralBinaryNetworkExecutionDescriptor, data: NeuralBinaryNetworkData,
        configuration: NeuralBinaryNetworkConfiguration, featureMagnitudes: [Float],
        featureMeansInMagnitudeUnits: [Float], featureScalesInMagnitudeUnits: [Float],
        inputWeights: [[Float]], hiddenBiases: [Float], outputWeights: [Float], outputBias: Float,
        finalTrainingLoss: Float
    ) {
        self.execution = execution
        featureColumnIDs = data.featureColumnIDs
        featureNames = data.featureNames
        targetColumnID = data.targetColumnID
        negativeLabel = data.negativeLabel
        positiveLabel = data.positiveLabel
        hiddenUnitCount = configuration.hiddenUnitCount
        seed = configuration.seed
        self.featureMagnitudes = featureMagnitudes
        self.featureMeansInMagnitudeUnits = featureMeansInMagnitudeUnits
        self.featureScalesInMagnitudeUnits = featureScalesInMagnitudeUnits
        self.inputWeights = inputWeights
        self.hiddenBiases = hiddenBiases
        self.outputWeights = outputWeights
        self.outputBias = outputBias
        completedEpochs = configuration.epochCount
        self.finalTrainingLoss = finalTrainingLoss
    }

    public func probability(positiveFor features: [Double]) throws -> Double {
        let logit = try logit(positiveFor: features)
        let probability: Float
        if logit >= 0 { probability = 1 / (1 + exp(-logit)) }
        else { let value = exp(logit); probability = value / (1 + value) }
        return Double(probability)
    }

    func logit(positiveFor features: [Double]) throws -> Float {
        guard features.count == featureNames.count else { throw NeuralBinaryNetworkError.inconsistentSnapshot }
        let normalized = try features.indices.map { index -> Float in
            let input = Float(features[index])
            guard features[index].isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            guard input.isFinite, features[index] == 0 || input != 0 else {
                throw NeuralBinaryNetworkError.float32FeatureOutOfRange(featureColumnIDs[index])
            }
            let result = ((input / featureMagnitudes[index]) - featureMeansInMagnitudeUnits[index]) / featureScalesInMagnitudeUnits[index]
            guard result.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            return result
        }
        var hidden = Array(repeating: Float.zero, count: hiddenUnitCount)
        for unit in 0 ..< hiddenUnitCount {
            var activation = hiddenBiases[unit]
            for index in normalized.indices { activation += inputWeights[unit][index] * normalized[index] }
            hidden[unit] = tanh(activation)
        }
        var logit = outputBias
        for unit in hidden.indices { logit += outputWeights[unit] * hidden[unit] }
        guard logit.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
        return logit
    }
}

public enum NeuralBinaryNetworkFloat32TrainingOutcome: Sendable {
    case completed(NeuralBinaryNetworkFloat32Model)
    case paused(NeuralBinaryNetworkFloat32Checkpoint)
}

public enum NeuralBinaryNetworkMPSGraphTrainer {
    public static func run(
        _ data: NeuralBinaryNetworkData, configuration: NeuralBinaryNetworkConfiguration,
        on device: any MTLDevice, restoringFrom checkpoint: NeuralBinaryNetworkFloat32Checkpoint? = nil,
        onProgress: @escaping @Sendable (NeuralBinaryNetworkProgress) async -> Void = { _ in },
        onCheckpoint: (@Sendable (NeuralBinaryNetworkFloat32Checkpoint) async -> NeuralBinaryNetworkTrainingDirective)? = nil,
        onGPUResourceObservation: (@Sendable (NeuralBinaryNetworkGPUResourceObservation) async -> Void)? = nil
    ) async throws -> NeuralBinaryNetworkFloat32TrainingOutcome {
        guard let queue = device.makeCommandQueue() else { throw NeuralBinaryNetworkError.gpuDeviceUnavailable }
        _ = queue // Probe that the requested Metal device can execute work before training starts.
        let execution = NeuralBinaryNetworkExecutionDescriptor.mpsGraphGPUFloat32(deviceRegistryID: device.registryID)
        let inputCount = data.featureNames.count
        let hiddenCount = configuration.hiddenUnitCount
        _ = try NeuralBinaryNetworkMemoryEstimate.estimate(
            featureCount: inputCount, rowCount: data.featureRows.count,
            hiddenUnitCount: hiddenCount, batchSize: min(configuration.batchSize, data.featureRows.count)
        )

        let magnitudes: [Float]
        let means: [Float]
        let scales: [Float]
        var standardized: [[Float]]
        var inputWeights: [[Float]]
        var hiddenBiases: [Float]
        var outputWeights: [Float]
        var outputBias: Float
        var generator: SplitMix64
        var epoch = 0
        var order = [Int]()
        var nextOffset = 0
        var completedUpdates = 0
        var finalLoss: Float = 0

        if let checkpoint {
            guard checkpoint.execution == execution, checkpoint.trainingData == data,
                  checkpoint.configuration == configuration else { throw NeuralBinaryNetworkError.incompatibleExecutionProfile }
            magnitudes = checkpoint.featureMagnitudes
            means = checkpoint.featureMeansInMagnitudeUnits
            scales = checkpoint.featureScalesInMagnitudeUnits
            standardized = try Self.standardize(data.featureRows, magnitudes: magnitudes, means: means, scales: scales)
            inputWeights = checkpoint.inputWeights
            hiddenBiases = checkpoint.hiddenBiases
            outputWeights = checkpoint.outputWeights
            outputBias = checkpoint.outputBias
            generator = SplitMix64(state: checkpoint.randomGeneratorState)
            epoch = checkpoint.epochIndex
            order = checkpoint.shuffledRowOrder
            nextOffset = checkpoint.nextBatchOffset
            completedUpdates = checkpoint.optimizer.completedUpdates
            finalLoss = checkpoint.finalTrainingLoss
        } else {
            let prepared = try Self.prepare(data.featureRows, featureColumnIDs: data.featureColumnIDs)
            magnitudes = prepared.magnitudes
            means = prepared.means
            scales = prepared.scales
            standardized = prepared.rows
            generator = SplitMix64(seed: configuration.seed)
            let limit = Float(sqrt(6.0 / Double(inputCount + hiddenCount)))
            guard limit.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            func randomWeight(_ rng: inout SplitMix64) -> Float {
                let unit = Double(rng.next() >> 11) / 9_007_199_254_740_992.0
                return Float((2 * unit - 1) * Double(limit))
            }
            inputWeights = Array(repeating: Array(repeating: 0, count: inputCount), count: hiddenCount)
            for unit in 0 ..< hiddenCount {
                for feature in 0 ..< inputCount { inputWeights[unit][feature] = randomWeight(&generator) }
            }
            hiddenBiases = Array(repeating: 0, count: hiddenCount)
            outputWeights = (0 ..< hiddenCount).map { _ in randomWeight(&generator) }
            outputBias = 0
        }

        while epoch < configuration.epochCount {
            try Task.checkCancellation()
            if order.isEmpty {
                order = Array(standardized.indices)
                order.shuffle(using: &generator)
                nextOffset = 0
            }
            while nextOffset < order.count {
                try Task.checkCancellation()
                let end = nextOffset + min(configuration.batchSize, order.count - nextOffset)
                let batchIndices = Array(order[nextOffset ..< end])
                let batchRows = batchIndices.map { standardized[$0] }
                let batchLabels = batchIndices.map { data.labels[$0] == data.positiveLabel ? Float(1) : Float(0) }
                let update = try NeuralBinaryNetworkMPSGraph.updateMiniBatch(
                    featureRows: batchRows, labels: batchLabels, inputWeights: inputWeights,
                    hiddenBiases: hiddenBiases, outputWeights: outputWeights, outputBias: outputBias,
                    learningRate: Float(configuration.learningRate), on: device
                )
                try Task.checkCancellation()
                inputWeights = update.inputWeights
                hiddenBiases = update.hiddenBiases
                outputWeights = update.outputWeights
                outputBias = update.outputBias
                nextOffset = end
                completedUpdates += 1
                if let onGPUResourceObservation {
                    await onGPUResourceObservation(NeuralBinaryNetworkGPUResourceObservation(
                        deviceIdentifier: String(device.registryID),
                        currentAllocatedSize: UInt64(max(0, device.currentAllocatedSize)),
                        recommendedMaxWorkingSetSize: device.recommendedMaxWorkingSetSize
                    ))
                }
                if let onCheckpoint {
                    let snapshot = try NeuralBinaryNetworkFloat32Checkpoint(
                        execution: execution,
                        optimizer: NeuralBinaryNetworkOptimizerCheckpoint(implementationVersion: execution.optimizerVersion,
                                                                          completedUpdates: completedUpdates),
                        trainingData: data, configuration: configuration,
                        featureMagnitudes: magnitudes, featureMeansInMagnitudeUnits: means, featureScalesInMagnitudeUnits: scales,
                        inputWeights: inputWeights, hiddenBiases: hiddenBiases, outputWeights: outputWeights, outputBias: outputBias,
                        epochIndex: epoch, shuffledRowOrder: order, nextBatchOffset: nextOffset,
                        randomGeneratorState: generator.stateValue, completedEpochs: epoch, finalTrainingLoss: finalLoss
                    )
                    if await onCheckpoint(snapshot) == .pause { return .paused(snapshot) }
                }
            }

            var lossTotal: Float = 0
            for start in stride(from: 0, to: standardized.count, by: configuration.batchSize) {
                let end = min(start + configuration.batchSize, standardized.count)
                let update = try NeuralBinaryNetworkMPSGraph.updateMiniBatch(
                    featureRows: Array(standardized[start ..< end]),
                    labels: (start ..< end).map { data.labels[$0] == data.positiveLabel ? Float(1) : Float(0) },
                    inputWeights: inputWeights, hiddenBiases: hiddenBiases, outputWeights: outputWeights,
                    outputBias: outputBias, learningRate: 0, on: device
                )
                lossTotal += update.meanLoss * Float(end - start)
            }
            finalLoss = lossTotal / Float(standardized.count)
            guard finalLoss.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            await onProgress(NeuralBinaryNetworkProgress(completedEpochs: epoch + 1,
                                                        epochCount: configuration.epochCount,
                                                        meanTrainingLoss: Double(finalLoss)))
            epoch += 1
            order = []
            nextOffset = 0
        }

        return .completed(NeuralBinaryNetworkFloat32Model(
            execution: execution, data: data, configuration: configuration,
            featureMagnitudes: magnitudes, featureMeansInMagnitudeUnits: means, featureScalesInMagnitudeUnits: scales,
            inputWeights: inputWeights, hiddenBiases: hiddenBiases, outputWeights: outputWeights,
            outputBias: outputBias, finalTrainingLoss: finalLoss
        ))
    }

    private static func prepare(
        _ rows: [[Double]], featureColumnIDs: [ColumnID]
    ) throws -> (magnitudes: [Float], means: [Float], scales: [Float], rows: [[Float]]) {
        guard let first = rows.first, !first.isEmpty else { throw NeuralBinaryNetworkError.emptyRows }
        guard featureColumnIDs.count == first.count else { throw NeuralBinaryNetworkError.inconsistentSnapshot }
        let converted = try rows.map { row -> [Float] in
            let values = row.map(Float.init)
            guard values.count == first.count else { throw NeuralBinaryNetworkError.inconsistentSnapshot }
            for index in row.indices where !values[index].isFinite || (row[index] != 0 && values[index] == 0) {
                throw NeuralBinaryNetworkError.float32FeatureOutOfRange(featureColumnIDs[index])
            }
            return values
        }
        var magnitudes = [Float]()
        var means = [Float]()
        var scales = [Float]()
        for feature in first.indices {
            let maxAbs = converted.reduce(Float.zero) { max($0, abs($1[feature])) }
            let magnitude = maxAbs == 0 ? Float(1) : maxAbs
            let mean = converted.reduce(Float.zero) { $0 + $1[feature] / magnitude } / Float(converted.count)
            let variance = converted.reduce(Float.zero) {
                let centered = ($1[feature] / magnitude) - mean
                return $0 + centered * centered
            } / Float(converted.count)
            let scale = sqrt(variance)
            guard magnitude.isFinite, mean.isFinite, scale.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            magnitudes.append(magnitude)
            means.append(mean)
            scales.append(scale == 0 ? 1 : scale)
        }
        return (magnitudes, means, scales, try standardize(converted, magnitudes: magnitudes, means: means, scales: scales))
    }

    private static func standardize(_ rows: [[Double]], magnitudes: [Float], means: [Float], scales: [Float]) throws -> [[Float]] {
        let converted = try rows.map { row -> [Float] in
            let values = row.map(Float.init)
            guard values.allSatisfy(\.isFinite) else { throw NeuralBinaryNetworkError.numericalFailure }
            return values
        }
        return try standardize(converted, magnitudes: magnitudes, means: means, scales: scales)
    }

    private static func standardize(_ rows: [[Float]], magnitudes: [Float], means: [Float], scales: [Float]) throws -> [[Float]] {
        let result = rows.map { row in
            row.indices.map { (row[$0] / magnitudes[$0] - means[$0]) / scales[$0] }
        }
        guard result.flatMap({ $0 }).allSatisfy(\.isFinite) else { throw NeuralBinaryNetworkError.numericalFailure }
        return result
    }
}
