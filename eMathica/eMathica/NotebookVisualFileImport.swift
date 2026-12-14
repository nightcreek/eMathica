import CoreGraphics
import DocumentModel
import DocumentRuntime
import Foundation
import ImageIO
import Notebook
import UniformTypeIdentifiers

nonisolated enum NotebookVisualFileImport: Sendable {
    static let maximumBytes = 20 * 1_024 * 1_024
    static let maximumPixels = 32_000_000
    static let maximumPDFPages = 8
    private static let imageTypes: [UTType] = [.png, .jpeg, .heic, .tiff]
    static var pickerTypes: [UTType] { imageTypes + [.pdf] }

    enum Failure: LocalizedError, Equatable {
        case invalidFile, tooLarge, unsupportedImage, invalidDimensions, staleSelection
        case unreadablePDF, encryptedPDF, tooManyPDFPages
        var errorDescription: String? {
            switch self {
            case .invalidFile: "请选择普通图片或 PDF 文件。"
            case .tooLarge: "图片或 PDF 不能超过 20 MiB。"
            case .unsupportedImage: "请选择有效的单张 PNG、JPEG、HEIC 或 TIFF；不支持多图或多页。"
            case .invalidDimensions: "页面或图片尺寸无效，或超出限制。"
            case .unreadablePDF: "无法读取这个 PDF。"
            case .encryptedPDF: "暂不支持加密 PDF。"
            case .tooManyPDFPages: "一次最多导入 8 页 PDF。"
            case .staleSelection: "笔记本已更改，请重新选择插入位置。"
            }
        }
    }

    struct Receipt: Sendable {
        let state: NotebookWorkspaceEditingState
        let objectID: UUID
    }

    /// Embeds the exact bytes; the source URL is used only during import.
    static func insert(
        at sourceURL: URL, media: NotebookMediaFileStore, session: NotebookWorkspaceEditingSession,
        pageID: NotebookPageID, transform: NotebookCanvasTransform, zIndex: Int,
        basedOn basis: DocumentCallbackBasis
    ) async throws -> Receipt {
        let current = await session.state()
        guard current.basis == basis else { throw Failure.staleSelection }
        guard let page = current.snapshot.content.page(id: pageID) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        try Task.checkCancellation()
        let (bytes, kind, pages) = try readValidated(from: sourceURL)
        try Task.checkCancellation()
        let asset = try await media.create(data: bytes, kind: kind)
        do {
            var nextPage = page
            var firstID: UUID?
            for (index, metadata) in pages.enumerated() {
                let resource = NotebookMediaResource(kind: kind, reference: asset.reference,
                                                      access: .embedded, metadata: metadata)
                let placement = try NotebookCanvasTransform(
                    x: transform.x + Double(index % 2) * (transform.width + 24),
                    y: transform.y + Double(index / 2) * (transform.height + 24),
                    width: transform.width, height: transform.height, rotationRadians: transform.rotationRadians
                )
                let (layer, overflow) = zIndex.addingReportingOverflow(index)
                guard !overflow else { throw NotebookCanvasError.invalidGeometry }
                let object = NotebookCanvasObject(transform: placement, zIndex: layer, content: .media(resource))
                nextPage = try nextPage.insertingCanvasObject(object)
                if firstID == nil { firstID = object.id }
            }
            guard let firstID else { throw Failure.invalidFile }
            let workspace = try current.snapshot.content.replacingPage(nextPage)
            let saved = try await session.commit(workspace, basedOn: basis)
            return Receipt(state: saved, objectID: firstID)
        } catch {
            // The workspace publisher never throws after publishing. This fresh, unexposed
            // version therefore has no possible retained references on the failure path.
            try? await media.remove(asset.reference, retainedReferences: [])
            throw error
        }
    }

    private static func readValidated(from url: URL) throws -> (Data, NotebookMediaKind, [NotebookMediaMetadata]) {
        guard url.isFileURL else { throw Failure.invalidFile }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let file = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard file.isRegularFile == true else { throw Failure.invalidFile }
        if let size = file.fileSize, size > maximumBytes { throw Failure.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let chunk = try handle.read(upToCount: min(64 * 1_024, maximumBytes + 1 - bytes.count)),
              !chunk.isEmpty {
            bytes.append(chunk)
            guard bytes.count <= maximumBytes else { throw Failure.tooLarge }
            try Task.checkCancellation()
        }
        if url.pathExtension.lowercased() == "pdf" {
            let document = try NotebookPDFPage.openDocument(data: bytes)
            var pages: [NotebookMediaMetadata] = []
            for number in 1...document.numberOfPages {
                try Task.checkCancellation()
                let preview = try NotebookPDFPage(document: document, number: number)
                guard preview.thumbnail(maximumSide: 64) != nil else { throw Failure.unreadablePDF }
                pages.append(try NotebookMediaMetadata(
                    originalWidth: Double(preview.displaySize.width), originalHeight: Double(preview.displaySize.height),
                    mediaType: UTType.pdf.identifier, title: url.lastPathComponent, pdfPageNumber: number
                ))
            }
            return (bytes, .pdf, pages)
        }
        let uncached = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let image = CGImageSourceCreateWithData(bytes as CFData, uncached),
              CGImageSourceGetStatus(image) == .statusComplete,
              CGImageSourceGetCount(image) == 1,
              let type = CGImageSourceGetType(image) as String?,
              imageTypes.contains(where: { $0.identifier == type }) else {
            throw Failure.unsupportedImage
        }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, uncached) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0, width <= maximumPixels / height else {
            throw Failure.invalidDimensions
        }
        guard CGImageSourceCreateThumbnailAtIndex(image, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary) != nil else { throw Failure.unsupportedImage }
        return (bytes, .image, [try NotebookMediaMetadata(originalWidth: Double(width), originalHeight: Double(height),
                                                          mediaType: type, title: url.lastPathComponent)])
    }
}


