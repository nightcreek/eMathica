import Foundation

/// Text and Markdown remain editable plain text; no markup or linked content is executed.
nonisolated enum NotebookTextFileImport {
    static let limit = 1_048_576

    static func isMarkdown(_ url: URL) -> Bool {
        ["md", "markdown"].contains(url.pathExtension.lowercased())
    }

    static func read(at url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let accepted = ["txt", "text", "md", "markdown"]
        guard accepted.contains(url.pathExtension.lowercased()),
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ImportError.unsupported
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ImportError.tooLarge }
        guard var text = String(data: data, encoding: .utf8) else { throw ImportError.invalidUTF8 }
        if text.first == "\u{FEFF}" { text.removeFirst() }
        if isMarkdown(url) { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    enum ImportError: LocalizedError {
        case unsupported, tooLarge, invalidUTF8
        var errorDescription: String? {
            switch self {
            case .unsupported: "Notebook 目前可以导入 TXT 和 Markdown 文本。"
            case .tooLarge: "这份文本超过 1 MB，暂时无法导入。"
            case .invalidUTF8: "这份文件不是 UTF-8 文本，未导入。"
            }
        }
    }
}
