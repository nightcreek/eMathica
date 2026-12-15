import Foundation
import Testing
@testable import eMathica

struct NotebookGBRBrushImportTests {
    @Test func grayscaleBytesAreOpacityAndMetadataIsBigEndianUTF8() throws {
        let gbr = fixture(name: Array("铅笔".utf8), spacing: 300, pixels: [0, 64, 255])
        let brush = try NotebookGBRBrushImport.decode(gbr)
        #expect(brush.name == "铅笔")
        #expect(brush.spacingPercent == 300)
        #expect(brush.width == 3 && brush.height == 1)
        #expect(brush.alpha == Data([0, 64, 255]))
    }

    @Test func rgbaUsesAlphaNotBrightness() throws {
        let gbr = fixture(channels: 4, pixels: [255, 255, 255, 255, 0, 0, 0, 0, 88, 20, 140, 128])
        #expect(try NotebookGBRBrushImport.decode(gbr).alpha == Data([255, 0, 128]))
    }

    @Test func rejectsUnsupportedAndMalformedFiles() throws {
        typealias Failure = NotebookGBRBrushImport.Failure
        #expect(throws: Failure.unsupportedVersion) { try NotebookGBRBrushImport.decode(fixture(version: 3)) }
        #expect(throws: Failure.invalidHeader) { try NotebookGBRBrushImport.decode(fixture(magic: 0)) }
        #expect(throws: Failure.unsupportedChannels) { try NotebookGBRBrushImport.decode(fixture(channels: 2)) }
        #expect(throws: Failure.invalidSpacing) { try NotebookGBRBrushImport.decode(fixture(spacing: 0)) }
        #expect(throws: Failure.invalidName) { try NotebookGBRBrushImport.decode(fixture(name: [0xFF])) }
        #expect(throws: Failure.invalidPayload) { try NotebookGBRBrushImport.decode(fixture(pixels: [0, 1])) }
        #expect(throws: Failure.invalidPayload) { try NotebookGBRBrushImport.decode(fixture(pixels: [0, 1, 2, 3])) }
        #expect(throws: Failure.tooLarge) { try NotebookGBRBrushImport.decode(fixture(width: UInt32.max)) }
        #expect(throws: Failure.tooLarge) { try NotebookGBRBrushImport.decode(fixture(width: 1024, height: 513)) }
    }

    private func fixture(version: UInt32 = 2, width: UInt32 = 3, height: UInt32 = 1, channels: UInt32 = 1,
                         magic: UInt32 = 0x47494D50, name: [UInt8] = [65], spacing: UInt32 = 25,
                         pixels: [UInt8] = [0, 1, 2]) -> Data {
        var bytes = Data()
        for value in [UInt32(29 + name.count), version, width, height, channels, magic, spacing] {
            var big = value.bigEndian
            withUnsafeBytes(of: &big) { bytes.append(contentsOf: $0) }
        }
        bytes.append(contentsOf: name)
        bytes.append(0)
        bytes.append(contentsOf: pixels)
        return bytes
    }
}
