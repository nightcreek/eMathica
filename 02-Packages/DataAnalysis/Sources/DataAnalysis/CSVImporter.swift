import Foundation

public struct CSVImportOptions: Sendable {
    /// Columns named here are parsed as finite Binary64 numbers.
    public var numericColumns: Set<String>
    /// Columns named here become categories. Other columns stay text.
    public var categoryColumns: Set<String>
    /// Only exact field matches are treated as missing; empty fields are always missing.
    public var additionalMissingTokens: Set<String>

    public init(
        numericColumns: Set<String>,
        additionalMissingTokens: Set<String> = [],
        categoryColumns: Set<String> = []
    ) {
        self.numericColumns = numericColumns
        self.additionalMissingTokens = additionalMissingTokens
        self.categoryColumns = categoryColumns
    }
}

public struct CSVImportPreview: Equatable, Sendable {
    public let headers: [String]
    public let sampleRows: [[String]]
    public let totalRowCount: Int

    public init(headers: [String], sampleRows: [[String]], totalRowCount: Int) {
        self.headers = headers
        self.sampleRows = sampleRows
        self.totalRowCount = totalRowCount
    }
}

public enum CSVImportError: Error, Equatable, Sendable {
    case invalidUTF8
    case emptyInput
    case malformedQuoting(atByte: Int)
    case emptyHeader(index: Int)
    case duplicateHeader(String)
    case unknownNumericColumn(String)
    case unknownCategoryColumn(String)
    case conflictingColumnTypes(String)
    case inconsistentFieldCount(record: Int, expected: Int, actual: Int)
}

public enum CSVImporter {
    /// Explicit field separator; quote and line-ending rules are the same for both.
    public enum Delimiter: Sendable {
        case comma, tab

        fileprivate var byte: UInt8 {
            switch self {
            case .comma: 44
            case .tab: 9
            }
        }
    }

    /// Parses a small display sample while validating the same CSV structure used by import.
    public static func preview(_ data: Data) throws -> CSVImportPreview {
        try preview(data, delimiter: .comma)
    }

    public static func preview(_ data: Data, delimiter: Delimiter) throws -> CSVImportPreview {
        var header: [String]?
        var sampleRows: [[String]] = []
        var totalRowCount = 0
        var validationError: CSVImportError?
        try parseRecords(data, separator: delimiter.byte) { record in
            guard let currentHeader = header else {
                do {
                    try Self.validateHeader(record)
                } catch let error as CSVImportError {
                    validationError = error
                } catch {
                    validationError = .emptyInput
                }
                header = record
                return
            }
            if record.count != currentHeader.count, validationError == nil {
                validationError = .inconsistentFieldCount(
                    record: totalRowCount + 2, expected: currentHeader.count, actual: record.count
                )
            }
            if record.count == currentHeader.count, sampleRows.count < 5 { sampleRows.append(record) }
            totalRowCount += 1
        }
        if let validationError { throw validationError }
        guard let header else { throw CSVImportError.emptyInput }
        return CSVImportPreview(
            headers: header,
            sampleRows: sampleRows,
            totalRowCount: totalRowCount
        )
    }

    public static func importTable(_ data: Data, options: CSVImportOptions) throws -> DataTable {
        try importTable(data, options: options, delimiter: .comma)
    }

    public static func importTable(
        _ data: Data, options: CSVImportOptions, delimiter: Delimiter
    ) throws -> DataTable {
        var header: [String]?
        var cellsByColumn: [[TableCell]] = []
        var rowCount = 0
        var validationError: CSVImportError?
        try parseRecords(data, separator: delimiter.byte) { row in
            guard let currentHeader = header else {
                do {
                    try Self.validateHeader(row)
                    try Self.validate(options: options, header: row)
                } catch let error as CSVImportError {
                    validationError = error
                } catch {
                    validationError = .emptyInput
                }
                header = row
                if validationError == nil {
                    cellsByColumn = Array(repeating: [], count: row.count)
                }
                return
            }
            if row.count != currentHeader.count {
                if validationError == nil {
                    validationError = .inconsistentFieldCount(
                        record: rowCount + 2, expected: currentHeader.count, actual: row.count
                    )
                }
                rowCount += 1
                return
            }
            if validationError == nil {
                for columnIndex in currentHeader.indices {
                    let raw = row[columnIndex]
                    let cell: TableCell
                    if raw.isEmpty || options.additionalMissingTokens.contains(raw) {
                        cell = .missing
                    } else if options.numericColumns.contains(currentHeader[columnIndex]) {
                        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let value = Double(trimmed), value.isFinite {
                            cell = .number(value)
                        } else {
                            cell = .invalid(
                                rawValue: raw,
                                issue: Double(trimmed) == nil ? .notNumeric : .nonFiniteNumber
                            )
                        }
                    } else if options.categoryColumns.contains(currentHeader[columnIndex]) {
                        cell = .category(raw)
                    } else {
                        cell = .text(raw)
                    }
                    cellsByColumn[columnIndex].append(cell)
                }
            }
            rowCount += 1
        }
        if let validationError { throw validationError }
        guard let header else { throw CSVImportError.emptyInput }
        let columns = header.enumerated().map { index, name in
            DataColumn(
                id: ColumnID(rawValue: "csv-column-\(index)"),
                name: name,
                kind: options.numericColumns.contains(name) ? .number
                    : options.categoryColumns.contains(name) ? .category : .text,
                cells: cellsByColumn[index]
            )
        }
        return try DataTable(
            rowIDs: (0 ..< rowCount).map { RowID(rawValue: "csv-row-\($0 + 1)") },
            columns: columns
        )
    }

