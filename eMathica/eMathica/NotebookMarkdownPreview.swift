import AppKit
import Foundation
import Formula
import FormulaUI
import FormulaUIApple
import SwiftUI

/// Presentation-only subset. The document retains the source, not these rows or styling.
nonisolated enum NotebookMarkdownProjection {
    enum Kind: Equatable { case body, heading(Int), list, quote, code, blank, math }
    enum InlinePart {
        case text(AttributedString)
        case math(Formula, literal: String)
    }

    struct Row {
        var kind: Kind
        var text: AttributedString
        var formula: Formula? = nil
        var inlineParts: [InlinePart] = []
    }

    static func rows(_ source: String) -> [Row] {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var fence: (marker: Character, count: Int)?
        let lines = normalized.components(separatedBy: "\n")
        let projected: [Row] = lines.map { line in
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
                return textRow(.heading(hashes), String(trimmed.dropFirst(hashes + 1)))
            }
            if let bullet = trimmed.first, "-*+".contains(bullet), trimmed.dropFirst().first == " " {
                return textRow(.list, "• " + String(trimmed.dropFirst(2)))
            }
            if trimmed.hasPrefix("> ") {
                return textRow(.quote, String(trimmed.dropFirst(2)))
            }
            return textRow(.body, line)
        }
        return displayMath(in: lines, ordinary: projected)
    }

    private static func textRow(_ kind: Kind, _ source: String) -> Row {
        Row(kind: kind, text: inline(source), inlineParts: inlineMath(source))
    }

    /// Only whole-line display math is interpreted here. Source, code, and inline text
    /// retain their ordinary Markdown behavior; an unhandled block remains visible verbatim.
    private static func displayMath(in lines: [String], ordinary: [Row]) -> [Row] {
        var result: [Row] = []
        var i = 0
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            guard ordinary[i].kind == .body, line.hasPrefix("$$"), !line.hasPrefix("$$$") else {
                result.append(ordinary[i]); i += 1; continue
            }
            if line == "$$" {
                var end = i + 1
                while end < lines.count {
                    let next = lines[end].trimmingCharacters(in: .whitespaces)
                    if next == "$$", ordinary[end].kind == .body { break }
                    if ordinary[end].kind == .code || ordinary[end].kind == .blank && !next.isEmpty { break }
                    end += 1
                }
                let closed = end < lines.count && ordinary[end].kind == .body
                    && lines[end].trimmingCharacters(in: .whitespaces) == "$$"
                guard closed else {
                    result.append(contentsOf: ordinary[i..<end])
                    i = end
                    continue
                }
                let range = i..<(end + 1)
                if let formula = try? Formula(latexMath: lines[(i + 1)..<end].joined(separator: "\n")) {
                    result.append(Row(kind: .math, text: AttributedString(lines[range].joined(separator: "\n")), formula: formula))
                } else {
                    result.append(contentsOf: lines[range].map { Row(kind: .body, text: AttributedString($0)) })
                }
                i = range.upperBound
            } else {
                if line.hasSuffix("$$"), line.count > 4,
                   let formula = try? Formula(latexMath: String(line.dropFirst(2).dropLast(2))) {
                    result.append(Row(kind: .math, text: AttributedString(lines[i]), formula: formula))
                } else {
                    result.append(Row(kind: .body, text: AttributedString(lines[i])))
                }
                i += 1
            }
        }
        return result
    }

    /// The explicit TeX delimiter avoids treating currency or Markdown dollars as math.
    /// Lines with code spans or link syntax retain their ordinary Markdown projection.
    private static func inlineMath(_ source: String) -> [InlinePart] {
        guard source.contains(#"\("#), !source.contains("`"), !source.contains("["),
              source.utf8.count <= 8192,
              let delimiter = try? NSRegularExpression(pattern: #"(?<!\\)\\\(([^\r\n]{1,256}?)\\\)"#)
        else { return [] }
        let found = delimiter.matches(in: source, range: NSRange(source.startIndex..., in: source))
        guard !found.isEmpty, found.count <= 8 else { return [] }
        var parts: [InlinePart] = []
        var cursor = source.startIndex
        for match in found {
            guard let entire = Range(match.range, in: source),
                  let expression = Range(match.range(at: 1), in: source) else { return [] }
            if cursor < entire.lowerBound { parts.append(.text(inline(String(source[cursor..<entire.lowerBound])))) }
            let literal = String(source[entire])
            if let formula = try? Formula(latexMath: String(source[expression])) {
                parts.append(.math(formula, literal: literal))
            } else {
                parts.append(.text(AttributedString(literal)))
            }
            cursor = entire.upperBound
        }
        if cursor < source.endIndex { parts.append(.text(inline(String(source[cursor...])))) }
        return parts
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(Array(NotebookMarkdownProjection.rows(source).enumerated()), id: \.offset) { _, row in
                    switch row.kind {
                    case .heading(let level):
                        inlineText(row).font(level == 1 ? .title2.bold() : .headline)
                    case .code:
                        Text(row.text).font(.system(.body, design: .monospaced))
                    case .quote:
                        inlineText(row).foregroundStyle(.secondary).padding(.leading, 10)
                    case .blank:
                        Color.clear.frame(height: 4).accessibilityHidden(true)
                    case .math:
                        if let formula = row.formula {
                            NotebookPreviewFormulaDisplay(formula: formula, maxScale: 1)
                                .frame(height: 62)
                                .allowsHitTesting(false)
                                .accessibilityLabel("LaTeX 公式")
                        }
                    case .list, .body:
                        inlineText(row).font(.body)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel("Markdown 预览")
    }

    private func inlineText(_ row: NotebookMarkdownProjection.Row) -> Text {
        guard !row.inlineParts.isEmpty else { return Text(row.text) }
        return row.inlineParts.reduce(Text("")) { previous, part in
            let next: Text
            switch part {
            case .text(let text):
                next = Text(text)
            case .math(let formula, let literal):
                if let image = NotebookMarkdownInlineFormula.image(formula, dark: colorScheme == .dark) {
                    next = Text(Image(nsImage: image)).baselineOffset(-2)
                } else {
                    next = Text(verbatim: literal)
                }
            }
            return Text("\(previous)\(next)")
        }
    }
}

enum NotebookMarkdownInlineFormula {
    static func image(_ formula: Formula, dark: Bool) -> NSImage? {
        guard let font = try? CoreTextFormulaFont.xitsMath(size: 14) else { return nil }
        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 1)
        guard let layout = try? metrics.makeLayout(using: { provider in
            try FormulaLayoutEngine.makePlan(for: formula, metrics: provider, request: LayoutRequest(availableWidth: 16_384))
        }), layout.plan.diagnostics.isEmpty else { return nil }
        let bounds = layout.plan.bounds.size
        guard bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0, bounds.width <= 320, bounds.height <= 64 else { return nil }
        let width = Int(ceil(bounds.width + 4))
        let height = Int(ceil(bounds.height + 2))
        guard let context = CGContext(data: nil, width: width * 2, height: height * 2, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: 2, y: 2)
        context.translateBy(x: 2, y: 1)
        let ink = (dark ? NSColor.white : NSColor.black).cgColor
        guard (try? CoreGraphicsFormulaRenderer().draw(plan: layout.plan, resources: layout.fontResources, in: context,
                     style: FormulaRenderStyle(glyphColor: ink, ruleColor: ink))) != nil,
              let image = context.makeImage() else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: width, height: height))
    }
}
