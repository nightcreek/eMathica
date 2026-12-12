import DataAnalysis
import DocumentModel
import Foundation
import Persistence

struct DemoOptions {
    var inputURL: URL
    var numericColumn = ""
    var variance: VarianceConvention = .population
    var missingPolicy: MissingValuePolicy = .excludeRows
    var saveURL = FileManager.default.temporaryDirectory.appendingPathComponent("DataAnalysisDemo.emd3")
    var chartURL = FileManager.default.temporaryDirectory.appendingPathComponent("DataAnalysisDemo.svg")
    var edit: (row: Int, column: String, value: Double)?

    init(arguments: [String]) throws {
        guard let input = arguments.first else { throw DemoError.usage }
        inputURL = URL(fileURLWithPath: input)
        var index = 1
        while index < arguments.count {
            guard index + 1 < arguments.count else { throw DemoError.usage }
            let option = arguments[index]
            let value = arguments[index + 1]
            switch option {
            case "--number": numericColumn = value
            case "--variance":
                guard let parsed = VarianceConvention(rawValue: value) else { throw DemoError.usage }
                variance = parsed
            case "--missing":
                switch value {
                case "exclude": missingPolicy = .excludeRows
                case "reject": missingPolicy = .reject
                default: throw DemoError.usage
                }
            case "--save": saveURL = URL(fileURLWithPath: value)
            case "--chart": chartURL = URL(fileURLWithPath: value)
            case "--set":
                guard let equal = value.lastIndex(of: "=") else { throw DemoError.usage }
                let target = String(value[..<equal])
                let rawNumber = String(value[value.index(after: equal)...])
                guard let colon = target.firstIndex(of: ":"),
                      let row = Int(target[..<colon]), row > 0,
                      let number = Double(rawNumber), number.isFinite else { throw DemoError.usage }
                edit = (row, String(target[target.index(after: colon)...]), number)
            default: throw DemoError.usage
            }
            index += 2
        }
        guard arguments.contains("--number") else { throw DemoError.usage }
    }
}

enum DemoError: Error, CustomStringConvertible {
    case usage
    case columnNotFound(String)
    case rowOutOfRange(Int)
    case archiveContentMissing
    case saveVerificationFailed

    var description: String {
        switch self {
        case .usage:
            "Usage: DataAnalysisDemo <file.csv> --number <column> [--set <1-based-row>:<column>=<number>] [--variance population|sample] [--missing exclude|reject] [--save <archive>] [--chart <svg>]"
        case let .columnNotFound(name): "Numeric column not found: \(name)"
        case let .rowOutOfRange(row): "Data row is out of range: \(row)"
        case .archiveContentMissing: "The saved archive has no Data table partition."
        case .saveVerificationFailed: "Reopened data or statistics differ from the saved table."
        }
    }
}

func makeCodec() -> PersistenceCodec<DataTable> {
    PersistenceCodec(
        identifier: "emathica.data.table",
        contentType: "application/vnd.emathica.data-table+json",
        version: 1,
        encode: { Array(try JSONEncoder().encode($0)) },
        decode: { try JSONDecoder().decode(DataTable.self, from: Data($0)) }
    )
}

func summaryText(_ summary: NumericSummary) -> String {
    "rows=\(summary.totalRows), valid=\(summary.validRows), missing=\(summary.missingRows), invalid=\(summary.invalidRows), min=\(summary.minimum), max=\(summary.maximum), mean=\(summary.mean), variance(\(summary.varianceConvention.rawValue))=\(summary.variance), representation=\(summary.representation.rawValue)"
}

