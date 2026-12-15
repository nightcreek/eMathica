import CoreGraphics
import Foundation
import Formula
import Notebook

nonisolated enum NotebookPreviewPlacement {
    static let minimum = CGSize(width: 320, height: 230)
    static let textMinimum = CGSize(width: 160, height: 92)
    static let initial = CGSize(width: 460, height: 350)

    static func initialFrame(index: Int, near origin: CGPoint?) -> CGRect {
        let x = origin.map { max($0.x, 0) + 24 + Double(index % 5) * 22 }
            ?? (24 + Double(index % 2) * 480)
        let y = origin.map { max($0.y, 0) + 24 + Double(index % 5) * 22 }
            ?? (24 + Double(index / 2) * 370)
        return .init(origin: .init(x: x, y: y), size: initial)
    }

    static func frame(for transform: NotebookCanvasTransform) -> CGRect {
        .init(x: transform.x, y: transform.y, width: transform.width, height: transform.height)
    }

    static func transform(for frame: CGRect) throws -> NotebookCanvasTransform {
        try NotebookCanvasTransform(x: frame.origin.x, y: frame.origin.y,
                                    width: frame.width, height: frame.height)
    }

    /// Editing temporarily uses the visible page area without changing the object transform.
    static func focusedFrame(viewport: CGSize, origin: CGPoint) -> CGRect {
        let xInset = min(12, max(0, (viewport.width - 1) / 2))
        let yInset = min(12, max(0, (viewport.height - 1) / 2))
        return CGRect(x: origin.x + xInset, y: origin.y + yInset,
                      width: max(1, viewport.width - 2 * xInset),
                      height: max(1, viewport.height - 2 * yInset))
    }

    static func moved(_ frame: CGRect, by delta: CGSize) -> CGRect {
        .init(x: max(0, frame.minX + delta.width), y: max(0, frame.minY + delta.height),
              width: frame.width, height: frame.height)
    }

    static func resized(_ frame: CGRect, by delta: CGSize, minimum: CGSize = minimum) -> CGRect {
        .init(x: frame.minX, y: frame.minY,
              width: max(minimum.width, frame.width + delta.width),
              height: max(minimum.height, frame.height + delta.height))
    }

    static func reposition(id: UUID, to frame: CGRect, on pageID: NotebookPageID,
                           in workspace: NotebookWorkspace) throws -> NotebookWorkspace {
        guard let page = workspace.page(id: pageID) else { throw NotebookWorkspaceError.pageNotFound(pageID) }
        guard let block = page.canvas.object(id: id) else {
            throw NotebookCanvasError.objectNotFound(id)
        }
        return try workspace.replacingPage(page.replacingCanvasObject(block.moving(to: transform(for: frame))))
    }

    static func textBox(_ value: String, frame: CGRect, zIndex: Int = 0) throws -> NotebookCanvasObject {
        try .init(transform: transform(for: frame), zIndex: zIndex, content: .text(textContent(value)))
    }

    static func text(in object: NotebookCanvasObject) -> String? {
        guard case .text(let content) = object.content else { return nil }
        if let markdown = content.markdownSource { return markdown }
        return content.paragraphs.filter { $0.formula == nil }.map { $0.runs.map(\.text).joined() }.joined(separator: "\n")
    }

    static func editingText(_ edits: [UUID: String], on pageID: NotebookPageID,
                            in workspace: NotebookWorkspace) throws -> NotebookWorkspace {
        try editingTextSegments(edits.mapValues { [0: $0] }, on: pageID, in: workspace)
    }

    /// Segment n is the consecutive text between formula n-1 and formula n.
    static func textSegment(_ number: Int, in object: NotebookCanvasObject) -> String? {
        guard case .text(let content) = object.content, number >= 0 else { return nil }
        if let markdown = content.markdownSource { return number == 0 ? markdown : nil }
        var segments: [[NotebookTextParagraph]] = [[]]
        for paragraph in content.paragraphs {
            if paragraph.formula != nil { segments.append([]) }
            else { segments[segments.count - 1].append(paragraph) }
        }
        guard segments.indices.contains(number) else { return nil }
        return segments[number].map { $0.runs.map(\.text).joined() }.joined(separator: "\n")
    }

    static func editingTextSegments(_ edits: [UUID: [Int: String]], on pageID: NotebookPageID,
                                    in workspace: NotebookWorkspace) throws -> NotebookWorkspace {
        guard let page = workspace.page(id: pageID) else { throw NotebookWorkspaceError.pageNotFound(pageID) }
        let replacements = try edits.map { id, values in
            guard let object = page.canvas.object(id: id) else { throw NotebookCanvasError.objectNotFound(id) }
            return try object.replacingText(textApplying(values, to: object))
        }
        return try workspace.replacingPage(page.replacingCanvasObjects(replacements))
    }

    static func textApplying(_ edits: [Int: String], to object: NotebookCanvasObject) throws -> NotebookTextContent {
        guard case .text(let old) = object.content else { throw NotebookCanvasError.invalidTextContent }
        guard edits.keys.allSatisfy({ textSegment($0, in: object) != nil }) else {
            throw NotebookCanvasError.textIndexOutOfBounds
        }
        if old.markdownSource != nil {
            if let replacement = edits[0] { return try NotebookTextContent(markdownSource: replacement) }
            return old
        }
        var result: [NotebookTextParagraph] = []
        var segment: [NotebookTextParagraph] = []
        var index = 0
        func flush() {
            result += edits[index].map { textContent($0).paragraphs } ?? segment
            segment.removeAll()
        }
        for paragraph in old.paragraphs {
            if paragraph.formula != nil {
                flush()
                result.append(paragraph)
                index += 1
            } else {
                segment.append(paragraph)
            }
        }
        flush()
        return NotebookTextContent(paragraphs: result)
    }

    struct TextCaret: Equatable {
        let segment: Int
        let offset: Int
        let text: String
    }

    /// Insert a native formula block without creating a second canvas object or discarding text.
    static func insertingFormula(_ formula: Formula, at caret: TextCaret?,
                                 in content: NotebookTextContent) throws -> NotebookTextContent {
        guard content.markdownSource == nil else { throw NotebookCanvasError.invalidTextContent }
        var paragraphs = content.paragraphs
        guard let caret else {
            paragraphs.append(.init(formula: formula))
            return NotebookTextContent(paragraphs: paragraphs)
        }
        var segment = 0
        var start = 0
        var end = paragraphs.count
        for i in paragraphs.indices where paragraphs[i].formula != nil {
            if segment == caret.segment { end = i; break }
            segment += 1
            start = i + 1
        }
        guard segment == caret.segment else { throw NotebookCanvasError.textIndexOutOfBounds }
        let lines = paragraphs[start..<end].map { $0.runs.map(\.text).joined() }
        let text = lines.joined(separator: "\n")
        guard text == caret.text, (0...text.count).contains(caret.offset) else {
            throw NotebookCanvasError.textIndexOutOfBounds
        }
        if start == end { paragraphs.insert(.init(formula: formula), at: start) }
        else {
            var remaining = caret.offset
            for i in start..<end {
                let paragraph = paragraphs[i]
                let count = lines[i - start].count
                if remaining > count { remaining -= count + 1; continue }
                if remaining == 0 {
                    paragraphs.insert(.init(formula: formula), at: i)
                } else if remaining == count {
                    paragraphs.insert(.init(formula: formula), at: i + 1)
                } else {
                    // Slice the aggregate text at a grapheme boundary, preserving run styling.
                    let line = lines[i - start]
                    var units = line.utf16.distance(from: line.startIndex,
                                                    to: line.index(line.startIndex, offsetBy: remaining))
                    var left: [NotebookTextRun] = []
                    var right: [NotebookTextRun] = []
                    for run in paragraph.runs {
                        let length = run.text.utf16.count
                        if units == 0 { right.append(run) }
                        else if units >= length { left.append(run); units -= length }
                        else {
                            let point = String.Index(utf16Offset: units, in: run.text)
                            left.append(.init(text: String(run.text[..<point]), style: run.style))
                            right.append(.init(text: String(run.text[point...]), style: run.style))
                            units = 0
                        }
                    }
                    paragraphs.replaceSubrange(i...i, with: [
                        .init(runs: left, listKind: paragraph.listKind),
                        .init(formula: formula),
                        .init(runs: right)
                    ])
                }
                break
            }
        }
        return NotebookTextContent(paragraphs: paragraphs)
    }

    static func textContent(_ value: String, formulas: [Formula] = []) -> NotebookTextContent {
        NotebookTextContent(paragraphs: value.components(separatedBy: "\n").map {
            NotebookTextParagraph(runs: [.init(text: $0)])
        } + formulas.map { NotebookTextParagraph(formula: $0) })
    }

}