    private static func validateHeader(_ header: [String]) throws {
        guard !header.isEmpty else { throw CSVImportError.emptyInput }
        var names = Set<String>()
        for (index, name) in header.enumerated() {
            guard !name.isEmpty else { throw CSVImportError.emptyHeader(index: index) }
            guard names.insert(name).inserted else { throw CSVImportError.duplicateHeader(name) }
        }
    }

    private static func validate(options: CSVImportOptions, header: [String]) throws {
        let names = Set(header)
        for numericColumn in options.numericColumns where !names.contains(numericColumn) {
            throw CSVImportError.unknownNumericColumn(numericColumn)
        }
        for categoryColumn in options.categoryColumns where !names.contains(categoryColumn) {
            throw CSVImportError.unknownCategoryColumn(categoryColumn)
        }
        if let conflicting = options.numericColumns.intersection(options.categoryColumns).sorted().first {
            throw CSVImportError.conflictingColumnTypes(conflicting)
        }
    }

    private static func parseRecords(_ data: Data, separator: UInt8, onRecord: ([String]) -> Void) throws {
        guard let text = String(data: data, encoding: .utf8) else { throw CSVImportError.invalidUTF8 }
        if let _ = try text.utf8.withContiguousStorageIfAvailable({ bytes in
            try parseRecords(bytes, separator: separator, onRecord: onRecord)
        }) {
            return
        }
        let fallback = Array(text.utf8)
        try fallback.withUnsafeBufferPointer { bytes in
            try parseRecords(bytes, separator: separator, onRecord: onRecord)
        }
    }

    private static func parseRecords(
        _ bytes: UnsafeBufferPointer<UInt8>, separator: UInt8, onRecord: ([String]) -> Void
    ) throws {
        let bomLength = bytes.count >= 3
            && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF ? 3 : 0
        var record: [String] = []
        var field: [UInt8] = []
        var inQuotes = false
        var afterQuote = false
        var index = bomLength

        func finishField() {
            record.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
            afterQuote = false
        }
        func finishRecord() {
            finishField()
            onRecord(record)
            record = []
        }

        while index < bytes.count {
            let character = bytes[index]
            if inQuotes {
                if character == 34 {
                    if index + 1 < bytes.count && bytes[index + 1] == 34 {
                        field.append(34)
                        index += 1
                    } else {
                        inQuotes = false
                        afterQuote = true
                    }
                } else {
                    field.append(character)
                }
            } else if afterQuote {
                if character == separator {
                    finishField()
                } else if character == 10 {
                    finishRecord()
                } else if character == 13 {
                    if index + 1 < bytes.count && bytes[index + 1] == 10 { index += 1 }
                    finishRecord()
                } else {
                    throw CSVImportError.malformedQuoting(atByte: index - bomLength)
                }
            } else if character == separator {
                finishField()
            } else if character == 10 {
                finishRecord()
            } else if character == 13 {
                if index + 1 < bytes.count && bytes[index + 1] == 10 { index += 1 }
                finishRecord()
            } else if character == 34 {
                guard field.isEmpty else { throw CSVImportError.malformedQuoting(atByte: index - bomLength) }
                inQuotes = true
            } else {
                field.append(character)
            }
            index += 1
        }
        guard !inQuotes else { throw CSVImportError.malformedQuoting(atByte: bytes.count - bomLength) }
        if afterQuote || !field.isEmpty || !record.isEmpty { finishRecord() }
    }

}
