import Foundation
import CryptoKit

public enum NeuralBinaryNetworkError: Error, Equatable, Sendable {
    case noFeatures
    case invalidConfiguration
    case missingColumn(ColumnID)
    case wrongFeatureKind(ColumnID)
    case wrongTargetKind(ColumnID)
    case duplicateFeature(ColumnID)
    case emptyRows
    case missingFeature(RowID, ColumnID)
    case invalidFeature(RowID, ColumnID)
    case missingTarget(RowID, ColumnID)
    case invalidTarget(RowID, ColumnID)
    case unexpectedLabel(RowID, String)
    case tooFewRowsForClass(String)
    case inconsistentSnapshot
    case invalidCheckpoint
    case incompatibleExecutionProfile
    case gpuDeviceUnavailable
    case float32FeatureOutOfRange(ColumnID)
    case memoryEstimateOverflow
    case numericalFailure
}

public enum NeuralBinaryNetworkComputeBackend: String, Codable, Equatable, Sendable {
    case swiftScalarCPU
    case accelerateCPU
    case mpsGraphGPU
}

public enum NeuralBinaryNetworkNumericType: String, Codable, Equatable, Sendable {
    case float64
    case float32
}

/// Stable execution identity used to decide whether a saved run may be resumed.
public struct NeuralBinaryNetworkExecutionDescriptor: Codable, Equatable, Sendable {
    public let backend: NeuralBinaryNetworkComputeBackend
    public let numericType: NeuralBinaryNetworkNumericType
    public let implementationVersion: String
    public let modelAlgorithmVersion: String
    public let optimizerVersion: String
    public let deviceIdentifier: String?

    public init(
        backend: NeuralBinaryNetworkComputeBackend, numericType: NeuralBinaryNetworkNumericType,
        implementationVersion: String, modelAlgorithmVersion: String, optimizerVersion: String,
        deviceIdentifier: String? = nil
    ) {
        self.backend = backend
        self.numericType = numericType
        self.implementationVersion = implementationVersion
        self.modelAlgorithmVersion = modelAlgorithmVersion
        self.optimizerVersion = optimizerVersion
        self.deviceIdentifier = deviceIdentifier
    }

    public static let swiftScalarCPUFloat64 = Self(
        backend: .swiftScalarCPU, numericType: .float64,
        implementationVersion: "DataAnalysis.NeuralBinaryNetwork.SwiftScalarCPU.v1",
        modelAlgorithmVersion: "DataAnalysis.NeuralBinaryNetwork.tanh-sigmoid-SGD.v1",
        optimizerVersion: "DataAnalysis.NeuralBinaryNetwork.StatelessMiniBatchSGD.v1"
    )

    public static func mpsGraphGPUFloat32(deviceRegistryID: UInt64) -> Self {
        Self(
            backend: .mpsGraphGPU, numericType: .float32,
            implementationVersion: NeuralBinaryNetworkMPSGraph.implementationVersion,
            modelAlgorithmVersion: "DataAnalysis.NeuralBinaryNetwork.tanh-sigmoid-SGD.v1",
            optimizerVersion: "DataAnalysis.NeuralBinaryNetwork.StatelessMiniBatchSGD.Float32.v1",
            deviceIdentifier: String(deviceRegistryID)
        )
    }

    fileprivate var isImplemented: Bool { self == Self.swiftScalarCPUFloat64 }
}

/// The current optimizer has no momentum or accumulator tensors; update count is its complete evolving state.
public struct NeuralBinaryNetworkOptimizerCheckpoint: Codable, Equatable, Sendable {
    public let implementationVersion: String
    public let completedUpdates: Int

    init(
        implementationVersion: String = NeuralBinaryNetworkExecutionDescriptor.swiftScalarCPUFloat64.optimizerVersion,
        completedUpdates: Int
    ) {
        self.implementationVersion = implementationVersion
        self.completedUpdates = completedUpdates
    }
}

/// Configuration for a one-hidden-layer tanh/sigmoid classifier.
public struct NeuralBinaryNetworkConfiguration: Codable, Equatable, Sendable {
    public let hiddenUnitCount: Int
    public let epochCount: Int
    public let batchSize: Int
    public let learningRate: Double
    public let testFraction: Double
    public let seed: UInt64

    public init(
        hiddenUnitCount: Int = 8,
        epochCount: Int = 100,
        batchSize: Int = 16,
        learningRate: Double = 0.01,
        testFraction: Double = 0.25,
        seed: UInt64 = 1
    ) throws {
        guard hiddenUnitCount > 0, epochCount > 0, batchSize > 0,
              learningRate.isFinite, learningRate > 0,
              testFraction.isFinite, testFraction > 0, testFraction < 1 else {
            throw NeuralBinaryNetworkError.invalidConfiguration
        }
        self.hiddenUnitCount = hiddenUnitCount
        self.epochCount = epochCount
        self.batchSize = batchSize
        self.learningRate = learningRate
        self.testFraction = testFraction
        self.seed = seed
    }

    private enum CodingKeys: String, CodingKey {
        case hiddenUnitCount, epochCount, batchSize, learningRate, testFraction, seed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                hiddenUnitCount: c.decode(Int.self, forKey: .hiddenUnitCount),
                epochCount: c.decode(Int.self, forKey: .epochCount),
                batchSize: c.decode(Int.self, forKey: .batchSize),
                learningRate: c.decode(Double.self, forKey: .learningRate),
                testFraction: c.decode(Double.self, forKey: .testFraction),
                seed: c.decode(UInt64.self, forKey: .seed)
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .hiddenUnitCount, in: c, debugDescription: "Invalid neural-network configuration.")
        }
    }
}

/// A checked estimate of model parameters and batch activations, excluding source snapshots and runtime overhead.
public struct NeuralBinaryNetworkMemoryEstimate: Equatable, Sendable {
    public let parameterCount: Int
    public let batchActivationCount: Int
    public let normalizedTrainingValueCount: Int
    public let estimatedBytes: Int

    public static func estimate(featureCount: Int, rowCount: Int, hiddenUnitCount: Int, batchSize: Int) throws -> Self {
        guard featureCount > 0, rowCount > 0, hiddenUnitCount > 0, batchSize > 0 else {
            throw NeuralBinaryNetworkError.invalidConfiguration
        }
        func multiply(_ a: Int, _ b: Int) throws -> Int {
            let (value, overflow) = a.multipliedReportingOverflow(by: b)
            guard !overflow else { throw NeuralBinaryNetworkError.memoryEstimateOverflow }
            return value
        }
        func add(_ a: Int, _ b: Int) throws -> Int {
            let (value, overflow) = a.addingReportingOverflow(b)
            guard !overflow else { throw NeuralBinaryNetworkError.memoryEstimateOverflow }
            return value
        }
        let inputWeights = try multiply(featureCount, hiddenUnitCount)
        let parameters = try add(try add(inputWeights, hiddenUnitCount), try add(hiddenUnitCount, 1))
        let activations = try multiply(batchSize, try add(hiddenUnitCount, featureCount))
        let normalizedValues = try multiply(rowCount, featureCount)
        // Parameters, one same-sized gradient set, and one update workspace coexist during a batch.
        let parameterWorkspace = try multiply(parameters, 3)
        let scalars = try add(try add(parameterWorkspace, activations), normalizedValues)
        return Self(
            parameterCount: parameters,
            batchActivationCount: activations,
            normalizedTrainingValueCount: normalizedValues,
            estimatedBytes: try multiply(scalars, MemoryLayout<Double>.stride)
        )
    }
}

/// Immutable finite table snapshot used by the neural learner.
struct NeuralBinaryNetworkDataArchiveReference: Codable, Equatable, Sendable {
    let featureColumnIDs: [ColumnID]
    let featureNames: [String]
    let labels: [String]
    let rowIDs: [RowID]
    let targetColumnID: ColumnID
    let negativeLabel: String
    let positiveLabel: String
    let sourceDigest: String
}

