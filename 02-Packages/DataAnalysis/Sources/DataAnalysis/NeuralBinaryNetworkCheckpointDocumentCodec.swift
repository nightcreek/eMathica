import Foundation

/// Lossless compact wire format for a checkpoint stored in its owning Data document.
/// The enclosing `.emathica` archive supplies the partition checksum.
public enum NeuralBinaryNetworkCheckpointDocumentCodec {
    private static let magic = Array("EMNNCPV3".utf8)
    private static let version: UInt32 = 1

    private struct Header: Codable {
        let kind: String
        let schemaVersion: Int
        let algorithmVersion: String
        let execution: NeuralBinaryNetworkExecutionDescriptor
        let optimizer: NeuralBinaryNetworkOptimizerCheckpoint
        let trainingData: NeuralBinaryNetworkDataArchiveReference
        let configuration: NeuralBinaryNetworkConfiguration
        let epochIndex: Int
        let shuffledRowOrder: [Int]
        let nextBatchOffset: Int
        let randomGeneratorState: UInt64
        let completedEpochs: Int
        let finalTrainingLoss: Double
    }

    public static func encode(_ checkpoint: NeuralBinaryNetworkTrainingCheckpointRecord, table: DataTable) throws -> Data {
        let capacity = try encodedByteCount(checkpoint, table: table)
        guard capacity <= UInt64(Int.max) else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        var output: [UInt8] = []
        output.reserveCapacity(Int(capacity))
        try encodeChunks(checkpoint, table: table) { output.append(contentsOf: $0) }
        return Data(output)
    }

    /// Exact serialized length used by the enclosing archive's streamed partition framing.
    public static func encodedByteCount(_ checkpoint: NeuralBinaryNetworkTrainingCheckpointRecord, table: DataTable) throws -> UInt64 {
        let header = try encodedHeader(checkpoint, table: table)
        let width: Int
        switch checkpoint {
        case .cpuFloat64: width = 8
        case .gpuFloat32: width = 4
        }
        let featureCount = header.0.trainingData.featureNames.count
        let elementCount = try checkedElementCount(featureCount: featureCount, hiddenCount: header.0.configuration.hiddenUnitCount)
        let (numericLength, numericOverflow) = elementCount.multipliedReportingOverflow(by: width)
        let (headerLength, headerOverflow) = header.1.count.addingReportingOverflow(magic.count + 20)
        let (total, totalOverflow) = headerLength.addingReportingOverflow(numericLength)
        guard !numericOverflow, !headerOverflow, !totalOverflow else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        return UInt64(total)
    }

    /// Emits the v3 payload without materializing the model's numeric arrays as a second full-size buffer.
    public static func encodeChunks(
        _ checkpoint: NeuralBinaryNetworkTrainingCheckpointRecord,
        table: DataTable,
        chunkSize: Int = 64 * 1024,
        writeChunk: @escaping (Data) throws -> Void
    ) throws {
        guard chunkSize > 0, chunkSize <= 64 * 1024 else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        let header = try encodedHeader(checkpoint, table: table)
        let width: Int
        switch checkpoint {
        case .cpuFloat64: width = 8
        case .gpuFloat32: width = 4
        }
        let elementCount = try checkedElementCount(
            featureCount: header.0.trainingData.featureNames.count,
            hiddenCount: header.0.configuration.hiddenUnitCount
        )
        let (numericLength, overflow) = elementCount.multipliedReportingOverflow(by: width)
        guard !overflow else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        var output = ChunkEmitter(chunkSize: chunkSize, writeChunk: writeChunk)
        try output.append(magic)
        try output.append(UInt64(version), width: 4)
        try output.append(UInt64(header.1.count), width: 8)
        try output.append(header.1)
        try output.append(UInt64(numericLength), width: 8)
        try appendNumeric(checkpoint, to: &output)
        try output.flush()
    }

