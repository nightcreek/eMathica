import Foundation

public enum TextNormalizationMode: String, Codable, CaseIterable, Sendable {
    case trimWhitespace
    case lowercase
    case uppercase

    public func apply(to value: String) -> String {
        switch self {
        case .trimWhitespace: value.trimmingCharacters(in: .whitespacesAndNewlines)
        case .lowercase: value.lowercased()
        case .uppercase: value.uppercased()
        }
    }

    public var title: String {
        switch self {
        case .trimWhitespace: "trim surrounding whitespace"
        case .lowercase: "lowercase"
        case .uppercase: "uppercase"
        }
    }
}

/// A saved, replayable table-transform definition. Column references use identity, not display names.
public enum DataTransformStep: Codable, Equatable, Sendable {
    case projectColumns(columnIDs: [ColumnID])
    case categoryEquals(columnID: ColumnID, value: String)
    case textEquals(columnID: ColumnID, value: String)
    case numberBetween(columnID: ColumnID, minimum: Double, maximum: Double)
    case requireValidValue(columnID: ColumnID)
    case replaceMissingNumber(columnID: ColumnID, value: Double)
    case replaceMissingCategory(columnID: ColumnID, value: String)
    case replaceMissingText(columnID: ColumnID, value: String)
    case normalizeText(columnID: ColumnID, mode: TextNormalizationMode)
    case computedNumericColumn(id: ColumnID, name: String, expression: DataExpression)
    case groupedNumericSummary(
        groupColumnID: ColumnID,
        valueColumnID: ColumnID,
        missingPolicy: MissingValuePolicy,
        varianceConvention: VarianceConvention
    )
}

public struct DataTransformPipeline: Codable, Equatable, Sendable {
    public let steps: [DataTransformStep]

    public init(steps: [DataTransformStep] = []) {
        self.steps = steps
    }

    public func appending(_ step: DataTransformStep) -> DataTransformPipeline {
        DataTransformPipeline(steps: steps + [step])
    }

    public func replacingComputedNumericColumn(
        at index: Int,
        name: String,
        expression: DataExpression
    ) throws -> DataTransformPipeline {
        guard steps.indices.contains(index) else {
            throw DataTransformError.stepIndexOutOfRange(index)
        }
        guard case let .computedNumericColumn(id, _, _) = steps[index] else {
            throw DataTransformError.stepIsNotComputedNumericColumn(index)
        }
        var candidate = steps
        candidate[index] = .computedNumericColumn(id: id, name: name, expression: expression)
        return DataTransformPipeline(steps: candidate)
    }

    public func removingStep(at index: Int) throws -> DataTransformPipeline {
        guard steps.indices.contains(index) else {
            throw DataTransformError.stepIndexOutOfRange(index)
        }
        var candidate = steps
        candidate.remove(at: index)
        return DataTransformPipeline(steps: candidate)
    }

    public func movingStep(from sourceIndex: Int, to destinationIndex: Int) throws -> DataTransformPipeline {
        guard steps.indices.contains(sourceIndex) else {
            throw DataTransformError.stepIndexOutOfRange(sourceIndex)
        }
        guard steps.indices.contains(destinationIndex) else {
            throw DataTransformError.stepIndexOutOfRange(destinationIndex)
        }
        guard sourceIndex != destinationIndex else { return self }
        var candidate = steps
        let step = candidate.remove(at: sourceIndex)
        candidate.insert(step, at: destinationIndex)
        return DataTransformPipeline(steps: candidate)
    }

    public var isEmpty: Bool { steps.isEmpty }

    public var referencedColumnIDs: Set<ColumnID> {
        Set(steps.flatMap { step in
            switch step {
            case let .projectColumns(columnIDs): columnIDs
            case let .categoryEquals(columnID, _), let .textEquals(columnID, _), let .numberBetween(columnID, _, _),
                 let .requireValidValue(columnID), let .replaceMissingNumber(columnID, _),
                 let .replaceMissingCategory(columnID, _), let .replaceMissingText(columnID, _),
                 let .normalizeText(columnID, _): [columnID]
            case let .computedNumericColumn(_, _, expression): Array(expression.referencedColumnIDs)
            case let .groupedNumericSummary(groupColumnID, valueColumnID, _, _): [groupColumnID, valueColumnID]
            }
        })
    }