public struct NeuralBinaryNetworkData: Codable, Equatable, Sendable {
    /// When present on a persistence codec, checkpoint snapshots are represented by stable row/column
    /// identity plus a digest and reconstructed from the document's authoritative table.
    public static let archiveTableCodingUserInfoKey = CodingUserInfoKey(rawValue: "org.emathica.data.neural-network.archive-table")!
    public let featureColumnIDs: [ColumnID]
    public let featureNames: [String]
    public let featureRows: [[Double]]
    public let labels: [String]
    public let rowIDs: [RowID]
    public let targetColumnID: ColumnID
    public let negativeLabel: String
    public let positiveLabel: String
    /// Present only when decoded from a document-bound checkpoint representation.
    let archiveSourceDigest: String?

    public init(
        table: DataTable,
        rowIDs: [RowID],
        featureColumnIDs: [ColumnID],
        targetColumnID: ColumnID,
        negativeLabel: String,
        positiveLabel: String
    ) throws {
        guard !featureColumnIDs.isEmpty else { throw NeuralBinaryNetworkError.noFeatures }
        guard !rowIDs.isEmpty else { throw NeuralBinaryNetworkError.emptyRows }
        guard negativeLabel != positiveLabel, !negativeLabel.isEmpty, !positiveLabel.isEmpty else {
            throw NeuralBinaryNetworkError.invalidConfiguration
        }
        var ids = Set<ColumnID>()
        for id in featureColumnIDs where !ids.insert(id).inserted { throw NeuralBinaryNetworkError.duplicateFeature(id) }
        guard let target = table.columns.first(where: { $0.id == targetColumnID }) else {
            throw NeuralBinaryNetworkError.missingColumn(targetColumnID)
        }
        guard target.kind == .category else { throw NeuralBinaryNetworkError.wrongTargetKind(targetColumnID) }
        let features = try featureColumnIDs.map { id -> DataColumn in
            guard let column = table.columns.first(where: { $0.id == id }) else { throw NeuralBinaryNetworkError.missingColumn(id) }
            guard column.kind == .number else { throw NeuralBinaryNetworkError.wrongFeatureKind(id) }
            return column
        }
        var matrix: [[Double]] = []
        var selectedLabels: [String] = []
        var seenRows = Set<RowID>()
        var rowIndexes: [RowID: Int] = [:]
        rowIndexes.reserveCapacity(table.rowIDs.count)
        for (index, id) in table.rowIDs.enumerated() {
            rowIndexes[id] = index
        }
        for rowID in rowIDs {
            guard seenRows.insert(rowID).inserted, let rowIndex = rowIndexes[rowID] else {
                throw NeuralBinaryNetworkError.inconsistentSnapshot
            }
            var row: [Double] = []
            for feature in features {
                switch feature.cells[rowIndex] {
                case let .number(value): row.append(value)
                case .missing: throw NeuralBinaryNetworkError.missingFeature(rowID, feature.id)
                case .invalid: throw NeuralBinaryNetworkError.invalidFeature(rowID, feature.id)
                default: throw NeuralBinaryNetworkError.wrongFeatureKind(feature.id)
                }
            }
            switch target.cells[rowIndex] {
            case let .category(label) where label == negativeLabel || label == positiveLabel:
                selectedLabels.append(label)
            case let .category(label): throw NeuralBinaryNetworkError.unexpectedLabel(rowID, label)
            case .missing: throw NeuralBinaryNetworkError.missingTarget(rowID, targetColumnID)
            case .invalid: throw NeuralBinaryNetworkError.invalidTarget(rowID, targetColumnID)
            default: throw NeuralBinaryNetworkError.wrongTargetKind(targetColumnID)
            }
            matrix.append(row)
        }
        guard selectedLabels.contains(negativeLabel) else { throw NeuralBinaryNetworkError.tooFewRowsForClass(negativeLabel) }
        guard selectedLabels.contains(positiveLabel) else { throw NeuralBinaryNetworkError.tooFewRowsForClass(positiveLabel) }
        featureRows = matrix
        labels = selectedLabels
        self.rowIDs = rowIDs
        self.featureColumnIDs = featureColumnIDs
        featureNames = features.map(\.name)
        self.targetColumnID = targetColumnID
        self.negativeLabel = negativeLabel
        self.positiveLabel = positiveLabel
        archiveSourceDigest = nil
    }

    init(
        featureColumnIDs: [ColumnID], featureNames: [String], featureRows: [[Double]], labels: [String],
        rowIDs: [RowID], targetColumnID: ColumnID, negativeLabel: String, positiveLabel: String
    ) throws {
        guard !featureColumnIDs.isEmpty, featureColumnIDs.count == featureNames.count,
              !featureRows.isEmpty, featureRows.count == labels.count, labels.count == rowIDs.count,
              !negativeLabel.isEmpty, !positiveLabel.isEmpty, negativeLabel != positiveLabel,
              labels.contains(negativeLabel), labels.contains(positiveLabel),
              Set(featureColumnIDs).count == featureColumnIDs.count, Set(rowIDs).count == rowIDs.count,
              featureRows.allSatisfy({ $0.count == featureNames.count && $0.allSatisfy(\.isFinite) }),
              labels.allSatisfy({ $0 == negativeLabel || $0 == positiveLabel }) else {
            throw NeuralBinaryNetworkError.inconsistentSnapshot
        }
        self.featureColumnIDs = featureColumnIDs
        self.featureNames = featureNames
        self.featureRows = featureRows
        self.labels = labels
        self.rowIDs = rowIDs
        self.targetColumnID = targetColumnID
        self.negativeLabel = negativeLabel
        self.positiveLabel = positiveLabel
        archiveSourceDigest = nil
    }

    private enum CodingKeys: String, CodingKey {
        case featureColumnIDs, featureNames, featureRows, labels, rowIDs, targetColumnID, negativeLabel, positiveLabel, sourceDigest
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        do {
            if !c.contains(.featureRows) || !c.contains(.labels) {
                guard let table = decoder.userInfo[Self.archiveTableCodingUserInfoKey] as? DataTable else {
                    throw NeuralBinaryNetworkError.inconsistentSnapshot
                }
                let restored = try Self(
                    table: table,
                    rowIDs: c.decode([RowID].self, forKey: .rowIDs),
                    featureColumnIDs: c.decode([ColumnID].self, forKey: .featureColumnIDs),
                    targetColumnID: c.decode(ColumnID.self, forKey: .targetColumnID),
                    negativeLabel: c.decode(String.self, forKey: .negativeLabel),
                    positiveLabel: c.decode(String.self, forKey: .positiveLabel)
                )
                let digest = try c.decode(String.self, forKey: .sourceDigest)
                guard digest.count == 64, digest.allSatisfy(\.isHexDigit) else {
                    throw NeuralBinaryNetworkError.inconsistentSnapshot
                }
                guard restored.featureNames == (try c.decode([String].self, forKey: .featureNames)),
                      restored.labels == (try c.decode([String].self, forKey: .labels)) else {
                    throw NeuralBinaryNetworkError.inconsistentSnapshot
                }
                self = Self(
                    featureColumnIDs: restored.featureColumnIDs, featureNames: restored.featureNames,
                    featureRows: restored.featureRows, labels: restored.labels, rowIDs: restored.rowIDs,
                    targetColumnID: restored.targetColumnID, negativeLabel: restored.negativeLabel,
                    positiveLabel: restored.positiveLabel, archiveSourceDigest: digest
                )
                return
            }
            try self.init(
                featureColumnIDs: c.decode([ColumnID].self, forKey: .featureColumnIDs),
                featureNames: c.decode([String].self, forKey: .featureNames),
                featureRows: c.decode([[Double]].self, forKey: .featureRows),
                labels: c.decode([String].self, forKey: .labels), rowIDs: c.decode([RowID].self, forKey: .rowIDs),
                targetColumnID: c.decode(ColumnID.self, forKey: .targetColumnID),
                negativeLabel: c.decode(String.self, forKey: .negativeLabel),
                positiveLabel: c.decode(String.self, forKey: .positiveLabel)
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .featureRows, in: c, debugDescription: "Invalid neural-network data snapshot.")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if encoder.userInfo[Self.archiveTableCodingUserInfoKey] is DataTable {
            try c.encode(featureColumnIDs, forKey: .featureColumnIDs)
            try c.encode(featureNames, forKey: .featureNames)
            try c.encode(labels, forKey: .labels)
            try c.encode(rowIDs, forKey: .rowIDs)
            try c.encode(targetColumnID, forKey: .targetColumnID)
            try c.encode(negativeLabel, forKey: .negativeLabel)
            try c.encode(positiveLabel, forKey: .positiveLabel)
            try c.encode(archiveSourceDigest ?? Self.sourceDigest(for: self), forKey: .sourceDigest)
        } else {
            try c.encode(featureColumnIDs, forKey: .featureColumnIDs)
            try c.encode(featureNames, forKey: .featureNames)
            try c.encode(featureRows, forKey: .featureRows)
            try c.encode(labels, forKey: .labels)
            try c.encode(rowIDs, forKey: .rowIDs)
            try c.encode(targetColumnID, forKey: .targetColumnID)
            try c.encode(negativeLabel, forKey: .negativeLabel)
            try c.encode(positiveLabel, forKey: .positiveLabel)
        }
    }

