import CoreGraphics
import DocumentModel
import DocumentRuntime
import Foundation
import Formula
import ImageIO
import UniformTypeIdentifiers
import Notebook
import Testing
@testable import eMathica

struct NotebookPDFImportTests {
    @MainActor @Test func editableMarkdownAndMathMLCoexistWithUnmodifiedPDF() async throws {
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = folder.appendingPathComponent("Notebook.emathica")
        let page = try NotebookPage(title: "Mixed imports")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Mixed imports", pages: [page]), at: archive
        )
        let media = NotebookMediaFileStore(rootURL: folder.appendingPathComponent("Media"))
        let rect = try NotebookCanvasTransform(x: 24, y: 32, width: 300, height: 160)
        let pdf = folder.appendingPathComponent("source.pdf")
        let pdfBytes = try Self.makePDF()
        try pdfBytes.write(to: pdf)
        let initial = await session.state()
        let pdfResult = try await NotebookVisualFileImport.insert(at: pdf, media: media, session: session,
            pageID: page.id, transform: rect, zIndex: 0, basedOn: initial.basis)
        let mml = folder.appendingPathComponent("source.mml")
        let mmlBytes = Data(#"<math xmlns="http://www.w3.org/1998/Math/MathML"><mi>x</mi></math>"#.utf8)
        try mmlBytes.write(to: mml)
        let formulaResult = try await NotebookMathMLFileImport.insert(at: mml, into: session,
            pageID: page.id, transform: rect, zIndex: 1, basedOn: pdfResult.state.basis)
        let markdown = folder.appendingPathComponent("source.md")
        let source = "# 原始标题"
        try Data(source.utf8).write(to: markdown)
        let block = NotebookCanvasObject(transform: rect, zIndex: 2,
            content: .text(try .init(markdownSource: NotebookTextFileImport.read(at: markdown))))
        let beforeText = formulaResult.state.snapshot.content
        let updatedPage = try #require(beforeText.page(id: page.id)).insertingCanvasObject(block)
        let afterText = try await session.commit(beforeText.replacingPage(updatedPage), basedOn: formulaResult.state.basis)
        let updatedSource = "# 更新后的标题"
        let editing = try NotebookPreviewPlacement.editingText([block.id: updatedSource], on: page.id, in: afterText.snapshot.content)
        let saved = try await session.commit(editing, basedOn: afterText.basis)
        let undone = try await session.undo(basedOn: saved.basis)
        let reverted = try #require(undone.snapshot.content.page(id: page.id)?.canvas.object(id: block.id))
        #expect(NotebookPreviewPlacement.text(in: reverted) == source)
        _ = try await session.redo(basedOn: undone.basis)
        #expect(try Data(contentsOf: pdf) == pdfBytes)
        #expect(try Data(contentsOf: mml) == mmlBytes)
        #expect(try Data(contentsOf: markdown) == Data(source.utf8))
        for file in [pdf, mml, markdown] { try FileManager.default.removeItem(at: file) }
        let reopened = try await NotebookWorkspaceEditingSession.open(at: archive)
        let reopenedState = await reopened.state()
        let actual = try #require(reopenedState.snapshot.content.page(id: page.id))
        #expect(actual.canvas.objects.map(\.id) == [pdfResult.objectID, formulaResult.objectID, block.id])
        let restoredMarkdown = try #require(actual.canvas.object(id: block.id))
        #expect(NotebookPreviewPlacement.text(in: restoredMarkdown) == updatedSource)
        #expect(NotebookMarkdownProjection.rows(updatedSource).map(\.kind) == [.heading(1)])
        let restoredFormula = try #require(actual.canvas.object(id: formulaResult.objectID))
        guard case .formula(let formula) = restoredFormula.content else { Issue.record("Expected native formula"); return }
        #expect(formula.content == [.symbol("x")])
        let restoredPDF = try #require(actual.canvas.object(id: pdfResult.objectID))
        guard case .media(let resource) = restoredPDF.content,
            case .found(let asset) = await media.resolve(resource.reference, kind: .pdf)
            else { Issue.record("Expected original embedded PDF"); return }
        #expect(asset.data == pdfBytes)
    }

