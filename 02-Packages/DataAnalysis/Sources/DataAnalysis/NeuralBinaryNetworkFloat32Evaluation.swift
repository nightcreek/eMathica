import Foundation
import Metal

public extension NeuralBinaryNetworkEvaluator {
    static func evaluate(_ model: NeuralBinaryNetworkFloat32Model, on data: NeuralBinaryNetworkData) throws -> NeuralBinaryNetworkReport {
        guard model.featureColumnIDs == data.featureColumnIDs, model.targetColumnID == data.targetColumnID,
              model.negativeLabel == data.negativeLabel, model.positiveLabel == data.positiveLabel else {
            throw NeuralBinaryNetworkError.inconsistentSnapshot
        }
        var evaluations = [NeuralBinaryNetworkRowEvaluation]()
        var confusion = Array(repeating: Array(repeating: 0, count: 2), count: 2)
        var totalLoss = 0.0
        var correct = 0
        for index in data.featureRows.indices {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            let logit = try model.logit(positiveFor: data.featureRows[index])
            let probability: Float
            if logit >= 0 { probability = 1 / (1 + exp(-logit)) }
            else { let value = exp(logit); probability = value / (1 + value) }
            let actual = data.labels[index]
            let predicted = probability >= 0.5 ? model.positiveLabel : model.negativeLabel
            let actualIndex = actual == model.negativeLabel ? 0 : 1
            let predictedIndex = predicted == model.negativeLabel ? 0 : 1
            confusion[actualIndex][predictedIndex] += 1
            if actual == predicted { correct += 1 }
            let label: Float = actualIndex == 1 ? 1 : 0
            let loss = max(logit, 0) - logit * label + log1p(exp(-abs(logit)))
            guard loss.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            totalLoss += Double(loss)
            evaluations.append(NeuralBinaryNetworkRowEvaluation(
                rowID: data.rowIDs[index], actualLabel: actual,
                predictedLabel: predicted, positiveProbability: Double(probability)
            ))
        }
        return NeuralBinaryNetworkReport(
            rowEvaluations: evaluations, confusionCounts: confusion,
            accuracy: Double(correct) / Double(data.rowIDs.count),
            meanTestLoss: totalLoss / Double(data.rowIDs.count)
        )
    }
}

public struct NeuralBinaryNetworkFloat32ExperimentRecord: Codable, Equatable, Sendable {
    public let split: NeuralBinaryNetworkSplit
    public let configuration: NeuralBinaryNetworkConfiguration
    public let model: NeuralBinaryNetworkFloat32Model
    public let report: NeuralBinaryNetworkReport

    public init(
        split: NeuralBinaryNetworkSplit, configuration: NeuralBinaryNetworkConfiguration,
        model: NeuralBinaryNetworkFloat32Model, report: NeuralBinaryNetworkReport
    ) throws {
        guard split.seed == configuration.seed, split.testFraction == configuration.testFraction,
              model.seed == configuration.seed, model.hiddenUnitCount == configuration.hiddenUnitCount,
              model.completedEpochs == configuration.epochCount,
              model.featureColumnIDs == split.trainingData.featureColumnIDs,
              model.targetColumnID == split.trainingData.targetColumnID,
              model.negativeLabel == split.trainingData.negativeLabel,
              model.positiveLabel == split.trainingData.positiveLabel,
              Set(split.trainingData.rowIDs).isDisjoint(with: Set(split.testData.rowIDs)),
              try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData) == report else {
            throw NeuralBinaryNetworkError.inconsistentSnapshot
        }
        self.split = split
        self.configuration = configuration
        self.model = model
        self.report = report
    }

    public func retrain(
        on device: any MTLDevice, onProgress: @escaping @Sendable (NeuralBinaryNetworkProgress) async -> Void = { _ in }
    ) async throws -> NeuralBinaryNetworkFloat32Model {
        switch try await NeuralBinaryNetworkMPSGraphTrainer.run(
            split.trainingData, configuration: configuration, on: device, onProgress: onProgress
        ) {
        case let .completed(model): model
        case .paused: throw NeuralBinaryNetworkError.invalidCheckpoint
        }
    }

    public func reevaluate(_ model: NeuralBinaryNetworkFloat32Model) throws -> NeuralBinaryNetworkReport {
        try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData)
    }

    private enum CodingKeys: String, CodingKey { case split, configuration, model, report }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                split: c.decode(NeuralBinaryNetworkSplit.self, forKey: .split),
                configuration: c.decode(NeuralBinaryNetworkConfiguration.self, forKey: .configuration),
                model: c.decode(NeuralBinaryNetworkFloat32Model.self, forKey: .model),
                report: c.decode(NeuralBinaryNetworkReport.self, forKey: .report)
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .report, in: c, debugDescription: "Invalid Float32 neural-network experiment record.")
        }
    }
}