    public func matchesArchivedSource() -> Bool {
        guard let archiveSourceDigest else { return true }
        return Self.sourceDigest(for: self) == archiveSourceDigest
    }

    func archivedReference() -> NeuralBinaryNetworkDataArchiveReference {
        NeuralBinaryNetworkDataArchiveReference(
            featureColumnIDs: featureColumnIDs, featureNames: featureNames, labels: labels, rowIDs: rowIDs,
            targetColumnID: targetColumnID, negativeLabel: negativeLabel, positiveLabel: positiveLabel,
            sourceDigest: archiveSourceDigest ?? Self.sourceDigest(for: self)
        )
    }

    static func restoring(
        _ reference: NeuralBinaryNetworkDataArchiveReference, from table: DataTable
    ) throws -> Self {
        guard reference.sourceDigest.count == 64, reference.sourceDigest.allSatisfy(\.isHexDigit) else {
            throw NeuralBinaryNetworkError.inconsistentSnapshot
        }
        let rebuilt = try Self(
            table: table, rowIDs: reference.rowIDs, featureColumnIDs: reference.featureColumnIDs,
            targetColumnID: reference.targetColumnID, negativeLabel: reference.negativeLabel,
            positiveLabel: reference.positiveLabel
        )
        guard rebuilt.featureNames == reference.featureNames, rebuilt.labels == reference.labels else {
            throw NeuralBinaryNetworkError.inconsistentSnapshot
        }
        return Self(
            featureColumnIDs: rebuilt.featureColumnIDs, featureNames: rebuilt.featureNames,
            featureRows: rebuilt.featureRows, labels: rebuilt.labels, rowIDs: rebuilt.rowIDs,
            targetColumnID: rebuilt.targetColumnID, negativeLabel: rebuilt.negativeLabel,
            positiveLabel: rebuilt.positiveLabel, archiveSourceDigest: reference.sourceDigest
        )
    }

    private init(
        featureColumnIDs: [ColumnID], featureNames: [String], featureRows: [[Double]], labels: [String],
        rowIDs: [RowID], targetColumnID: ColumnID, negativeLabel: String, positiveLabel: String,
        archiveSourceDigest: String?
    ) {
        self.featureColumnIDs = featureColumnIDs
        self.featureNames = featureNames
        self.featureRows = featureRows
        self.labels = labels
        self.rowIDs = rowIDs
        self.targetColumnID = targetColumnID
        self.negativeLabel = negativeLabel
        self.positiveLabel = positiveLabel
        self.archiveSourceDigest = archiveSourceDigest
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.featureColumnIDs == rhs.featureColumnIDs && lhs.featureNames == rhs.featureNames
            && lhs.featureRows == rhs.featureRows && lhs.labels == rhs.labels && lhs.rowIDs == rhs.rowIDs
            && lhs.targetColumnID == rhs.targetColumnID && lhs.negativeLabel == rhs.negativeLabel
            && lhs.positiveLabel == rhs.positiveLabel
    }

