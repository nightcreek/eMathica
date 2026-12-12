import Foundation

/// Describes how one column in a materialized table relates to its analysis result.
public enum DataMaterializedColumnOrigin: Codable, Equatable, Sendable {
    /// The column is copied from the completed row-level analysis result.
    case analysisColumn(ColumnID)
    /// The column contains the category key used for a grouped summary.
    case groupCategory(ColumnID)
    /// The column contains the number of valid rows in each group.
    case groupCount(categoryColumnID: ColumnID, valueColumnID: ColumnID)
    /// The column contains a numeric statistic calculated for each group.
    case groupStatistic(
        statistic: GroupedNumericStatistic,
        categoryColumnID: ColumnID,
        valueColumnID: ColumnID
    )
}

/// Identifies the statistic stored in a grouped materialized column.
public enum GroupedNumericStatistic: String, Codable, Sendable {
    case minimum
    case maximum
    case mean
    case variance
}

/// Records which source rows contributed to a materialized output row.
public enum DataMaterializedRowOrigin: Codable, Equatable, Sendable {
    /// A row copied from a row-level analysis result.
    case sourceRow(RowID)
    /// A group row summarized from all listed source rows.
    case group(category: String, sourceRowIDs: [RowID])
}

/// The saved source and identity mapping for an independently materialized table.
public struct DataMaterializationProvenance: Codable, Equatable, Sendable {
    /// The exact table captured before the analysis pipeline was applied.
    public let sourceTable: DataTable
    /// The ordered analysis steps used to produce the materialized table.
    public let sourcePipeline: DataTransformPipeline
    /// Maps each new row identity to the source rows that contributed to it.
    public let rowOrigins: [RowID: DataMaterializedRowOrigin]
    /// Maps each new column identity to the corresponding analysis source.
    public let columnOrigins: [ColumnID: DataMaterializedColumnOrigin]

    /// Verifies that the saved row and column origins belong to the re-executed analysis result.
    public func validate(against result: DataTransformResult) throws {
        for origin in rowOrigins.values {
            switch origin {
            case let .sourceRow(rowID):
                guard result.table.rowIDs.contains(rowID), result.groupedNumericSummary == nil else {
                    throw DataMaterializationError.invalidRowOrigin
                }
            case let .group(category, sourceRowIDs):
                guard let summary = result.groupedNumericSummary,
                      let group = summary.groups.first(where: { $0.category == category }),
                      group.sourceRowIDs == sourceRowIDs else {
                    throw DataMaterializationError.invalidRowOrigin
                }
            }
        }

        for origin in columnOrigins.values {
            switch origin {
            case let .analysisColumn(columnID):
                guard result.table.column(id: columnID) != nil, result.groupedNumericSummary == nil else {
                    throw DataMaterializationError.invalidColumnOrigin
                }
            case let .groupCategory(columnID):
                guard result.groupedNumericSummary?.groupColumnID == columnID else {
                    throw DataMaterializationError.invalidColumnOrigin
                }
            case let .groupCount(categoryColumnID, valueColumnID),
                 let .groupStatistic(_, categoryColumnID, valueColumnID):
                guard let summary = result.groupedNumericSummary,
                      summary.groupColumnID == categoryColumnID,
                      summary.valueColumnID == valueColumnID else {
                    throw DataMaterializationError.invalidColumnOrigin
                }
            }
        }
    }
}

/// An invalid or incomplete materialized source mapping.
public enum DataMaterializationError: Error, Equatable, Sendable {
    case invalidRowOrigin
    case invalidColumnOrigin
}

/// A fixed independent table together with the provenance that produced it.
public struct DataTableMaterialization: Equatable, Sendable {
    /// The new author table, with identities independent of its source table.
    public let table: DataTable
    /// The source snapshot, pipeline, and identity mapping for this table.
    public let provenance: DataMaterializationProvenance

    /// Creates a fresh table from a completed pipeline result and retains its source closure.
    ///
    /// Row-level results receive new row and column identities. A grouped summary is represented
    /// as a table with category, count, minimum, maximum, mean, and selected variance columns;
    /// each aggregate row records all valid source rows in that category.
    public static func make(
        from sourceTable: DataTable,
        applying pipeline: DataTransformPipeline,
        evaluateExpression: DataExpressionEvaluator? = nil
    ) throws -> DataTableMaterialization {
        let result = try pipeline.execute(on: sourceTable, evaluateExpression: evaluateExpression)
        if let summary = result.groupedNumericSummary {
            return try makeGrouped(
                sourceTable: sourceTable,
                pipeline: pipeline,
                result: result,
                summary: summary
            )
        }
        return try makeRows(sourceTable: sourceTable, pipeline: pipeline, result: result)
    }