    /// Incrementally decodes a v3 payload while retaining only its JSON header and final model state.
    public struct StreamDecoder {
        private let expectedByteCount: UInt64
        private var receivedByteCount: UInt64 = 0
        private var prefix: [UInt8] = []
        private var headerLength: Int?
        private var header: Header?
        private var numericLengthPrefix: [UInt8] = []
        private var expectedNumericByteCount: Int?
        private var numericWidth: Int?
        private var expectedElementCount: Int?
        private var numericElementsDecoded = 0
        private var numericTail: [UInt8] = []

        private var cpuMagnitudes: [Double] = []
        private var cpuMeans: [Double] = []
        private var cpuScales: [Double] = []
        private var cpuWeights: [[Double]] = []
        private var cpuBiases: [Double] = []
        private var cpuOutputWeights: [Double] = []
        private var cpuOutputBias: Double?
        private var gpuMagnitudes: [Float] = []
        private var gpuMeans: [Float] = []
        private var gpuScales: [Float] = []
        private var gpuWeights: [[Float]] = []
        private var gpuBiases: [Float] = []
        private var gpuOutputWeights: [Float] = []
        private var gpuOutputBias: Float?

        public init(expectedByteCount: UInt64) {
            self.expectedByteCount = expectedByteCount
            prefix.reserveCapacity(20)
            numericTail.reserveCapacity(8)
        }