    private static func sourceDigest(for data: Self) -> String {
        var hasher = SHA256()
        var buffer: [UInt8] = []
        buffer.reserveCapacity(64 * 1024)
        func flush(_ buffer: inout [UInt8], into hasher: inout SHA256) {
            guard !buffer.isEmpty else { return }
            hasher.update(data: Data(buffer))
            buffer.removeAll(keepingCapacity: true)
        }
        func append(_ value: String, to buffer: inout [UInt8], hasher: inout SHA256) {
            let bytes = Array(value.utf8)
            var length = UInt64(bytes.count).littleEndian
            withUnsafeBytes(of: &length) { buffer.append(contentsOf: $0) }
            buffer.append(contentsOf: bytes)
            if buffer.count >= 64 * 1024 { flush(&buffer, into: &hasher) }
        }
        func append(_ value: UInt64, to buffer: inout [UInt8], hasher: inout SHA256) {
            var encoded = value.littleEndian
            withUnsafeBytes(of: &encoded) { buffer.append(contentsOf: $0) }
            if buffer.count >= 64 * 1024 { flush(&buffer, into: &hasher) }
        }
        append("emathica-neural-training-data-v1", to: &buffer, hasher: &hasher)
        append(UInt64(data.featureColumnIDs.count), to: &buffer, hasher: &hasher)
        for id in data.featureColumnIDs { append(id.rawValue, to: &buffer, hasher: &hasher) }
        append(UInt64(data.featureNames.count), to: &buffer, hasher: &hasher)
        for name in data.featureNames { append(name, to: &buffer, hasher: &hasher) }
        append(data.targetColumnID.rawValue, to: &buffer, hasher: &hasher)
        append(data.negativeLabel, to: &buffer, hasher: &hasher)
        append(data.positiveLabel, to: &buffer, hasher: &hasher)
        append(UInt64(data.rowIDs.count), to: &buffer, hasher: &hasher)
        for index in data.rowIDs.indices {
            append(data.rowIDs[index].rawValue, to: &buffer, hasher: &hasher)
            append(data.labels[index], to: &buffer, hasher: &hasher)
            append(UInt64(data.featureRows[index].count), to: &buffer, hasher: &hasher)
            for value in data.featureRows[index] {
                var bits = value.bitPattern.littleEndian
                withUnsafeBytes(of: &bits) { buffer.append(contentsOf: $0) }
                if buffer.count >= 64 * 1024 { flush(&buffer, into: &hasher) }
            }
        }
        flush(&buffer, into: &hasher)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

public struct NeuralBinaryNetworkProgress: Equatable, Sendable {
    public let completedEpochs: Int
    public let epochCount: Int
    public let meanTrainingLoss: Double

    public init(completedEpochs: Int, epochCount: Int, meanTrainingLoss: Double) {
        self.completedEpochs = completedEpochs
        self.epochCount = epochCount
        self.meanTrainingLoss = meanTrainingLoss
    }
}

/// A versioned training state captured after a completed mini-batch.
public struct NeuralBinaryNetworkTrainingCheckpoint: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let legacySchemaVersion = 0

    /// Version of the serialized checkpoint shape; schema 0 denotes the original unversioned CPU payload.
    public let schemaVersion: Int
    public let algorithmVersion: String
    public let execution: NeuralBinaryNetworkExecutionDescriptor
    public let optimizer: NeuralBinaryNetworkOptimizerCheckpoint
    public let trainingData: NeuralBinaryNetworkData
    public let configuration: NeuralBinaryNetworkConfiguration
    public let featureMagnitudes: [Double]
    public let featureMeansInMagnitudeUnits: [Double]
    public let featureScalesInMagnitudeUnits: [Double]
    public let inputWeights: [[Double]]
    public let hiddenBiases: [Double]
    public let outputWeights: [Double]
    public let outputBias: Double
    public let epochIndex: Int
    public let shuffledRowOrder: [Int]
    public let nextBatchOffset: Int
    public let randomGeneratorState: UInt64
    public let completedEpochs: Int
    public let finalTrainingLoss: Double

    init(
        trainingData: NeuralBinaryNetworkData, configuration: NeuralBinaryNetworkConfiguration,
        featureMagnitudes: [Double], featureMeansInMagnitudeUnits: [Double], featureScalesInMagnitudeUnits: [Double],
        inputWeights: [[Double]], hiddenBiases: [Double], outputWeights: [Double], outputBias: Double,
        epochIndex: Int, shuffledRowOrder: [Int], nextBatchOffset: Int, randomGeneratorState: UInt64,
        completedEpochs: Int, finalTrainingLoss: Double,
        schemaVersion: Int = currentSchemaVersion,
        execution: NeuralBinaryNetworkExecutionDescriptor = .swiftScalarCPUFloat64,
        optimizer: NeuralBinaryNetworkOptimizerCheckpoint? = nil, validateSnapshot: Bool = false
    ) throws {
        guard schemaVersion == Self.legacySchemaVersion || schemaVersion == Self.currentSchemaVersion,
              epochIndex >= 0, epochIndex < configuration.epochCount,
              nextBatchOffset >= 0, nextBatchOffset <= shuffledRowOrder.count,
              nextBatchOffset == shuffledRowOrder.count || nextBatchOffset.isMultiple(of: configuration.batchSize),
              shuffledRowOrder.count == trainingData.featureRows.count,
              (!validateSnapshot || Set(shuffledRowOrder) == Set(trainingData.featureRows.indices)),
              completedEpochs == epochIndex,
              featureMagnitudes.count == trainingData.featureNames.count,
              featureMeansInMagnitudeUnits.count == trainingData.featureNames.count,
              featureScalesInMagnitudeUnits.count == trainingData.featureNames.count,
              inputWeights.count == configuration.hiddenUnitCount,
              inputWeights.allSatisfy({ $0.count == trainingData.featureNames.count }),
              hiddenBiases.count == configuration.hiddenUnitCount,
              outputWeights.count == configuration.hiddenUnitCount,
              (!validateSnapshot || ((featureMagnitudes + featureMeansInMagnitudeUnits + featureScalesInMagnitudeUnits + inputWeights.flatMap { $0 } + hiddenBiases + outputWeights + [outputBias, finalTrainingLoss]).allSatisfy(\.isFinite)
                  && featureMagnitudes.allSatisfy({ $0 > 0 }) && featureScalesInMagnitudeUnits.allSatisfy({ $0 > 0 })
                  && finalTrainingLoss >= 0)) else {
            throw NeuralBinaryNetworkError.invalidCheckpoint
        }
        guard execution.isImplemented, execution.modelAlgorithmVersion == NeuralBinaryNetworkTrainer.algorithmVersion,
              execution.optimizerVersion == NeuralBinaryNetworkExecutionDescriptor.swiftScalarCPUFloat64.optimizerVersion,
              optimizer?.implementationVersion == nil
                  || optimizer?.implementationVersion == execution.optimizerVersion,
              (optimizer?.completedUpdates ?? 0) == Self.expectedUpdates(
                  epochIndex: epochIndex, batchOffset: nextBatchOffset,
                  rowCount: shuffledRowOrder.count, batchSize: configuration.batchSize
              ) else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        self.schemaVersion = schemaVersion
        algorithmVersion = NeuralBinaryNetworkTrainer.algorithmVersion
        self.execution = execution
        self.optimizer = optimizer ?? NeuralBinaryNetworkOptimizerCheckpoint(completedUpdates: Self.expectedUpdates(
            epochIndex: epochIndex, batchOffset: nextBatchOffset,
            rowCount: shuffledRowOrder.count, batchSize: configuration.batchSize
        ))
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
        case schemaVersion, algorithmVersion, trainingData, configuration, featureMagnitudes, featureMeansInMagnitudeUnits,
             featureScalesInMagnitudeUnits, inputWeights, hiddenBiases, outputWeights, outputBias,
             epochIndex, shuffledRowOrder, nextBatchOffset, randomGeneratorState, completedEpochs, finalTrainingLoss,
             execution, optimizer
    }

    private static func expectedUpdates(epochIndex: Int, batchOffset: Int, rowCount: Int, batchSize: Int) -> Int {
        let batchesPerEpoch = rowCount / batchSize + (rowCount.isMultiple(of: batchSize) ? 0 : 1)
        let currentEpochBatches = batchOffset / batchSize + (batchOffset.isMultiple(of: batchSize) ? 0 : 1)
        let (previousUpdates, overflow) = epochIndex.multipliedReportingOverflow(by: batchesPerEpoch)
        let (updates, additionOverflow) = previousUpdates.addingReportingOverflow(currentEpochBatches)
        guard !overflow, !additionOverflow else { return -1 }
        return updates
    }

    public init(from decoder: Decoder) throws {
        try self.init(from: decoder, requiringExplicitSchema: false)
    }

    init(from decoder: Decoder, requiringExplicitSchema: Bool) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        do {
            let encodedSchemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion)
            guard !requiringExplicitSchema || encodedSchemaVersion == Self.currentSchemaVersion else {
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
            if let encodedSchemaVersion {
                guard encodedSchemaVersion == Self.currentSchemaVersion else {
                    throw NeuralBinaryNetworkError.invalidCheckpoint
                }
            }
            let schemaVersion = encodedSchemaVersion ?? Self.legacySchemaVersion
            let version = try c.decode(String.self, forKey: .algorithmVersion)
            guard version == NeuralBinaryNetworkTrainer.algorithmVersion else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            let data = try c.decode(NeuralBinaryNetworkData.self, forKey: .trainingData)
            let configuration = try c.decode(NeuralBinaryNetworkConfiguration.self, forKey: .configuration)
            let epochIndex = try c.decode(Int.self, forKey: .epochIndex)
            let rowOrder = try c.decode([Int].self, forKey: .shuffledRowOrder)
            let nextOffset = try c.decode(Int.self, forKey: .nextBatchOffset)
            let execution: NeuralBinaryNetworkExecutionDescriptor
            let updates: NeuralBinaryNetworkOptimizerCheckpoint
            if schemaVersion == Self.legacySchemaVersion {
                execution = try c.decodeIfPresent(NeuralBinaryNetworkExecutionDescriptor.self, forKey: .execution) ?? .swiftScalarCPUFloat64
                updates = try c.decodeIfPresent(NeuralBinaryNetworkOptimizerCheckpoint.self, forKey: .optimizer)
                    ?? NeuralBinaryNetworkOptimizerCheckpoint(completedUpdates: Self.expectedUpdates(
                    epochIndex: epochIndex, batchOffset: nextOffset,
                    rowCount: rowOrder.count, batchSize: configuration.batchSize
                ))
            } else {
                execution = try c.decode(NeuralBinaryNetworkExecutionDescriptor.self, forKey: .execution)
                updates = try c.decode(NeuralBinaryNetworkOptimizerCheckpoint.self, forKey: .optimizer)
            }
            try self.init(
                trainingData: data,
                configuration: configuration,
                featureMagnitudes: c.decode([Double].self, forKey: .featureMagnitudes),
                featureMeansInMagnitudeUnits: c.decode([Double].self, forKey: .featureMeansInMagnitudeUnits),
                featureScalesInMagnitudeUnits: c.decode([Double].self, forKey: .featureScalesInMagnitudeUnits),
                inputWeights: c.decode([[Double]].self, forKey: .inputWeights),
                hiddenBiases: c.decode([Double].self, forKey: .hiddenBiases),
                outputWeights: c.decode([Double].self, forKey: .outputWeights),
                outputBias: c.decode(Double.self, forKey: .outputBias),
                epochIndex: epochIndex,
                shuffledRowOrder: rowOrder,
                nextBatchOffset: nextOffset,
                randomGeneratorState: c.decode(UInt64.self, forKey: .randomGeneratorState),
                completedEpochs: c.decode(Int.self, forKey: .completedEpochs),
                finalTrainingLoss: c.decode(Double.self, forKey: .finalTrainingLoss),
                schemaVersion: schemaVersion, execution: execution,
                optimizer: updates, validateSnapshot: true
            )
        } catch let error as DecodingError {
            throw error
        } catch NeuralBinaryNetworkError.invalidCheckpoint {
            throw DecodingError.dataCorrupted(.init(
                codingPath: c.codingPath,
                debugDescription: "Neural-network checkpoint failed structural or execution-compatibility validation."
            ))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        // Decoding a legacy payload upgrades it in memory; every new write uses the current schema.
        try c.encode(Self.currentSchemaVersion, forKey: .schemaVersion)
        try c.encode(algorithmVersion, forKey: .algorithmVersion)
        try c.encode(execution, forKey: .execution)
        try c.encode(optimizer, forKey: .optimizer)
        try c.encode(trainingData, forKey: .trainingData)
        try c.encode(configuration, forKey: .configuration)
        try c.encode(featureMagnitudes, forKey: .featureMagnitudes)
        try c.encode(featureMeansInMagnitudeUnits, forKey: .featureMeansInMagnitudeUnits)
        try c.encode(featureScalesInMagnitudeUnits, forKey: .featureScalesInMagnitudeUnits)
        try c.encode(inputWeights, forKey: .inputWeights)
        try c.encode(hiddenBiases, forKey: .hiddenBiases)
        try c.encode(outputWeights, forKey: .outputWeights)
        try c.encode(outputBias, forKey: .outputBias)
        try c.encode(epochIndex, forKey: .epochIndex)
        try c.encode(shuffledRowOrder, forKey: .shuffledRowOrder)
        try c.encode(nextBatchOffset, forKey: .nextBatchOffset)
        try c.encode(randomGeneratorState, forKey: .randomGeneratorState)
        try c.encode(completedEpochs, forKey: .completedEpochs)
        try c.encode(finalTrainingLoss, forKey: .finalTrainingLoss)
    }
}

public enum NeuralBinaryNetworkTrainingDirective: Equatable, Sendable {
    case continueTraining
    case pause
}

public enum NeuralBinaryNetworkTrainingOutcome: Sendable {
    case completed(NeuralBinaryNetworkModel)
    case paused(NeuralBinaryNetworkTrainingCheckpoint)
}

public struct NeuralBinaryNetworkModel: Codable, Equatable, Sendable {
    public let algorithmVersion: String
    public let execution: NeuralBinaryNetworkExecutionDescriptor
    public let featureColumnIDs: [ColumnID]
    public let featureNames: [String]
    public let targetColumnID: ColumnID
    public let negativeLabel: String
    public let positiveLabel: String
    public let hiddenUnitCount: Int
    public let seed: UInt64
    public let featureMagnitudes: [Double]
    public let featureMeansInMagnitudeUnits: [Double]
    public let featureScalesInMagnitudeUnits: [Double]
    public let inputWeights: [[Double]]
    public let hiddenBiases: [Double]
    public let outputWeights: [Double]
    public let outputBias: Double
    public let completedEpochs: Int
    public let finalTrainingLoss: Double

