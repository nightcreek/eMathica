import DocumentModel
import DocumentRuntime
import Foundation
import Notebook

/// Transaction boundary for a future approved local Office conversion service.
nonisolated enum NotebookOfficeFileImport {
    enum Format: String, Sendable {
        case docx, pptx

        var outputExtension: String { self == .docx ? "odt" : "odp" }
    }

    enum Failure: LocalizedError, Equatable {
        case unsupportedFile, unavailable, invalidSource, sourceTooLarge, invalidOutput, staleWorkspace

        var errorDescription: String? {
            switch self {
            case .unsupportedFile: "请选择 .docx 或 .pptx 文件。"
            case .unavailable: "本地 Office 转换器不可用。可以先用 LibreOffice 另存为 ODT 或 ODP，再导入。"
            case .invalidSource: "无法读取 Office 文件。"
            case .sourceTooLarge: "Office 文件超过 16 MiB。"
            case .invalidOutput: "转换器没有返回可编辑的 ODT 或 ODP，未导入。"
            case .staleWorkspace: "转换期间笔记已修改，请重新选择导入位置。"
            }
        }
    }

    typealias Converter = @Sendable (_ format: Format, _ source: Data) async throws -> Data
    static let maximumSourceBytes = 16 * 1024 * 1024

    struct Receipt {
        let state: NotebookWorkspaceEditingState
        let pageID: NotebookPageID
    }

    static func insert(at url: URL, using convert: Converter?, into session: NotebookWorkspaceEditingSession,
                       pageID: NotebookPageID, transform: NotebookCanvasTransform, zIndex: Int,
                       basedOn basis: DocumentCallbackBasis) async throws -> Receipt {
        guard url.isFileURL, let format = Format(rawValue: url.pathExtension.lowercased()) else {
            throw Failure.unsupportedFile
        }
        guard let convert else { throw Failure.unavailable }
        try Task.checkCancellation()
        let initial = await session.state()
        guard initial.basis == basis else { throw Failure.staleWorkspace }
        if format == .docx && initial.snapshot.content.page(id: pageID) == nil {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        let source = try readSource(url)
        let output = try await convert(format, source)
        try Task.checkCancellation()
        guard await session.state().basis == basis else { throw Failure.staleWorkspace }
        guard output.count <= NotebookODTFileImport.maximumArchiveBytes,
              output.starts(with: [0x50, 0x4B, 0x03, 0x04]) else { throw Failure.invalidOutput }

        let manager = FileManager.default
        let stage = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: stage) }
        let staged = stage.appendingPathComponent("output").appendingPathExtension(format.outputExtension)
        try output.write(to: staged)
        do {
            switch format {
            case .docx:
                let state = try await NotebookODTFileImport.insert(at: staged, into: session, pageID: pageID,
                    transform: transform, zIndex: zIndex, basedOn: basis)
                return Receipt(state: state, pageID: pageID)
            case .pptx:
                let receipt = try await NotebookODPFileImport.insert(at: staged, into: session, basedOn: basis)
                return Receipt(state: receipt.state, pageID: receipt.firstPageID)
            }
        } catch NotebookODTFileImport.Failure.invalidPackage {
            throw Failure.invalidOutput
        } catch NotebookODPFileImport.Failure.invalidPackage {
            throw Failure.invalidOutput
        }
    }

    private static func readSource(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure.invalidSource
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let part = try handle.read(upToCount: min(64 * 1024, maximumSourceBytes + 1 - bytes.count)),
              !part.isEmpty {
            bytes.append(part)
            guard bytes.count <= maximumSourceBytes else { throw Failure.sourceTooLarge }
            try Task.checkCancellation()
        }
        guard bytes.starts(with: [0x50, 0x4B, 0x03, 0x04]) else { throw Failure.invalidSource }
        return bytes
    }
}
