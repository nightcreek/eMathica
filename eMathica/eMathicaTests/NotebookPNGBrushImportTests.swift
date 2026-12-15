import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookPNGBrushImportTests {
    @Test func transparentPNGUsesAlphaInsteadOfRGB() throws {
        let data = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAAD0lEQVR4nGP4z8DAAMQNAAx9An9bIXjXAAAAAElFTkSuQmCC"))
        let brush = try NotebookPNGBrushImport.decode(data, name: "Transparent")
        #expect(brush.name == "Transparent" && brush.width == 2 && brush.height == 1)
        #expect(brush.alpha == Data([0, 128]))
        let style = try NotebookBrushStamp.style(for: brush)
        #expect(style.tip?.alpha == Data([0, 128]))
    }

    @Test func opaquePNGUsesDarkOnWhiteAndAcceptsLocalFile() throws {
        let data = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGNgYGD4//8/AAYBAv4CsjmuAAAAAElFTkSuQmCC"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("细笔.PNG")
        try data.write(to: url)
        let brush = try NotebookBrushTipSource.read(at: url)
        #expect(brush.name == "细笔")
        #expect(brush.alpha == Data([255, 0]))
    }

    @Test func rejectsEmptyWrongAndOversizedPNGBeforeCreatingATip() throws {
        let empty = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAAEElEQVR4nGNgAIL///8zAAAJAAL+OmWsswAAAABJRU5ErkJggg=="))
        #expect(throws: NotebookPNGBrushImport.Failure.emptyTip) {
            try NotebookPNGBrushImport.decode(empty, name: "Blank")
        }
        #expect(throws: NotebookPNGBrushImport.Failure.invalidPNG) {
            try NotebookPNGBrushImport.decode(Data([1, 2, 3]), name: "Wrong")
        }
        var header = Data(empty.prefix(24))
        header.replaceSubrange(16..<20, with: [0, 0, 4, 1])
        #expect(throws: NotebookPNGBrushImport.Failure.tooLarge) {
            try NotebookPNGBrushImport.decode(header, name: "Oversize")
        }
    }
}