    fileprivate init(
        data: NeuralBinaryNetworkData, configuration: NeuralBinaryNetworkConfiguration,
        featureMagnitudes: [Double], featureMeansInMagnitudeUnits: [Double], featureScalesInMagnitudeUnits: [Double],
        inputWeights: [[Double]], hiddenBiases: [Double],
        outputWeights: [Double], outputBias: Double, finalTrainingLoss: Double
    ) throws {
        guard featureMagnitudes.count == data.featureNames.count,
              featureMeansInMagnitudeUnits.count == data.featureNames.count,
              featureScalesInMagnitudeUnits.count == data.featureNames.count,
              inputWeights.count == configuration.hiddenUnitCount,
              inputWeights.allSatisfy({ $0.count == data.featureNames.count }),
              hiddenBiases.count == configuration.hiddenUnitCount,
              outputWeights.count == configuration.hiddenUnitCount,
              (featureMagnitudes + featureMeansInMagnitudeUnits + featureScalesInMagnitudeUnits + inputWeights.flatMap { $0 } + hiddenBiases + outputWeights + [outputBias, finalTrainingLoss]).allSatisfy(\.isFinite),
              featureMagnitudes.allSatisfy({ $0 > 0 }), featureScalesInMagnitudeUnits.allSatisfy({ $0 > 0 }), finalTrainingLoss >= 0 else {
            throw NeuralBinaryNetworkError.numericalFailure
        }
        algorithmVersion = NeuralBinaryNetworkTrainer.algorithmVersion
        execution = .swiftScalarCPUFloat64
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
        NeuralBinaryNetworkTrainer.sigmoid(try logit(positiveFor: features))
    }

    fileprivate func logit(positiveFor features: [Double]) throws -> Double {
        guard features.count == featureNames.count else { throw NeuralBinaryNetworkError.inconsistentSnapshot }
        var normalized: [Double] = []
        normalized.reserveCapacity(features.count)
        for index in features.indices {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            let value = features[index]
            guard value.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            let result = ((value / featureMagnitudes[index]) - featureMeansInMagnitudeUnits[index]) / featureScalesInMagnitudeUnits[index]
            guard result.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            normalized.append(result)
        }
        var hidden: [Double] = []
        hidden.reserveCapacity(inputWeights.count)
        for unit in inputWeights.indices {
            try Task.checkCancellation()
            var activation = hiddenBiases[unit]
            for index in inputWeights[unit].indices {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                activation += inputWeights[unit][index] * normalized[index]
            }
            hidden.append(tanh(activation))
        }
        var logit = outputBias
        for unit in outputWeights.indices {
            if unit.isMultiple(of: 1024) { try Task.checkCancellation() }
            logit += outputWeights[unit] * hidden[unit]
        }
        guard logit.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
        return logit
    }

    private enum CodingKeys: String, CodingKey {
        case algorithmVersion, featureColumnIDs, featureNames, targetColumnID, negativeLabel, positiveLabel,
             hiddenUnitCount, seed, featureMagnitudes, featureMeansInMagnitudeUnits, featureScalesInMagnitudeUnits,
             inputWeights, hiddenBiases, outputWeights,
             outputBias, completedEpochs, finalTrainingLoss, execution
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(String.self, forKey: .algorithmVersion)
        let execution = try c.decodeIfPresent(NeuralBinaryNetworkExecutionDescriptor.self, forKey: .execution) ?? .swiftScalarCPUFloat64
        let featureIDs = try c.decode([ColumnID].self, forKey: .featureColumnIDs)
        let names = try c.decode([String].self, forKey: .featureNames)
        let targetID = try c.decode(ColumnID.self, forKey: .targetColumnID)
        let negative = try c.decode(String.self, forKey: .negativeLabel)
        let positive = try c.decode(String.self, forKey: .positiveLabel)
        let hiddenCount = try c.decode(Int.self, forKey: .hiddenUnitCount)
        let seed = try c.decode(UInt64.self, forKey: .seed)
        let magnitudes = try c.decode([Double].self, forKey: .featureMagnitudes)
        let means = try c.decode([Double].self, forKey: .featureMeansInMagnitudeUnits)
        let scales = try c.decode([Double].self, forKey: .featureScalesInMagnitudeUnits)
        let weights = try c.decode([[Double]].self, forKey: .inputWeights)
        let biases = try c.decode([Double].self, forKey: .hiddenBiases)
        let output = try c.decode([Double].self, forKey: .outputWeights)
        let outputBias = try c.decode(Double.self, forKey: .outputBias)
        let epochs = try c.decode(Int.self, forKey: .completedEpochs)
        let loss = try c.decode(Double.self, forKey: .finalTrainingLoss)
        guard version == NeuralBinaryNetworkTrainer.algorithmVersion, execution.isImplemented,
              hiddenCount > 0, epochs > 0, featureIDs.count == names.count, !featureIDs.isEmpty,
              magnitudes.count == names.count, means.count == names.count, scales.count == names.count, weights.count == hiddenCount,
              weights.allSatisfy({ $0.count == names.count }), biases.count == hiddenCount, output.count == hiddenCount,
              !negative.isEmpty, !positive.isEmpty, negative != positive,
              (magnitudes + means + scales + weights.flatMap { $0 } + biases + output + [outputBias, loss]).allSatisfy(\.isFinite),
              magnitudes.allSatisfy({ $0 > 0 }), scales.allSatisfy({ $0 > 0 }), loss >= 0 else {
            throw DecodingError.dataCorruptedError(forKey: .inputWeights, in: c, debugDescription: "Invalid neural-network model.")
        }
        algorithmVersion = version
        self.execution = execution
        featureColumnIDs = featureIDs
        featureNames = names
        targetColumnID = targetID
        negativeLabel = negative
        positiveLabel = positive
        self.hiddenUnitCount = hiddenCount
        self.seed = seed
        featureMagnitudes = magnitudes
        featureMeansInMagnitudeUnits = means
        featureScalesInMagnitudeUnits = scales
        inputWeights = weights
        hiddenBiases = biases
        outputWeights = output
        self.outputBias = outputBias
        completedEpochs = epochs
        finalTrainingLoss = loss
    }
}

public struct NeuralBinaryNetworkRowEvaluation: Equatable, Codable, Sendable {
    public let rowID: RowID
    public let actualLabel: String
    public let predictedLabel: String
    public let positiveProbability: Double
}

public struct NeuralBinaryNetworkReport: Equatable, Codable, Sendable {
    public let rowEvaluations: [NeuralBinaryNetworkRowEvaluation]
    public let confusionCounts: [[Int]]
    public let accuracy: Double
    public let meanTestLoss: Double

