import DataAnalysis
import Foundation
import Metal
import Testing

private struct LegacyCheckpointDocumentHeader: Encodable {
    let kind: String
    let schemaVersion: Int
    let algorithmVersion: String
    let execution: NeuralBinaryNetworkExecutionDescriptor
    let optimizer: NeuralBinaryNetworkOptimizerCheckpoint
    let trainingData: NeuralBinaryNetworkData
    let configuration: NeuralBinaryNetworkConfiguration
    let epochIndex: Int
    let shuffledRowOrder: [Int]
    let nextBatchOffset: Int
    let randomGeneratorState: UInt64
    let completedEpochs: Int
    let finalTrainingLoss: Double
}

private func neuralTable() throws -> (DataTable, [RowID], ColumnID, ColumnID) {
    let rows = (0 ..< 8).map { RowID(rawValue: "nn-\($0)") }
    let feature = ColumnID(rawValue: "nn-x")
    let target = ColumnID(rawValue: "nn-class")
    let values: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
    let labels = ["low", "low", "low", "low", "high", "high", "high", "high"]
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: feature, name: "x", kind: .number, cells: values.map(TableCell.number)),
        DataColumn(id: target, name: "class", kind: .category, cells: labels.map(TableCell.category))
    ])
    return (table, rows, feature, target)
}

@Test func documentBoundTrainingDataOmitsNumericSnapshotAndDetectsSourceChanges() throws {
    let rowCount = 10_000
    let rowIDs = (0 ..< rowCount).map { RowID(rawValue: "row-\($0)") }
    let feature = ColumnID(rawValue: "feature")
    let target = ColumnID(rawValue: "target")
    let table = try DataTable(rowIDs: rowIDs, columns: [
        DataColumn(id: feature, name: "feature", kind: .number,
                   cells: (0 ..< rowCount).map { .number(Double($0 % 257) * 0.125) }),
        DataColumn(id: target, name: "class", kind: .category,
                   cells: (0 ..< rowCount).map { .category($0 < rowCount / 2 ? "low" : "high") })
    ])
    let trainingData = try NeuralBinaryNetworkData(
        table: table, rowIDs: rowIDs, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high"
    )
    let ordinaryBytes = try JSONEncoder().encode(trainingData)
    let boundEncoder = JSONEncoder()
    boundEncoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = table
    let boundBytes = try boundEncoder.encode(trainingData)
    #expect(boundBytes.count < ordinaryBytes.count)

    let boundDecoder = JSONDecoder()
    boundDecoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = table
    let restored = try boundDecoder.decode(NeuralBinaryNetworkData.self, from: boundBytes)
    #expect(restored == trainingData)
    #expect(restored.matchesArchivedSource())

    let changed = try table.replacingCell(at: rowIDs[0], columnID: feature, with: .number(1234))
    let changedDecoder = JSONDecoder()
    changedDecoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = changed
    let mismatched = try changedDecoder.decode(NeuralBinaryNetworkData.self, from: boundBytes)
    #expect(!mismatched.matchesArchivedSource())
}

private actor NeuralProgressRecorder {
    private var values: [NeuralBinaryNetworkProgress] = []
    func append(_ value: NeuralBinaryNetworkProgress) { values.append(value) }
    func snapshot() -> [NeuralBinaryNetworkProgress] { values }
}

private actor NeuralFirstProgressGate {
    private var firstProgressSeen = false
    private var callbackReleased = false
    private var waiter: CheckedContinuation<Void, Never>?
    private var callbackWaiter: CheckedContinuation<Void, Never>?

    func record(_ progress: NeuralBinaryNetworkProgress) async {
        guard progress.completedEpochs == 1, !firstProgressSeen else { return }
        firstProgressSeen = true
        waiter?.resume()
        waiter = nil
        await withCheckedContinuation { continuation in
            if callbackReleased {
                continuation.resume()
            } else {
                callbackWaiter = continuation
            }
        }
    }

    func waitForFirstProgress() async {
        guard !firstProgressSeen else { return }
        await withCheckedContinuation { continuation in waiter = continuation }
    }

    func releaseProgressCallback() {
        callbackReleased = true
        callbackWaiter?.resume()
        callbackWaiter = nil
    }
}

private actor NeuralGPUResourceObservationRecorder {
    private var values: [NeuralBinaryNetworkGPUResourceObservation] = []
    func append(_ value: NeuralBinaryNetworkGPUResourceObservation) { values.append(value) }
    func snapshot() -> [NeuralBinaryNetworkGPUResourceObservation] { values }
}

private actor NeuralCheckpointPauseGate {
    private var completedBatches = 0

    func directive() -> NeuralBinaryNetworkTrainingDirective {
        completedBatches += 1
        return completedBatches == 2 ? .pause : .continueTraining
    }
}

private actor NeuralGPUCheckpointCancellationGate {
    private var firstCheckpointReached = false
    private var checkpointWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func holdAtFirstCheckpoint() async {
        guard !firstCheckpointReached else { return }
        firstCheckpointReached = true
        checkpointWaiter?.resume()
        checkpointWaiter = nil
        await withCheckedContinuation { releaseWaiter = $0 }
    }

    func waitForFirstCheckpoint() async {
        guard !firstCheckpointReached else { return }
        await withCheckedContinuation { checkpointWaiter = $0 }
    }

    func releaseCheckpointCallback() {
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

@Test func neuralNetworkTrainsOnKnownSeparableDataAndReportsHoldoutRows() async throws {
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 17
    )
    #expect(Set(split.trainingData.rowIDs).isDisjoint(with: Set(split.testData.rowIDs)))
    #expect(split.trainingData.rowIDs.count + split.testData.rowIDs.count == table.rowIDs.count)
    #expect(split.trainingData.labels.contains("low") && split.trainingData.labels.contains("high"))
    #expect(split.testData.labels.contains("low") && split.testData.labels.contains("high"))

    let config = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 4, epochCount: 180, batchSize: 4, learningRate: 0.08, seed: 7
    )
    let progress = NeuralProgressRecorder()
    let model = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: config) { value in
        await progress.append(value)
    }
    let report = try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData)

    #expect(model.algorithmVersion == NeuralBinaryNetworkTrainer.algorithmVersion)
    #expect(model.completedEpochs == config.epochCount)
    #expect(model.finalTrainingLoss.isFinite && model.finalTrainingLoss < 0.25)
    #expect(report.evaluatedCount == split.testData.rowIDs.count)
    #expect(report.rowEvaluations.map(\.rowID) == split.testData.rowIDs)
    #expect(report.confusionCounts.flatMap { $0 }.reduce(0, +) == report.evaluatedCount)
    #expect(report.accuracy == 1)
    #expect(report.rowEvaluations.allSatisfy { (0 ... 1).contains($0.positiveProbability) })
    let progressValues = await progress.snapshot()
    #expect(progressValues.map(\.completedEpochs) == Array(1 ... config.epochCount))
    #expect(progressValues.allSatisfy { $0.epochCount == config.epochCount && $0.meanTrainingLoss.isFinite })
}

