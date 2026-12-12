import DataAnalysis
import DataFeature
import Foundation
import Persistence
import Testing

extension Tag {
    @Tag static var largeCheckpoint: Self
}

@MainActor
struct LargeCheckpointArchiveTests {
    @Test(.tags(.largeCheckpoint))
    func cpuFloat64CheckpointAboveLegacyPartitionLimitSurvivesStoreReopenAndResume() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataLargeCheckpoint-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        #expect(store.createClassificationPracticeTable() == nil)
        try await store.save(to: url, directoryURL: directory)

        let numericColumns = store.table.columns.filter { $0.kind == .number }
        let target = try #require(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            guard case let .category(label) = cell else { return nil }
            return label
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable,
            featureColumnIDs: numericColumns.map(\.id),
            targetColumnID: target.id,
            negativeLabel: try #require(labels.first),
            positiveLabel: try #require(labels.last),
            testFraction: 0.25,
            seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 1_500_000,
            epochCount: 2,
            batchSize: 2,
            learningRate: 0.001,
            testFraction: 0.25,
            seed: 73
        )

        store.startNeuralNetworkTraining(
            split: split,
            configuration: configuration,
            profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        defer { store.cancelNeuralNetworkTraining() }
        store.pauseNeuralNetworkTraining()
        try await waitForCheckpointPause(store)
        #expect(store.neuralNetworkTrainingState.phase == .paused,
                "CPU Float64 must pause at a complete batch and retain its checkpoint.")

        let firstCheckpoint = try #require(store.neuralNetworkTrainingCheckpoint)
        guard case .cpuFloat64 = firstCheckpoint else {
            Issue.record("The large checkpoint must retain the explicitly selected CPU Float64 profile.")
            return
        }
        let firstArchive = try EmathicaDocumentArchive.inspect(from: url)
        let firstPartition = try #require(firstArchive.partitions.first {
            $0.identifier == "data.neural-network-training-checkpoint"
        })
        #expect(firstArchive.version == EmathicaDocumentArchive.currentVersion,
                "A checkpoint above the old partition limit must use archive v2.")
        #expect(firstPartition.version == 3)
        #expect(firstPartition.contentType == "org.emathica.data.neural-network-training-checkpoint+binary")
        #expect(firstPartition.payloadBytes > UInt64(EmathicaDocumentArchive.maximumPayloadBytes))

        let reopened = DataDocumentStore()
        defer { reopened.cancelNeuralNetworkTraining() }
        let opening = Task { try await reopened.openAsynchronously(from: url) }
        await Task.yield()
        #expect(reopened.isOpeningDocument, "Starting a large open must yield the main actor while decoding.")
        try await opening.value
        #expect(reopened.table == store.table)
        #expect(reopened.neuralNetworkTrainingState.phase == .paused)
        #expect(reopened.neuralNetworkTrainingState.executionProfile == .highPrecisionCPUFloat64)
        #expect(reopened.neuralNetworkTrainingState.canResume)
        #expect(reopened.neuralNetworkTrainingCheckpoint == firstCheckpoint)
        try await reopened.save(to: url, directoryURL: directory)

        let firstBatchOffset: Int
        if case let .cpuFloat64(checkpoint) = firstCheckpoint {
            firstBatchOffset = checkpoint.nextBatchOffset
        } else {
            Issue.record("The checkpoint changed precision unexpectedly.")
            return
        }
        reopened.startNeuralNetworkTraining(
            split: split,
            configuration: configuration,
            forDocumentSession: reopened.documentSessionID
        )
        reopened.pauseNeuralNetworkTraining()
        try await waitForCheckpointPause(reopened)
        #expect(reopened.neuralNetworkTrainingState.phase == .paused)

        let secondCheckpoint = try #require(reopened.neuralNetworkTrainingCheckpoint)
        guard case let .cpuFloat64(resumedCheckpoint) = secondCheckpoint else {
            Issue.record("Resume must not change the stored CPU Float64 profile.")
            return
        }
        #expect(resumedCheckpoint.nextBatchOffset > firstBatchOffset,
                "Resuming must advance from the stored batch cursor.")
        #expect(resumedCheckpoint.trainingData == split.trainingData)
        #expect(resumedCheckpoint.configuration == configuration)

        try await reopened.save(to: url, directoryURL: directory)
        let secondArchive = try EmathicaDocumentArchive.inspect(from: url)
        #expect(secondArchive.version == EmathicaDocumentArchive.currentVersion)
        #expect(try #require(secondArchive.partitions.first {
            $0.identifier == "data.neural-network-training-checkpoint"
        }).payloadBytes > UInt64(EmathicaDocumentArchive.maximumPayloadBytes))

        let reopenedAgain = DataDocumentStore()
        try await reopenedAgain.openAsynchronously(from: url)
        #expect(reopenedAgain.neuralNetworkTrainingState.phase == .paused)
        #expect(reopenedAgain.neuralNetworkTrainingState.executionProfile == .highPrecisionCPUFloat64)
        #expect(reopenedAgain.neuralNetworkTrainingCheckpoint == secondCheckpoint)
    }

    @Test(.tags(.largeCheckpoint))
    func asyncOpenFailureLeavesCurrentDocumentUnchanged() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataAsyncOpenFailure-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let invalidURL = directory.appendingPathComponent("Invalid.emathica")
        try Data("not an archive".utf8).write(to: invalidURL)

        let store = DataDocumentStore()
        let originalTable = store.table
        do {
            try await store.openAsynchronously(from: invalidURL)
            Issue.record("An invalid archive must fail to open.")
        } catch {
            #expect(store.table == originalTable)
            #expect(!store.isOpeningDocument)
        }
    }

    private func waitForCheckpointPause(_ store: DataDocumentStore) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(180))
        while store.neuralNetworkTrainingState.phase == .running {
            guard clock.now < deadline else { throw LargeCheckpointTestError.pauseTimedOut }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

private enum LargeCheckpointTestError: Error {
    case pauseTimedOut
}
