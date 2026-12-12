import Foundation

enum MatrixParameterTextParser {
    static func matrix(_ text: String) -> [[Double]]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let rows = trimmed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var matrix: [[Double]] = []
        matrix.reserveCapacity(rows.count)
        for row in rows {
            guard let values = numbers(String(row)) else { return nil }
            matrix.append(values)
        }
        return matrix
    }

    static func vector(_ text: String) -> [Double]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let rows = trimmed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard rows.count == 1 else { return nil }
        return numbers(String(rows[0]))
    }

    static func scalar(_ text: String) -> Double? {
        guard let values = vector(text), values.count == 1 else { return nil }
        return values[0]
    }

    private static func numbers(_ text: String) -> [Double]? {
        let normalized = text.replacingOccurrences(of: "，", with: ",")
        let segments = normalized.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "," })
        var values: [Double] = []

        for segment in segments {
            let tokens = segment.split(whereSeparator: \.isWhitespace)
            guard !tokens.isEmpty else { return nil }
            for token in tokens {
                guard let value = Double(token), value.isFinite else { return nil }
                values.append(value)
            }
        }

        return values.isEmpty ? nil : values
    }
}