@Test func neuralNetworkTrainingIsSeedReproducibleAndModelCodable() async throws {
    let (table, _, feature, target) = try neuralTable()
    let splitA = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 42
    )
    let splitB = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 42
    )
    #expect(splitA == splitB)
    let config = try NeuralBinaryNetworkConfiguration(hiddenUnitCount: 3, epochCount: 12, batchSize: 2, seed: 42)
    let modelA = try await NeuralBinaryNetworkTrainer.fit(splitA.trainingData, configuration: config)
    let modelB = try await NeuralBinaryNetworkTrainer.fit(splitB.trainingData, configuration: config)
    #expect(modelA == modelB)
    let data = try JSONEncoder().encode(modelA)
    let decoded = try JSONDecoder().decode(NeuralBinaryNetworkModel.self, from: data)
    #expect(decoded == modelA)
    var legacyModelObject = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    legacyModelObject.removeValue(forKey: "execution")
    let legacyModelData = try JSONSerialization.data(withJSONObject: legacyModelObject)
    let legacyModel = try JSONDecoder().decode(NeuralBinaryNetworkModel.self, from: legacyModelData)
    #expect(legacyModel.execution == .swiftScalarCPUFloat64)
    #expect(try decoded.probability(positiveFor: [3]) == modelA.probability(positiveFor: [3]))
}