// Only passive raster presentation; the original PDF remains an immutable separate resource.
nonisolated struct NotebookPDFPage {
    private let document: CGPDFDocument
    private let page: CGPDFPage
    let displaySize: CGSize

    init(data: Data, number: Int = 1) throws {
        try self.init(document: Self.openDocument(data: data), number: number)
    }

    static func openDocument(data: Data) throws -> CGPDFDocument {
        guard data.count <= NotebookVisualFileImport.maximumBytes else {
            throw NotebookVisualFileImport.Failure.tooLarge
        }
        guard data.starts(with: "%PDF-".utf8),
              let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider) else {
            throw NotebookVisualFileImport.Failure.unreadablePDF
        }
        guard !document.isEncrypted else { throw NotebookVisualFileImport.Failure.encryptedPDF }
        guard document.numberOfPages > 0 else { throw NotebookVisualFileImport.Failure.unreadablePDF }
        guard document.numberOfPages <= NotebookVisualFileImport.maximumPDFPages else {
            throw NotebookVisualFileImport.Failure.tooManyPDFPages
        }
        return document
    }

    init(document: CGPDFDocument, number: Int) throws {
        guard number >= 1, number <= document.numberOfPages, let page = document.page(at: number) else {
            throw NotebookVisualFileImport.Failure.unreadablePDF
        }
        let box = page.getBoxRect(.cropBox)
        guard box.origin.x.isFinite, box.origin.y.isFinite,
              box.width.isFinite, box.height.isFinite,
              box.width > 0, box.height > 0, box.width <= 20_000, box.height <= 20_000,
              abs(box.origin.x) <= 20_000, abs(box.origin.y) <= 20_000,
              max(box.width, box.height) / min(box.width, box.height) <= 100 else {
            throw NotebookVisualFileImport.Failure.invalidDimensions
        }
        self.document = document
        self.page = page
        let quarterTurn = abs(page.rotationAngle % 180) == 90
        displaySize = quarterTurn ? CGSize(width: box.height, height: box.width) : box.size
    }

    func thumbnail(maximumSide: Int) -> CGImage? {
        guard (1...2_048).contains(maximumSide) else { return nil }
        let scale = CGFloat(maximumSide) / max(displaySize.width, displaySize.height)
        let width = max(1, Int((displaySize.width * scale).rounded(.down)))
        let height = max(1, Int((displaySize.height * scale).rounded(.down)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let destination = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(destination)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: destination, rotate: 0, preserveAspectRatio: true))
        withExtendedLifetime(document) { context.drawPDFPage(page) }
        return context.makeImage()
    }
}
