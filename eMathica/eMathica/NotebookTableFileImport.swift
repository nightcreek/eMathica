import DataAnalysis
import Foundation
import Notebook

/// Imports literal Notebook cells, without numeric guessing or formula evaluation.
nonisolated enum NotebookTableFileImport {
    static let maximumBytes = 1_048_576
    static let maximumRows = 500
    static let maximumColumns = 40
    static let maximumCells = 10_000

    static func accepts(_ url: URL) -> Bool {
        delimiter(for: url) != nil
    }

    private static func delimiter(for url: URL) -> CSVImporter.Delimiter? {
        switch url.pathExtension.lowercased() {
        case "csv": .comma
        case "tsv": .tab
        default: nil
        }
    }

    static func read(at url: URL) throws -> NotebookTableContent {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let delimiter = delimiter(for: url),
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ImportError.unsupported
        }
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let data = try input.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes else { throw ImportError.tooLarge }
        do {
            let info = try CSVImporter.preview(data, delimiter: delimiter)
            guard info.totalRowCount <= maximumRows, info.headers.count <= maximumColumns,
                  (info.totalRowCount + 1) * info.headers.count <= maximumCells else {
                throw ImportError.tooManyCells
            }
            let table = try CSVImporter.importTable(data, options: .init(numericColumns: []), delimiter: delimiter)
            var rows = [info.headers.map { NotebookTableCell(text: $0) }]
            for index in table.rowIDs.indices {
                rows.append(try table.columns.map { column in
                    switch column.cells[index] {
                    case .text(let value): return NotebookTableCell(text: value)
                    case .missing: return NotebookTableCell()
                    default: throw ImportError.unexpectedCellType
                    }
                })
            }
            return try .init(rows: rows, sourceName: url.lastPathComponent)
        } catch let error as CSVImportError {
            throw ImportError.malformed(error)
        }
    }

    enum ImportError: LocalizedError {
        case unsupported, tooLarge, tooManyCells, unexpectedCellType, malformed(CSVImportError)
        var errorDescription: String? {
            switch self {
            case .unsupported: "请选择 CSV 或 TSV 文件。"
            case .tooLarge: "这份表格超过 1 MB，未导入。"
            case .tooManyCells: "Notebook 表格最多导入 500 行数据、40 列和 10,000 个单元格。"
            case .unexpectedCellType: "表格中有无法保留为文字的单元格，未导入。"
            case .malformed(.invalidUTF8): "表格不是 UTF-8 文本，未导入。"
            case .malformed(.emptyInput): "表格为空，未导入。"
            case .malformed(.emptyHeader(let index)): "表格第 \(index + 1) 列缺少表头。"
            case .malformed(.duplicateHeader(let header)): "表头重名：\(header)。"
            case .malformed(.inconsistentFieldCount(let record, let expected, let actual)):
                "表格第 \(record) 条记录虽然需要 \(expected) 列，但实际有 \(actual) 列。"
            case .malformed(.malformedQuoting): "表格的引号不成对或位置不正确。"
            case .malformed: "表格格式不受支持，未导入。"
            }
        }
    }
}