@Test func neuralNetworkTrainerPropagatesCancellationAfterProgress() async throws {
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 47
    )
    let configuration = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 4, epochCount: 200, batchSize: 2, learningRate: 0.04, seed: 53
    )
    let gate = NeuralFirstProgressGate()
    let task = Task {
        try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: configuration) { progress in
            await gate.record(progress)
        }
    }

    await gate.waitForFirstProgress()
    task.cancel()
    await gate.releaseProgressCallback()

    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func neuralNetworkCheckpointRoundTripResumesBitIdentically() async throws {
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 83
    )
    let configuration = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 5, epochCount: 12, batchSize: 1, learningRate: 0.025, seed: 89
    )
    let uninterrupted: NeuralBinaryNetworkModel
    switch try await NeuralBinaryNetworkTrainer.run(split.trainingData, configuration: configuration) {
    case let .completed(model): uninterrupted = model
    case .paused: Issue.record("Training unexpectedly paused without a checkpoint callback."); return
    }

    let checkpoint: NeuralBinaryNetworkTrainingCheckpoint
    let pauseGate = NeuralCheckpointPauseGate()
    switch try await NeuralBinaryNetworkTrainer.run(
        split.trainingData, configuration: configuration,
        onCheckpoint: { _ in await pauseGate.directive() }
    ) {
    case .completed:
        Issue.record("Training unexpectedly completed after a pause request.")
        return
    case let .paused(value): checkpoint = value
    }
    #expect(checkpoint.epochIndex == 0)
    #expect(checkpoint.nextBatchOffset == configuration.batchSize * 2)
    #expect(checkpoint.shuffledRowOrder.count == split.trainingData.rowIDs.count)

    let encoded = try JSONEncoder().encode(checkpoint)
    let restored = try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: encoded)
    #expect(restored.schemaVersion == NeuralBinaryNetworkTrainingCheckpoint.currentSchemaVersion)
    #expect(restored.execution == .swiftScalarCPUFloat64)
    #expect(restored.optimizer.completedUpdates == 2)

    var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    legacyObject.removeValue(forKey: "schemaVersion")
    legacyObject.removeValue(forKey: "execution")
    legacyObject.removeValue(forKey: "optimizer")
    let legacyBytes = try JSONSerialization.data(withJSONObject: legacyObject)
    let legacyRestored = try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: legacyBytes)
    #expect(legacyRestored.schemaVersion == NeuralBinaryNetworkTrainingCheckpoint.legacySchemaVersion)
    #expect(legacyRestored.execution == .swiftScalarCPUFloat64)
    #expect(legacyRestored.optimizer.completedUpdates == 2)
    let migratedLegacyBytes = try JSONEncoder().encode(legacyRestored)
    let migratedLegacyObject = try #require(JSONSerialization.jsonObject(with: migratedLegacyBytes) as? [String: Any])
    #expect(migratedLegacyObject["schemaVersion"] as? Int == NeuralBinaryNetworkTrainingCheckpoint.currentSchemaVersion)
    #expect(migratedLegacyObject["execution"] != nil)
    #expect(migratedLegacyObject["optimizer"] != nil)

    var missingCurrentIdentity = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    missingCurrentIdentity.removeValue(forKey: "execution")
    let missingCurrentIdentityBytes = try JSONSerialization.data(withJSONObject: missingCurrentIdentity)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: missingCurrentIdentityBytes)
    }

    var missingCurrentOptimizer = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    missingCurrentOptimizer.removeValue(forKey: "optimizer")
    let missingCurrentOptimizerBytes = try JSONSerialization.data(withJSONObject: missingCurrentOptimizer)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: missingCurrentOptimizerBytes)
    }

    var unsupportedSchema = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    unsupportedSchema["schemaVersion"] = 999
    let unsupportedSchemaBytes = try JSONSerialization.data(withJSONObject: unsupportedSchema)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: unsupportedSchemaBytes)
    }

    var malformedEpoch = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    malformedEpoch["epochIndex"] = "not-an-integer"
    let malformedEpochBytes = try JSONSerialization.data(withJSONObject: malformedEpoch)
    do {
        _ = try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: malformedEpochBytes)
        Issue.record("A malformed epochIndex should fail decoding.")
    } catch let DecodingError.typeMismatch(_, context) {
        #expect(context.codingPath.last?.stringValue == "epochIndex")
    }

    var malformedSnapshot = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    malformedSnapshot["hiddenBiases"] = [0.0]
    let malformedSnapshotBytes = try JSONSerialization.data(withJSONObject: malformedSnapshot)
    do {
        _ = try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: malformedSnapshotBytes)
        Issue.record("A structurally invalid model snapshot should fail decoding.")
    } catch let DecodingError.dataCorrupted(context) {
        #expect(context.codingPath.isEmpty)
        #expect(context.debugDescription.contains("structural or execution-compatibility"))
    }

    var explicitLegacySchema = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    explicitLegacySchema["schemaVersion"] = NeuralBinaryNetworkTrainingCheckpoint.legacySchemaVersion
    let explicitLegacySchemaBytes = try JSONSerialization.data(withJSONObject: explicitLegacySchema)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: explicitLegacySchemaBytes)
    }
    let envelopedCPUCheckpoint = try JSONEncoder().encode(NeuralBinaryNetworkTrainingCheckpointRecord.cpuFloat64(checkpoint))
    #expect(try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpointRecord.self, from: envelopedCPUCheckpoint) == .cpuFloat64(checkpoint))
    let boundEncoder = JSONEncoder()
    boundEncoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = table
    let boundBytes = try boundEncoder.encode(NeuralBinaryNetworkTrainingCheckpointRecord.cpuFloat64(checkpoint))
    let boundObject = try #require(JSONSerialization.jsonObject(with: boundBytes) as? [String: Any])
    let boundPayload = try #require(boundObject["payload"] as? [String: Any])
    let boundData = try #require(boundPayload["trainingData"] as? [String: Any])
    #expect(boundData["featureRows"] == nil)
    #expect(boundData["labels"] != nil)
    let boundDecoder = JSONDecoder()
    boundDecoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = table
    #expect(try boundDecoder.decode(NeuralBinaryNetworkTrainingCheckpointRecord.self, from: boundBytes) == .cpuFloat64(checkpoint))
    let changedTable = try table.replacingCell(at: split.trainingData.rowIDs[0], columnID: feature, with: .number(999))
    let changedTableDecoder = JSONDecoder()
    changedTableDecoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = changedTable
    let changedSourceCheckpoint = try changedTableDecoder.decode(
        NeuralBinaryNetworkTrainingCheckpointRecord.self, from: boundBytes
    )
    #expect(!changedSourceCheckpoint.trainingData.matchesArchivedSource())
    let compactBytes = try NeuralBinaryNetworkCheckpointDocumentCodec.encode(
        .cpuFloat64(checkpoint), table: table
    )
    let legacyHeaderEncoder = JSONEncoder()
    legacyHeaderEncoder.outputFormatting = [.sortedKeys]
    legacyHeaderEncoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = table
    let legacyHeaderBytes = try legacyHeaderEncoder.encode(LegacyCheckpointDocumentHeader(
        kind: "cpuFloat64", schemaVersion: checkpoint.schemaVersion,
        algorithmVersion: checkpoint.algorithmVersion, execution: checkpoint.execution,
        optimizer: checkpoint.optimizer, trainingData: checkpoint.trainingData,
        configuration: checkpoint.configuration, epochIndex: checkpoint.epochIndex,
        shuffledRowOrder: checkpoint.shuffledRowOrder, nextBatchOffset: checkpoint.nextBatchOffset,
        randomGeneratorState: checkpoint.randomGeneratorState, completedEpochs: checkpoint.completedEpochs,
        finalTrainingLoss: checkpoint.finalTrainingLoss
    ))
    let declaredHeaderLength = (0 ..< 8).reduce(UInt64(0)) { value, index in
        value | (UInt64(compactBytes[12 + index]) << (index * 8))
    }
    #expect(declaredHeaderLength == UInt64(legacyHeaderBytes.count))
    #expect(compactBytes[20 ..< 20 + legacyHeaderBytes.count] == legacyHeaderBytes)
    var streamedCompactBytes = Data()
    try NeuralBinaryNetworkCheckpointDocumentCodec.encodeChunks(
        .cpuFloat64(checkpoint), table: table, chunkSize: 257
    ) { chunk in
        #expect(chunk.count <= 257)
        streamedCompactBytes.append(chunk)
    }
    #expect(streamedCompactBytes == compactBytes)
    #expect(try NeuralBinaryNetworkCheckpointDocumentCodec.encodedByteCount(.cpuFloat64(checkpoint), table: table) == UInt64(compactBytes.count))
    #expect(try NeuralBinaryNetworkCheckpointDocumentCodec.decode(compactBytes, table: table) == .cpuFloat64(checkpoint))
    var incrementalCPUDecoder = NeuralBinaryNetworkCheckpointDocumentCodec.StreamDecoder(
        expectedByteCount: UInt64(compactBytes.count)
    )
    for lowerBound in stride(from: 0, to: compactBytes.count, by: 113) {
        try incrementalCPUDecoder.append(compactBytes[lowerBound ..< min(lowerBound + 113, compactBytes.count)])
    }
    #expect(try incrementalCPUDecoder.finish(table: table) == .cpuFloat64(checkpoint))
    #expect(throws: NeuralBinaryNetworkError.invalidCheckpoint) {
        try NeuralBinaryNetworkCheckpointDocumentCodec.decode(Data(compactBytes.dropLast()), table: table)
    }
    let changedTableRecord = try NeuralBinaryNetworkCheckpointDocumentCodec.decode(compactBytes, table: changedTable)
    #expect(!changedTableRecord.trainingData.matchesArchivedSource())
    var missingEnvelopeSchema = try #require(JSONSerialization.jsonObject(with: envelopedCPUCheckpoint) as? [String: Any])
    var missingEnvelopePayload = try #require(missingEnvelopeSchema["payload"] as? [String: Any])
    missingEnvelopePayload.removeValue(forKey: "schemaVersion")
    missingEnvelopeSchema["payload"] = missingEnvelopePayload
    let missingEnvelopeSchemaBytes = try JSONSerialization.data(withJSONObject: missingEnvelopeSchema)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpointRecord.self, from: missingEnvelopeSchemaBytes)
    }
    let secondPauseGate = NeuralCheckpointPauseGate()
    let secondCheckpoint: NeuralBinaryNetworkTrainingCheckpoint
    switch try await NeuralBinaryNetworkTrainer.run(
        split.trainingData, configuration: configuration, restoringFrom: restored,
        onCheckpoint: { _ in await secondPauseGate.directive() }
    ) {
    case .completed:
        Issue.record("Training unexpectedly completed before the second pause.")
        return
    case let .paused(value): secondCheckpoint = value
    }
    #expect(secondCheckpoint.epochIndex == 0)
    #expect(secondCheckpoint.nextBatchOffset == configuration.batchSize * 4)
    #expect(secondCheckpoint.shuffledRowOrder == restored.shuffledRowOrder)
    #expect(secondCheckpoint.randomGeneratorState == restored.randomGeneratorState)
    #expect(secondCheckpoint.optimizer.completedUpdates == 4)

    let secondBytes = try JSONEncoder().encode(secondCheckpoint)
    let secondRestored = try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpoint.self, from: secondBytes)
    #expect(secondRestored == secondCheckpoint)

    let resumed: NeuralBinaryNetworkModel
    switch try await NeuralBinaryNetworkTrainer.run(
        split.trainingData, configuration: configuration, restoringFrom: secondRestored
    ) {
    case let .completed(model): resumed = model
    case .paused: Issue.record("Training unexpectedly paused without a checkpoint callback."); return
    }
    #expect(resumed == uninterrupted)
}

@Test func neuralNetworkRefusesToRunWithUnimplementedExecutionIdentity() async throws {
    let (table, rowIDs, feature, target) = try neuralTable()
    let data = try NeuralBinaryNetworkData(table: table, rowIDs: rowIDs, featureColumnIDs: [feature], targetColumnID: target,
                                           negativeLabel: "low", positiveLabel: "high")
    let configuration = try NeuralBinaryNetworkConfiguration(hiddenUnitCount: 2, epochCount: 1, seed: 3)
    let accelerateProfile = NeuralBinaryNetworkExecutionDescriptor(
        backend: .accelerateCPU, numericType: .float64,
        implementationVersion: "DataAnalysis.NeuralBinaryNetwork.Accelerate.v1",
        modelAlgorithmVersion: NeuralBinaryNetworkTrainer.algorithmVersion,
        optimizerVersion: NeuralBinaryNetworkExecutionDescriptor.swiftScalarCPUFloat64.optimizerVersion
    )

    await #expect(throws: NeuralBinaryNetworkError.incompatibleExecutionProfile) {
        try await NeuralBinaryNetworkTrainer.run(data, configuration: configuration, execution: accelerateProfile)
    }
}

