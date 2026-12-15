import DocumentModel
import DocumentRuntime
import Foundation
import Formula
import Notebook
import UniformTypeIdentifiers

nonisolated enum NotebookMathMLFileImport {
    private static let extensions = ["mml", "mathml"]
    static var pickerTypes: [UTType] { extensions.compactMap { UTType(filenameExtension: $0) } }
    static func accepts(_ url: URL) -> Bool {
        url.isFileURL && extensions.contains(url.pathExtension.lowercased())
    }

    enum Failure: LocalizedError {
        case invalidFile, tooLarge, unsupportedNotation
        var errorDescription: String? {
            switch self {
            case .invalidFile: "请选择 UTF-8 的 .mml 或 .mathml 文件。"
            case .tooLarge: "这个 MathML 公式文件超过 64 KiB。"
            case .unsupportedNotation: "此 MathML 公式有不支持或不完整的结构，未导入。"
            }
        }
    }

    static func insert(
        at source: URL, into session: NotebookWorkspaceEditingSession, pageID: NotebookPageID,
        transform: NotebookCanvasTransform, zIndex: Int, basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookFormulaInsertion {
        let notation = try read(from: source)
        try Task.checkCancellation()
        return try await session.insertFormulaBlock(notation, on: pageID, transform: transform, zIndex: zIndex,
                                                    basedOn: basis)
    }

    private static func read(from source: URL) throws -> Formula {
        guard accepts(source) else { throw Failure.invalidFile }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw Failure.invalidFile }
        let handle = try FileHandle(forReadingFrom: source)
        defer { try? handle.close() }
        let limit = 65_536
        var bytes = Data()
        while let chunk = try handle.read(upToCount: min(16_384, limit + 1 - bytes.count)),
              !chunk.isEmpty {
            bytes.append(chunk)
            guard bytes.count <= limit else { throw Failure.tooLarge }
            try Task.checkCancellation()
        }
        guard let text = String(data: bytes, encoding: .utf8) else { throw Failure.invalidFile }
        do { return try Formula(presentationMathML: text) }
        catch { throw Failure.unsupportedNotation }
    }
}
