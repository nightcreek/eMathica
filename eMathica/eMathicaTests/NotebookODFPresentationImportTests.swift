import Foundation
import Notebook
import Testing
@testable import eMathica

private final class OfficeSlidesFixtureMarker: NSObject {}

struct NotebookODFPresentationImportTests {
    @Test func realLibreOfficeSlidesStayOrderedAndEditable() throws {
        let pages = try NotebookODFPresentationImport.parse(fixture())
        #expect(pages.map(\.title) == ["page1", "page2"])
        #expect(pages.map { $0.canvas.objects.count } == [1, 2])
        for (i, page) in pages.enumerated() {
            let object = try #require(page.canvas.objects.first)
            guard case .text(let native) = object.content else { Issue.record("Expected native text"); return }
            #expect(native.paragraphs.flatMap(\.runs).map(\.text) == ["独立页面\(i + 1) 001"])
            #expect(!object.isTextEditingLocked)
            let edited = try object.replacingText(.init(paragraphs: [.init(runs: [.init(text: "new")])]))
            #expect(edited.id == object.id)
        }
        let rect = try #require(pages.last?.canvas.objects.last)
        guard case .shape(let shape) = rect.content else { Issue.record("Expected a native shape"); return }
        #expect(shape.kind == .rectangle)
        #expect(abs(rect.transform.x - 216) < 0.01)
        #expect(abs(rect.transform.y - 288) < 0.01)
        #expect(rect.zIndex == 1)
    }

    @Test func rejectsAuthoredNotesUnknownShapesAndInvalidDimensions() throws {
        let xml = try #require(String(data: fixture(), encoding: .utf8))
        for changed in [
            xml.replacingOccurrences(of: "<draw:text-box/>", with: "<draw:text-box><text:p>not empty</text:p></draw:text-box>"),
            xml.replacingOccurrences(of: "draw:type=\"ooxml-rect\"", with: "draw:type=\"ellipse\""),
            xml.replacingOccurrences(of: "draw:formula=\"logwidth/2\"", with: "draw:formula=\"1\"")
        ] {
            #expect(changed != xml)
            #expect(throws: NotebookODFPresentationImport.Failure.unsupportedStructure) {
                try NotebookODFPresentationImport.parse(Data(changed.utf8))
            }
        }
        let invalid = xml.replacingOccurrences(of: "svg:x=\"7.62cm\"", with: "svg:x=\"nanpt\"")
        #expect(invalid != xml)
        #expect(throws: NotebookODFPresentationImport.Failure.invalidGeometry) {
            try NotebookODFPresentationImport.parse(Data(invalid.utf8))
        }
    }

    private func fixture() throws -> Data {
        let url = try #require(Bundle(for: OfficeSlidesFixtureMarker.self)
            .url(forResource: "OfficeSlidesFixture", withExtension: "xml"))
        return try Data(contentsOf: url)
    }
}