@Test func mpsGraphFloat32BatchUpdateMatchesFloat64ReferenceWithinFloat32Tolerance() throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for the MPSGraph training check.")
        return
    }
    let rows: [[Float]] = [[-1.2, 0.4], [0.3, -0.7], [0.8, 1.1], [-0.2, -0.5]]
    let labels: [Float] = [0, 1, 1, 0]
    let inputWeights: [[Float]] = [[0.15, -0.2], [0.35, 0.1]]
    let hiddenBiases: [Float] = [0.05, -0.03]
    let outputWeights: [Float] = [0.2, -0.25]
    let outputBias: Float = 0.04
    let learningRate: Float = 0.07
    let result = try NeuralBinaryNetworkMPSGraph.updateMiniBatch(
        featureRows: rows, labels: labels, inputWeights: inputWeights, hiddenBiases: hiddenBiases,
        outputWeights: outputWeights, outputBias: outputBias, learningRate: learningRate, on: device
    )

    var gradInput = Array(repeating: Array(repeating: 0.0, count: 2), count: 2)
    var gradHidden = Array(repeating: 0.0, count: 2)
    var gradOutput = Array(repeating: 0.0, count: 2)
    var gradOutputBias = 0.0
    var referenceLoss = 0.0
    for (index, row) in rows.enumerated() {
        let x = row.map(Double.init)
        let hidden = (0 ..< 2).map { unit in
            tanh(Double(hiddenBiases[unit]) + (0 ..< 2).reduce(0.0) { $0 + Double(inputWeights[unit][$1]) * x[$1] })
        }
        let logit = Double(outputBias) + (0 ..< 2).reduce(0.0) { $0 + Double(outputWeights[$1]) * hidden[$1] }
        let label = Double(labels[index])
        let probability = 1 / (1 + exp(-logit))
        referenceLoss += max(logit, 0) - label * logit + log1p(exp(-abs(logit)))
        let delta = probability - label
        gradOutputBias += delta / Double(rows.count)
        for unit in 0 ..< 2 {
            gradOutput[unit] += delta * hidden[unit] / Double(rows.count)
            let hiddenDelta = delta * Double(outputWeights[unit]) * (1 - hidden[unit] * hidden[unit]) / Double(rows.count)
            gradHidden[unit] += hiddenDelta
            for feature in 0 ..< 2 { gradInput[unit][feature] += hiddenDelta * x[feature] }
        }
    }
    #expect(abs(Double(result.meanLoss) - referenceLoss / Double(rows.count)) < 2e-5)
    #expect(result.deviceRegistryID == device.registryID)
    for unit in 0 ..< 2 {
        #expect(abs(Double(result.hiddenBiases[unit]) - (Double(hiddenBiases[unit]) - Double(learningRate) * gradHidden[unit])) < 2e-5)
        #expect(abs(Double(result.outputWeights[unit]) - (Double(outputWeights[unit]) - Double(learningRate) * gradOutput[unit])) < 2e-5)
        for feature in 0 ..< 2 {
            #expect(abs(Double(result.inputWeights[unit][feature]) - (Double(inputWeights[unit][feature]) - Double(learningRate) * gradInput[unit][feature])) < 2e-5)
        }
    }
    #expect(abs(Double(result.outputBias) - (Double(outputBias) - Double(learningRate) * gradOutputBias)) < 2e-5)
}

@Test func mpsGraphFloat32BatchUpdateMatchesFloat64ReferenceAcrossInputScales() throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for the Float32 input-scale validation.")
        return
    }
    let baseRows: [[Double]] = [
        [-0.9, 0.25, 0.4],
        [0.15, -0.55, 0.8],
        [0.65, 0.35, -0.2],
        [-0.3, -0.45, 0.1],
    ]
    let labels: [Double] = [0, 1, 1, 0]
    let inputWeights: [[Double]] = [
        [0.12, -0.21, 0.08],
        [-0.17, 0.11, 0.24],
        [0.09, 0.19, -0.13],
    ]
    let hiddenBiases = [0.03, -0.07, 0.02]
    let outputWeights = [0.22, -0.15, 0.18]
    let outputBias = 0.035
    let learningRate = 0.025

    for inputScale in [0.25, 1.0, 4.0] {
        let rows = baseRows.map { $0.map { Float($0 * inputScale) } }
        let floatLabels = labels.map(Float.init)
        let floatInputWeights = inputWeights.map { $0.map(Float.init) }
        let floatHiddenBiases = hiddenBiases.map(Float.init)
        let floatOutputWeights = outputWeights.map(Float.init)
        let referenceInputWeights = floatInputWeights.map { $0.map(Double.init) }
        let referenceHiddenBiases = floatHiddenBiases.map(Double.init)
        let referenceOutputWeights = floatOutputWeights.map(Double.init)
        let referenceOutputBias = Double(Float(outputBias))
        let referenceLearningRate = Double(Float(learningRate))
        let result = try NeuralBinaryNetworkMPSGraph.updateMiniBatch(
            featureRows: rows,
            labels: floatLabels,
            inputWeights: floatInputWeights,
            hiddenBiases: floatHiddenBiases,
            outputWeights: floatOutputWeights,
            outputBias: Float(outputBias),
            learningRate: Float(learningRate),
            on: device
        )

        var gradInput = Array(repeating: Array(repeating: 0.0, count: 3), count: 3)
        var gradHidden = Array(repeating: 0.0, count: 3)
        var gradOutput = Array(repeating: 0.0, count: 3)
        var gradOutputBias = 0.0
        var referenceLoss = 0.0
        for (rowIndex, floatRow) in rows.enumerated() {
            let row = floatRow.map(Double.init)
            let hidden = referenceInputWeights.indices.map { unit in
                tanh(referenceHiddenBiases[unit] + referenceInputWeights[unit].indices.reduce(0.0) {
                    $0 + referenceInputWeights[unit][$1] * row[$1]
                })
            }
            let logit = referenceOutputBias + referenceOutputWeights.indices.reduce(0.0) {
                $0 + referenceOutputWeights[$1] * hidden[$1]
            }
            let label = Double(floatLabels[rowIndex])
            let delta = 1 / (1 + exp(-logit)) - label
            referenceLoss += max(logit, 0) - label * logit + log1p(exp(-abs(logit)))
            gradOutputBias += delta / Double(rows.count)
            for unit in referenceInputWeights.indices {
                gradOutput[unit] += delta * hidden[unit] / Double(rows.count)
                let hiddenDelta = delta * referenceOutputWeights[unit] * (1 - hidden[unit] * hidden[unit]) / Double(rows.count)
                gradHidden[unit] += hiddenDelta
                for feature in referenceInputWeights[unit].indices {
                    gradInput[unit][feature] += hiddenDelta * Double(floatRow[feature])
                }
            }
        }

        func withinFloat32Tolerance(_ actual: Float, _ expected: Double) -> Bool {
            abs(Double(actual) - expected) <= 2e-5
        }
        #expect(withinFloat32Tolerance(result.meanLoss, referenceLoss / Double(rows.count)))
        for unit in referenceInputWeights.indices {
            #expect(withinFloat32Tolerance(
                result.hiddenBiases[unit],
                referenceHiddenBiases[unit] - referenceLearningRate * gradHidden[unit]
            ))
            #expect(withinFloat32Tolerance(
                result.outputWeights[unit],
                referenceOutputWeights[unit] - referenceLearningRate * gradOutput[unit]
            ))
            for feature in referenceInputWeights[unit].indices {
                #expect(withinFloat32Tolerance(
                    result.inputWeights[unit][feature],
                    referenceInputWeights[unit][feature] - referenceLearningRate * gradInput[unit][feature]
                ))
            }
        }
        #expect(withinFloat32Tolerance(
            result.outputBias,
            referenceOutputBias - referenceLearningRate * gradOutputBias
        ))
    }
}

