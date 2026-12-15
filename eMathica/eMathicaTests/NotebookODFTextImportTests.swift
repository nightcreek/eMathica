import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookODFTextImportTests {
    @Test func namespacesAndParagraphOrderAreIndependentOfPrefix() throws {
        let content = try NotebookODFTextImport.parse(Self.fixture(
            "<t:p>  第一段 <t:span>&amp; math</t:span><t:s/>x  </t:p><t:p/><t:p>001</t:p>"))
        #expect(content.paragraphs.map { $0.runs.map(\.text).joined() } == ["第一段 & math x", "", "001"])
    }

    @Test func explicitlyAuthoredWhitespacePreservesCountsAndRejectsExpansionBeyondBudget() throws {
        let content = try NotebookODFTextImport.parse(Self.fixture(
            #"<t:p><t:s t:c="2"/>A<t:span><t:s t:c="3"/><t:tab/>B</t:span><t:line-break/>C<t:s t:c="2"/></t:p>"#))
        #expect(content.paragraphs.first?.runs.map(\.text).joined() == "  A   \tB\nC  ")
        for bad in [#"<t:s t:c="0"/>"#, #"<t:s t:c="-1"/>"#, #"<t:tab t:tab-ref="1"/>"#,
                    "<t:line-break>hidden</t:line-break>"] {
            #expect(throws: NotebookODFTextImport.Failure.unsupportedStructure) {
                try NotebookODFTextImport.parse(Self.fixture("<t:p>A" + bad + "</t:p>"))
            }
        }
        let repeated = String(repeating: #"<t:s t:c="4096"/>"#, count: 17)
        #expect(throws: NotebookODFTextImport.Failure.tooLarge) {
            try NotebookODFTextImport.parse(Self.fixture("<t:p>" + repeated + "</t:p>"))
        }
    }

    @Test func rejectsNonTextBodiesAndDoesNotSilentlyDiscardContent() throws {
        for unsupported in ["<t:p>before</t:p><t:list/>", "<t:p>before <t:span t:style-name=\"Emphasis\">x</t:span></t:p>",
                            "<t:p><![CDATA[hidden]]></t:p>", "<t:p>before<o:annotation/></t:p>"] {
            #expect(throws: NotebookODFTextImport.Failure.unsupportedStructure) {
                try NotebookODFTextImport.parse(Self.fixture(unsupported))
            }
        }
        #expect(throws: NotebookODFTextImport.Failure.invalidXML) {
            try NotebookODFTextImport.parse(Data("<!DOCTYPE x><x/>".utf8))
        }
        #expect(throws: NotebookODFTextImport.Failure.tooLarge) {
            try NotebookODFTextImport.parse(Data(repeating: 0, count: NotebookODFTextImport.maximumXMLBytes + 1))
        }
    }

    @Test func insertsAndReopensAsEditableTextAndRejectsInvalidInputAtomically() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Office sample.emathica")
        let page = try NotebookPage(title: "正文")
        let session = try await NotebookWorkspaceEditingSession.create(NotebookWorkspace(title: "Test", pages: [page]), at: file)
        let initial = await session.state()
        let frame = try NotebookCanvasTransform(x: 16, y: 30, width: 320, height: 150)
        await #expect(throws: NotebookODFTextImport.Failure.unsupportedStructure) {
            try await NotebookODFTextImport.insert(Self.fixture("<t:p>first</t:p><t:list/>"), into: session,
                pageID: page.id, transform: frame, zIndex: 1, basedOn: initial.basis)
        }
        #expect(await session.state().basis == initial.basis)
        let inserted = try await NotebookODFTextImport.insert(Self.libreOfficeWriterBody,
            into: session, pageID: page.id, transform: frame, zIndex: 1, basedOn: initial.basis)
        let object = try #require(inserted.snapshot.content.page(id: page.id)?.canvas.objects.first)
        #expect(NotebookPreviewPlacement.text(in: object) == "Notebook正文甲 001\n \nNotebook正文乙")
        let edit = try NotebookPreviewPlacement.editingText([object.id: "002\n修订"], on: page.id, in: inserted.snapshot.content)
        let saved = try await session.commit(edit, basedOn: inserted.basis)
        let undo = try await session.undo(basedOn: saved.basis)
        let reverted = try #require(undo.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        #expect(NotebookPreviewPlacement.text(in: reverted) == "Notebook正文甲 001\n \nNotebook正文乙")
        _ = try await session.redo(basedOn: undo.basis)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: file)
        let reopenedState = await reopened.state()
        let restored = try #require(reopenedState.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        #expect(NotebookPreviewPlacement.text(in: restored) == "002\n修订")
    }

    @Test func realWriterMetadataIsNotABypassForUnsupportedObjects() throws {
        let original = try #require(String(data: Self.libreOfficeWriterBody, encoding: .utf8))
        for xml in [
            original.replacingOccurrences(of: "<office:scripts/>", with: "<office:scripts><office:script/></office:scripts>"),
            original.replacingOccurrences(of: "<office:automatic-styles/>", with: "<office:automatic-styles><style:style/></office:automatic-styles>"),
            original.replacingOccurrences(of: "text:style-name=\"Standard\"", with: "text:style-name=\"Heading\"")
        ] {
            #expect(xml != original)
            #expect(throws: NotebookODFTextImport.Failure.unsupportedStructure) {
                try NotebookODFTextImport.parse(Data(xml.utf8))
            }
        }
    }

    // Exact extracted Writer ODT content.xml from our synthetic DOCX conversion fixture.
    private static let libreOfficeWriterBody = Data(#"""
    <?xml version="1.0" encoding="UTF-8"?>
    <office:document-content xmlns:css3t="http://www.w3.org/TR/css3-text/" xmlns:grddl="http://www.w3.org/2003/g/data-view#" xmlns:xhtml="http://www.w3.org/1999/xhtml" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xforms="http://www.w3.org/2002/xforms" xmlns:dom="http://www.w3.org/2001/xml-events" xmlns:script="urn:oasis:names:tc:opendocument:xmlns:script:1.0" xmlns:form="urn:oasis:names:tc:opendocument:xmlns:form:1.0" xmlns:math="http://www.w3.org/1998/Math/MathML" xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:ooo="http://openoffice.org/2004/office" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" xmlns:ooow="http://openoffice.org/2004/writer" xmlns:xlink="http://www.w3.org/1999/xlink" xmlns:drawooo="http://openoffice.org/2010/draw" xmlns:oooc="http://openoffice.org/2004/calc" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:calcext="urn:org:documentfoundation:names:experimental:calc:xmlns:calcext:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:of="urn:oasis:names:tc:opendocument:xmlns:of:1.2" xmlns:tableooo="http://openoffice.org/2009/table" xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" xmlns:dr3d="urn:oasis:names:tc:opendocument:xmlns:dr3d:1.0" xmlns:rpt="http://openoffice.org/2005/report" xmlns:formx="urn:openoffice:names:experimental:ooxml-odf-interop:xmlns:form:1.0" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" xmlns:chart="urn:oasis:names:tc:opendocument:xmlns:chart:1.0" xmlns:officeooo="http://openoffice.org/2009/office" xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0" xmlns:loext="urn:org:documentfoundation:names:experimental:office:xmlns:loext:1.0" xmlns:number="urn:oasis:names:tc:opendocument:xmlns:datastyle:1.0" xmlns:field="urn:openoffice:names:experimental:ooo-ms-interop:xmlns:field:1.0" office:version="1.4"><office:scripts/><office:font-face-decls><style:font-face style:name="Calibri" svg:font-family="Calibri" style:font-family-generic="roman" style:font-pitch="variable"/><style:font-face style:name="Cambria" svg:font-family="Cambria" style:font-family-generic="roman" style:font-pitch="variable" style:font-charset="x-symbol"/><style:font-face style:name="Cambria1" svg:font-family="Cambria" style:font-family-generic="roman" style:font-pitch="variable"/><style:font-face style:name="Courier" svg:font-family="Courier" style:font-family-generic="roman" style:font-pitch="variable"/><style:font-face style:name="F" svg:font-family="" style:font-family-generic="system" style:font-pitch="variable"/><style:font-face style:name="Liberation Sans" svg:font-family="&apos;Liberation Sans&apos;" style:font-family-generic="swiss" style:font-pitch="variable"/><style:font-face style:name="Noto Sans" svg:font-family="&apos;Noto Sans&apos;" style:font-family-generic="swiss"/><style:font-face style:name="Noto Sans CJK SC" svg:font-family="&apos;Noto Sans CJK SC&apos;" style:font-family-generic="system" style:font-pitch="variable"/><style:font-face style:name="Noto Sans1" svg:font-family="&apos;Noto Sans&apos;" style:font-family-generic="system" style:font-pitch="variable"/><style:font-face style:name="ＭＳ ゴシック" svg:font-family="&apos;ＭＳ ゴシック&apos;" style:font-family-generic="system" style:font-pitch="variable"/><style:font-face style:name="ＭＳ 明朝" svg:font-family="&apos;ＭＳ 明朝&apos;" style:font-family-generic="system" style:font-pitch="variable"/></office:font-face-decls><office:automatic-styles/><office:body><office:text><text:sequence-decls><text:sequence-decl text:display-outline-level="0" text:name="Illustration"/><text:sequence-decl text:display-outline-level="0" text:name="Table"/><text:sequence-decl text:display-outline-level="0" text:name="Text"/><text:sequence-decl text:display-outline-level="0" text:name="Drawing"/><text:sequence-decl text:display-outline-level="0" text:name="Figure"/></text:sequence-decls><text:p text:style-name="Standard">Notebook正文甲 001</text:p><text:p text:style-name="Standard"><text:s/></text:p><text:p text:style-name="Standard">Notebook正文乙</text:p></office:text></office:body></office:document-content>
    """#.utf8)

    private static func fixture(_ body: String) -> Data {
        Data("""
        <o:document-content xmlns:o="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
                            xmlns:t="urn:oasis:names:tc:opendocument:xmlns:text:1.0" o:version="1.3">
          <o:body><o:text>\(body)</o:text></o:body>
        </o:document-content>
        """.utf8)
    }
}