    public func execute(
        on source: DataTable,
        evaluateExpression: DataExpressionEvaluator? = nil
    ) throws -> DataTransformResult {
        guard !isEmpty else {
            return DataTransformResult(table: source, receipts: [], groupedNumericSummary: nil)
        }

        var selectedRows = source.rowIDs
        var selectedColumnIDs = source.columns.map(\.id)
        var replacementsByColumn: [ColumnID: [RowID: Double]] = [:]
        var categoryReplacementsByColumn: [ColumnID: [RowID: String]] = [:]
        var textReplacementsByColumn: [ColumnID: [RowID: String]] = [:]
        var receipts: [DataTransformStepReceipt] = []
        var groupingStep: DataTransformStep?
        var computedColumns: [DataColumn] = []

        if let computedIndex = steps.firstIndex(where: { if case .computedNumericColumn = $0 { true } else { false } }),
           steps[computedIndex...].contains(where: { if case .computedNumericColumn = $0 { false } else { true } }) {
            throw DataTransformError.computedColumnsMustBeFinalSteps
        }

        if let groupedIndex = steps.firstIndex(where: { if case .groupedNumericSummary = $0 { true } else { false } }),
           groupedIndex != steps.count - 1 {
            throw DataTransformError.groupedSummaryMustBeFinalStep
        }

        func effectiveCell(in column: DataColumn, rowID: RowID, at index: Int) -> TableCell {
            if let value = replacementsByColumn[column.id]?[rowID] { return .number(value) }
            if let value = categoryReplacementsByColumn[column.id]?[rowID] { return .category(value) }
            if let value = textReplacementsByColumn[column.id]?[rowID] { return .text(value) }
            return column.cells[index]
        }

        func effectiveCategoryCell(in column: DataColumn, rowID: RowID, at index: Int) -> TableCell {
            guard let value = categoryReplacementsByColumn[column.id]?[rowID] else {
                return effectiveCell(in: column, rowID: rowID, at: index)
            }
            return .category(value)
        }

        for step in steps {
            switch step {
            case let .projectColumns(columnIDs):
                guard !columnIDs.isEmpty else { throw DataTransformError.emptyProjection }
                guard Set(columnIDs).count == columnIDs.count else {
                    throw DataTransformError.duplicateProjectedColumn
                }
                let available = Set(selectedColumnIDs)
                guard columnIDs.allSatisfy(available.contains) else {
                    let missing = columnIDs.first(where: { !available.contains($0) })!
                    throw DataTransformError.columnNotFound(missing)
                }
                let inputColumns = selectedColumnIDs.count
                selectedColumnIDs = columnIDs
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: selectedRows.count,
                    outputRows: selectedRows.count,
                    excludedRows: 0,
                    changedCells: 0,
                    inputColumns: inputColumns,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .categoryEquals(columnID, value):
                guard selectedColumnIDs.contains(columnID), let column = source.column(id: columnID) else {
                    throw DataTransformError.columnNotFound(columnID)
                }
                guard column.kind == .category else {
                    throw DataTransformError.columnIsNotCategorical(columnID)
                }
                guard !value.isEmpty else { throw DataTransformError.emptyCategoryValue }

                let before = selectedRows
                let selectedSet = Set(before)
                selectedRows = source.rowIDs.enumerated().compactMap { index, rowID in
                    let cell = effectiveCategoryCell(in: column, rowID: rowID, at: index)
                    guard selectedSet.contains(rowID), case let .category(category) = cell, category == value else {
                        return nil
                    }
                    return rowID
                }
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: before.count,
                    outputRows: selectedRows.count,
                    excludedRows: before.count - selectedRows.count,
                    changedCells: 0,
                    inputColumns: selectedColumnIDs.count,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .textEquals(columnID, value):
                guard selectedColumnIDs.contains(columnID), let column = source.column(id: columnID) else {
                    throw DataTransformError.columnNotFound(columnID)
                }
                guard column.kind == .text else {
                    throw DataTransformError.columnIsNotText(columnID)
                }
                guard !value.isEmpty else { throw DataTransformError.emptyTextValue }

                let before = selectedRows
                let selectedSet = Set(before)
                selectedRows = source.rowIDs.enumerated().compactMap { index, rowID in
                    let cell = effectiveCell(in: column, rowID: rowID, at: index)
                    guard selectedSet.contains(rowID), case let .text(text) = cell, text == value else {
                        return nil
                    }
                    return rowID
                }
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: before.count,
                    outputRows: selectedRows.count,
                    excludedRows: before.count - selectedRows.count,
                    changedCells: 0,
                    inputColumns: selectedColumnIDs.count,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .numberBetween(columnID, minimum, maximum):
                guard selectedColumnIDs.contains(columnID), let column = source.column(id: columnID) else {
                    throw DataTransformError.columnNotFound(columnID)
                }
                guard column.kind == .number else {
                    throw DataTransformError.columnIsNotNumeric(columnID)
                }
                guard minimum.isFinite, maximum.isFinite, minimum <= maximum else {
                    throw DataTransformError.invalidNumericRange
                }

                let before = selectedRows
                let selectedSet = Set(before)
                selectedRows = source.rowIDs.enumerated().compactMap { index, rowID in
                    let cell = effectiveCell(in: column, rowID: rowID, at: index)
                    guard selectedSet.contains(rowID), case let .number(number) = cell,
                          number.isFinite, minimum <= number, number <= maximum else {
                        return nil
                    }
                    return rowID
                }
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: before.count,
                    outputRows: selectedRows.count,
                    excludedRows: before.count - selectedRows.count,
                    changedCells: 0,
                    inputColumns: selectedColumnIDs.count,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .requireValidValue(columnID):
                guard selectedColumnIDs.contains(columnID), let column = source.column(id: columnID) else {
                    throw DataTransformError.columnNotFound(columnID)
                }

                let before = selectedRows
                let selectedSet = Set(before)
                selectedRows = source.rowIDs.enumerated().compactMap { index, rowID -> RowID? in
                    guard selectedSet.contains(rowID) else { return nil }
                    switch effectiveCategoryCell(in: column, rowID: rowID, at: index) {
                    case .number, .text, .category, .boolean: return rowID
                    case .missing, .invalid: return nil
                    }
                }
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: before.count,
                    outputRows: selectedRows.count,
                    excludedRows: before.count - selectedRows.count,
                    changedCells: 0,
                    inputColumns: selectedColumnIDs.count,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .replaceMissingNumber(columnID, value):
                guard selectedColumnIDs.contains(columnID), let column = source.column(id: columnID) else {
                    throw DataTransformError.columnNotFound(columnID)
                }
                guard column.kind == .number else {
                    throw DataTransformError.columnIsNotNumeric(columnID)
                }
                guard value.isFinite else { throw DataTransformError.nonFiniteReplacement }

                let selectedSet = Set(selectedRows)
                var replacements = replacementsByColumn[columnID] ?? [:]
                var changedCells = 0
                for (index, rowID) in source.rowIDs.enumerated() where selectedSet.contains(rowID) {
                    if case .missing = effectiveCell(in: column, rowID: rowID, at: index) {
                        replacements[rowID] = value
                        changedCells += 1
                    }
                }
                replacementsByColumn[columnID] = replacements
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: selectedRows.count,
                    outputRows: selectedRows.count,
                    excludedRows: 0,
                    changedCells: changedCells,
                    inputColumns: selectedColumnIDs.count,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .replaceMissingCategory(columnID, value):
                guard selectedColumnIDs.contains(columnID), let column = source.column(id: columnID) else {
                    throw DataTransformError.columnNotFound(columnID)
                }
                guard column.kind == .category else {
                    throw DataTransformError.columnIsNotCategorical(columnID)
                }
                guard !value.isEmpty else { throw DataTransformError.emptyCategoryValue }

                let selectedSet = Set(selectedRows)
                var replacements = categoryReplacementsByColumn[columnID] ?? [:]
                var changedCells = 0
                for (index, rowID) in source.rowIDs.enumerated() where selectedSet.contains(rowID) {
                    if case .missing = effectiveCategoryCell(in: column, rowID: rowID, at: index) {
                        replacements[rowID] = value
                        changedCells += 1
                    }
                }
                categoryReplacementsByColumn[columnID] = replacements
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: selectedRows.count,
                    outputRows: selectedRows.count,
                    excludedRows: 0,
                    changedCells: changedCells,
                    inputColumns: selectedColumnIDs.count,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .replaceMissingText(columnID, value):
                guard selectedColumnIDs.contains(columnID), let column = source.column(id: columnID) else {
                    throw DataTransformError.columnNotFound(columnID)
                }
                guard column.kind == .text else {
                    throw DataTransformError.columnIsNotText(columnID)
                }

                let selectedSet = Set(selectedRows)
                var replacements = textReplacementsByColumn[columnID] ?? [:]
                var changedCells = 0
                for (index, rowID) in source.rowIDs.enumerated() where selectedSet.contains(rowID) {
                    if case .missing = effectiveCell(in: column, rowID: rowID, at: index) {
                        replacements[rowID] = value
                        changedCells += 1
                    }
                }
                textReplacementsByColumn[columnID] = replacements
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: selectedRows.count,
                    outputRows: selectedRows.count,
                    excludedRows: 0,
                    changedCells: changedCells,
                    inputColumns: selectedColumnIDs.count,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .normalizeText(columnID, mode):
                guard selectedColumnIDs.contains(columnID), let column = source.column(id: columnID) else {
                    throw DataTransformError.columnNotFound(columnID)
                }
                guard column.kind == .text else { throw DataTransformError.columnIsNotText(columnID) }

                let selectedSet = Set(selectedRows)
                var replacements = textReplacementsByColumn[columnID] ?? [:]
                var changedCells = 0
                for (index, rowID) in source.rowIDs.enumerated() where selectedSet.contains(rowID) {
                    guard case let .text(value) = effectiveCell(in: column, rowID: rowID, at: index) else { continue }
                    let normalized = mode.apply(to: value)
                    if normalized != value {
                        replacements[rowID] = normalized
                        changedCells += 1
                    }
                }
                textReplacementsByColumn[columnID] = replacements
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: selectedRows.count,
                    outputRows: selectedRows.count,
                    excludedRows: 0,
                    changedCells: changedCells,
                    inputColumns: selectedColumnIDs.count,
                    outputColumns: selectedColumnIDs.count
                ))
            case let .computedNumericColumn(id, name, expression):
                guard source.column(id: id) == nil, !computedColumns.contains(where: { $0.id == id }) else {
                    throw DataTransformError.duplicateComputedColumnID(id)
                }
                guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw DataTransformError.emptyComputedColumnName
                }
                guard !source.columns.contains(where: { $0.name == name }), !computedColumns.contains(where: { $0.name == name }) else {
                    throw DataTransformError.duplicateComputedColumnName(name)
                }
                guard let evaluator = evaluateExpression else {
                    throw DataTransformError.expressionEvaluatorUnavailable
                }
                guard expression.isWithinEvaluationBudget else {
                    throw DataTransformError.invalidExpression
                }
                let referencedColumnIDs = expression.referencedColumnIDs.sorted { $0.rawValue < $1.rawValue }
                guard !referencedColumnIDs.isEmpty else {
                    throw DataTransformError.expressionRequiresColumn
                }
                for columnID in referencedColumnIDs {
                    guard selectedColumnIDs.contains(columnID),
                          let column = source.column(id: columnID) ?? computedColumns.first(where: { $0.id == columnID }) else {
                        throw DataTransformError.columnNotFound(columnID)
                    }
                    guard column.kind == .number else {
                        throw DataTransformError.columnIsNotNumeric(columnID)
                    }
                }

