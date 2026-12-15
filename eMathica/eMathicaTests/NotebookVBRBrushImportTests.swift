import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookVBRBrushImportTests {
    @Test func circleAndRotatedOvalKeepAspectAndHardness() throws {
        let round = try brush("GIMP-VBR\n1.0\n圆\n25.0\n12.0\n0.20\n1.0\n0\n")
        #expect(round.width == round.height && round.spacingPercent == 25)
        #expect(round.alpha.contains(0) && round.alpha.contains(255) && round.alpha.contains { $0 > 0 && $0 < 255 })
        let angled = try brush("GIMP-VBR\r\n1.0\r\n椭圆\r\n25\r\n12\r\n0.8\r\n3\r\n90\r\n")
        #expect(angled.height > angled.width * 2)
    }

    @Test func shapeAndBorderDifferAndSpikesAreRejected() throws {
        let square = try brush("GIMP-VBR\n1.5\n方\nsquare\n40\n12\n2\n1\n1\n0\n")
        let diamond = try brush("GIMP-VBR\n1.5\n菱形\ndiamond\n40\n12\n2\n1\n1\n0\n")
        #expect(square.width == diamond.width && square.height == diamond.height)
        #expect(square.alpha.reduce(0) { $0 + Int($1) } > diamond.alpha.reduce(0) { $0 + Int($1) })
        #expect(throws: NotebookVBRBrushImport.Failure.unsupported) {
            try brush("GIMP-VBR\n1.5\nStar\ndiamond\n40\n12\n5\n1\n1\n0\n")
        }
        #expect(throws: NotebookVBRBrushImport.Failure.invalid) {
            try brush("GIMP-VBR\n1.0\nBad\n25\nInfinity\n1\n1\n0\n")
        }
        #expect(throws: NotebookVBRBrushImport.Failure.invalid) {
            try NotebookVBRBrushImport.decode(Data(repeating: 88, count: 4097))
        }
    }

    @Test func localVBRRoutesToReusableTip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("软方笔.VBR")
        try Data("GIMP-VBR\n1.5\n软方笔\nsquare\n20\n6\n2\n0.6\n1\n23\n".utf8).write(to: url)
        let decoded = try NotebookBrushTipSource.read(at: url)
        let style = try NotebookBrushStamp.style(for: decoded)
        #expect(decoded.name == "软方笔")
        #expect(style.tip?.alpha == decoded.alpha && style.tip?.spacingPercent == 20)
    }

    private func brush(_ source: String) throws -> NotebookBrushTipSource {
        try NotebookVBRBrushImport.decode(Data(source.utf8))
    }
}