@Test func mpsGraphFloat32RejectsNonzeroFeatureValuesThatUnderflowToZero() async throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for Float32 input-range validation.")
        return
    }
    let rows = (0 ..< 8).map { RowID(rawValue: "tiny-nn-\($0)") }
    let feature = ColumnID(rawValue: "tiny-nn-feature")
    let target = ColumnID(rawValue: "tiny-nn-class")
    let values: [Double] = [-4e-46, -3e-46, -2e-46, -1e-46, 1e-46, 2e-46, 3e-46, 4e-46]
    let labels = ["low", "low", "low", "low", "high", "high", "high", "high"]
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: feature, name: "tiny_feature", kind: .number, cells: values.map(TableCell.number)),
        DataColumn(id: target, name: "class", kind: .category, cells: labels.map(TableCell.category)),
    ])
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 73
    )
    let configuration = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 2, epochCount: 2, batchSize: 2, seed: 73
    )

    await #expect(throws: NeuralBinaryNetworkError.float32FeatureOutOfRange(feature)) {
        try await NeuralBinaryNetworkMPSGraphTrainer.run(
            split.trainingData, configuration: configuration, on: device
        )
    }
}

@Test func mpsGraphFloat32TrainerPropagatesCancellationAtBatchBoundary() async throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for GPU batch-boundary cancellation validation.")
        return
    }
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 107
    )
    let configuration = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 3, epochCount: 10_000, batchSize: 1, learningRate: 0.04, seed: 109
    )
    let gate = NeuralGPUCheckpointCancellationGate()
    let task = Task {
        try await NeuralBinaryNetworkMPSGraphTrainer.run(
            split.trainingData,
            configuration: configuration,
            on: device,
            onCheckpoint: { _ in
                await gate.holdAtFirstCheckpoint()
                return .continueTraining
            }
        )
    }

    await gate.waitForFirstCheckpoint()
    task.cancel()
    await gate.releaseCheckpointCallback()
    await #expect(throws: CancellationError.self) { _ = try await task.value }
}

@Test func mpsGraphFloat32GradientsMatchIndependentCentralFiniteDifferences() throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for the Float32 gradient check.")
        return
    }
    let rows: [[Float]] = [[-0.7, 0.2], [0.4, -0.9], [0.8, 0.5]]
    let labels: [Float] = [0, 1, 1]
    let inputWeights: [[Float]] = [[0.12, -0.31], [0.27, 0.18]]
    let hiddenBiases: [Float] = [0.07, -0.11]
    let outputWeights: [Float] = [0.23, -0.16]
    let outputBias: Float = 0.035
    let learningRate: Float = 0.01

    let update = try NeuralBinaryNetworkMPSGraph.updateMiniBatch(
        featureRows: rows, labels: labels, inputWeights: inputWeights, hiddenBiases: hiddenBiases,
        outputWeights: outputWeights, outputBias: outputBias, learningRate: learningRate, on: device
    )

    func loss(inputWeights: [[Double]], hiddenBiases: [Double], outputWeights: [Double], outputBias: Double) -> Double {
        zip(rows, labels).reduce(0) { total, pair in
            let x = pair.0.map(Double.init)
            let hidden = hiddenBiases.indices.map { unit in
                tanh(hiddenBiases[unit] + inputWeights[unit].indices.reduce(0) { $0 + inputWeights[unit][$1] * x[$1] })
            }
            let logit = outputBias + outputWeights.indices.reduce(0) { $0 + outputWeights[$1] * hidden[$1] }
            let y = Double(pair.1)
            return total + max(logit, 0) - y * logit + log1p(exp(-abs(logit)))
        } / Double(rows.count)
    }

    let baseInput = inputWeights.map { $0.map(Double.init) }
    let baseHidden = hiddenBiases.map(Double.init)
    let baseOutput = outputWeights.map(Double.init)
    let epsilon = 1e-3
    func agrees(_ analytical: Double, with numerical: Double) -> Bool {
        abs(analytical - numerical) <= 2e-4 + 2e-3 * abs(numerical)
    }

    for unit in inputWeights.indices {
        for feature in inputWeights[unit].indices {
            var plus = baseInput, minus = baseInput
            plus[unit][feature] += epsilon
            minus[unit][feature] -= epsilon
            let central = (loss(inputWeights: plus, hiddenBiases: baseHidden, outputWeights: baseOutput, outputBias: Double(outputBias))
                - loss(inputWeights: minus, hiddenBiases: baseHidden, outputWeights: baseOutput, outputBias: Double(outputBias))) / (2 * epsilon)
            let gradient = (Double(inputWeights[unit][feature]) - Double(update.inputWeights[unit][feature])) / Double(learningRate)
            #expect(agrees(gradient, with: central))
        }
    }
    for unit in hiddenBiases.indices {
        var plus = baseHidden, minus = baseHidden
        plus[unit] += epsilon
        minus[unit] -= epsilon
        let central = (loss(inputWeights: baseInput, hiddenBiases: plus, outputWeights: baseOutput, outputBias: Double(outputBias))
            - loss(inputWeights: baseInput, hiddenBiases: minus, outputWeights: baseOutput, outputBias: Double(outputBias))) / (2 * epsilon)
        let gradient = (Double(hiddenBiases[unit]) - Double(update.hiddenBiases[unit])) / Double(learningRate)
        #expect(agrees(gradient, with: central))
    }
    for unit in outputWeights.indices {
        var plus = baseOutput, minus = baseOutput
        plus[unit] += epsilon
        minus[unit] -= epsilon
        let central = (loss(inputWeights: baseInput, hiddenBiases: baseHidden, outputWeights: plus, outputBias: Double(outputBias))
            - loss(inputWeights: baseInput, hiddenBiases: baseHidden, outputWeights: minus, outputBias: Double(outputBias))) / (2 * epsilon)
        let gradient = (Double(outputWeights[unit]) - Double(update.outputWeights[unit])) / Double(learningRate)
        #expect(agrees(gradient, with: central))
    }
    let biasGradient = (Double(outputBias) - Double(update.outputBias)) / Double(learningRate)
    let numericBiasGradient = (loss(inputWeights: baseInput, hiddenBiases: baseHidden, outputWeights: baseOutput, outputBias: Double(outputBias) + epsilon)
        - loss(inputWeights: baseInput, hiddenBiases: baseHidden, outputWeights: baseOutput, outputBias: Double(outputBias) - epsilon)) / (2 * epsilon)
    #expect(agrees(biasGradient, with: numericBiasGradient))
}