    @Test func importsOriginalPDFAndRendersFromCopiedBytesAfterColdReopen() async throws {
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("手稿.PDF")
        let bytes = try Self.makePDF()
        try bytes.write(to: source)
        let archive = folder.appendingPathComponent("Notebook.emathica")
        let mediaRoot = folder.appendingPathComponent("Media")
        let page = try NotebookPage(title: "Notes")
        let workspace = try NotebookWorkspace(title: "Test", pages: [page])
        let session = try await NotebookWorkspaceEditingSession.create(workspace, at: archive)
        let start = await session.state()
        let media = NotebookMediaFileStore(rootURL: mediaRoot)
        let receipt = try await NotebookVisualFileImport.insert(
            at: source, media: media, session: session, pageID: page.id,
            transform: NotebookCanvasTransform(x: 8, y: 12, width: 300, height: 200),
            zIndex: 0, basedOn: start.basis
        )

        #expect(try Data(contentsOf: source) == bytes)
        let undone = try await session.undo(basedOn: receipt.state.basis)
        #expect(undone.snapshot.content.page(id: page.id)?.canvas.objects.isEmpty == true)
        _ = try await session.redo(basedOn: undone.basis)
        try FileManager.default.moveItem(at: source, to: folder.appendingPathComponent("moved.pdf"))

        let cold = try await NotebookWorkspaceEditingSession.open(at: archive)
        let current = await cold.state()
        let object = try #require(current.snapshot.content.page(id: page.id)?.canvas.object(id: receipt.objectID))
        guard case .media(let resource) = object.content else { Issue.record("Expected PDF media"); return }
        #expect(resource.kind == .pdf)
        #expect(resource.access == .embedded)
        #expect(resource.metadata.originalWidth == 180)
        #expect(resource.metadata.originalHeight == 120)
        #expect(resource.metadata.title == "手稿.PDF")
        let coldMedia = NotebookMediaFileStore(rootURL: mediaRoot)
        guard case .found(let asset) = await coldMedia.resolve(resource.reference, kind: .pdf) else {
            Issue.record("Copied PDF is missing"); return
        }
        #expect(asset.data == bytes)
        let picture = try #require(try NotebookPDFPage(data: asset.data).thumbnail(maximumSide: 90))
        #expect(picture.width == 90 && picture.height == 60)
        let pixels = try #require(picture.dataProvider?.data) as Data
        let center = (picture.height / 2) * picture.bytesPerRow + (picture.width / 2) * 4
        #expect(pixels[center] > 225 && pixels[center + 1] < 30 && pixels[center + 2] < 30)
    }