    public init(rowEvaluations: [NeuralBinaryNetworkRowEvaluation], confusionCounts: [[Int]], accuracy: Double, meanTestLoss: Double) {
        self.rowEvaluations = rowEvaluations
        self.confusionCounts = confusionCounts
        self.accuracy = accuracy
        self.meanTestLoss = meanTestLoss
    }

    public var evaluatedCount: Int { rowEvaluations.count }
}

public struct NeuralBinaryNetworkSplit: Codable, Equatable, Sendable {
    public let trainingData: NeuralBinaryNetworkData
    public let testData: NeuralBinaryNetworkData
    public let testFraction: Double
    public let seed: UInt64

    public static func make(
        table: DataTable, featureColumnIDs: [ColumnID], targetColumnID: ColumnID,
        negativeLabel: String, positiveLabel: String, testFraction: Double, seed: UInt64
    ) throws -> Self {
        guard testFraction.isFinite, testFraction > 0, testFraction < 1 else { throw NeuralBinaryNetworkError.invalidConfiguration }
        guard let target = table.columns.first(where: { $0.id == targetColumnID }), target.kind == .category else {
            throw NeuralBinaryNetworkError.wrongTargetKind(targetColumnID)
        }
        var classRows: [String: [RowID]] = [negativeLabel: [], positiveLabel: []]
        for (index, id) in table.rowIDs.enumerated() {
            switch target.cells[index] {
            case let .category(label) where label == negativeLabel || label == positiveLabel:
                classRows[label, default: []].append(id)
            case let .category(label): throw NeuralBinaryNetworkError.unexpectedLabel(id, label)
            case .missing: throw NeuralBinaryNetworkError.missingTarget(id, targetColumnID)
            case .invalid: throw NeuralBinaryNetworkError.invalidTarget(id, targetColumnID)
            default: throw NeuralBinaryNetworkError.wrongTargetKind(targetColumnID)
            }
        }
        var generator = SplitMix64(seed: seed)
        var testIDs = Set<RowID>()
        for label in [negativeLabel, positiveLabel] {
            guard var rows = classRows[label], rows.count >= 2 else { throw NeuralBinaryNetworkError.tooFewRowsForClass(label) }
            rows.shuffle(using: &generator)
            let rounded = Int((Double(rows.count) * testFraction).rounded(.toNearestOrAwayFromZero))
            let count = min(max(rounded, 1), rows.count - 1)
            testIDs.formUnion(rows.prefix(count))
        }
        let trainingIDs = table.rowIDs.filter { !testIDs.contains($0) }
        let selectedTestIDs = table.rowIDs.filter(testIDs.contains)
        return Self(
            trainingData: try NeuralBinaryNetworkData(table: table, rowIDs: trainingIDs, featureColumnIDs: featureColumnIDs,
                targetColumnID: targetColumnID, negativeLabel: negativeLabel, positiveLabel: positiveLabel),
            testData: try NeuralBinaryNetworkData(table: table, rowIDs: selectedTestIDs, featureColumnIDs: featureColumnIDs,
                targetColumnID: targetColumnID, negativeLabel: negativeLabel, positiveLabel: positiveLabel),
            testFraction: testFraction, seed: seed
        )
    }
}

public enum NeuralBinaryNetworkTrainer {
    public static let algorithmVersion = "DataAnalysis.NeuralBinaryNetwork.tanh-sigmoid-SGD.v1"

    public static func fit(
        _ data: NeuralBinaryNetworkData, configuration: NeuralBinaryNetworkConfiguration,
        onProgress: @escaping @Sendable (NeuralBinaryNetworkProgress) async -> Void = { _ in }
    ) async throws -> NeuralBinaryNetworkModel {
        switch try await run(data, configuration: configuration, onProgress: onProgress) {
        case let .completed(model): return model
        case .paused: throw NeuralBinaryNetworkError.invalidCheckpoint
        }
    }

