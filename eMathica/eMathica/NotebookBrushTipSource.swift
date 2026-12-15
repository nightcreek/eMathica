import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct NotebookBrushTipSource: Equatable, Sendable {
    let name: String
    let spacingPercent: Int
    let width: Int
    let height: Int
    /// Row-major opacity mask: 0 transparent, 255 opaque.
    let alpha: Data

    static func read(at url: URL) throws -> Self {
        switch url.pathExtension.lowercased() {
        case "gbr": try NotebookGBRBrushImport.read(at: url)
        case "vbr": try NotebookVBRBrushImport.read(at: url)
        default: try NotebookPNGBrushImport.read(at: url)
        }
    }
}

nonisolated enum NotebookPNGBrushImport {
    enum Failure: LocalizedError, Equatable {
        case invalidPNG, tooLarge, emptyTip

        var errorDescription: String? {
            switch self {
            case .invalidPNG: "请选择一张有效的静态 PNG，或 GIMP GBR/VBR 笔刷。"
            case .tooLarge: "PNG 笔尖超过 1024 像素边长、52 万像素或 4 MiB。"
            case .emptyTip: "PNG 中没有可用的笔尖。请用透明背景，或在白底上画深色图案。"
            }
        }
    }

    static let maximumBytes = 4 * 1024 * 1024

    static func read(at url: URL) throws -> NotebookBrushTipSource {
        guard url.isFileURL, url.pathExtension.lowercased() == "png" else { throw Failure.invalidPNG }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw Failure.invalidPNG }
        if let size = values.fileSize, size > maximumBytes { throw Failure.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let part = try handle.read(upToCount: min(64 * 1024, maximumBytes + 1 - bytes.count)), !part.isEmpty {
            bytes.append(part)
            guard bytes.count <= maximumBytes else { throw Failure.tooLarge }
        }
        return try decode(bytes, name: url.deletingPathExtension().lastPathComponent)
    }

    static func decode(_ data: Data, name: String) throws -> NotebookBrushTipSource {
        guard data.count <= maximumBytes else { throw Failure.tooLarge }
        let header = Array(data.prefix(24))
        guard header.count == 24, header.prefix(8).elementsEqual([137,80,78,71,13,10,26,10]),
              header[8..<16].elementsEqual([0,0,0,13,73,72,68,82]) else { throw Failure.invalidPNG }
        func uint32(_ at: Int) -> Int {
            header[at..<(at+4)].reduce(0) { ($0 << 8) | Int($1) }
        }
        let width = uint32(16), height = uint32(20)
        guard width > 0, height > 0 else { throw Failure.invalidPNG }
        guard width <= 1024, height <= 1024, width * height <= 512 * 1024 else { throw Failure.tooLarge }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, options),
              image.width == width, image.height == height,
              let context = CGContext(data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.invalidPNG }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let hasTransparency = (0..<(width * height)).contains { pixels[$0 * 4 + 3] < 255 }
        var mask = Data()
        mask.reserveCapacity(width * height)
        for i in 0..<(width * height) {
            let offset = i * 4
            if hasTransparency {
                mask.append(pixels[offset + 3])
            } else {
                let luma = (54 * Int(pixels[offset]) + 183 * Int(pixels[offset+1]) + 19 * Int(pixels[offset+2]) + 128) / 256
                mask.append(UInt8(255 - luma))
            }
        }
        guard mask.contains(where: { $0 > 0 }) else { throw Failure.emptyTip }
        return .init(name: name, spacingPercent: 20, width: width, height: height, alpha: mask)
    }
}
