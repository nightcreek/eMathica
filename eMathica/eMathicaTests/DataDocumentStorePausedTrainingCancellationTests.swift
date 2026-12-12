import DataAnalysis
import DataFeature
import Foundation
import Testing
@testable import eMathica

@Suite("Paused neural training cancellation")
@MainActor
struct DataDocumentStorePausedTrainingCancellationTests {
    @Test func unpublishedPauseCheckpointCanBeDiscardedAfterWriteAccessReturns() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("UnpublishedPauseDiscard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let documentURL = directory.appendingPathComponent("Training.emathica")
        let store = DataDocumentStore()
        #expect(store.createClassificationPracticeTable() == nil)
        try await store.save(to: documentURL, directoryURL: directory)
        let originalArchive = try Data(contentsOf: documentURL)
        let feature = try #require(store.table.columns.first(where: { $0.kind == .number }))
        let target = try #require(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { label } else { nil }
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 811
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 811
        )

        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration,
            profile: .highPrecisionCPUFloat64, forDocumentSession: store.documentSessionID
        )
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(5))
        }

        #expect(store.neuralNetworkTrainingState.phase == .failed)
        #expect(store.neuralNetworkTrainingState.canDiscardUnpublishedCheckpoint)
        #expect(!store.neuralNetworkTrainingState.canResume)
        #expect(store.neuralNetworkTrainingCheckpoint != nil)
        #expect(try Data(contentsOf: documentURL) == originalArchive)

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        store.cancelNeuralNetworkTraining()
        #expect(store.neuralNetworkTrainingState.isCancelling)
        #expect(!store.neuralNetworkTrainingState.canDiscardUnpublishedCheckpoint)
        for _ in 0 ..< 1_000 where store.neuralNetworkTrainingState.isCancelling {
            try await Task.sleep(for: .milliseconds(5))
        }

        #expect(store.neuralNetworkTrainingState.phase == .idle)
        #expect(store.neuralNetworkTrainingCheckpoint == nil)
        #expect(store.neuralNetworkTrainingState.diagnostic?.contains("恢复检查点已清除") == true)
        let reopened = DataDocumentStore()
        try reopened.open(from: documentURL, directoryURL: directory)
        #expect(reopened.neuralNetworkTrainingCheckpoint == nil)
        #expect(!reopened.canAutomaticallyResumeNeuralNetworkTraining)
    }

    @Test func cancellingPausedCheckpointClearsItAndRejectsResumeSignals() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PausedTrainingCancellation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let documentURL = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        #expect(store.createClassificationPracticeTable() == nil)
        try await store.save(to: documentURL, directoryURL: directory)
        let feature = try #require(store.table.columns.first(where: { $0.kind == .number }))
        let target = try #require(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { label } else { nil }
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 103
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 103
        )
        store.startNeuralNetworkTraining(
            split: split,
            configuration: configuration,
            profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )

        #expect(await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试暂停态取消"))
        #expect(store.neuralNetworkTrainingState.phase == .paused)
        #expect(store.canAutomaticallyResumeNeuralNetworkTraining)
        try await store.save(to: documentURL, directoryURL: directory)

        store.cancelNeuralNetworkTraining()

        #expect(store.neuralNetworkTrainingState.isCancelling)
        #expect(!store.neuralNetworkTrainingState.canResume)
        #expect(!store.canAutomaticallyResumeNeuralNetworkTraining)
        #expect(!store.resumeNeuralNetworkTrainingForResourceAvailability())

        for _ in 0 ..< 1_000 where store.neuralNetworkTrainingState.isCancelling {
            try await Task.sleep(for: .milliseconds(5))
        }

        #expect(store.neuralNetworkTrainingState.phase == .idle)
        #expect(store.neuralNetworkTrainingCheckpoint == nil)
        #expect(store.neuralNetworkTrainingState.diagnostic?.contains("恢复检查点已清除") == true)
        #expect(store.activeComputeTaskDescription == nil)

        let reopened = DataDocumentStore()
        try reopened.open(from: documentURL, directoryURL: directory)
        #expect(reopened.neuralNetworkTrainingCheckpoint == nil)
        #expect(!reopened.canAutomaticallyResumeNeuralNetworkTraining)
    }
}
