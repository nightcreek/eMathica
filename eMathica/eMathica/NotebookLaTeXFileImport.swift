import DocumentModel
import DocumentRuntime
import Foundation
import Formula
import Notebook
import UniformTypeIdentifiers

/// Imports a deliberately small TeX document subset, with no execution or expansion.
nonisolated enum NotebookLaTeXFileImport {
    static let pickerTypes = [UTType(filenameExtension: "tex")].compactMap { $0 }

    static func accepts(_ url: URL) -> Bool { url.isFileURL && url.pathExtension.lowercased() == "tex" }

    static let maximumBytes = 128 * 1024
    static let maximumRows = 128

    enum Failure: LocalizedError, Equatable {
        case invalidFile, tooLarge, tooManyRows, empty, unsupportedDocument, unterminatedMath, staleSelection
        var errorDescription: String? {
            switch self {
            case .invalidFile: "请选择 UTF-8 的 .tex 文件。"
            case .tooLarge: "TeX 文件超过 128 KiB。"
            case .tooManyRows: "这份 TeX 文件的文字或公式行太多。"
            case .empty: "没有可导入的文字或公式。"
            case .unsupportedDocument: "这份 TeX 文档包含暂不支持的命令或结构，未导入。"
            case .unterminatedMath: "有公式没有闭合，未导入。"
            case .staleSelection: "笔记已更改，请重新选择导入位置。"
            }
        }
    }

    static func insert(
        at url: URL, into session: NotebookWorkspaceEditingSession, pageID: NotebookPageID,
        transform: NotebookCanvasTransform, zIndex: Int, basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookWorkspaceEditingState {
        let before = await session.state()
        guard before.basis == basis else { throw Failure.staleSelection }
        guard let page = before.snapshot.content.page(id: pageID) else { throw NotebookWorkspaceError.pageNotFound(pageID) }
        let content = try parse(read(at: url))
        let box = NotebookCanvasObject(transform: transform, zIndex: zIndex, content: .text(content))
        let candidate = try before.snapshot.content.replacingPage(page.insertingCanvasObject(box))
        try Task.checkCancellation()
        return try await session.commit(candidate, basedOn: basis)
    }

    private static func read(at url: URL) throws -> String {
        guard accepts(url) else { throw Failure.invalidFile }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw Failure.invalidFile }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let chunk = try handle.read(upToCount: min(16 * 1024, maximumBytes + 1 - bytes.count)),
              !chunk.isEmpty {
            bytes.append(chunk)
            guard bytes.count <= maximumBytes else { throw Failure.tooLarge }
            try Task.checkCancellation()
        }
        guard var text = String(data: bytes, encoding: .utf8) else { throw Failure.invalidFile }
        if text.first == "\u{FEFF}" { text.removeFirst() }
        return text
    }

    static func parse(_ source: String) throws -> NotebookTextContent {
        guard source.utf8.count <= maximumBytes else { throw Failure.tooLarge }
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var body = normalized[...].trimmingCharacters(in: .whitespacesAndNewlines)[...]
        let openDocument = #"\begin{document}"#
        let closeDocument = #"\end{document}"#
        if let open = body.range(of: openDocument) {
            let allowedPreamble: Set<String> = [#"\documentclass{article}"#, #"\usepackage{amsmath}"#,
                #"\usepackage{amssymb}"#, #"\usepackage{amsmath,amssymb}"#]
            let lines = body[..<open.lowerBound].split(separator: "\n").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard lines.allSatisfy({ $0.isEmpty || allowedPreamble.contains($0) }),
                  body.hasSuffix(closeDocument) else { throw Failure.unsupportedDocument }
            body = body[open.upperBound...].dropLast(closeDocument.count)
        }
        var rows: [NotebookTextParagraph] = []
        var literal = ""
        func append(_ row: NotebookTextParagraph) throws {
            guard rows.count < maximumRows else { throw Failure.tooManyRows }
            rows.append(row)
        }
        func flush() throws {
            if !literal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try append(.init(runs: [.init(text: literal)]))
            }
            literal = ""
        }
        while let ch = body.first {
            var delimiter: (start: String, end: String)?
            if body.hasPrefix("$$") { delimiter = ("$$", "$$") }
            else if ch == "$" { delimiter = ("$", "$") }
            else if body.hasPrefix(#"\("#) { delimiter = (#"\("#, #"\)"#) }
            else if body.hasPrefix(#"\["#) { delimiter = (#"\["#, #"\]"#) }

            if let delimiter {
                try flush()
                body = body.dropFirst(delimiter.start.count)
                guard let end = body.range(of: delimiter.end) else { throw Failure.unterminatedMath }
                let formula = try Formula(latexMath: String(body[..<end.lowerBound]))
                try append(.init(formula: formula))
                body = body[end.upperBound...]
            } else if ch == "\n" {
                try flush()
                body = body.dropFirst()
            } else if ch == "\\", let escaped = body.dropFirst().first, "$%&#_{}".contains(escaped) {
                literal.append(escaped)
                body = body.dropFirst(2)
            } else if "\\%&#_^{}~".contains(ch) || ch.isNewline || ch.unicodeScalars.contains(where: { $0.value < 32 && $0.value != 9 }) {
                throw Failure.unsupportedDocument
            } else {
                literal.append(ch)
                body = body.dropFirst()
            }
        }
        try flush()
        guard !rows.isEmpty else { throw Failure.empty }
        // The existing Notebook model can interleave text and formula paragraphs,
        // not inline formula runs. Keep order and make even inline math editable.
        return .init(paragraphs: rows)
    }
}