    public static func run(
        _ data: NeuralBinaryNetworkData,
        configuration: NeuralBinaryNetworkConfiguration,
        execution: NeuralBinaryNetworkExecutionDescriptor = .swiftScalarCPUFloat64,
        restoringFrom checkpoint: NeuralBinaryNetworkTrainingCheckpoint? = nil,
        onProgress: @escaping @Sendable (NeuralBinaryNetworkProgress) async -> Void = { _ in },
        onCheckpoint: (@Sendable (NeuralBinaryNetworkTrainingCheckpoint) async -> NeuralBinaryNetworkTrainingDirective)? = nil
    ) async throws -> NeuralBinaryNetworkTrainingOutcome {
        guard execution.isImplemented else { throw NeuralBinaryNetworkError.incompatibleExecutionProfile }
        // The final batch is capped by the training rows, so estimate the largest batch that can run.
        let effectiveBatchSize = min(configuration.batchSize, data.featureRows.count)
        _ = try NeuralBinaryNetworkMemoryEstimate.estimate(
            featureCount: data.featureNames.count, rowCount: data.featureRows.count,
            hiddenUnitCount: configuration.hiddenUnitCount, batchSize: effectiveBatchSize
        )
        try Task.checkCancellation()
        let magnitudes: [Double]
        let means: [Double]
        let scales: [Double]
        let standardized: [[Double]]
        let inputCount = data.featureNames.count
        let hiddenCount = configuration.hiddenUnitCount
        var inputWeights: [[Double]]
        var outputWeights: [Double]
        var hiddenBiases: [Double]
        var outputBias: Double
        var generator: SplitMix64
        var epoch = 0
        var order: [Int] = []
        var nextBatchOffset = 0
        var finalLoss = 0.0
        var completedUpdates = 0

        if let checkpoint {
            guard checkpoint.algorithmVersion == algorithmVersion, checkpoint.execution == execution,
                  checkpoint.trainingData == data, checkpoint.configuration == configuration,
                  Set(checkpoint.shuffledRowOrder) == Set(data.featureRows.indices) else {
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
            magnitudes = checkpoint.featureMagnitudes
            means = checkpoint.featureMeansInMagnitudeUnits
            scales = checkpoint.featureScalesInMagnitudeUnits
            inputWeights = checkpoint.inputWeights
            hiddenBiases = checkpoint.hiddenBiases
            outputWeights = checkpoint.outputWeights
            outputBias = checkpoint.outputBias
            generator = SplitMix64(state: checkpoint.randomGeneratorState)
            epoch = checkpoint.epochIndex
            order = checkpoint.shuffledRowOrder
            nextBatchOffset = checkpoint.nextBatchOffset
            finalLoss = checkpoint.finalTrainingLoss
            completedUpdates = checkpoint.optimizer.completedUpdates
            standardized = try Self.normalize(data.featureRows, magnitudes: magnitudes, means: means, scales: scales)
        } else {
            let prepared = try standardize(data.featureRows)
            magnitudes = prepared.magnitudes
            means = prepared.means
            scales = prepared.scales
            standardized = prepared.rows
            let limit = sqrt(6.0 / Double(inputCount + hiddenCount))
            guard limit.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
            generator = SplitMix64(seed: configuration.seed)
            func randomWeight(_ generator: inout SplitMix64) -> Double {
                let unit = Double(generator.next() >> 11) / 9_007_199_254_740_992.0
                return (2 * unit - 1) * limit
            }
            inputWeights = Array(repeating: Array(repeating: 0.0, count: inputCount), count: hiddenCount)
            for h in 0 ..< hiddenCount {
                try Task.checkCancellation()
                for i in 0 ..< inputCount {
                    if i.isMultiple(of: 1024) { try Task.checkCancellation() }
                    inputWeights[h][i] = randomWeight(&generator)
                }
            }
            outputWeights = []
            outputWeights.reserveCapacity(hiddenCount)
            for unit in 0 ..< hiddenCount {
                if unit.isMultiple(of: 1024) { try Task.checkCancellation() }
                outputWeights.append(randomWeight(&generator))
            }
            hiddenBiases = Array(repeating: 0.0, count: hiddenCount)
            outputBias = 0.0
        }

        while epoch < configuration.epochCount {
            try Task.checkCancellation()
            if order.isEmpty {
                order = Array(standardized.indices)
                order.shuffle(using: &generator)
                nextBatchOffset = 0
            }
            while nextBatchOffset < order.count {
                try Task.checkCancellation()
                let end = nextBatchOffset + min(configuration.batchSize, order.count - nextBatchOffset)
                let batch = order[nextBatchOffset ..< end]
                var gradInput = Array(repeating: Array(repeating: 0.0, count: inputCount), count: hiddenCount)
                var gradHidden = Array(repeating: 0.0, count: hiddenCount)
                var gradOutput = Array(repeating: 0.0, count: hiddenCount)
                var gradOutputBias = 0.0
                for (batchOffset, rowIndex) in batch.enumerated() {
                    if batchOffset.isMultiple(of: 128) { try Task.checkCancellation() }
                    let x = standardized[rowIndex]
                    var hidden: [Double] = []
                    hidden.reserveCapacity(hiddenCount)
                    var forwardProductsUntilCancellation = 0
                    try x.withUnsafeBufferPointer { inputValues in
                        for h in 0 ..< hiddenCount {
                            var activation = hiddenBiases[h]
                            try inputWeights[h].withUnsafeBufferPointer { weights in
                                for i in 0 ..< inputCount {
                                    if forwardProductsUntilCancellation == 0 {
                                        try Task.checkCancellation()
                                        forwardProductsUntilCancellation = 1024
                                    }
                                    forwardProductsUntilCancellation -= 1
                                    activation += weights[i] * inputValues[i]
                                }
                            }
                            hidden.append(tanh(activation))
                        }
                    }
                    var logit = outputBias
                    for h in outputWeights.indices {
                        if h.isMultiple(of: 1024) { try Task.checkCancellation() }
                        logit += outputWeights[h] * hidden[h]
                    }
                    guard logit.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
                    let y = data.labels[rowIndex] == data.positiveLabel ? 1.0 : 0.0
                    let delta = sigmoid(logit) - y
                    let scale = 1.0 / Double(batch.count)
                    gradOutputBias += delta * scale
                    var gradientProductsUntilCancellation = 0
                    try x.withUnsafeBufferPointer { inputValues in
                        for h in 0 ..< hiddenCount {
                            if h.isMultiple(of: 1024) { try Task.checkCancellation() }
                            gradOutput[h] += delta * hidden[h] * scale
                            let hiddenDelta = delta * outputWeights[h] * (1 - hidden[h] * hidden[h]) * scale
                            gradHidden[h] += hiddenDelta
                            try gradInput[h].withUnsafeMutableBufferPointer { inputGradient in
                                for i in 0 ..< inputCount {
                                    if gradientProductsUntilCancellation == 0 {
                                        try Task.checkCancellation()
                                        gradientProductsUntilCancellation = 1024
                                    }
                                    gradientProductsUntilCancellation -= 1
                                    inputGradient[i] += hiddenDelta * inputValues[i]
                                }
                            }
                        }
                    }
                }
                for h in 0 ..< hiddenCount {
                    if h.isMultiple(of: 1024) { try Task.checkCancellation() }
                    hiddenBiases[h] -= configuration.learningRate * gradHidden[h]
                    outputWeights[h] -= configuration.learningRate * gradOutput[h]
                    for i in 0 ..< inputCount {
                        if i.isMultiple(of: 1024) { try Task.checkCancellation() }
                        inputWeights[h][i] -= configuration.learningRate * gradInput[h][i]
                    }
                }
                outputBias -= configuration.learningRate * gradOutputBias
                completedUpdates += 1
                for row in inputWeights {
                    for (index, value) in row.enumerated() {
                        if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                        guard value.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
                    }
                }
                for values in [hiddenBiases, outputWeights, [outputBias]] {
                    for (index, value) in values.enumerated() {
                        if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                        guard value.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
                    }
                }
                nextBatchOffset = end
                if let onCheckpoint {
                    let snapshot = try NeuralBinaryNetworkTrainingCheckpoint(
                        trainingData: data, configuration: configuration,
                        featureMagnitudes: magnitudes, featureMeansInMagnitudeUnits: means, featureScalesInMagnitudeUnits: scales,
                        inputWeights: inputWeights, hiddenBiases: hiddenBiases, outputWeights: outputWeights, outputBias: outputBias,
                        epochIndex: epoch, shuffledRowOrder: order, nextBatchOffset: nextBatchOffset,
                        randomGeneratorState: generator.stateValue, completedEpochs: epoch, finalTrainingLoss: finalLoss,
                        execution: execution, optimizer: NeuralBinaryNetworkOptimizerCheckpoint(completedUpdates: completedUpdates)
                    )
                    if await onCheckpoint(snapshot) == .pause { return .paused(snapshot) }
                    try Task.checkCancellation()
                }
            }
            finalLoss = try meanLoss(
                rows: standardized, labels: data.labels, weights: inputWeights,
                hiddenBiases: hiddenBiases, outputWeights: outputWeights, outputBias: outputBias,
                positiveLabel: data.positiveLabel
            )
            await onProgress(NeuralBinaryNetworkProgress(completedEpochs: epoch + 1, epochCount: configuration.epochCount, meanTrainingLoss: finalLoss))
            try Task.checkCancellation()
            epoch += 1
            order = []
            nextBatchOffset = 0
        }
        return .completed(try NeuralBinaryNetworkModel(
            data: data, configuration: configuration, featureMagnitudes: magnitudes,
            featureMeansInMagnitudeUnits: means, featureScalesInMagnitudeUnits: scales,
            inputWeights: inputWeights, hiddenBiases: hiddenBiases, outputWeights: outputWeights,
            outputBias: outputBias, finalTrainingLoss: finalLoss
        ))
    }

    fileprivate static func sigmoid(_ value: Double) -> Double {
        if value >= 0 { return 1 / (1 + exp(-value)) }
        let e = exp(value)
        return e / (1 + e)
    }

    private static func standardize(_ rows: [[Double]]) throws -> (
        magnitudes: [Double], means: [Double], scales: [Double], rows: [[Double]]
    ) {
        guard let first = rows.first, !first.isEmpty else { throw NeuralBinaryNetworkError.emptyRows }
        var magnitudes: [Double] = []
        var means: [Double] = []
        var scales: [Double] = []
        for feature in first.indices {
            try Task.checkCancellation()
            var maxAbs = 0.0
            for (rowIndex, row) in rows.enumerated() {
                if rowIndex.isMultiple(of: 256) { try Task.checkCancellation() }
                maxAbs = max(maxAbs, abs(row[feature]))
            }
            let magnitude = maxAbs == 0 ? 1 : maxAbs
            var scaledSum = 0.0
            for (rowIndex, row) in rows.enumerated() {
                if rowIndex.isMultiple(of: 256) { try Task.checkCancellation() }
                scaledSum += row[feature] / magnitude
            }
            let scaledMean = scaledSum / Double(rows.count)
            var squaredDeviationSum = 0.0
            for (rowIndex, row) in rows.enumerated() {
                if rowIndex.isMultiple(of: 256) { try Task.checkCancellation() }
                let difference = row[feature] / magnitude - scaledMean
                squaredDeviationSum += difference * difference
            }
            let variance = squaredDeviationSum / Double(rows.count)
            let scaledDeviation = variance > 0 ? sqrt(variance) : 1
            guard magnitude.isFinite, scaledMean.isFinite, scaledDeviation.isFinite, scaledDeviation > 0 else {
                throw NeuralBinaryNetworkError.numericalFailure
            }
            magnitudes.append(magnitude)
            means.append(scaledMean)
            scales.append(scaledDeviation)
        }
        return (magnitudes, means, scales, try normalize(rows, magnitudes: magnitudes, means: means, scales: scales))
    }

    private static func normalize(_ rows: [[Double]], magnitudes: [Double], means: [Double], scales: [Double]) throws -> [[Double]] {
        guard let first = rows.first, !first.isEmpty,
              magnitudes.count == first.count, means.count == first.count, scales.count == first.count,
              magnitudes.allSatisfy({ $0.isFinite && $0 > 0 }), means.allSatisfy(\.isFinite),
              scales.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw NeuralBinaryNetworkError.invalidCheckpoint
        }
        var normalized: [[Double]] = []
        normalized.reserveCapacity(rows.count)
        for (rowIndex, row) in rows.enumerated() {
            if rowIndex.isMultiple(of: 256) { try Task.checkCancellation() }
            guard row.count == first.count else { throw NeuralBinaryNetworkError.inconsistentSnapshot }
            var normalizedRow: [Double] = []
            normalizedRow.reserveCapacity(row.count)
            for index in row.indices {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                let value = ((row[index] / magnitudes[index]) - means[index]) / scales[index]
                guard value.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
                normalizedRow.append(value)
            }
            normalized.append(normalizedRow)
        }
        return normalized
    }

