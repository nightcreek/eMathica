import Foundation
import Testing
import DataAnalysis
import DataFeature
import PlaneFeatureApple
@testable import eMathica

@Suite("App compute resource coordination")
@MainActor
struct AppComputeResourceCoordinatorTests {
    @Test func planeAdmissionRespectsObservedThermalAndMemoryPressureButAllowsLowPowerInteraction() async {
        let coordinator = AppComputeResourceCoordinator(
            dataStore: eMathica.DataDocumentStore(),
            stableResourceInterval: .milliseconds(1)
        )

        coordinator.handleThermalState(.critical)
        let admittedDuringCriticalThermal = await coordinator.enterPlaneWorkspace()
        #expect(admittedDuringCriticalThermal == false)

        coordinator.handleThermalState(.nominal)
        coordinator.handleMemoryPressure(.warning)
        let admittedDuringElevatedMemoryPressure = await coordinator.enterPlaneWorkspace()
        #expect(admittedDuringElevatedMemoryPressure == false)

        coordinator.handleMemoryPressure(.normal)
        coordinator.handleLowPowerMode(true)
        let admittedDuringLowPowerMode = await coordinator.enterPlaneWorkspace()
        #expect(admittedDuringLowPowerMode)
        coordinator.leavePlaneWorkspace()
        coordinator.handleLowPowerMode(false)
    }

    @Test func stalePlaneWorkspaceCannotReleaseTheCurrentFormulaSelectionActivity() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("StalePlaneWorkspace-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        #expect(store.createClassificationPracticeTable() == nil)
        try await store.save(to: directory.appendingPathComponent("Training.emathica"), directoryURL: directory)
        let feature = try #require(store.table.columns.first(where: { $0.kind == .number }))
        let target = try #require(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { label } else { nil }
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 97
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 97
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )

        let paused = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试工作区信号")
        #expect(paused)
        #expect(store.canAutomaticallyResumeNeuralNetworkTraining)

        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: .milliseconds(10)
        )
        #expect(store.neuralNetworkTrainingState.phase == .paused)

        let oldWorkspace = try #require(await coordinator.enterPlaneWorkspaceSession())
        let oldHandler = coordinator.makePlaneActivityHandler(for: oldWorkspace)
        coordinator.leavePlaneWorkspace(entryID: oldWorkspace)
        let currentWorkspace = try #require(await coordinator.enterPlaneWorkspaceSession())
        let currentHandler = coordinator.makePlaneActivityHandler(for: currentWorkspace)
        currentHandler(.formulaSelection(isActive: true))
        coordinator.trainingStateChanged()

        oldHandler(.formulaSelection(isActive: false))
        coordinator.leavePlaneWorkspace(entryID: oldWorkspace)
        try await Task.sleep(for: .milliseconds(60))

        #expect(store.neuralNetworkTrainingState.phase == .paused,
                "A stale handler or leave callback must not release the current Plane interaction claim.")
        currentHandler(.formulaSelection(isActive: false))
        coordinator.leavePlaneWorkspace(entryID: currentWorkspace)
    }

    @Test func rapidPlaneActivityDoesNotResumeTrainingUntilTheFinalQuietWindow() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoordinatorRapidActivity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        #expect(store.createClassificationPracticeTable() == nil)
        let documentURL = directory.appendingPathComponent("Training.emathica")
        try await store.save(to: documentURL, directoryURL: directory)
        let feature = try #require(store.analysisTable.columns.first(where: { $0.kind == .number }))
        let target = try #require(store.analysisTable.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 149
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 1_000_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 149
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        #expect(await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "连续 Plane 活动测试"))
        try await store.save(to: documentURL, directoryURL: directory)

        let stableInterval = Duration.milliseconds(120)
        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: stableInterval
        )
        let workspaceID = try #require(await coordinator.enterPlaneWorkspaceSession())
        let reportActivity = coordinator.makePlaneActivityHandler(for: workspaceID)

        for _ in 0 ..< 4 {
            reportActivity(.viewportGesture(isActive: true))
            try await Task.sleep(for: .milliseconds(20))
            reportActivity(.viewportGesture(isActive: false))
            try await Task.sleep(for: .milliseconds(20))
            #expect(store.neuralNetworkTrainingState.phase == .paused,
                    "Training must remain yielded while new foreground activity arrives inside the quiet window.")
        }

        for _ in 0 ..< 100 where store.neuralNetworkTrainingState.phase != .running {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.neuralNetworkTrainingState.phase == .running,
                "Training should resume after the final Plane activity has remained quiet long enough.")
        #expect(store.neuralNetworkTrainingState.executionProfile == .highPrecisionCPUFloat64)

        store.cancelNeuralNetworkTraining()
        for _ in 0 ..< 400 where store.neuralNetworkTrainingState.phase != .idle
            && store.neuralNetworkTrainingState.phase != .failed {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(store.neuralNetworkTrainingState.phase == .idle)
        coordinator.leavePlaneWorkspace(entryID: workspaceID)
    }

    @Test func coordinatorDoesNotMislabelNonCheckpointTrainingFailure() throws {
        let store = eMathica.DataDocumentStore()
        #expect(store.createClassificationPracticeTable() == nil)
        let feature = try #require(store.analysisTable.columns.first(where: { $0.kind == .number }))
        let target = try #require(store.analysisTable.columns.first(where: { $0.kind == .category }))
        let labels = Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        }).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable,
            featureColumnIDs: [feature.id],
            targetColumnID: target.id,
            negativeLabel: try #require(labels.first),
            positiveLabel: try #require(labels.last),
            testFraction: 0.25,
            seed: 11
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: Int.max,
            epochCount: 1,
            batchSize: 1,
            seed: 11
        )
        store.startNeuralNetworkTraining(
            split: split,
            configuration: configuration,
            profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        #expect(store.neuralNetworkTrainingState.phase == .failed)
        #expect(store.neuralNetworkTrainingState.diagnostic?.contains("无法估算训练工作区") == true)

        let coordinator = AppComputeResourceCoordinator(dataStore: store)
        coordinator.trainingStateChanged()

        #expect(coordinator.statusMessage == "Data 训练无法继续，请在 Data 中查看具体诊断。")
        #expect(store.neuralNetworkTrainingState.diagnostic?.contains("无法估算训练工作区") == true)
    }

    @Test func cancellationInvalidatesQueuedAutomaticResume() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoordinatorCancelResume-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        #expect(store.createClassificationPracticeTable() == nil)
        let documentURL = directory.appendingPathComponent("Training.emathica")
        try await store.save(to: documentURL, directoryURL: directory)
        let feature = try #require(store.analysisTable.columns.first(where: { $0.kind == .number }))
        let target = try #require(store.analysisTable.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable,
            featureColumnIDs: [feature.id],
            targetColumnID: target.id,
            negativeLabel: try #require(labels.first),
            positiveLabel: try #require(labels.last),
            testFraction: 0.25,
            seed: 127
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 127
        )
        store.startNeuralNetworkTraining(
            split: split,
            configuration: configuration,
            profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        #expect(await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "排队恢复竞争测试"))
        #expect(store.canAutomaticallyResumeNeuralNetworkTraining)
        try await store.save(to: documentURL, directoryURL: directory)

        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: .milliseconds(100)
        )
        let workspaceID = try #require(await coordinator.enterPlaneWorkspaceSession())
        let reportActivity = coordinator.makePlaneActivityHandler(for: workspaceID)
        reportActivity(.viewportGesture(isActive: true))
        reportActivity(.viewportGesture(isActive: false))
        store.cancelNeuralNetworkTraining()

        for _ in 0 ..< 400 where store.neuralNetworkTrainingState.isCancelling {
            try await Task.sleep(for: .milliseconds(5))
        }
        try await Task.sleep(for: .milliseconds(150))

        #expect(store.neuralNetworkTrainingState.phase == .idle)
        #expect(!store.isNeuralNetworkTrainingRunning)
        #expect(!store.canAutomaticallyResumeNeuralNetworkTraining)
        coordinator.leavePlaneWorkspace(entryID: workspaceID)
    }

    @Test func coordinatorReleaseCancelsPendingResumePermission() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoordinatorReleaseResume-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        #expect(store.createClassificationPracticeTable() == nil)
        let documentURL = directory.appendingPathComponent("Training.emathica")
        try await store.save(to: documentURL, directoryURL: directory)
        let feature = try #require(store.analysisTable.columns.first(where: { $0.kind == .number }))
        let target = try #require(store.analysisTable.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable,
            featureColumnIDs: [feature.id],
            targetColumnID: target.id,
            negativeLabel: try #require(labels.first),
            positiveLabel: try #require(labels.last),
            testFraction: 0.25,
            seed: 131
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 131
        )
        store.startNeuralNetworkTraining(
            split: split,
            configuration: configuration,
            profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        #expect(await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "协调器释放测试"))
        try await store.save(to: documentURL, directoryURL: directory)

        weak var releasedCoordinator: AppComputeResourceCoordinator?
        do {
            let coordinator = AppComputeResourceCoordinator(
                dataStore: store, stableResourceInterval: .milliseconds(100)
            )
            releasedCoordinator = coordinator
            #expect(await coordinator.enterPlaneWorkspace())
        }

        #expect(releasedCoordinator == nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(store.neuralNetworkTrainingState.phase == .paused)
        #expect(!store.isNeuralNetworkTrainingRunning)
        #expect(store.canAutomaticallyResumeNeuralNetworkTraining)
    }
}