    @Test func importsTwoPagesAsIndependentObjectsWithOneSharedOriginal() async throws {
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("figures.pdf")
        let bytes = try Self.makePDF(pageCount: 2)
        try bytes.write(to: source)
        let archive = folder.appendingPathComponent("Notebook.emathica")
        let mediaRoot = folder.appendingPathComponent("Media")
        let page = try NotebookPage(title: "Notes")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Test", pages: [page]), at: archive
        )
        let start = await session.state()
        let media = NotebookMediaFileStore(rootURL: mediaRoot)
        let rect = try NotebookCanvasTransform(x: 8, y: 12, width: 300, height: 200)
        let imported = try await NotebookVisualFileImport.insert(
            at: source, media: media, session: session, pageID: page.id, transform: rect,
            zIndex: 0, basedOn: start.basis
        )
        #expect(imported.state.snapshot.revision.rawValue == start.snapshot.revision.rawValue + 1)
        let actualPage = try #require(imported.state.snapshot.content.page(id: page.id))
        #expect(actualPage.canvas.objects.count == 2)
        let first = try #require(actualPage.canvas.objects.first)
        let last = try #require(actualPage.canvas.objects.last)
        #expect(first.id != last.id)
        #expect(first.transform.x + first.transform.width < last.transform.x)
        guard case .media(let firstResource) = first.content,
              case .media(let lastResource) = last.content else { Issue.record("Expected two media objects"); return }
        #expect(firstResource.reference == lastResource.reference)
        #expect(firstResource.metadata.pdfPageNumber == 1)
        #expect(lastResource.metadata.pdfPageNumber == 2)
        let inventory = try await NotebookVisualAttachmentInventory.inspect(imported.state.snapshot.content, through: media)
        #expect(inventory.count == 1)
        let item = try #require(inventory.first)
        #expect(item.source.reference == firstResource.reference)
        #expect(item.uses.map(\.objectID) == [first.id, last.id])
        #expect(item.uses.allSatisfy { $0.pageID == page.id })
        #expect(item.availability == .verified(byteCount: bytes.count))
        let emptyStore = NotebookMediaFileStore(rootURL: folder.appendingPathComponent("NoMedia"))
        let missing = try await NotebookVisualAttachmentInventory.inspect(imported.state.snapshot.content, through: emptyStore)
        #expect(missing.map(\.availability) == [.missing])
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("NoMedia").path))
        let undone = try await session.undo(basedOn: imported.state.basis)
        #expect(undone.snapshot.content.page(id: page.id)?.canvas.objects.isEmpty == true)
        let redone = try await session.redo(basedOn: undone.basis)
        let removedFirst = try actualPage.removingCanvasObject(id: first.id)
        _ = try await session.commit(redone.snapshot.content.replacingPage(removedFirst), basedOn: redone.basis)
        #expect(try Data(contentsOf: source) == bytes)
        try FileManager.default.moveItem(at: source, to: folder.appendingPathComponent("moved.pdf"))
        let reopened = try await NotebookWorkspaceEditingSession.open(at: archive)
        let current = await reopened.state()
        let coldObjects = try #require(current.snapshot.content.page(id: page.id)?.canvas.objects)
        #expect(coldObjects.map(\.id) == [last.id])
        guard case .media(let retained)? = coldObjects.first?.content,
              case .found(let asset) = await NotebookMediaFileStore(rootURL: mediaRoot)
                .resolve(retained.reference, kind: .pdf) else { Issue.record("Expected retained PDF bytes"); return }
        #expect(asset.data == bytes)
        let number = try #require(retained.metadata.pdfPageNumber)
        #expect(number == 2)
        let image = try #require(try NotebookPDFPage(data: asset.data, number: number).thumbnail(maximumSide: 90))
        let pixels = try #require(image.dataProvider?.data) as Data
        let center = (image.height / 2) * image.bytesPerRow + (image.width / 2) * 4
        #expect(pixels[center] < 30 && pixels[center + 1] < 30 && pixels[center + 2] > 225)
    }

    @Test func legacyMediaWithoutAPageStillDecodesAndPageNumberMustBePositive() throws {
        let legacy = Data(#"{"mediaType":"com.adobe.pdf","title":"fig.pdf"}"#.utf8)
        let decoded = try JSONDecoder().decode(NotebookMediaMetadata.self, from: legacy)
        #expect(decoded.title == "fig.pdf" && decoded.pdfPageNumber == nil)
        let withPage = try NotebookMediaMetadata(title: "fig.pdf", pdfPageNumber: 2)
        #expect(try JSONDecoder().decode(NotebookMediaMetadata.self, from: JSONEncoder().encode(withPage)) == withPage)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookMediaMetadata.self, from: Data(#"{"pdfPageNumber":0}"#.utf8))
        }
        #expect(throws: NotebookCanvasError.invalidGeometry) {
            try NotebookMediaMetadata(pdfPageNumber: 0)
        }
    }

    @Test func rejectsUnsupportedPDFWithoutWritingMediaOrChangingNotebook() async throws {
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = try NotebookPage(title: "Notes")
        let archive = folder.appendingPathComponent("Notebook.emathica")
        let mediaRoot = folder.appendingPathComponent("Media")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Test", pages: [page]), at: archive
        )
        let start = await session.state()
        let media = NotebookMediaFileStore(rootURL: mediaRoot)
        let rect = try NotebookCanvasTransform(x: 8, y: 12, width: 100, height: 100)
        let encrypted = try Self.makePDF(password: "fixture")
        let provider = try #require(CGDataProvider(data: encrypted as CFData))
        let lockedDocument = try #require(CGPDFDocument(provider))
        try #require(lockedDocument.isEncrypted)
        let fixtures: [(Data, NotebookVisualFileImport.Failure)] = [
            (try Self.makePDF(pageCount: NotebookVisualFileImport.maximumPDFPages + 1), .tooManyPDFPages),
            (encrypted, .encryptedPDF),
            (Data("%PDF-1.7\ninvalid".utf8), .unreadablePDF),
        ]
        for (payload, error) in fixtures {
            let source = folder.appendingPathComponent("unsupported.pdf")
            try payload.write(to: source)
            await #expect(throws: error) {
                try await NotebookVisualFileImport.insert(at: source, media: media, session: session, pageID: page.id,
                                                          transform: rect, zIndex: 0, basedOn: start.basis)
            }
        }
        #expect(await session.state().basis == start.basis)
        #expect(!FileManager.default.fileExists(atPath: mediaRoot.path))
    }

    @Test func existingPNGStillImportsAsImage() async throws {
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("figure.png")
        let image = try #require(try NotebookPDFPage(data: Self.makePDF()).thumbnail(maximumSide: 18))
        let writer = try #require(CGImageDestinationCreateWithURL(source as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, image, nil)
        #expect(CGImageDestinationFinalize(writer))
        let page = try NotebookPage(title: "Notes")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Test", pages: [page]), at: folder.appendingPathComponent("notebook.emathica")
        )
        let media = NotebookMediaFileStore(rootURL: folder.appendingPathComponent("Media"))
        let basis = await session.state().basis
        let rect = try NotebookCanvasTransform(x: 0, y: 0, width: 100, height: 100)
        let receipt = try await NotebookVisualFileImport.insert(at: source, media: media, session: session, pageID: page.id,
                                                               transform: rect, zIndex: 0, basedOn: basis)
        let object = try #require(receipt.state.snapshot.content.page(id: page.id)?.canvas.object(id: receipt.objectID))
        guard case .media(let resource) = object.content else { Issue.record("Expected image media"); return }
        #expect(resource.kind == .image && resource.metadata.mediaType == UTType.png.identifier)
        #expect(resource.metadata.originalWidth == 18)
    }

    @Test(arguments: [UTType.heic, UTType.tiff])
    func importsStaticImageAndReopensFromOriginalBytes(_ type: UTType) async throws {
        #expect(NotebookVisualFileImport.pickerTypes.contains(type))
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("figure").appendingPathExtension(try #require(type.preferredFilenameExtension))
        let bytes = try Self.makeImage(type: type)
        try bytes.write(to: source)
        let page = try NotebookPage(title: "Notes")
        let archive = folder.appendingPathComponent("notebook.emathica")
        let root = folder.appendingPathComponent("Media")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Test", pages: [page]), at: archive
        )
        let transform = try NotebookCanvasTransform(x: 5, y: 7, width: 100, height: 100)
        let receipt = try await NotebookVisualFileImport.insert(
            at: source, media: NotebookMediaFileStore(rootURL: root), session: session, pageID: page.id,
            transform: transform, zIndex: 0, basedOn: await session.state().basis
        )
        #expect(try Data(contentsOf: source) == bytes)
        let undone = try await session.undo(basedOn: receipt.state.basis)
        #expect(undone.snapshot.content.page(id: page.id)?.canvas.objects.isEmpty == true)
        _ = try await session.redo(basedOn: undone.basis)
        try FileManager.default.moveItem(at: source, to: folder.appendingPathComponent("moved"))

        let cold = try await NotebookWorkspaceEditingSession.open(at: archive)
        let state = await cold.state()
        let object = try #require(state.snapshot.content.page(id: page.id)?.canvas.object(id: receipt.objectID))
        guard case .media(let resource) = object.content,
              case .found(let asset) = await NotebookMediaFileStore(rootURL: root).resolve(resource.reference, kind: .image)
        else { Issue.record("Missing copied image"); return }
        #expect(resource.kind == .image && resource.access == .embedded)
        #expect(resource.metadata.mediaType == type.identifier)
        #expect(resource.metadata.originalWidth == 96 && resource.metadata.originalHeight == 64)
        #expect(object.transform == transform)
        #expect(asset.data == bytes)
        let image = try #require(CGImageSourceCreateWithData(asset.data as CFData, nil))
        #expect(CGImageSourceCreateImageAtIndex(image, 0, nil) != nil)
    }

    @Test func rejectsMultiPageTIFFBeforeWritingAnyNotebookResources() async throws {
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("multiple.tiff")
        let bytes = try Self.makeImage(type: .tiff, count: 2)
        let image = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
        try #require(CGImageSourceGetCount(image) == 2)
        try bytes.write(to: source)
        let page = try NotebookPage(title: "Notes")
        let root = folder.appendingPathComponent("Media")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Test", pages: [page]), at: folder.appendingPathComponent("notebook.emathica")
        )
        let start = await session.state()
        let transform = try NotebookCanvasTransform(x: 0, y: 0, width: 100, height: 100)
        await #expect(throws: NotebookVisualFileImport.Failure.unsupportedImage) {
            try await NotebookVisualFileImport.insert(
                at: source, media: NotebookMediaFileStore(rootURL: root), session: session,
                pageID: page.id, transform: transform, zIndex: 0, basedOn: start.basis
            )
        }
        #expect(await session.state().basis == start.basis)
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test func visualAttachmentInventoryDistinguishesCorruptAndLinkedResources() async throws {
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let root = folder.appendingPathComponent("Media")
        let media = NotebookMediaFileStore(rootURL: root)
        let bytes = try Self.makeImage(type: .png)
        let asset = try await media.create(data: bytes, kind: .image)
        let blobs = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        let blob = try #require(blobs.first(where: { $0.pathExtension == "media" }))
        // Same byte count, different payload: the content manifest must reject it.
        try Data(repeating: 0, count: bytes.count).write(to: blob)
        let metadata = try NotebookMediaMetadata()
        let external = try NotebookResourceReference(provider: "external.photo", key: "example", version: nil)
        let transform = try NotebookCanvasTransform(x: 0, y: 0, width: 10, height: 10)
        let page = try NotebookPage(title: "Notes")
            .insertingCanvasObject(.init(transform: transform, zIndex: 0,
                content: .media(.init(kind: .image, reference: asset.reference, access: .embedded, metadata: metadata))))
            .insertingCanvasObject(.init(transform: transform, zIndex: 1,
                content: .media(.init(kind: .image, reference: external, access: .linked, metadata: metadata))))
        let workspace = try NotebookWorkspace(title: "Test", pages: [page])
        let values = try await NotebookVisualAttachmentInventory.inspect(workspace, through: media)
        #expect(values.count == 2)
        let first = try #require(values.first)
        guard case .unreadable(let diagnostic) = first.availability else { Issue.record("Corrupt bytes must be rejected"); return }
        #expect(diagnostic.code == "notebook_media_integrity_failure")
        #expect(values.last?.availability == .external)
    }

    private static func makeImage(type: UTType, count: Int = 1) throws -> Data {
        let image = try #require(try NotebookPDFPage(data: makePDF()).thumbnail(maximumSide: 96))
        let bytes = NSMutableData()
        let writer = try #require(CGImageDestinationCreateWithData(bytes, type.identifier as CFString, count, nil))
        for _ in 0..<count { CGImageDestinationAddImage(writer, image, nil) }
        try #require(CGImageDestinationFinalize(writer))
        return bytes as Data
    }

    private static func makePDF(pageCount: Int = 1, password: String? = nil) throws -> Data {
        let bytes = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: bytes))
        var mediaBox = CGRect(x: 0, y: 0, width: 180, height: 120)
        let options = password.map {
            [kCGPDFContextOwnerPassword: "fixture-owner", kCGPDFContextUserPassword: $0] as CFDictionary
        }
        let context = try #require(CGContext(consumer: consumer, mediaBox: &mediaBox, options))
        for index in 0..<pageCount {
            context.beginPDFPage(nil)
            context.setFillColor(red: index.isMultiple(of: 2) ? 1 : 0, green: 0,
                                 blue: index.isMultiple(of: 2) ? 0 : 1, alpha: 1)
            context.fill(CGRect(x: 15, y: 15, width: 150, height: 90))
            context.endPDFPage()
        }
        context.closePDF()
        return bytes as Data
    }

    private static func makeFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
