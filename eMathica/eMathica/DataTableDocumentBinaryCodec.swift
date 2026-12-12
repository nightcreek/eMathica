import DataAnalysis
import Foundation
import Persistence

/// App-owned native document encoding for DataTable. DataAnalysis owns table semantics;
/// Persistence treats this payload as opaque bytes.
nonisolated enum DataTableDocumentBinaryCodec {
    static let identifier = "data.table"
    static let contentType = "org.emathica.data.table+binary"
    static let version: UInt32 = 2
    private static let magic = Array("EMDTBL02".utf8)
    private static let chunkSize = 64 * 1024

    enum CodecError: Error, Equatable {
        case malformed
        case unsupportedVersion(UInt32)
        case invalidUTF8
        case integerOverflow
        case invalidTag(UInt8)
        case shapeMismatch
        case trailingBytes
        case payloadLengthMismatch
    }

    static func encodedByteCount(_ table: DataTable) throws -> UInt64 {
        var total = UInt64(magic.count)
        try add(16, to: &total) // row and column counts
        for rowID in table.rowIDs {
            try add(stringByteCount(rowID.rawValue), plusLengthPrefixTo: &total)
        }
        for column in table.columns {
            try add(stringByteCount(column.id.rawValue), plusLengthPrefixTo: &total)
            try add(stringByteCount(column.name), plusLengthPrefixTo: &total)
            try add(1, to: &total) // ColumnKind
            for cell in column.cells {
                try add(1, to: &total) // cell tag
                switch cell {
                case .number:
                    try add(8, to: &total)
                case .text(let value), .category(let value):
                    try add(stringByteCount(value), plusLengthPrefixTo: &total)
                case .boolean:
                    try add(1, to: &total)
                case .missing:
                    break
                case .invalid(let rawValue, _):
                    try add(stringByteCount(rawValue), plusLengthPrefixTo: &total)
                    try add(1, to: &total) // CellIssue
                }
            }
        }
        return total
    }

    static func encode(_ table: DataTable) throws -> [UInt8] {
        var result: [UInt8] = []
        if let capacity = Int(exactly: try encodedByteCount(table)) { result.reserveCapacity(capacity) }
        try encode(table) { chunk in result.append(contentsOf: chunk) }
        return result
    }

    static func encode(_ table: DataTable, to sink: PartitionPayloadChunkSink) throws {
        try encode(table) { try sink.write(Data($0)) }
    }

    static func encode(_ table: DataTable, writeChunk: @escaping ([UInt8]) throws -> Void) throws {
        var writer = ChunkWriter(writeChunk: writeChunk)
        try writer.append(contentsOf: magic)
        try writer.append(UInt64(table.rowIDs.count))
        try writer.append(UInt64(table.columns.count))
        for rowID in table.rowIDs { try writer.appendString(rowID.rawValue) }
        for column in table.columns {
            try writer.appendString(column.id.rawValue)
            try writer.appendString(column.name)
            try writer.append(kindTag(column.kind))
            for cell in column.cells {
                switch cell {
                case .number(let value):
                    try writer.append(UInt8(1))
                    try writer.append(value.bitPattern)
                case .text(let value):
                    try writer.append(UInt8(2))
                    try writer.appendString(value)
                case .category(let value):
                    try writer.append(UInt8(3))
                    try writer.appendString(value)
                case .boolean(let value):
                    try writer.append(UInt8(4))
                    try writer.append(UInt8(value ? 1 : 0))
                case .missing:
                    try writer.append(UInt8(0))
                case .invalid(let rawValue, let issue):
                    try writer.append(UInt8(5))
                    try writer.appendString(rawValue)
                    try writer.append(issueTag(issue))
                }
            }
        }
        try writer.finish()
    }

    static func makeStreamedPayload(_ table: DataTable) throws -> StreamedPartitionPayload {
        let byteCount = try encodedByteCount(table)
        return StreamedPartitionPayload(
            identifier: identifier, contentType: contentType, version: version, byteCount: byteCount
        ) { sink in try encode(table, to: sink) }
    }

    static func decode(_ bytes: [UInt8]) throws -> DataTable {
        let decoder = StreamDecoder(expectedByteCount: UInt64(bytes.count))
        try decoder.append(Data(bytes))
        return try decoder.finish()
    }

    static func decode(_ payload: PartitionPayload) throws -> DataTable {
        guard payload.identifier == identifier else { throw CodecError.malformed }
        guard payload.contentType == contentType, payload.version == version else {
            throw CodecError.unsupportedVersion(payload.version)
        }
        return try decode(payload.bytes)
    }

    final class StreamDecoder {
        private enum Phase {
            case magic
            case rowCount
            case columnCount
            case rowIDLength
            case rowIDBytes(UInt64)
            case columnIDLength
            case columnIDBytes(UInt64)
            case columnNameLength
            case columnNameBytes(UInt64)
            case columnKind
            case cellTag
            case cellNumber
            case cellStringLength(UInt8)
            case cellStringBytes(UInt8, UInt64)
            case cellBoolean
            case cellIssue
            case complete
        }

        private let expectedByteCount: UInt64
        private var receivedByteCount: UInt64 = 0
        private var input: [UInt8] = []
        private var inputOffset = 0
        private var phase: Phase = .magic
        private var rowCount: Int?
        private var columnCount: Int?
        private var rowIDs: [RowID] = []
        private var columns: [DataColumn] = []
        private var currentColumnID: ColumnID?
        private var currentColumnName: String?
        private var currentColumnKind: ColumnKind?
        private var currentCells: [TableCell] = []
        private var cellIndex = 0
        private var pendingStringLength: UInt64?
        private var pendingStringBytes: [UInt8] = []

        init(expectedByteCount: UInt64) {
            self.expectedByteCount = expectedByteCount
        }

        func append(_ chunk: Data) throws {
            let (nextCount, overflow) = receivedByteCount.addingReportingOverflow(UInt64(chunk.count))
            guard !overflow, nextCount <= expectedByteCount else { throw CodecError.payloadLengthMismatch }
            receivedByteCount = nextCount
            input.append(contentsOf: chunk)
            try parseAvailable()
        }

        func finish() throws -> DataTable {
            guard receivedByteCount == expectedByteCount else { throw CodecError.payloadLengthMismatch }
            try parseAvailable()
            guard case .complete = phase, inputOffset == input.count,
                  pendingStringLength == nil, pendingStringBytes.isEmpty else {
                throw CodecError.malformed
            }
            return try DataTable(rowIDs: rowIDs, columns: columns)
        }

        private func parseAvailable() throws {
            parseLoop: while true {
                switch phase {
                case .magic:
                    guard let bytes = take(magic.count) else { break parseLoop }
                    guard bytes == magic else { throw CodecError.malformed }
                    phase = .rowCount

                case .rowCount:
                    guard let value = takeInteger(width: 8) else { break parseLoop }
                    let remaining = remainingByteCount
                    guard value <= UInt64(Int.max), value <= remaining / 8 else { throw CodecError.shapeMismatch }
                    rowCount = Int(value)
                    rowIDs.reserveCapacity(Int(value))
                    phase = .columnCount

                case .columnCount:
                    guard let value = takeInteger(width: 8) else { break parseLoop }
                    let (minimumBytesPerColumn, overflow) = UInt64(rowCount ?? 0).addingReportingOverflow(17)
                    guard !overflow, value <= UInt64(Int.max),
                          value <= remainingByteCount / minimumBytesPerColumn else {
                        throw CodecError.shapeMismatch
                    }
                    columnCount = Int(value)
                    columns.reserveCapacity(Int(value))
                    if rowIDs.count < (rowCount ?? 0) { phase = .rowIDLength }
                    else if value > 0 { phase = .columnIDLength }
                    else { phase = .complete }

                case .rowIDLength:
                    guard let length = takeInteger(width: 8) else { break parseLoop }
                    try validateStringLength(length)
                    phase = .rowIDBytes(length)

                case .rowIDBytes(let length):
                    guard let value = try takeString(length: length) else { break parseLoop }
                    rowIDs.append(RowID(rawValue: value))
                    if rowIDs.count == (rowCount ?? 0) {
                        phase = (columnCount ?? 0) == 0 ? .complete : .columnIDLength
                    } else {
                        phase = .rowIDLength
                    }

                case .columnIDLength:
                    guard let length = takeInteger(width: 8) else { break parseLoop }
                    try validateStringLength(length)
                    phase = .columnIDBytes(length)

                case .columnIDBytes(let length):
                    guard let value = try takeString(length: length) else { break parseLoop }
                    currentColumnID = ColumnID(rawValue: value)
                    phase = .columnNameLength

                case .columnNameLength:
                    guard let length = takeInteger(width: 8) else { break parseLoop }
                    try validateStringLength(length)
                    phase = .columnNameBytes(length)

                case .columnNameBytes(let length):
                    guard let value = try takeString(length: length) else { break parseLoop }
                    currentColumnName = value
                    phase = .columnKind

                case .columnKind:
                    guard let tag = takeByte() else { break parseLoop }
                    currentColumnKind = try kind(for: tag)
                    currentCells = []
                    currentCells.reserveCapacity(rowCount ?? 0)
                    cellIndex = 0
                    if (rowCount ?? 0) == 0 { try finishCurrentColumn() }
                    else { phase = .cellTag }

                case .cellTag:
                    guard let tag = takeByte() else { break parseLoop }
                    switch tag {
                    case 0: try appendCell(.missing)
                    case 1: phase = .cellNumber
                    case 2, 3: phase = .cellStringLength(tag)
                    case 4: phase = .cellBoolean
                    case 5: phase = .cellStringLength(tag)
                    default: throw CodecError.invalidTag(tag)
                    }

                case .cellNumber:
                    guard let bits = takeInteger(width: 8) else { break parseLoop }
                    try appendCell(.number(Double(bitPattern: bits)))

                case .cellStringLength(let tag):
                    guard let length = takeInteger(width: 8) else { break parseLoop }
                    try validateStringLength(length)
                    phase = .cellStringBytes(tag, length)

                case .cellStringBytes(let tag, let length):
                    guard let value = try takeString(length: length) else { break parseLoop }
                    switch tag {
                    case 2: try appendCell(.text(value))
                    case 3: try appendCell(.category(value))
                    case 5:
                        guard let issueTag = takeByte() else {
                            // Keep the decoded field pending until the issue tag arrives.
                            pendingDecodedInvalidRawValue = value
                            phase = .cellIssue
                            break parseLoop
                        }
                        try appendCell(.invalid(rawValue: value, issue: issue(for: issueTag)))
                    default: throw CodecError.invalidTag(tag)
                    }

                case .cellBoolean:
                    guard let value = takeByte() else { break parseLoop }
                    guard value <= 1 else { throw CodecError.invalidTag(value) }
                    try appendCell(.boolean(value == 1))

                case .cellIssue:
                    guard let tag = takeByte(), let rawValue = pendingDecodedInvalidRawValue else { break parseLoop }
                    pendingDecodedInvalidRawValue = nil
                    try appendCell(.invalid(rawValue: rawValue, issue: issue(for: tag)))

                case .complete:
                    guard inputOffset == input.count else { throw CodecError.trailingBytes }
                    break parseLoop
                }
            }
            compactInputIfNeeded()
        }

        private var pendingDecodedInvalidRawValue: String?

        private var remainingByteCount: UInt64 { expectedByteCount - receivedByteCount + UInt64(input.count - inputOffset) }

        private func appendCell(_ cell: TableCell) throws {
            currentCells.append(cell)
            cellIndex += 1
            if cellIndex == (rowCount ?? 0) { try finishCurrentColumn() }
            else { phase = .cellTag }
        }

        private func finishCurrentColumn() throws {
            guard let id = currentColumnID, let name = currentColumnName, let kind = currentColumnKind else {
                throw CodecError.malformed
            }
            columns.append(DataColumn(id: id, name: name, kind: kind, cells: currentCells))
            currentColumnID = nil
            currentColumnName = nil
            currentColumnKind = nil
            currentCells = []
            if columns.count == (columnCount ?? 0) { phase = .complete }
            else { phase = .columnIDLength }
        }

        private func take(_ count: Int) -> [UInt8]? {
            guard count >= 0, input.count - inputOffset >= count else { return nil }
            defer { inputOffset += count }
            return Array(input[inputOffset ..< inputOffset + count])
        }

        private func takeByte() -> UInt8? {
            guard inputOffset < input.count else { return nil }
            defer { inputOffset += 1 }
            return input[inputOffset]
        }

        private func takeInteger(width: Int) -> UInt64? {
            guard let bytes = take(width) else { return nil }
            return bytes.enumerated().reduce(UInt64(0)) { partial, item in
                partial | (UInt64(item.element) << (item.offset * 8))
            }
        }

        private func takeString(length: UInt64) throws -> String? {
            if pendingStringLength == nil {
                pendingStringLength = length
                pendingStringBytes.removeAll(keepingCapacity: true)
            }
            guard pendingStringLength == length else { throw CodecError.malformed }
            let remaining = length - UInt64(pendingStringBytes.count)
            let available = input.count - inputOffset
            let amount = Int(min(remaining, UInt64(available)))
            if amount > 0 {
                pendingStringBytes.append(contentsOf: input[inputOffset ..< inputOffset + amount])
                inputOffset += amount
            }
            guard UInt64(pendingStringBytes.count) == length else { return nil }
            guard let value = String(bytes: pendingStringBytes, encoding: .utf8) else { throw CodecError.invalidUTF8 }
            pendingStringLength = nil
            pendingStringBytes.removeAll(keepingCapacity: false)
            return value
        }

        private func validateStringLength(_ length: UInt64) throws {
            guard length <= UInt64(Int.max), length <= remainingByteCount else { throw CodecError.shapeMismatch }
        }

        private func compactInputIfNeeded() {
            guard inputOffset > 0 else { return }
            if inputOffset == input.count {
                input.removeAll(keepingCapacity: true)
                inputOffset = 0
            } else if inputOffset >= chunkSize {
                input = Array(input[inputOffset...])
                inputOffset = 0
            }
        }
    }

    private struct ChunkWriter {
        private var bytes: [UInt8] = []
        private let writeChunk: ([UInt8]) throws -> Void

        init(writeChunk: @escaping ([UInt8]) throws -> Void) {
            self.writeChunk = writeChunk
            bytes.reserveCapacity(chunkSize)
        }

        mutating func append(_ value: UInt8) throws {
            bytes.append(value)
            if bytes.count == chunkSize { try flush() }
        }

        mutating func append(_ value: UInt64) throws {
            for shift in stride(from: 0, to: 64, by: 8) { try append(UInt8(truncatingIfNeeded: value >> shift)) }
        }

        mutating func append(contentsOf values: [UInt8]) throws {
            for value in values { try append(value) }
        }

        mutating func appendString(_ value: String) throws {
            try append(UInt64(value.utf8.count))
            for byte in value.utf8 { try append(byte) }
        }

        mutating func finish() throws { try flush() }

        private mutating func flush() throws {
            guard !bytes.isEmpty else { return }
            try writeChunk(bytes)
            bytes.removeAll(keepingCapacity: true)
        }
    }

    private static func stringByteCount(_ value: String) throws -> UInt64 {
        guard let count = UInt64(exactly: value.utf8.count) else { throw CodecError.integerOverflow }
        return count
    }

    private static func add(_ amount: UInt64, to total: inout UInt64) throws {
        let (next, overflow) = total.addingReportingOverflow(amount)
        guard !overflow else { throw CodecError.integerOverflow }
        total = next
    }

    private static func add(_ byteCount: UInt64, plusLengthPrefixTo total: inout UInt64) throws {
        try add(8, to: &total)
        try add(byteCount, to: &total)
    }

    private static func kindTag(_ kind: ColumnKind) -> UInt8 {
        switch kind {
        case .number: 0
        case .text: 1
        case .category: 2
        case .boolean: 3
        }
    }

    private static func kind(for tag: UInt8) throws -> ColumnKind {
        switch tag {
        case 0: .number
        case 1: .text
        case 2: .category
        case 3: .boolean
        default: throw CodecError.invalidTag(tag)
        }
    }

    private static func issueTag(_ issue: CellIssue) -> UInt8 {
        switch issue {
        case .notNumeric: 0
        case .nonFiniteNumber: 1
        case .undefinedExpression: 2
        case .expressionEvaluationFailed: 3
        }
    }

    private static func issue(for tag: UInt8) throws -> CellIssue {
        switch tag {
        case 0: .notNumeric
        case 1: .nonFiniteNumber
        case 2: .undefinedExpression
        case 3: .expressionEvaluationFailed
        default: throw CodecError.invalidTag(tag)
        }
    }
}