@Test func mpsGraphFloat32CheckpointResumesOnTheSameMetalDevice() async throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for Float32 resume testing.")
        return
    }
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 73
    )
    let data = split.trainingData
    let configuration = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 3, epochCount: 2, batchSize: 2, learningRate: 0.05, seed: 73
    )
    let resourceObservations = NeuralGPUResourceObservationRecorder()
    let uninterrupted: NeuralBinaryNetworkFloat32Model
    switch try await NeuralBinaryNetworkMPSGraphTrainer.run(
        data, configuration: configuration, on: device,
        onGPUResourceObservation: { await resourceObservations.append($0) }
    ) {
    case let .completed(model): uninterrupted = model
    case .paused: Issue.record("Training unexpectedly paused without a checkpoint callback."); return
    }
    let observations = await resourceObservations.snapshot()
    #expect(observations.count == 6)
    #expect(observations.allSatisfy { $0.deviceIdentifier == String(device.registryID) })

    let checkpoint: NeuralBinaryNetworkFloat32Checkpoint
    switch try await NeuralBinaryNetworkMPSGraphTrainer.run(
        data, configuration: configuration, on: device, onCheckpoint: { _ in .pause }
    ) {
    case .completed: Issue.record("Training unexpectedly completed after a pause request."); return
    case let .paused(value): checkpoint = value
    }
    #expect(checkpoint.execution.numericType == .float32)
    #expect(checkpoint.execution.deviceIdentifier == String(device.registryID))
    #expect(checkpoint.epochIndex == 0)
    #expect(checkpoint.nextBatchOffset == 2)
    #expect(checkpoint.optimizer.completedUpdates == 1)
    #expect(checkpoint.inputWeights.flatMap { $0 }.allSatisfy { $0.isFinite })
    let encoded = try JSONEncoder().encode(checkpoint)
    let restored = try JSONDecoder().decode(NeuralBinaryNetworkFloat32Checkpoint.self, from: encoded)
    #expect(restored == checkpoint)
    let compactGPUBytes = try NeuralBinaryNetworkCheckpointDocumentCodec.encode(.gpuFloat32(checkpoint), table: table)
    var streamedGPUBytes = Data()
    try NeuralBinaryNetworkCheckpointDocumentCodec.encodeChunks(.gpuFloat32(checkpoint), table: table) {
        streamedGPUBytes.append($0)
    }
    #expect(streamedGPUBytes == compactGPUBytes)
    #expect(try NeuralBinaryNetworkCheckpointDocumentCodec.encodedByteCount(.gpuFloat32(checkpoint), table: table) == UInt64(compactGPUBytes.count))
    #expect(try NeuralBinaryNetworkCheckpointDocumentCodec.decode(compactGPUBytes, table: table) == .gpuFloat32(checkpoint))
    var incrementalGPUDecoder = NeuralBinaryNetworkCheckpointDocumentCodec.StreamDecoder(
        expectedByteCount: UInt64(compactGPUBytes.count)
    )
    for lowerBound in stride(from: 0, to: compactGPUBytes.count, by: 97) {
        try incrementalGPUDecoder.append(compactGPUBytes[lowerBound ..< min(lowerBound + 97, compactGPUBytes.count)])
    }
    #expect(try incrementalGPUDecoder.finish(table: table) == .gpuFloat32(checkpoint))

    let secondCheckpoint: NeuralBinaryNetworkFloat32Checkpoint
    switch try await NeuralBinaryNetworkMPSGraphTrainer.run(
        data, configuration: configuration, on: device, restoringFrom: restored,
        onCheckpoint: { _ in .pause }
    ) {
    case .completed: Issue.record("Training unexpectedly completed before the second GPU checkpoint."); return
    case let .paused(value): secondCheckpoint = value
    }
    #expect(secondCheckpoint.epochIndex == checkpoint.epochIndex)
    #expect(secondCheckpoint.nextBatchOffset == 4)
    #expect(secondCheckpoint.shuffledRowOrder == checkpoint.shuffledRowOrder)
    #expect(secondCheckpoint.randomGeneratorState == checkpoint.randomGeneratorState)
    #expect(secondCheckpoint.optimizer.completedUpdates == 2)
    let secondEncoded = try JSONEncoder().encode(secondCheckpoint)
    let secondRestored = try JSONDecoder().decode(NeuralBinaryNetworkFloat32Checkpoint.self, from: secondEncoded)
    #expect(secondRestored == secondCheckpoint)

    var wrongDeviceObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    var wrongDeviceExecution = try #require(wrongDeviceObject["execution"] as? [String: Any])
    wrongDeviceExecution["deviceIdentifier"] = "different-metal-device"
    wrongDeviceObject["execution"] = wrongDeviceExecution
    let wrongDeviceBytes = try JSONSerialization.data(withJSONObject: wrongDeviceObject)
    let wrongDeviceCheckpoint = try JSONDecoder().decode(NeuralBinaryNetworkFloat32Checkpoint.self, from: wrongDeviceBytes)
    await #expect(throws: NeuralBinaryNetworkError.incompatibleExecutionProfile) {
        try await NeuralBinaryNetworkMPSGraphTrainer.run(
            data, configuration: configuration, on: device, restoringFrom: wrongDeviceCheckpoint
        )
    }

    var wrongVersionObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    var wrongVersionExecution = try #require(wrongVersionObject["execution"] as? [String: Any])
    wrongVersionExecution["implementationVersion"] = "future-unverified-provider"
    wrongVersionObject["execution"] = wrongVersionExecution
    let wrongVersionBytes = try JSONSerialization.data(withJSONObject: wrongVersionObject)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(NeuralBinaryNetworkFloat32Checkpoint.self, from: wrongVersionBytes)
    }

    let envelopedGPUCheckpoint = try JSONEncoder().encode(NeuralBinaryNetworkTrainingCheckpointRecord.gpuFloat32(checkpoint))
    #expect(try JSONDecoder().decode(NeuralBinaryNetworkTrainingCheckpointRecord.self, from: envelopedGPUCheckpoint) == .gpuFloat32(checkpoint))

    let resumed: NeuralBinaryNetworkFloat32Model
    switch try await NeuralBinaryNetworkMPSGraphTrainer.run(
        data, configuration: configuration, on: device, restoringFrom: secondRestored
    ) {
    case let .completed(model): resumed = model
    case .paused: Issue.record("Training unexpectedly paused without another pause request."); return
    }
    #expect(resumed.execution == uninterrupted.execution)
    #expect(abs(resumed.finalTrainingLoss - uninterrupted.finalTrainingLoss) < 2e-5)
    #expect(zip(resumed.inputWeights.flatMap { $0 }, uninterrupted.inputWeights.flatMap { $0 })
        .allSatisfy { abs($0 - $1) < 2e-5 })
    #expect(zip(resumed.hiddenBiases, uninterrupted.hiddenBiases).allSatisfy { abs($0 - $1) < 2e-5 })
    #expect(zip(resumed.outputWeights, uninterrupted.outputWeights).allSatisfy { abs($0 - $1) < 2e-5 })
    #expect(abs(resumed.outputBias - uninterrupted.outputBias) < 2e-5)
    #expect(abs(try resumed.probability(positiveFor: [-2]) - uninterrupted.probability(positiveFor: [-2])) < 2e-5)
    #expect(abs(try resumed.probability(positiveFor: [2]) - uninterrupted.probability(positiveFor: [2])) < 2e-5)
    #expect(throws: NeuralBinaryNetworkError.float32FeatureOutOfRange(feature)) {
        try resumed.probability(positiveFor: [1e-46])
    }
    let report = try NeuralBinaryNetworkEvaluator.evaluate(resumed, on: split.testData)
    #expect(report.evaluatedCount == split.testData.rowIDs.count)
    let record = try NeuralBinaryNetworkFloat32ExperimentRecord(
        split: split, configuration: configuration, model: resumed, report: report
    )
    let recordBytes = try JSONEncoder().encode(record)
    #expect(try JSONDecoder().decode(NeuralBinaryNetworkFloat32ExperimentRecord.self, from: recordBytes) == record)
}

