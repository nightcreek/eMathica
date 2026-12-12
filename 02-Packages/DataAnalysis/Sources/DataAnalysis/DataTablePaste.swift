import Foundation

public struct DataTablePasteMatrix: Equatable, Sendable {
    public let rows: [[String]]
    public let columnCount: Int

    fileprivate init(rows: [[String]], columnCount: Int) {
        self.rows = rows
        self.columnCount = columnCount
    }
}

public enum DataTablePasteError: Error, Equatable, Sendable {
    case emptyPaste
    case unterminatedQuotedField(row: Int, column: Int)
    case charactersAfterQuotedField(row: Int, column: Int)
    case nonRectangularRow(row: Int, expected: Int, actual: Int)
    case startCellNotFound
    case pasteExceedsColumns(startColumn: String, pastedColumnCount: Int, availableColumnCount: Int)
    case newRowCountMismatch(expected: Int, actual: Int)
    case invalidValue(row: Int, column: String, value: String, expected: ColumnKind)
}

/// Parses and atomically applies a rectangular, tab-separated cell paste.
public enum DataTablePaste {
    public static func parse(_ text: String) throws -> DataTablePasteMatrix {
        let characters = Array(text)
        guard !characters.isEmpty else { throw DataTablePasteError.emptyPaste }

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotedField = false
        var afterQuotedField = false
        var endedWithRecordSeparator = false
        var index = 0

        while index < characters.count {
            let character = characters[index]
            if inQuotedField {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 2
                    } else {
                        inQuotedField = false
                        afterQuotedField = true
                        index += 1
                    }
                } else {
                    field.append(character)
                    index += 1
                }
                endedWithRecordSeparator = false
                continue
            }

            if afterQuotedField {
                if character == "\t" {
                    row.append(field)
                    field = ""
                    afterQuotedField = false
                    endedWithRecordSeparator = false
                    index += 1
                } else if isRecordSeparator(character) {
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                    afterQuotedField = false
                    index = nextRecordIndex(after: index, characters: characters)
                    endedWithRecordSeparator = true
                } else {
                    throw DataTablePasteError.charactersAfterQuotedField(row: rows.count + 1, column: row.count + 1)
                }
                continue
            }

            switch character {
            case "\"" where field.isEmpty:
                inQuotedField = true
                endedWithRecordSeparator = false
                index += 1
            case "\t":
                row.append(field)
                field = ""
                endedWithRecordSeparator = false
                index += 1
            default:
                if isRecordSeparator(character) {
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                    index = nextRecordIndex(after: index, characters: characters)
                    endedWithRecordSeparator = true
                } else {
                    field.append(character)
                    endedWithRecordSeparator = false
                    index += 1
                }
            }
        }

        if inQuotedField {
            throw DataTablePasteError.unterminatedQuotedField(row: rows.count + 1, column: row.count + 1)
        }
        if !endedWithRecordSeparator {
            row.append(field)
            rows.append(row)
        }
        guard let width = rows.first?.count, width > 0 else { throw DataTablePasteError.emptyPaste }
        for (index, row) in rows.enumerated() where row.count != width {
            throw DataTablePasteError.nonRectangularRow(row: index + 1, expected: width, actual: row.count)
        }
        return DataTablePasteMatrix(rows: rows, columnCount: width)
    }

    public static func applying(
        _ matrix: DataTablePasteMatrix,
        to table: DataTable,
        startingAt rowID: RowID,
        columnID: ColumnID,
        newRowIDs: [RowID]
    ) throws -> DataTable {
        guard let startingRow = table.rowIDs.firstIndex(of: rowID),
              let startingColumn = table.columns.firstIndex(where: { $0.id == columnID }) else {
            throw DataTablePasteError.startCellNotFound
        }
        guard startingColumn + matrix.columnCount <= table.columns.count else {
            throw DataTablePasteError.pasteExceedsColumns(
                startColumn: table.columns[startingColumn].name,
                pastedColumnCount: matrix.columnCount,
                availableColumnCount: table.columns.count - startingColumn
            )
        }

        let requiredRowCount = max(0, startingRow + matrix.rows.count - table.rowIDs.count)
        guard newRowIDs.count == requiredRowCount else {
            throw DataTablePasteError.newRowCountMismatch(expected: requiredRowCount, actual: newRowIDs.count)
        }
        let rowIDs = table.rowIDs + newRowIDs
        var cellsByColumn = table.columns.map { column in
            column.cells + Array(repeating: TableCell.missing, count: requiredRowCount)
        }

        for (pasteRow, values) in matrix.rows.enumerated() {
            let targetRow = startingRow + pasteRow
            for (pasteColumn, rawValue) in values.enumerated() {
                let targetColumn = startingColumn + pasteColumn
                let column = table.columns[targetColumn]
                guard let cell = typedCell(rawValue, kind: column.kind) else {
                    throw DataTablePasteError.invalidValue(
                        row: pasteRow + 1,
                        column: column.name,
                        value: rawValue,
                        expected: column.kind
                    )
                }
                cellsByColumn[targetColumn][targetRow] = cell
            }
        }
        let columns = zip(table.columns, cellsByColumn).map { pair in
            let (column, cells) = pair
            return DataColumn(id: column.id, name: column.name, kind: column.kind, cells: cells)
        }
        return try DataTable(rowIDs: rowIDs, columns: columns)
    }

    private static func typedCell(_ rawValue: String, kind: ColumnKind) -> TableCell? {
        guard !rawValue.isEmpty else { return .missing }
        switch kind {
        case .number:
            guard let value = Double(rawValue.trimmingCharacters(in: .whitespacesAndNewlines)), value.isFinite else {
                return nil
            }
            return .number(value)
        case .text:
            return .text(rawValue)
        case .category:
            return .category(rawValue)
        case .boolean:
            switch rawValue.lowercased() {
            case "true", "yes", "1": return .boolean(true)
            case "false", "no", "0": return .boolean(false)
            default: return nil
            }
        }
    }

    private static func isRecordSeparator(_ character: Character) -> Bool {
        character == "\n" || character == "\r" || character == "\r\n"
    }

    private static func nextRecordIndex(after index: Int, characters: [Character]) -> Int {
        return index + 1
    }
}