        public mutating func append(_ chunk: Data) throws {
            guard !chunk.isEmpty, chunk.count <= 64 * 1024 else {
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
            let (nextCount, overflow) = receivedByteCount.addingReportingOverflow(UInt64(chunk.count))
            guard !overflow, nextCount <= expectedByteCount else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            receivedByteCount = nextCount
            let bytes = Array(chunk)
            var index = 0
            if header == nil {
                while index < bytes.count, header == nil {
                    let targetCount = headerLength.map { 20 + $0 } ?? 20
                    let count = min(targetCount - prefix.count, bytes.count - index)
                    prefix.append(contentsOf: bytes[index ..< index + count])
                    index += count
                    if prefix.count == 20, headerLength == nil {
                        guard Array(prefix[0 ..< 8]) == magic,
                              Self.integer(prefix, offset: 8, width: 4) == UInt64(version) else {
                            throw NeuralBinaryNetworkError.invalidCheckpoint
                        }
                        let decodedLength = Self.integer(prefix, offset: 12, width: 8)
                        guard expectedByteCount >= 20, decodedLength <= UInt64(Int.max),
                              decodedLength <= expectedByteCount - 20 else {
                            throw NeuralBinaryNetworkError.invalidCheckpoint
                        }
                        headerLength = Int(decodedLength)
                        prefix.reserveCapacity(20 + Int(decodedLength))
                    }
                    if let headerLength, prefix.count == 20 + headerLength {
                        try prepareHeader()
                    }
                }
            }
            if header != nil, numericLengthPrefix.count < 8, index < bytes.count {
                let count = min(8 - numericLengthPrefix.count, bytes.count - index)
                numericLengthPrefix.append(contentsOf: bytes[index ..< index + count])
                index += count
                if numericLengthPrefix.count == 8 {
                    guard let expectedNumericByteCount,
                          Self.integer(numericLengthPrefix, offset: 0, width: 8) == UInt64(expectedNumericByteCount) else {
                        throw NeuralBinaryNetworkError.invalidCheckpoint
                    }
                }
            }
            if index < bytes.count, numericLengthPrefix.count == 8 {
                try consumeNumeric(bytes[index...])
            }
        }

        public func finish(table: DataTable) throws -> NeuralBinaryNetworkTrainingCheckpointRecord {
            guard receivedByteCount == expectedByteCount, let header,
                  let expectedElementCount, let numericWidth,
                  numericLengthPrefix.count == 8,
                  numericElementsDecoded == expectedElementCount, numericTail.isEmpty else {
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
            let trainingData = try NeuralBinaryNetworkData.restoring(header.trainingData, from: table)
            switch header.kind {
            case "cpuFloat64":
                guard header.algorithmVersion == NeuralBinaryNetworkTrainer.algorithmVersion,
                      let outputBias = cpuOutputBias else { throw NeuralBinaryNetworkError.invalidCheckpoint }
                _ = numericWidth
                return .cpuFloat64(try NeuralBinaryNetworkTrainingCheckpoint(
                    trainingData: trainingData, configuration: header.configuration,
                    featureMagnitudes: cpuMagnitudes, featureMeansInMagnitudeUnits: cpuMeans,
                    featureScalesInMagnitudeUnits: cpuScales, inputWeights: cpuWeights,
                    hiddenBiases: cpuBiases, outputWeights: cpuOutputWeights, outputBias: outputBias,
                    epochIndex: header.epochIndex, shuffledRowOrder: header.shuffledRowOrder,
                    nextBatchOffset: header.nextBatchOffset, randomGeneratorState: header.randomGeneratorState,
                    completedEpochs: header.completedEpochs, finalTrainingLoss: header.finalTrainingLoss,
                    schemaVersion: header.schemaVersion, execution: header.execution, optimizer: header.optimizer,
                    validateSnapshot: true
                ))
            case "gpuFloat32":
                guard header.schemaVersion == 1,
                      header.algorithmVersion == NeuralBinaryNetworkTrainer.algorithmVersion,
                      Double(Float(header.finalTrainingLoss)) == header.finalTrainingLoss,
                      let outputBias = gpuOutputBias else { throw NeuralBinaryNetworkError.invalidCheckpoint }
                return .gpuFloat32(try NeuralBinaryNetworkFloat32Checkpoint(
                    execution: header.execution, optimizer: header.optimizer, trainingData: trainingData,
                    configuration: header.configuration, featureMagnitudes: gpuMagnitudes,
                    featureMeansInMagnitudeUnits: gpuMeans, featureScalesInMagnitudeUnits: gpuScales,
                    inputWeights: gpuWeights, hiddenBiases: gpuBiases, outputWeights: gpuOutputWeights,
                    outputBias: outputBias, epochIndex: header.epochIndex,
                    shuffledRowOrder: header.shuffledRowOrder, nextBatchOffset: header.nextBatchOffset,
                    randomGeneratorState: header.randomGeneratorState, completedEpochs: header.completedEpochs,
                    finalTrainingLoss: Float(header.finalTrainingLoss)
                ))
            default:
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
        }

        private mutating func prepareHeader() throws {
            guard let headerLength else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            let json = Data(prefix[20 ..< 20 + headerLength])
            let decoded = try JSONDecoder().decode(Header.self, from: json)
            let width = decoded.kind == "cpuFloat64" ? 8 : decoded.kind == "gpuFloat32" ? 4 : 0
            guard width != 0 else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            let featureCount = decoded.trainingData.featureNames.count
            let hiddenCount = decoded.configuration.hiddenUnitCount
            let elementCount = try NeuralBinaryNetworkCheckpointDocumentCodec.checkedElementCount(
                featureCount: featureCount, hiddenCount: hiddenCount
            )
            let (numericByteCount, overflow) = elementCount.multipliedReportingOverflow(by: width)
            let (headerByteCount, headerOverflow) = 28.addingReportingOverflow(headerLength)
            let (wholeByteCount, totalOverflow) = headerByteCount.addingReportingOverflow(numericByteCount)
            guard !overflow, !headerOverflow, !totalOverflow, UInt64(wholeByteCount) == expectedByteCount else {
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
            header = decoded
            expectedNumericByteCount = numericByteCount
            numericWidth = width
            expectedElementCount = elementCount
            if width == 8 {
                cpuMagnitudes.reserveCapacity(featureCount)
                cpuMeans.reserveCapacity(featureCount)
                cpuScales.reserveCapacity(featureCount)
                cpuWeights = (0 ..< hiddenCount).map { _ in Array<Double>() }
                for index in cpuWeights.indices { cpuWeights[index].reserveCapacity(featureCount) }
                cpuBiases.reserveCapacity(hiddenCount)
                cpuOutputWeights.reserveCapacity(hiddenCount)
            } else {
                gpuMagnitudes.reserveCapacity(featureCount)
                gpuMeans.reserveCapacity(featureCount)
                gpuScales.reserveCapacity(featureCount)
                gpuWeights = (0 ..< hiddenCount).map { _ in Array<Float>() }
                for index in gpuWeights.indices { gpuWeights[index].reserveCapacity(featureCount) }
                gpuBiases.reserveCapacity(hiddenCount)
                gpuOutputWeights.reserveCapacity(hiddenCount)
            }
        }

        private mutating func consumeNumeric<S: Sequence>(_ bytes: S) throws where S.Element == UInt8 {
            guard let width = numericWidth, let expectedElementCount else {
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
            numericTail.append(contentsOf: bytes)
            var cursor = 0
            while numericTail.count - cursor >= width {
                guard numericElementsDecoded < expectedElementCount else {
                    throw NeuralBinaryNetworkError.invalidCheckpoint
                }
                let bits = Self.integer(numericTail, offset: cursor, width: width)
                if width == 8 { try append(Double(bitPattern: bits)) }
                else { try append(Float(bitPattern: UInt32(truncatingIfNeeded: bits))) }
                numericElementsDecoded += 1
                cursor += width
            }
            if cursor > 0 { numericTail.removeFirst(cursor) }
        }

        private mutating func append(_ value: Double) throws {
            guard let header, let expectedElementCount else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            let featureCount = header.trainingData.featureNames.count
            let hiddenCount = header.configuration.hiddenUnitCount
            let index = numericElementsDecoded
            switch index {
            case 0 ..< featureCount: cpuMagnitudes.append(value)
            case featureCount ..< 2 * featureCount: cpuMeans.append(value)
            case 2 * featureCount ..< 3 * featureCount: cpuScales.append(value)
            case 3 * featureCount ..< 3 * featureCount + featureCount * hiddenCount:
                let matrixIndex = index - 3 * featureCount
                cpuWeights[matrixIndex / featureCount].append(value)
            case 3 * featureCount + featureCount * hiddenCount ..< 3 * featureCount + featureCount * hiddenCount + hiddenCount:
                cpuBiases.append(value)
            case 3 * featureCount + featureCount * hiddenCount + hiddenCount ..< expectedElementCount - 1:
                cpuOutputWeights.append(value)
            case expectedElementCount - 1: cpuOutputBias = value
            default: throw NeuralBinaryNetworkError.invalidCheckpoint
            }
        }

        private mutating func append(_ value: Float) throws {
            guard let header, let expectedElementCount else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            let featureCount = header.trainingData.featureNames.count
            let hiddenCount = header.configuration.hiddenUnitCount
            let index = numericElementsDecoded
            switch index {
            case 0 ..< featureCount: gpuMagnitudes.append(value)
            case featureCount ..< 2 * featureCount: gpuMeans.append(value)
            case 2 * featureCount ..< 3 * featureCount: gpuScales.append(value)
            case 3 * featureCount ..< 3 * featureCount + featureCount * hiddenCount:
                let matrixIndex = index - 3 * featureCount
                gpuWeights[matrixIndex / featureCount].append(value)
            case 3 * featureCount + featureCount * hiddenCount ..< 3 * featureCount + featureCount * hiddenCount + hiddenCount:
                gpuBiases.append(value)
            case 3 * featureCount + featureCount * hiddenCount + hiddenCount ..< expectedElementCount - 1:
                gpuOutputWeights.append(value)
            case expectedElementCount - 1: gpuOutputBias = value
            default: throw NeuralBinaryNetworkError.invalidCheckpoint
            }
        }

        private static func integer(_ bytes: [UInt8], offset: Int, width: Int) -> UInt64 {
            (0 ..< width).reduce(0) { result, index in
                result | (UInt64(bytes[offset + index]) << (index * 8))
            }
        }
    }

    public static func decode(_ data: Data, table: DataTable) throws -> NeuralBinaryNetworkTrainingCheckpointRecord {
        var cursor = 0
        guard try take(data, count: magic.count, cursor: &cursor) == magic,
              try readInteger(data, width: 4, cursor: &cursor) == UInt64(version) else {
            throw NeuralBinaryNetworkError.invalidCheckpoint
        }
        let headerLength = try checkedInt(readInteger(data, width: 8, cursor: &cursor))
        let headerBytes = try take(data, count: headerLength, cursor: &cursor)
        let numericLength = try checkedInt(readInteger(data, width: 8, cursor: &cursor))
        guard numericLength == data.count - cursor else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        let jsonDecoder = JSONDecoder()
        jsonDecoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = table
        let header = try jsonDecoder.decode(Header.self, from: Data(headerBytes))
        let featureCount = header.trainingData.featureNames.count
        let hiddenCount = header.configuration.hiddenUnitCount
        let elementCount = try checkedElementCount(featureCount: featureCount, hiddenCount: hiddenCount)
        let width = header.kind == "cpuFloat64" ? 8 : 4
        let (requiredNumericLength, overflow) = elementCount.multipliedReportingOverflow(by: width)
        guard !overflow, requiredNumericLength == numericLength else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        let trainingData = try NeuralBinaryNetworkData.restoring(header.trainingData, from: table)
        var numeric = NumericReader(data: data, cursor: cursor)
        switch header.kind {
        case "cpuFloat64":
            guard header.algorithmVersion == NeuralBinaryNetworkTrainer.algorithmVersion else {
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
            let magnitudes = try numeric.doubleArray(count: featureCount)
            let means = try numeric.doubleArray(count: featureCount)
            let scales = try numeric.doubleArray(count: featureCount)
            let weights = try numeric.doubleMatrix(rows: hiddenCount, columns: featureCount)
            let biases = try numeric.doubleArray(count: hiddenCount)
            let outputWeights = try numeric.doubleArray(count: hiddenCount)
            let outputBias = try numeric.double()
            guard numeric.cursor == data.count else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            let checkpoint = try NeuralBinaryNetworkTrainingCheckpoint(
                trainingData: trainingData, configuration: header.configuration,
                featureMagnitudes: magnitudes, featureMeansInMagnitudeUnits: means,
                featureScalesInMagnitudeUnits: scales, inputWeights: weights, hiddenBiases: biases,
                outputWeights: outputWeights, outputBias: outputBias, epochIndex: header.epochIndex,
                shuffledRowOrder: header.shuffledRowOrder, nextBatchOffset: header.nextBatchOffset,
                randomGeneratorState: header.randomGeneratorState, completedEpochs: header.completedEpochs,
                finalTrainingLoss: header.finalTrainingLoss, schemaVersion: header.schemaVersion,
                execution: header.execution, optimizer: header.optimizer, validateSnapshot: true
            )
            return .cpuFloat64(checkpoint)
        case "gpuFloat32":
            guard header.schemaVersion == 1,
                  header.algorithmVersion == NeuralBinaryNetworkTrainer.algorithmVersion,
                  Double(Float(header.finalTrainingLoss)) == header.finalTrainingLoss else {
                throw NeuralBinaryNetworkError.invalidCheckpoint
            }
            let magnitudes = try numeric.floatArray(count: featureCount)
            let means = try numeric.floatArray(count: featureCount)
            let scales = try numeric.floatArray(count: featureCount)
            let weights = try numeric.floatMatrix(rows: hiddenCount, columns: featureCount)
            let biases = try numeric.floatArray(count: hiddenCount)
            let outputWeights = try numeric.floatArray(count: hiddenCount)
            let outputBias = try numeric.float()
            guard numeric.cursor == data.count else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            let checkpoint = try NeuralBinaryNetworkFloat32Checkpoint(
                execution: header.execution, optimizer: header.optimizer, trainingData: trainingData,
                configuration: header.configuration, featureMagnitudes: magnitudes,
                featureMeansInMagnitudeUnits: means, featureScalesInMagnitudeUnits: scales,
                inputWeights: weights, hiddenBiases: biases, outputWeights: outputWeights,
                outputBias: outputBias, epochIndex: header.epochIndex,
                shuffledRowOrder: header.shuffledRowOrder, nextBatchOffset: header.nextBatchOffset,
                randomGeneratorState: header.randomGeneratorState, completedEpochs: header.completedEpochs,
                finalTrainingLoss: Float(header.finalTrainingLoss)
            )
            return .gpuFloat32(checkpoint)
        default:
            throw NeuralBinaryNetworkError.invalidCheckpoint
        }
    }

    private static func encodedHeader(
        _ checkpoint: NeuralBinaryNetworkTrainingCheckpointRecord, table: DataTable
    ) throws -> (Header, Data) {
        let header: Header
        switch checkpoint {
        case let .cpuFloat64(value):
            header = Header(
                kind: "cpuFloat64", schemaVersion: value.schemaVersion, algorithmVersion: value.algorithmVersion,
                execution: value.execution, optimizer: value.optimizer, trainingData: value.trainingData.archivedReference(),
                configuration: value.configuration, epochIndex: value.epochIndex,
                shuffledRowOrder: value.shuffledRowOrder, nextBatchOffset: value.nextBatchOffset,
                randomGeneratorState: value.randomGeneratorState, completedEpochs: value.completedEpochs,
                finalTrainingLoss: value.finalTrainingLoss
            )
        case let .gpuFloat32(value):
            header = Header(
                kind: "gpuFloat32", schemaVersion: value.schemaVersion,
                algorithmVersion: value.execution.modelAlgorithmVersion, execution: value.execution,
                optimizer: value.optimizer, trainingData: value.trainingData.archivedReference(), configuration: value.configuration,
                epochIndex: value.epochIndex, shuffledRowOrder: value.shuffledRowOrder,
                nextBatchOffset: value.nextBatchOffset, randomGeneratorState: value.randomGeneratorState,
                completedEpochs: value.completedEpochs, finalTrainingLoss: Double(value.finalTrainingLoss)
            )
        }
        let jsonEncoder = JSONEncoder()
        jsonEncoder.outputFormatting = [.sortedKeys]
        jsonEncoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = table
        return (header, try jsonEncoder.encode(header))
    }

    private static func appendNumeric(
        _ checkpoint: NeuralBinaryNetworkTrainingCheckpointRecord, to output: inout ChunkEmitter
    ) throws {
        switch checkpoint {
        case let .cpuFloat64(value):
            for number in value.featureMagnitudes { try output.append(number.bitPattern, width: 8) }
            for number in value.featureMeansInMagnitudeUnits { try output.append(number.bitPattern, width: 8) }
            for number in value.featureScalesInMagnitudeUnits { try output.append(number.bitPattern, width: 8) }
            for row in value.inputWeights {
                for number in row { try output.append(number.bitPattern, width: 8) }
            }
            for number in value.hiddenBiases { try output.append(number.bitPattern, width: 8) }
            for number in value.outputWeights { try output.append(number.bitPattern, width: 8) }
            try output.append(value.outputBias.bitPattern, width: 8)
        case let .gpuFloat32(value):
            for number in value.featureMagnitudes { try output.append(UInt64(number.bitPattern), width: 4) }
            for number in value.featureMeansInMagnitudeUnits { try output.append(UInt64(number.bitPattern), width: 4) }
            for number in value.featureScalesInMagnitudeUnits { try output.append(UInt64(number.bitPattern), width: 4) }
            for row in value.inputWeights {
                for number in row { try output.append(UInt64(number.bitPattern), width: 4) }
            }
            for number in value.hiddenBiases { try output.append(UInt64(number.bitPattern), width: 4) }
            for number in value.outputWeights { try output.append(UInt64(number.bitPattern), width: 4) }
            try output.append(UInt64(value.outputBias.bitPattern), width: 4)
        }
    }

    private static func checkedElementCount(featureCount: Int, hiddenCount: Int) throws -> Int {
        guard featureCount > 0, hiddenCount > 0 else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        let (matrixCount, matrixOverflow) = featureCount.multipliedReportingOverflow(by: hiddenCount)
        let (threeFeatures, featureOverflow) = featureCount.multipliedReportingOverflow(by: 3)
        let (twoHidden, hiddenOverflow) = hiddenCount.multipliedReportingOverflow(by: 2)
        guard !matrixOverflow, !featureOverflow, !hiddenOverflow else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        let (first, firstOverflow) = matrixCount.addingReportingOverflow(threeFeatures)
        let (second, secondOverflow) = first.addingReportingOverflow(twoHidden)
        let (total, totalOverflow) = second.addingReportingOverflow(1)
        guard !firstOverflow, !secondOverflow, !totalOverflow else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        return total
    }

    private static func checkedInt(_ value: UInt64) throws -> Int {
        guard value <= UInt64(Int.max) else { throw NeuralBinaryNetworkError.invalidCheckpoint }
        return Int(value)
    }

    private static func take(_ data: Data, count: Int, cursor: inout Int) throws -> [UInt8] {
        guard count >= 0, cursor <= data.count, count <= data.count - cursor else {
            throw NeuralBinaryNetworkError.invalidCheckpoint
        }
        let bytes = Array(data[cursor ..< cursor + count])
        cursor += count
        return bytes
    }

    private static func readInteger(_ data: Data, width: Int, cursor: inout Int) throws -> UInt64 {
        try take(data, count: width, cursor: &cursor).enumerated().reduce(0) {
            $0 | (UInt64($1.element) << ($1.offset * 8))
        }
    }

    private struct ChunkEmitter {
        let chunkSize: Int
        let writeChunk: (Data) throws -> Void
        var buffer: [UInt8]

        init(chunkSize: Int, writeChunk: @escaping (Data) throws -> Void) {
            self.chunkSize = chunkSize
            self.writeChunk = writeChunk
            buffer = []
            buffer.reserveCapacity(chunkSize)
        }

        mutating func append(_ value: UInt64, width: Int) throws {
            for index in 0 ..< width {
                buffer.append(UInt8(truncatingIfNeeded: value >> (index * 8)))
                if buffer.count == chunkSize { try flush() }
            }
        }

        mutating func append(_ bytes: [UInt8]) throws {
            var lowerBound = 0
            while lowerBound < bytes.count {
                let count = min(chunkSize - buffer.count, bytes.count - lowerBound)
                buffer.append(contentsOf: bytes[lowerBound ..< lowerBound + count])
                lowerBound += count
                if buffer.count == chunkSize { try flush() }
            }
        }

        mutating func append(_ data: Data) throws {
            var lowerBound = data.startIndex
            while lowerBound < data.endIndex {
                let count = min(chunkSize - buffer.count, data.distance(from: lowerBound, to: data.endIndex))
                let upperBound = data.index(lowerBound, offsetBy: count)
                buffer.append(contentsOf: data[lowerBound ..< upperBound])
                lowerBound = upperBound
                if buffer.count == chunkSize { try flush() }
            }
        }

        mutating func flush() throws {
            guard !buffer.isEmpty else { return }
            try writeChunk(Data(buffer))
            buffer.removeAll(keepingCapacity: true)
        }
    }

    private struct NumericReader {
        let data: Data
        var cursor: Int

        mutating func double() throws -> Double { Double(bitPattern: try integer(width: 8)) }
        mutating func float() throws -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: try integer(width: 4))) }
        mutating func doubleArray(count: Int) throws -> [Double] { try (0 ..< count).map { _ in try double() } }
        mutating func floatArray(count: Int) throws -> [Float] { try (0 ..< count).map { _ in try float() } }
        mutating func doubleMatrix(rows: Int, columns: Int) throws -> [[Double]] {
            try (0 ..< rows).map { _ in try doubleArray(count: columns) }
        }
        mutating func floatMatrix(rows: Int, columns: Int) throws -> [[Float]] {
            try (0 ..< rows).map { _ in try floatArray(count: columns) }
        }
        mutating func integer(width: Int) throws -> UInt64 {
            guard cursor <= data.count, width <= data.count - cursor else { throw NeuralBinaryNetworkError.invalidCheckpoint }
            defer { cursor += width }
            return data[cursor ..< cursor + width].enumerated().reduce(0) {
                $0 | (UInt64($1.element) << ($1.offset * 8))
            }
        }
    }
}