@Test func neuralNetworkGPUResourceObservationUsesOnlyAdvisoryPauseThreshold() {
    #expect(!NeuralBinaryNetworkGPUResourceObservation(
        deviceIdentifier: "gpu", currentAllocatedSize: 99, recommendedMaxWorkingSetSize: 100
    ).shouldRequestSafePause)
    #expect(NeuralBinaryNetworkGPUResourceObservation(
        deviceIdentifier: "gpu", currentAllocatedSize: 100, recommendedMaxWorkingSetSize: 100
    ).shouldRequestSafePause)
    #expect(NeuralBinaryNetworkGPUResourceObservation(
        deviceIdentifier: "gpu", currentAllocatedSize: 101, recommendedMaxWorkingSetSize: 100
    ).shouldRequestSafePause)
    #expect(!NeuralBinaryNetworkGPUResourceObservation(
        deviceIdentifier: "gpu", currentAllocatedSize: .max, recommendedMaxWorkingSetSize: 0
    ).shouldRequestSafePause)
}

@Test func mpsGraphFloat32ConvergesOnSeparableDataNearCPUFloat64Reference() async throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for Float32 convergence validation.")
        return
    }
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 73
    )
    let configuration = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 4, epochCount: 80, batchSize: split.trainingData.rowIDs.count,
        learningRate: 0.08, testFraction: 0.25, seed: 73
    )
    let cpuModel = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: configuration)
    let gpuModel: NeuralBinaryNetworkFloat32Model
    switch try await NeuralBinaryNetworkMPSGraphTrainer.run(split.trainingData, configuration: configuration, on: device) {
    case let .completed(model): gpuModel = model
    case .paused: Issue.record("Training unexpectedly paused without a checkpoint callback."); return
    }
    let cpuReport = try NeuralBinaryNetworkEvaluator.evaluate(cpuModel, on: split.testData)
    let gpuReport = try NeuralBinaryNetworkEvaluator.evaluate(gpuModel, on: split.testData)

    #expect(gpuModel.finalTrainingLoss.isFinite)
    #expect(gpuModel.finalTrainingLoss < 0.25)
    #expect(abs(Double(gpuModel.finalTrainingLoss) - cpuModel.finalTrainingLoss) < 0.08)
    #expect(gpuReport.accuracy == cpuReport.accuracy)
    #expect(gpuReport.evaluatedCount == cpuReport.evaluatedCount)
    #expect(abs(gpuReport.meanTestLoss - cpuReport.meanTestLoss) < 0.12)
}

@Test func mpsGraphFloat32ConvergesAcrossFeatureAndClassBalanceVariations() async throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for the Float32 convergence range validation.")
        return
    }

    for (negativeCount, positiveCount, featureCount, seed) in [
        (16, 16, 2, UInt64(31)),
        (24, 8, 4, UInt64(47)),
    ] {
        let rowCount = negativeCount + positiveCount
        let rowIDs = (0 ..< rowCount).map { RowID(rawValue: "nn-range-\(seed)-\($0)") }
        let featureIDs = (0 ..< featureCount).map { ColumnID(rawValue: "nn-range-\(seed)-x\($0)") }
        let targetID = ColumnID(rawValue: "nn-range-\(seed)-class")
        let labels = (0 ..< rowCount).map { $0 < negativeCount ? "low" : "high" }
        let columns = featureIDs.enumerated().map { featureIndex, id in
            DataColumn(
                id: id, name: "x\(featureIndex)", kind: .number,
                cells: (0 ..< rowCount).map { row in
                    let classSign = row < negativeCount ? -1.0 : 1.0
                    let centeredIndex = Double(row % min(negativeCount, positiveCount))
                    let classOffset = classSign * (featureIndex == 0 ? 1.4 : 0.15)
                    let smallVariation = ((centeredIndex * Double(featureIndex + 3)).truncatingRemainder(dividingBy: 7) - 3) * 0.025
                    return .number(classOffset + smallVariation)
                }
            )
        } + [
            DataColumn(id: targetID, name: "class", kind: .category, cells: labels.map(TableCell.category))
        ]
        let table = try DataTable(rowIDs: rowIDs, columns: columns)
        let split = try NeuralBinaryNetworkSplit.make(
            table: table, featureColumnIDs: featureIDs, targetColumnID: targetID,
            negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: seed
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 6, epochCount: 80, batchSize: split.trainingData.rowIDs.count,
            learningRate: 0.08, testFraction: 0.25, seed: seed
        )
        let cpuModel = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: configuration)
        let gpuModel: NeuralBinaryNetworkFloat32Model
        switch try await NeuralBinaryNetworkMPSGraphTrainer.run(split.trainingData, configuration: configuration, on: device) {
        case let .completed(model): gpuModel = model
        case .paused: Issue.record("Training unexpectedly paused without a checkpoint callback."); continue
        }
        let cpuReport = try NeuralBinaryNetworkEvaluator.evaluate(cpuModel, on: split.testData)
        let gpuReport = try NeuralBinaryNetworkEvaluator.evaluate(gpuModel, on: split.testData)

        #expect(gpuModel.finalTrainingLoss.isFinite)
        #expect(cpuModel.finalTrainingLoss.isFinite)
        #expect(gpuModel.finalTrainingLoss < 0.35)
        #expect(abs(Double(gpuModel.finalTrainingLoss) - cpuModel.finalTrainingLoss) < 0.1)
        #expect(gpuReport.accuracy == cpuReport.accuracy)
        #expect(gpuReport.evaluatedCount == cpuReport.evaluatedCount)
        #expect(abs(gpuReport.meanTestLoss - cpuReport.meanTestLoss) < 0.15)
    }
}