    private static func meanLoss(
        rows: [[Double]], labels: [String], weights: [[Double]], hiddenBiases: [Double],
        outputWeights: [Double], outputBias: Double, positiveLabel: String
    ) throws -> Double {
        var sum = 0.0
        for (index, row) in rows.enumerated() {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            var hidden: [Double] = []
            hidden.reserveCapacity(weights.count)
            for h in weights.indices {
                var activation = hiddenBiases[h]
                for i in weights[h].indices {
                    if i.isMultiple(of: 1024) { try Task.checkCancellation() }
                    activation += weights[h][i] * row[i]
                }
                hidden.append(tanh(activation))
            }
            var logit = outputBias
            for h in outputWeights.indices {
                if h.isMultiple(of: 1024) { try Task.checkCancellation() }
                logit += outputWeights[h] * hidden[h]
            }
            let y = labels[index] == positiveLabel ? 1.0 : 0.0
            sum += max(logit, 0) - logit * y + log1p(exp(-abs(logit)))
        }
        let result = sum / Double(rows.count)
        guard result.isFinite else { throw NeuralBinaryNetworkError.numericalFailure }
        return result
    }
}

public enum NeuralBinaryNetworkEvaluator {
    public static func evaluate(_ model: NeuralBinaryNetworkModel, on data: NeuralBinaryNetworkData) throws -> NeuralBinaryNetworkReport {
        guard model.featureColumnIDs == data.featureColumnIDs, model.targetColumnID == data.targetColumnID,
              model.negativeLabel == data.negativeLabel, model.positiveLabel == data.positiveLabel else {
            throw NeuralBinaryNetworkError.inconsistentSnapshot
        }
        var evaluations: [NeuralBinaryNetworkRowEvaluation] = []
        var confusion = Array(repeating: Array(repeating: 0, count: 2), count: 2)
        var loss = 0.0
        var correct = 0
        for index in data.featureRows.indices {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            let logit = try model.logit(positiveFor: data.featureRows[index])
            let probability = NeuralBinaryNetworkTrainer.sigmoid(logit)
            let predicted = probability >= 0.5 ? model.positiveLabel : model.negativeLabel
            let actual = data.labels[index]
            let actualIndex = actual == model.negativeLabel ? 0 : 1
            let predictedIndex = predicted == model.negativeLabel ? 0 : 1
            confusion[actualIndex][predictedIndex] += 1
            if actual == predicted { correct += 1 }
            let y = actualIndex == 1 ? 1.0 : 0.0
            loss += max(logit, 0) - logit * y + log1p(exp(-abs(logit)))
            evaluations.append(NeuralBinaryNetworkRowEvaluation(
                rowID: data.rowIDs[index], actualLabel: actual, predictedLabel: predicted, positiveProbability: probability
            ))
        }
        return NeuralBinaryNetworkReport(
            rowEvaluations: evaluations, confusionCounts: confusion,
            accuracy: Double(correct) / Double(data.rowIDs.count), meanTestLoss: loss / Double(data.rowIDs.count)
        )
    }
}

/// A fixed holdout experiment with enough snapshots to reproduce its training and report.
public struct NeuralBinaryNetworkExperimentRecord: Codable, Equatable, Sendable {
    public let split: NeuralBinaryNetworkSplit
    public let configuration: NeuralBinaryNetworkConfiguration
    public let model: NeuralBinaryNetworkModel
    public let report: NeuralBinaryNetworkReport

    public init(
        split: NeuralBinaryNetworkSplit,
        configuration: NeuralBinaryNetworkConfiguration,
        model: NeuralBinaryNetworkModel,
        report: NeuralBinaryNetworkReport
    ) throws {
        try Self.validate(split: split, configuration: configuration, model: model, report: report)
        self.split = split
        self.configuration = configuration
        self.model = model
        self.report = report
    }

    public func retrain(onProgress: @escaping @Sendable (NeuralBinaryNetworkProgress) async -> Void = { _ in }) async throws -> NeuralBinaryNetworkModel {
        try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: configuration, onProgress: onProgress)
    }

    public func reevaluate(_ model: NeuralBinaryNetworkModel) throws -> NeuralBinaryNetworkReport {
        try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData)
    }

    private enum CodingKeys: String, CodingKey { case split, configuration, model, report }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let split = try c.decode(NeuralBinaryNetworkSplit.self, forKey: .split)
        let configuration = try c.decode(NeuralBinaryNetworkConfiguration.self, forKey: .configuration)
        let model = try c.decode(NeuralBinaryNetworkModel.self, forKey: .model)
        let report = try c.decode(NeuralBinaryNetworkReport.self, forKey: .report)
        do {
            try Self.validate(split: split, configuration: configuration, model: model, report: report)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .report, in: c, debugDescription: "Invalid neural-network experiment record.")
        }
        self.split = split
        self.configuration = configuration
        self.model = model
        self.report = report
    }

    private static func validate(
        split: NeuralBinaryNetworkSplit,
        configuration: NeuralBinaryNetworkConfiguration,
        model: NeuralBinaryNetworkModel,
        report: NeuralBinaryNetworkReport
    ) throws {
        guard split.seed == configuration.seed, split.testFraction == configuration.testFraction,
              model.seed == configuration.seed, model.hiddenUnitCount == configuration.hiddenUnitCount,
              model.completedEpochs == configuration.epochCount,
              split.trainingData.rowIDs.count > 0, split.testData.rowIDs.count > 0,
              Set(split.trainingData.rowIDs).isDisjoint(with: Set(split.testData.rowIDs)),
              model.featureColumnIDs == split.trainingData.featureColumnIDs,
              model.featureColumnIDs == split.testData.featureColumnIDs,
              model.targetColumnID == split.trainingData.targetColumnID,
              model.targetColumnID == split.testData.targetColumnID,
              model.negativeLabel == split.trainingData.negativeLabel,
              model.positiveLabel == split.trainingData.positiveLabel,
              split.trainingData.negativeLabel == split.testData.negativeLabel,
              split.trainingData.positiveLabel == split.testData.positiveLabel else {
            throw NeuralBinaryNetworkError.inconsistentSnapshot
        }
        let regenerated = try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData)
        guard regenerated == report else { throw NeuralBinaryNetworkError.inconsistentSnapshot }
    }
}

extension SplitMix64: RandomNumberGenerator {}
