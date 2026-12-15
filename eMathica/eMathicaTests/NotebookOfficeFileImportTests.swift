import DocumentModel
import Foundation
import Formula
import Notebook
import Testing
@testable import eMathica

private final class NotebookOfficeFixtureMarker: NSObject {}

struct NotebookOfficeFileImportTests {
    @Test func routesRealOfficeFixturesToEditableNotebookContent() async throws {
        try await withNotebook { session, page, target in
            let base = await session.state()
            let position = try NotebookCanvasTransform(x: 10, y: 20, width: 300, height: 250)
            let docx = try fixture("OfficeWriterSourceFixture", "docx")
            let writerBytes = try Data(contentsOf: fixture("OfficeWriterMathFixture", "odt"))
            let docxBytes = try Data(contentsOf: docx)
            let writer = try await NotebookOfficeFileImport.insert(at: docx, using: { format, source in
                #expect(format == .docx)
                #expect(source == docxBytes)
                return writerBytes
            }, into: session, pageID: page.id, transform: position, zIndex: 0, basedOn: base.basis)
            let box = try #require(writer.state.snapshot.content.page(id: page.id)?.canvas.objects.first)
            #expect(box.transform == position)
            guard case .text(let text) = box.content else { Issue.record("Expected native text"); return }
            #expect(text.paragraphs.compactMap(\.formula).count == 1)
            #expect(!box.isTextEditingLocked)
            #expect(try Data(contentsOf: docx) == docxBytes)

            let pptx = try fixture("OfficeSlidesSourceFixture", "pptx")
            let slideBytes = try Data(contentsOf: fixture("OfficeSlidesFixture", "odp"))
            let pptxBytes = try Data(contentsOf: pptx)
            let slides = try await NotebookOfficeFileImport.insert(at: pptx, using: { format, source in
                #expect(format == .pptx)
                #expect(source == pptxBytes)
                return slideBytes
            }, into: session, pageID: page.id, transform: position, zIndex: 0, basedOn: writer.state.basis)
            #expect(slides.state.snapshot.content.pages.map(\.title) == ["Original", "page1", "page2"])
            #expect(slides.pageID == slides.state.snapshot.content.pages.dropFirst().first?.id)
            #expect(try Data(contentsOf: pptx) == pptxBytes)
            let reopened = try await NotebookWorkspaceEditingSession.open(at: target)
            let restored = await reopened.state()
            let pages = restored.snapshot.content.pages
            #expect(pages.map(\.id) == slides.state.snapshot.content.pages.map(\.id))
            #expect(pages.dropFirst().elementsEqual(slides.state.snapshot.content.pages.dropFirst()))
            let restoredBox = try #require(pages.first?.canvas.object(id: box.id))
            #expect(restoredBox.transform == position)
            guard case .text(let restoredText) = restoredBox.content else { Issue.record("Expected reopened text"); return }
            #expect(restoredText.paragraphs.map(\.runs) == text.paragraphs.map(\.runs))
            #expect(restoredText.paragraphs.compactMap { $0.formula?.content } ==
                text.paragraphs.compactMap { $0.formula?.content })
        }
    }

    @Test func missingConverterAndWrongFormatsNeverChangeTheDocument() async throws {
        try await withNotebook { session, page, _ in
            let before = await session.state()
            let source = try fixture("OfficeWriterSourceFixture", "docx")
            let position = try NotebookCanvasTransform(x: 0, y: 0, width: 100, height: 100)
            await #expect(throws: NotebookOfficeFileImport.Failure.unavailable) {
                try await NotebookOfficeFileImport.insert(at: source, using: nil, into: session,
                    pageID: page.id, transform: position, zIndex: 0, basedOn: before.basis)
            }
            let odp = try Data(contentsOf: fixture("OfficeSlidesFixture", "odp"))
            for invalid in [Data("%PDF-1.7".utf8), odp] {
                await #expect(throws: NotebookOfficeFileImport.Failure.invalidOutput) {
                    try await NotebookOfficeFileImport.insert(at: source, using: { _, _ in invalid },
                        into: session, pageID: page.id, transform: position, zIndex: 0, basedOn: before.basis)
                }
            }
            #expect(await session.state().basis == before.basis)
            #expect(await session.state().snapshot.content == before.snapshot.content)
        }
    }

    private func fixture(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle(for: NotebookOfficeFixtureMarker.self).url(forResource: name, withExtension: ext))
    }

    private func withNotebook(_ body: (NotebookWorkspaceEditingSession, NotebookPage, URL) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let page = try NotebookPage(title: "Original")
        let target = root.appendingPathComponent("Notebook.emathica")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Office", pages: [page]), at: target)
        try await body(session, page, target)
    }
}