@Test func mpsGraphFloat32MiniBatchTrainingConvergesNearCPUFloat64Reference() async throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
        Issue.record("This Mac has no Metal device for the Float32 mini-batch convergence validation.")
        return
    }
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 73
    )
    let configuration = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 4, epochCount: 40, batchSize: 2,
        learningRate: 0.08, testFraction: 0.25, seed: 73
    )
    let cpuModel = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: configuration)
    let gpuModel: NeuralBinaryNetworkFloat32Model
    switch try await NeuralBinaryNetworkMPSGraphTrainer.run(split.trainingData, configuration: configuration, on: device) {
    case let .completed(model): gpuModel = model
    case .paused: Issue.record("Training unexpectedly paused without a checkpoint callback."); return
    }
    let cpuReport = try NeuralBinaryNetworkEvaluator.evaluate(cpuModel, on: split.testData)
    let gpuReport = try NeuralBinaryNetworkEvaluator.evaluate(gpuModel, on: split.testData)

    #expect(gpuModel.finalTrainingLoss.isFinite)
    #expect(cpuModel.finalTrainingLoss.isFinite)
    #expect(gpuModel.finalTrainingLoss < 0.35)
    #expect(abs(Double(gpuModel.finalTrainingLoss) - cpuModel.finalTrainingLoss) < 0.1)
    #expect(gpuReport.accuracy == cpuReport.accuracy)
    #expect(abs(gpuReport.meanTestLoss - cpuReport.meanTestLoss) < 0.15)
}

@Test func neuralNetworkHoldoutLogLossRemainsStableWhenProbabilityRoundsToOne() async throws {
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 9
    )
    let configuration = try NeuralBinaryNetworkConfiguration(hiddenUnitCount: 2, epochCount: 1, seed: 9)
    let trained = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: configuration)
    var encodedModel = try #require(
        JSONSerialization.jsonObject(with: JSONEncoder().encode(trained)) as? [String: Any]
    )
    encodedModel["outputWeights"] = Array(repeating: 0.0, count: trained.hiddenUnitCount)
    encodedModel["outputBias"] = 100.0
    let extremeModel = try JSONDecoder().decode(
        NeuralBinaryNetworkModel.self,
        from: JSONSerialization.data(withJSONObject: encodedModel)
    )

    let report = try NeuralBinaryNetworkEvaluator.evaluate(extremeModel, on: split.testData)

    #expect(report.rowEvaluations.allSatisfy { $0.positiveProbability == 1 })
    #expect(abs(report.meanTestLoss - 50) < 1e-10)
}

@Test func neuralNetworkConfigurationAndMemoryEstimatesRejectInvalidOrOverflowingInputs() throws {
    #expect(throws: NeuralBinaryNetworkError.invalidConfiguration) {
        try NeuralBinaryNetworkConfiguration(hiddenUnitCount: 0)
    }
    #expect(throws: NeuralBinaryNetworkError.invalidConfiguration) {
        try NeuralBinaryNetworkConfiguration(learningRate: .infinity)
    }
    let estimate = try NeuralBinaryNetworkMemoryEstimate.estimate(featureCount: 2, rowCount: 4, hiddenUnitCount: 3, batchSize: 4)
    #expect(estimate.parameterCount == 13)
    #expect(estimate.batchActivationCount == 20)
    #expect(estimate.normalizedTrainingValueCount == 8)
    #expect(estimate.estimatedBytes == 67 * MemoryLayout<Double>.stride)
    #expect(throws: NeuralBinaryNetworkError.memoryEstimateOverflow) {
        try NeuralBinaryNetworkMemoryEstimate.estimate(featureCount: Int.max, rowCount: Int.max, hiddenUnitCount: 2, batchSize: 2)
    }
}

@Test func neuralNetworkMemoryEstimateUsesEffectiveBatchSizeWhenConfiguredBatchExceedsTrainingRows() async throws {
    let (table, _, feature, target) = try neuralTable()
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 23
    )
    let common = (hiddenUnitCount: 3, epochCount: 2, learningRate: 0.03, testFraction: 0.25, seed: UInt64(29))
    let oversizedBatch = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: common.hiddenUnitCount, epochCount: common.epochCount, batchSize: Int.max,
        learningRate: common.learningRate, testFraction: common.testFraction, seed: common.seed
    )
    let effectiveBatch = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: common.hiddenUnitCount, epochCount: common.epochCount,
        batchSize: split.trainingData.rowIDs.count,
        learningRate: common.learningRate, testFraction: common.testFraction, seed: common.seed
    )

    let oversizedModel = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: oversizedBatch)
    let effectiveModel = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: effectiveBatch)

    #expect(oversizedModel == effectiveModel)
}

@Test func neuralNetworkSnapshotRejectsMissingAndInvalidFeatures() throws {
    let rowIDs = [RowID(rawValue: "a"), RowID(rawValue: "b")]
    let featureID = ColumnID(rawValue: "x")
    let targetID = ColumnID(rawValue: "label")
    let table = try DataTable(rowIDs: rowIDs, columns: [
        DataColumn(id: featureID, name: "x", kind: .number, cells: [.missing, .number(1)]),
        DataColumn(id: targetID, name: "class", kind: .category, cells: [.category("n"), .category("p")])
    ])
    #expect(throws: NeuralBinaryNetworkError.missingFeature(rowIDs[0], featureID)) {
        try NeuralBinaryNetworkData(table: table, rowIDs: rowIDs, featureColumnIDs: [featureID], targetColumnID: targetID,
            negativeLabel: "n", positiveLabel: "p")
    }
}

@Test func neuralNetworkExperimentRoundTripsAndCanRetrainAndReevaluateSnapshots() async throws {
    let (table, _, feature, target) = try neuralTable()
    let config = try NeuralBinaryNetworkConfiguration(
        hiddenUnitCount: 4, epochCount: 60, batchSize: 4, learningRate: 0.08, testFraction: 0.25, seed: 91
    )
    let split = try NeuralBinaryNetworkSplit.make(
        table: table, featureColumnIDs: [feature], targetColumnID: target,
        negativeLabel: "low", positiveLabel: "high", testFraction: config.testFraction, seed: config.seed
    )
    let model = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: config)
    let report = try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData)
    let record = try NeuralBinaryNetworkExperimentRecord(split: split, configuration: config, model: model, report: report)
    let bytes = try JSONEncoder().encode(record)
    let restored = try JSONDecoder().decode(NeuralBinaryNetworkExperimentRecord.self, from: bytes)
    #expect(restored == record)
    #expect(try restored.reevaluate(restored.model) == record.report)
    #expect(try await restored.retrain() == record.model)

    let inconsistent = NeuralBinaryNetworkReport(
        rowEvaluations: record.report.rowEvaluations,
        confusionCounts: [[0, 0], [0, 0]], accuracy: 0, meanTestLoss: 0
    )
    #expect(throws: NeuralBinaryNetworkError.inconsistentSnapshot) {
        try NeuralBinaryNetworkExperimentRecord(split: split, configuration: config, model: model, report: inconsistent)
    }
}
