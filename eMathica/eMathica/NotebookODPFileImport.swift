import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import UniformTypeIdentifiers

/// Converts supported local ODP content to native Notebook pages in one revision.
nonisolated enum NotebookODPFileImport {
    static let pickerTypes = [UTType(filenameExtension: "odp")].compactMap { $0 }

    enum Failure: LocalizedError, Equatable {
        case invalidPackage, tooLarge, unsupportedSlides, staleWorkspace

        var errorDescription: String? {
            switch self {
            case .invalidPackage: "只能导入未加密、结构完整的 ODP 幻灯片。"
            case .tooLarge: "ODP 文件或幻灯片内容超出了导入大小限制。"
            case .unsupportedSlides: "这份 ODP 包含暂不支持的幻灯片内容，未导入。"
            case .staleWorkspace: "笔记已更改，请重新导入幻灯片。"
            }
        }
    }

    struct Receipt {
        let state: NotebookWorkspaceEditingState
        let firstPageID: NotebookPageID
    }

    static func accepts(_ url: URL) -> Bool { url.isFileURL && url.pathExtension.lowercased() == "odp" }

    static func insert(at url: URL, into session: NotebookWorkspaceEditingSession,
                       basedOn basis: DocumentCallbackBasis) async throws -> Receipt {
        let before = await session.state()
        guard before.basis == basis else { throw Failure.staleWorkspace }
        let slides: [NotebookPage]
        do {
            let source = try NotebookODTFileImport.readPresentationContent(
                at: url, limit: NotebookODFPresentationImport.maximumXMLBytes)
            slides = try NotebookODFPresentationImport.parse(source)
        } catch NotebookODTFileImport.Failure.tooLarge {
            throw Failure.tooLarge
        } catch NotebookODTFileImport.Failure.invalidPackage {
            throw Failure.invalidPackage
        } catch NotebookODFPresentationImport.Failure.tooLarge {
            throw Failure.tooLarge
        } catch is NotebookODFPresentationImport.Failure {
            throw Failure.unsupportedSlides
        }
        guard let first = slides.first else { throw Failure.unsupportedSlides }
        let content = try slides.reduce(before.snapshot.content) { try $0.addingPage($1) }
        try Task.checkCancellation()
        return Receipt(state: try await session.commit(content, basedOn: basis), firstPageID: first.id)
    }
}
