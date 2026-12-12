import DataAnalysis

enum DataViewSortDirection: Hashable {
    case ascending
    case descending
}

struct DataViewRow: Identifiable, Equatable {
    let id: RowID
    let sourceIndex: Int
}

enum DataViewSorting {
    static func rows(
        in table: DataTable,
        by columnID: ColumnID?,
        direction: DataViewSortDirection
    ) -> [DataViewRow] {
        let rows = table.rowIDs.enumerated().map { DataViewRow(id: $0.element, sourceIndex: $0.offset) }
        guard let columnID, let column = table.column(id: columnID) else { return rows }

        return rows.sorted { lhs, rhs in
            let left = column.cells[lhs.sourceIndex]
            let right = column.cells[rhs.sourceIndex]
            let leftIsSpecial = isMissingOrInvalid(left)
            let rightIsSpecial = isMissingOrInvalid(right)

            if leftIsSpecial || rightIsSpecial {
                if leftIsSpecial != rightIsSpecial { return !leftIsSpecial }
                return lhs.sourceIndex < rhs.sourceIndex
            }

            let order = compareValidCells(left, right)
            if order == .same { return lhs.sourceIndex < rhs.sourceIndex }
            return direction == .ascending ? order == .ascending : order == .descending
        }
    }

    private static func compareValidCells(_ lhs: TableCell, _ rhs: TableCell) -> ViewSortOrder {
        switch (lhs, rhs) {
        case let (.number(a), .number(b)):
            if a == b { return .same }
            return a < b ? .ascending : .descending
        case let (.text(a), .text(b)), let (.category(a), .category(b)):
            if a == b { return .same }
            return a < b ? .ascending : .descending
        case let (.boolean(a), .boolean(b)):
            if a == b { return .same }
            return a == false ? .ascending : .descending
        default:
            return .same
        }
    }

    private static func isMissingOrInvalid(_ cell: TableCell) -> Bool {
        switch cell {
        case .missing, .invalid: true
        default: false
        }
    }
}

private enum ViewSortOrder {
    case ascending
    case descending
    case same
}
