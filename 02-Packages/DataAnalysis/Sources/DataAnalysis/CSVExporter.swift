import Foundation

public enum CSVExportLoss: String, CaseIterable, Equatable, Hashable, Sendable {
    case stableRowAndColumnIdentityNotEncoded
    case columnKindsNotEncoded
    case missingCellsUseEmptyFields
    case invalidStateNotEncoded
    case emptyTextSharesMissingEncoding
}

public struct CSVExportArtifact: Equatable, Sendable {
    public let data: Data
    public let losses: Set<CSVExportLoss>

    public init(data: Data, losses: Set<CSVExportLoss>) {
        self.data = data
        self.losses = losses
    }
}

/// Encodes a fixed DataTable snapshot as UTF-8 CSV. It does not encode document or experiment metadata.
public enum CSVExporter {
    public static func export(_ table: DataTable) -> CSVExportArtifact {
        var losses: Set<CSVExportLoss> = [
            .stableRowAndColumnIdentityNotEncoded,
            .columnKindsNotEncoded,
        ]
        var records = [table.columns.map { escape($0.name) }.joined(separator: ",")]
        records.reserveCapacity(table.rowIDs.count + 1)

        for rowIndex in table.rowIDs.indices {
            let fields = table.columns.map { column -> String in
                let cell = column.cells[rowIndex]
                switch cell {
                case .number(let value):
                    return escape(String(value))
                case .text(let value):
                    if value.isEmpty { losses.insert(.emptyTextSharesMissingEncoding) }
                    return escape(value)
                case .category(let value):
                    return escape(value)
                case .boolean(let value):
                    return value ? "true" : "false"
                case .missing:
                    losses.insert(.missingCellsUseEmptyFields)
                    return ""
                case .invalid(let rawValue, _):
                    losses.insert(.invalidStateNotEncoded)
                    return escape(rawValue)
                }
            }
            records.append(fields.joined(separator: ","))
        }

        return CSVExportArtifact(
            data: Data(records.joined(separator: "\r\n").appending("\r\n").utf8),
            losses: losses
        )
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n" }) else {
            return field
        }
        return "\"\(field.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}