                let selectedSet = Set(selectedRows)
                var cells: [TableCell] = []
                cells.reserveCapacity(selectedRows.count)
                for (index, rowID) in source.rowIDs.enumerated() where selectedSet.contains(rowID) {
                    var bindings: [ColumnID: Double] = [:]
                    var blockedCell: TableCell?
                    for columnID in referencedColumnIDs {
                        guard let column = source.column(id: columnID) ?? computedColumns.first(where: { $0.id == columnID }) else {
                            throw DataTransformError.columnNotFound(columnID)
                        }
                        let cell: TableCell
                        if source.column(id: columnID) != nil {
                            cell = effectiveCell(in: column, rowID: rowID, at: index)
                        } else {
                            guard let computedRowIndex = selectedRows.firstIndex(of: rowID),
                                  column.cells.indices.contains(computedRowIndex) else {
                                throw DataTransformError.computedColumnRowNotFound(rowID)
                            }
                            cell = column.cells[computedRowIndex]
                        }
                        switch cell {
                        case let .number(value): bindings[columnID] = value
                        case .missing: blockedCell = .missing
                        case let .invalid(rawValue, issue): blockedCell = .invalid(rawValue: rawValue, issue: issue)
                        case .text, .category, .boolean:
                            throw DataTransformError.columnIsNotNumeric(columnID)
                        }
                        if blockedCell != nil { break }
                    }
                    if let blockedCell {
                        cells.append(blockedCell)
                        continue
                    }
                    switch evaluator(expression, bindings) {
                    case let .value(value) where value.isFinite:
                        cells.append(.number(value))
                    case let .value(value):
                        cells.append(.invalid(rawValue: String(value), issue: .nonFiniteNumber))
                    case let .undefined(reason):
                        cells.append(.invalid(rawValue: reason, issue: .undefinedExpression))
                    case let .failed(reason):
                        cells.append(.invalid(rawValue: reason, issue: .expressionEvaluationFailed))
                    }
                }
                let inputColumnCount = selectedColumnIDs.count
                let outputColumnCount = inputColumnCount + 1
                computedColumns.append(DataColumn(id: id, name: name, kind: .number, cells: cells))
                selectedColumnIDs.append(id)
                receipts.append(DataTransformStepReceipt(
                    step: step,
                    inputRows: selectedRows.count,
                    outputRows: selectedRows.count,
                    excludedRows: 0,
                    changedCells: cells.count,
                    inputColumns: inputColumnCount,
                    outputColumns: outputColumnCount
                ))
            case let .groupedNumericSummary(groupColumnID, valueColumnID, _, _):
                guard selectedColumnIDs.contains(groupColumnID), source.column(id: groupColumnID) != nil else {
                    throw DataTransformError.columnNotFound(groupColumnID)
                }
                guard selectedColumnIDs.contains(valueColumnID), source.column(id: valueColumnID) != nil else {
                    throw DataTransformError.columnNotFound(valueColumnID)
                }
                groupingStep = step
            }
        }

        let included = Set(selectedRows)
        var outputColumns = selectedColumnIDs.compactMap(source.column(id:)).map { column in
            DataColumn(
                id: column.id,
                name: column.name,
                kind: column.kind,
                cells: source.rowIDs.enumerated().compactMap { index, rowID in
                    guard included.contains(rowID) else { return nil }
                    return effectiveCategoryCell(in: column, rowID: rowID, at: index)
                }
            )
        }
        outputColumns.append(contentsOf: computedColumns)
        let transformed = try DataTable(rowIDs: selectedRows, columns: outputColumns)
        let groupedNumericSummary: GroupedNumericSummary?
        if let step = groupingStep,
           case let .groupedNumericSummary(groupColumnID, valueColumnID, missingPolicy, varianceConvention) = step {
            let summary = try GroupedNumericStatistics.summarize(
                transformed,
                groupColumnID: groupColumnID,
                valueColumnID: valueColumnID,
                missingPolicy: missingPolicy,
                varianceConvention: varianceConvention
            )
            receipts.append(DataTransformStepReceipt(
                step: step,
                inputRows: transformed.rowIDs.count,
                outputRows: summary.groups.count,
                excludedRows: summary.excludedRows,
                changedCells: 0,
                inputColumns: transformed.columns.count,
                outputColumns: transformed.columns.count
            ))
            groupedNumericSummary = summary
        } else {
            groupedNumericSummary = nil
        }
        return DataTransformResult(
            table: transformed,
            receipts: receipts,
            groupedNumericSummary: groupedNumericSummary
        )
    }
}

