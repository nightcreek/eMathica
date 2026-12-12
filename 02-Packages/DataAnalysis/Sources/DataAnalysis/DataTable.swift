import Foundation

public struct RowID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

public struct ColumnID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

public enum ColumnKind: String, Codable, Sendable {
    case number
    case text
    case category
    case boolean
}

public enum CellIssue: String, Codable, Sendable {
    case notNumeric
    case nonFiniteNumber
    case undefinedExpression
    case expressionEvaluationFailed
}

public enum TableCell: Equatable, Codable, Sendable {
    case number(Double)
    case text(String)
    case category(String)
    case boolean(Bool)
    case missing
    case invalid(rawValue: String, issue: CellIssue)

    fileprivate func matches(_ kind: ColumnKind) -> Bool {
        switch (self, kind) {
        case (.number, .number), (.text, .text), (.category, .category), (.boolean, .boolean): true
        case (.missing, _), (.invalid, _): true
        default: false
        }
    }
}

public struct DataColumn: Equatable, Codable, Sendable {
    public let id: ColumnID
    public let name: String
    public let kind: ColumnKind
    public let cells: [TableCell]

    public init(id: ColumnID, name: String, kind: ColumnKind, cells: [TableCell]) {
        self.id = id
        self.name = name
        self.kind = kind
        self.cells = cells
    }
}

public enum DataTableError: Error, Equatable, Sendable {
    case duplicateRowID(RowID)
    case duplicateColumnID(ColumnID)
    case emptyColumnName
    case duplicateColumnName(String)
    case cellCountMismatch(column: ColumnID, expected: Int, actual: Int)
    case cellKindMismatch(row: RowID, column: ColumnID, expected: ColumnKind)
    case nonFiniteNumber(row: RowID, column: ColumnID)
    case rowNotFound(RowID)
    case columnNotFound(ColumnID)
}

/// An immutable, typed table value. Row/column identity is independent of display position.
public struct DataTable: Equatable, Codable, Sendable {
    public let rowIDs: [RowID]
    public let columns: [DataColumn]

    public init() {
        rowIDs = []
        columns = []
    }

    public init(rowIDs: [RowID], columns: [DataColumn]) throws {
        var seenRows = Set<RowID>()
        for rowID in rowIDs where !seenRows.insert(rowID).inserted {
            throw DataTableError.duplicateRowID(rowID)
        }

        var seenColumns = Set<ColumnID>()
        var seenColumnNames = Set<String>()
        for column in columns {
            guard seenColumns.insert(column.id).inserted else {
                throw DataTableError.duplicateColumnID(column.id)
            }
            guard !column.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw DataTableError.emptyColumnName
            }
            guard seenColumnNames.insert(column.name).inserted else {
                throw DataTableError.duplicateColumnName(column.name)
            }
            guard column.cells.count == rowIDs.count else {
                throw DataTableError.cellCountMismatch(
                    column: column.id,
                    expected: rowIDs.count,
                    actual: column.cells.count
                )
            }
            for (index, cell) in column.cells.enumerated() {
                guard cell.matches(column.kind) else {
                    throw DataTableError.cellKindMismatch(
                        row: rowIDs[index], column: column.id, expected: column.kind
                    )
                }
                if case let .number(value) = cell, !value.isFinite {
                    throw DataTableError.nonFiniteNumber(row: rowIDs[index], column: column.id)
                }
            }
        }
        self.rowIDs = rowIDs
        self.columns = columns
    }

    public func addingRow(id: RowID) throws -> DataTable {
        try DataTable(
            rowIDs: rowIDs + [id],
            columns: columns.map { column in
                DataColumn(
                    id: column.id,
                    name: column.name,
                    kind: column.kind,
                    cells: column.cells + [.missing]
                )
            }
        )
    }

    public func addingColumn(id: ColumnID, name: String, kind: ColumnKind) throws -> DataTable {
        try DataTable(
            rowIDs: rowIDs,
            columns: columns + [DataColumn(
                id: id,
                name: name,
                kind: kind,
                cells: Array(repeating: .missing, count: rowIDs.count)
            )]
        )
    }

    public func removingRow(id: RowID) throws -> DataTable {
        guard let rowIndex = rowIDs.firstIndex(of: id) else { throw DataTableError.rowNotFound(id) }
        return try DataTable(
            rowIDs: rowIDs.enumerated().compactMap { $0.offset == rowIndex ? nil : $0.element },
            columns: columns.map { column in
                DataColumn(
                    id: column.id,
                    name: column.name,
                    kind: column.kind,
                    cells: column.cells.enumerated().compactMap { $0.offset == rowIndex ? nil : $0.element }
                )
            }
        )
    }

    public func removingColumn(id: ColumnID) throws -> DataTable {
        guard columns.contains(where: { $0.id == id }) else { throw DataTableError.columnNotFound(id) }
        return try DataTable(rowIDs: rowIDs, columns: columns.filter { $0.id != id })
    }

    public func renamingColumn(id: ColumnID, to name: String) throws -> DataTable {
        guard let columnIndex = columns.firstIndex(where: { $0.id == id }) else {
            throw DataTableError.columnNotFound(id)
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DataTableError.emptyColumnName
        }
        guard !columns.enumerated().contains(where: { $0.offset != columnIndex && $0.element.name == name }) else {
            throw DataTableError.duplicateColumnName(name)
        }
        var renamedColumns = columns
        let column = renamedColumns[columnIndex]
        renamedColumns[columnIndex] = DataColumn(id: column.id, name: name, kind: column.kind, cells: column.cells)
        return try DataTable(rowIDs: rowIDs, columns: renamedColumns)
    }

    public func replacingCell(
        at rowID: RowID,
        columnID: ColumnID,
        with cell: TableCell
    ) throws -> DataTable {
        guard let rowIndex = rowIDs.firstIndex(of: rowID) else {
            throw DataTableError.rowNotFound(rowID)
        }
        guard let columnIndex = columns.firstIndex(where: { $0.id == columnID }) else {
            throw DataTableError.columnNotFound(columnID)
        }
        var updatedColumns = columns
        var updatedCells = updatedColumns[columnIndex].cells
        updatedCells[rowIndex] = cell
        updatedColumns[columnIndex] = DataColumn(
            id: updatedColumns[columnIndex].id,
            name: updatedColumns[columnIndex].name,
            kind: updatedColumns[columnIndex].kind,
            cells: updatedCells
        )
        return try DataTable(rowIDs: rowIDs, columns: updatedColumns)
    }

    public func column(id: ColumnID) -> DataColumn? {
        columns.first { $0.id == id }
    }

    private enum CodingKeys: String, CodingKey { case rowIDs, columns }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            rowIDs: container.decode([RowID].self, forKey: .rowIDs),
            columns: container.decode([DataColumn].self, forKey: .columns)
        )
    }
}