func makeScatterSVG(table: DataTable, column: DataColumn) -> String {
    let values: [(String, Double)] = zip(table.rowIDs, column.cells).compactMap { row, cell in
        guard case let .number(value) = cell else { return nil }
        return (row.rawValue, value)
    }
    let width = 720.0
    let height = 360.0
    let left = 72.0
    let right = 24.0
    let top = 32.0
    let bottom = 48.0
    let plotWidth = width - left - right
    let plotHeight = height - top - bottom
    let minimum = values.map(\.1).min() ?? 0
    let maximum = values.map(\.1).max() ?? 1
    let magnitude = max(abs(minimum), abs(maximum))
    let scale = magnitude > 0 ? magnitude : 1
    let scaledMinimum = minimum / scale
    let scaledMaximum = maximum / scale
    let span = scaledMaximum - scaledMinimum
    let safeSpan = span > 0 ? span : 1
    var elements = [
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"720\" height=\"360\" viewBox=\"0 0 720 360\">",
        "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>",
        "<text x=\"72\" y=\"22\" font-family=\"sans-serif\" font-size=\"16\">\(xmlEscape(column.name))</text>",
        "<path d=\"M \(left) \(top) V \(top + plotHeight) H \(left + plotWidth)\" fill=\"none\" stroke=\"#526071\"/>",
        "<text x=\"8\" y=\"\(top + 5)\" font-family=\"sans-serif\" font-size=\"12\">\(maximum)</text>",
        "<text x=\"8\" y=\"\(top + plotHeight)\" font-family=\"sans-serif\" font-size=\"12\">\(minimum)</text>",
    ]
    for (index, item) in values.enumerated() {
        let x = values.count == 1 ? left + plotWidth / 2 : left + plotWidth * Double(index) / Double(values.count - 1)
        let fraction = span > 0 ? (scaledMaximum - item.1 / scale) / safeSpan : 0.5
        let y = top + plotHeight * fraction
        elements.append("<circle cx=\"\(x)\" cy=\"\(y)\" r=\"6\" fill=\"#1877c9\"><title>\(xmlEscape(item.0)): \(item.1)</title></circle>")
    }
    elements.append("<text x=\"\(left)\" y=\"\(height - 12)\" font-family=\"sans-serif\" font-size=\"12\">source row order; excluded values are reported in the summary</text>")
    elements.append("</svg>")
    return elements.joined(separator: "\n")
}

func xmlEscape(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "'", with: "&apos;")
}

do {
    let options = try DemoOptions(arguments: Array(CommandLine.arguments.dropFirst()))
    let csv = try Data(contentsOf: options.inputURL)
    var table = try CSVImporter.importTable(csv, options: CSVImportOptions(numericColumns: [options.numericColumn]))
    guard let numericColumn = table.columns.first(where: { $0.name == options.numericColumn && $0.kind == .number }) else {
        throw DemoError.columnNotFound(options.numericColumn)
    }

    if let edit = options.edit {
        guard edit.row <= table.rowIDs.count else { throw DemoError.rowOutOfRange(edit.row) }
        guard edit.column == options.numericColumn else { throw DemoError.columnNotFound(edit.column) }
        table = try table.replacingCell(
            at: table.rowIDs[edit.row - 1],
            columnID: numericColumn.id,
            with: .number(edit.value)
        )
    }

    let beforeSave = try DescriptiveStatistics.summarize(
        table,
        columnID: numericColumn.id,
        missingPolicy: options.missingPolicy,
        varianceConvention: options.variance
    )

    // This harness exercises the current injected codec and experimental archive envelope.
    // It is not the final .emathica format or the production durable-publication adapter.
    let payload = try makeCodec().encode(table)
    let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [payload])
    let archiveBytes = try SnapshotArchive.encode(snapshot)
    try Data(archiveBytes).write(to: options.saveURL, options: .atomic)
    let reopenedSnapshot = try SnapshotArchive.decode([UInt8](Data(contentsOf: options.saveURL)))
    guard let reopenedPayload = reopenedSnapshot.content.first(where: { $0.identifier == "emathica.data.table" }) else {
        throw DemoError.archiveContentMissing
    }
    let reopenedTable = try makeCodec().decode(reopenedPayload)
    let afterReopen = try DescriptiveStatistics.summarize(
        reopenedTable,
        columnID: numericColumn.id,
        missingPolicy: options.missingPolicy,
        varianceConvention: options.variance
    )
    guard reopenedTable == table, afterReopen == beforeSave else { throw DemoError.saveVerificationFailed }

    let chartColumn = reopenedTable.column(id: numericColumn.id)!
    try Data(makeScatterSVG(table: reopenedTable, column: chartColumn).utf8).write(to: options.chartURL, options: .atomic)
    print("DataAnalysis demo: CSV → cell edit → descriptive statistics → scatter chart → archive save/reopen")
    print("Summary: \(summaryText(afterReopen))")
    print("Reopened \(reopenedTable.rowIDs.count) rows and \(reopenedTable.columns.count) columns from \(options.saveURL.path)")
    print("Scatter chart: \(options.chartURL.path)")
} catch {
    fputs("DataAnalysisDemo: \(error)\n", stderr)
    exit(1)
}