public struct DataTransformStepReceipt: Equatable, Sendable {
    public let step: DataTransformStep
    public let inputRows: Int
    public let outputRows: Int
    public let excludedRows: Int
    public let changedCells: Int
    public let inputColumns: Int
    public let outputColumns: Int
}

public struct DataTransformResult: Equatable, Sendable {
    public let table: DataTable
    public let receipts: [DataTransformStepReceipt]
    public let groupedNumericSummary: GroupedNumericSummary?
}

public enum DataTransformError: Error, Equatable, Sendable {
    case columnNotFound(ColumnID)
    case columnIsNotCategorical(ColumnID)
    case columnIsNotNumeric(ColumnID)
    case columnIsNotText(ColumnID)
    case emptyCategoryValue
    case emptyTextValue
    case invalidNumericRange
    case nonFiniteReplacement
    case emptyProjection
    case duplicateProjectedColumn
    case groupedSummaryMustBeFinalStep
    case computedColumnsMustBeFinalSteps
    case duplicateComputedColumnID(ColumnID)
    case computedColumnRowNotFound(RowID)
    case emptyComputedColumnName
    case duplicateComputedColumnName(String)
    case expressionEvaluatorUnavailable
    case expressionRequiresColumn
    case invalidExpression
    case stepIndexOutOfRange(Int)
    case stepIsNotComputedNumericColumn(Int)
}