    private static func makeRows(
        sourceTable: DataTable,
        pipeline: DataTransformPipeline,
        result: DataTransformResult
    ) throws -> DataTableMaterialization {
        var usedRowIDs = Set(sourceTable.rowIDs)
        var rowOrigins: [RowID: DataMaterializedRowOrigin] = [:]
        let rows = result.table.rowIDs.map { sourceRowID -> RowID in
            let materializedID = makeRowID(avoiding: &usedRowIDs)
            rowOrigins[materializedID] = .sourceRow(sourceRowID)
            return materializedID
        }

        var usedColumnIDs = Set(sourceTable.columns.map(\.id))
        var columnOrigins: [ColumnID: DataMaterializedColumnOrigin] = [:]
        let columns = result.table.columns.map { sourceColumn -> DataColumn in
            let materializedID = makeColumnID(avoiding: &usedColumnIDs)
            columnOrigins[materializedID] = .analysisColumn(sourceColumn.id)
            return DataColumn(
                id: materializedID,
                name: sourceColumn.name,
                kind: sourceColumn.kind,
                cells: sourceColumn.cells
            )
        }
        return DataTableMaterialization(
            table: try DataTable(rowIDs: rows, columns: columns),
            provenance: DataMaterializationProvenance(
                sourceTable: sourceTable,
                sourcePipeline: pipeline,
                rowOrigins: rowOrigins,
                columnOrigins: columnOrigins
            )
        )
    }

    private static func makeGrouped(
        sourceTable: DataTable,
        pipeline: DataTransformPipeline,
        result: DataTransformResult,
        summary: GroupedNumericSummary
    ) throws -> DataTableMaterialization {
        guard let categoryColumn = result.table.column(id: summary.groupColumnID),
              let valueColumn = result.table.column(id: summary.valueColumnID) else {
            throw DataTransformError.columnNotFound(summary.groupColumnID)
        }

        var usedRowIDs = Set(sourceTable.rowIDs)
        var rowOrigins: [RowID: DataMaterializedRowOrigin] = [:]
        var summaryRows: [RowID] = []
        for group in summary.groups {
            let rowID = makeRowID(avoiding: &usedRowIDs)
            summaryRows.append(rowID)
            rowOrigins[rowID] = .group(category: group.category, sourceRowIDs: group.sourceRowIDs)
        }

        let summaryColumnSpecs: [(String, ColumnKind, DataMaterializedColumnOrigin, ([GroupedNumericSummaryEntry]) -> [TableCell])] = [
            (categoryColumn.name, .category, .groupCategory(summary.groupColumnID), { $0.map { .category($0.category) } }),
            ("Count", .number, .groupCount(categoryColumnID: summary.groupColumnID, valueColumnID: summary.valueColumnID), { $0.map { .number(Double($0.count)) } }),
            ("Minimum \(valueColumn.name)", .number, .groupStatistic(statistic: .minimum, categoryColumnID: summary.groupColumnID, valueColumnID: summary.valueColumnID), { $0.map { .number($0.minimum) } }),
            ("Maximum \(valueColumn.name)", .number, .groupStatistic(statistic: .maximum, categoryColumnID: summary.groupColumnID, valueColumnID: summary.valueColumnID), { $0.map { .number($0.maximum) } }),
            ("Mean \(valueColumn.name)", .number, .groupStatistic(statistic: .mean, categoryColumnID: summary.groupColumnID, valueColumnID: summary.valueColumnID), { $0.map { .number($0.mean) } }),
            ("\(summary.varianceConvention.rawValue.capitalized) variance \(valueColumn.name)", .number, .groupStatistic(statistic: .variance, categoryColumnID: summary.groupColumnID, valueColumnID: summary.valueColumnID), { $0.map { $0.variance.map(TableCell.number) ?? .missing } })
        ]

        var usedColumnNames = Set<String>()
        var usedColumnIDs = Set(sourceTable.columns.map(\.id))
        var columnOrigins: [ColumnID: DataMaterializedColumnOrigin] = [:]
        let columns = summaryColumnSpecs.map { spec in
            let (proposedName, kind, origin, cells) = spec
            let name = uniqueColumnName(proposedName, avoiding: &usedColumnNames)
            let id = makeColumnID(avoiding: &usedColumnIDs)
            columnOrigins[id] = origin
            return DataColumn(id: id, name: name, kind: kind, cells: cells(summary.groups))
        }
        return DataTableMaterialization(
            table: try DataTable(rowIDs: summaryRows, columns: columns),
            provenance: DataMaterializationProvenance(
                sourceTable: sourceTable,
                sourcePipeline: pipeline,
                rowOrigins: rowOrigins,
                columnOrigins: columnOrigins
            )
        )
    }

    private static func makeRowID(avoiding usedIDs: inout Set<RowID>) -> RowID {
        while true {
            let candidate = RowID(rawValue: "materialized-row-\(UUID().uuidString)")
            if usedIDs.insert(candidate).inserted { return candidate }
        }
    }

    private static func makeColumnID(avoiding usedIDs: inout Set<ColumnID>) -> ColumnID {
        while true {
            let candidate = ColumnID(rawValue: "materialized-column-\(UUID().uuidString)")
            if usedIDs.insert(candidate).inserted { return candidate }
        }
    }

    private static func uniqueColumnName(_ proposedName: String, avoiding usedNames: inout Set<String>) -> String {
        guard usedNames.insert(proposedName).inserted else {
            var suffix = 2
            while !usedNames.insert("\(proposedName) (\(suffix))").inserted { suffix += 1 }
            return "\(proposedName) (\(suffix))"
        }
        return proposedName
    }
}
