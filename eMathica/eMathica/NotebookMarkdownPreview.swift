import Foundation
import SwiftUI

/// Presentation-only subset. The document retains the source, not these rows or styling.
nonisolated enum NotebookMarkdownProjection {
    enum Kind: Equatable { case body, heading(Int), list, quote, code, blank }
    struct Row {
        var kind: Kind
        var text: AttributedString
    }

    static func rows(_ source: String) -> [Row] {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var fence: (marker: Character, count: Int)?
        return normalized.components(separatedBy: "\n").map { line in
            let trimmed = line.drop(while: { $0 == " " })
            let fenceRun = trimmed.prefix(while: { $0 == "`" || $0 == "~" })
            if let marker = fenceRun.first {
                let run = fenceRun.prefix(while: { $0 == marker }).count
                if run >= 3, let open = fence, marker == open.marker, run >= open.count,
                   trimmed.dropFirst(run).allSatisfy({ $0.isWhitespace }) {
                    fence = nil
                    return Row(kind: .blank, text: "")
                }
                if run >= 3, fence == nil {
                    fence = (marker, run)
                    return Row(kind: .blank, text: "")
                }
            }
            if fence != nil { return Row(kind: .code, text: AttributedString(line)) }
            if trimmed.isEmpty { return Row(kind: .blank, text: "") }
            let hashes = trimmed.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).first == " " {
                return Row(kind: .heading(hashes), text: inline(String(trimmed.dropFirst(hashes + 1))))
            }
            if let bullet = trimmed.first, "-*+".contains(bullet), trimmed.dropFirst().first == " " {
                return Row(kind: .list, text: inline("• " + String(trimmed.dropFirst(2))))
            }
            if trimmed.hasPrefix("> ") {
                return Row(kind: .quote, text: inline(String(trimmed.dropFirst(2))))
            }
            return Row(kind: .body, text: inline(line))
        }
    }

    private static func inline(_ source: String) -> AttributedString {
        guard let parsed = try? AttributedString(markdown: source,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(source) }
        // Only retain typographic intent, never URLs, attachments, or image attributes.
        var safe = AttributedString()
        for run in parsed.runs {
            var text = AttributedString(String(parsed[run.range].characters))
            text.inlinePresentationIntent = run.inlinePresentationIntent
            safe.append(text)
        }
        return safe
    }
}

struct NotebookMarkdownPreview: View {
    let source: String
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(Array(NotebookMarkdownProjection.rows(source).enumerated()), id: \.offset) { _, row in
                    switch row.kind {
                    case .heading(let level):
                        Text(row.text).font(level == 1 ? .title2.bold() : .headline)
                    case .code:
                        Text(row.text).font(.system(.body, design: .monospaced))
                    case .quote:
                        Text(row.text).foregroundStyle(.secondary).padding(.leading, 10)
                    case .blank:
                        Color.clear.frame(height: 4).accessibilityHidden(true)
                    case .list, .body:
                        Text(row.text).font(.body)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel("Markdown 预览")
    }
}
