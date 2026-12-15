import Foundation

/// Bounded reader for static GIMP brushes, version 2 only.
/// https://developer.gimp.org/core/standards/gbr/
nonisolated enum NotebookGBRBrushImport {
    typealias Brush = NotebookBrushTipSource

    enum Failure: LocalizedError, Equatable {
        case invalidFile, invalidHeader, unsupportedVersion, unsupportedChannels
        case invalidName, invalidSpacing, invalidPayload, tooLarge

        var errorDescription: String? {
            switch self {
            case .invalidFile: "请选择本地 .gbr 笔刷文件。"
            case .invalidHeader, .invalidPayload: "GBR 笔刷文件不完整，或格式不正确。"
            case .unsupportedVersion: "目前只支持 GIMP GBR 第 2 版。"
            case .unsupportedChannels: "目前只支持灰度或 RGBA 的 GBR 笔刷。"
            case .invalidName: "GBR 笔刷名称不是有效的 UTF-8。"
            case .invalidSpacing: "GBR 笔刷间距需要在 1% 到 1000% 之间。"
            case .tooLarge: "GBR 笔刷尺寸或文件大小超出限制。"
            }
        }
    }

    private static let headerBytes = 28
    private static let maximumNameBytes = 1024
    static let maximumDimension = 1024
    static let maximumPixelCount = 512 * 1024
    static let maximumFileBytes = headerBytes + maximumNameBytes + 1 + maximumPixelCount * 4

    static func read(at url: URL) throws -> Brush {
        guard url.isFileURL, url.pathExtension.lowercased() == "gbr" else { throw Failure.invalidFile }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw Failure.invalidFile }
        if let size = values.fileSize, size > maximumFileBytes { throw Failure.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let part = try handle.read(upToCount: min(64 * 1024, maximumFileBytes + 1 - bytes.count)), !part.isEmpty {
            bytes.append(part)
            guard bytes.count <= maximumFileBytes else { throw Failure.tooLarge }
        }
        return try decode(bytes)
    }

    static func decode(_ data: Data) throws -> Brush {
        guard data.count <= maximumFileBytes else { throw Failure.tooLarge }
        guard data.count >= headerBytes else { throw Failure.invalidHeader }
        return try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            func uint(_ offset: Int) -> Int {
                (0..<4).reduce(0) { ($0 << 8) | Int(bytes[offset + $1]) }
            }

            let headerSize = uint(0)
            guard uint(4) == 2 else { throw Failure.unsupportedVersion }
            guard uint(20) == 0x47494D50,
                  headerSize > headerBytes, headerSize <= data.count else { throw Failure.invalidHeader }
            guard headerSize <= headerBytes + maximumNameBytes + 1 else { throw Failure.tooLarge }
            let width = uint(8), height = uint(12), channels = uint(16), spacing = uint(24)
            guard width > 0, height > 0 else { throw Failure.invalidHeader }
            guard width <= maximumDimension, height <= maximumDimension,
                  width * height <= maximumPixelCount else { throw Failure.tooLarge }
            guard channels == 1 || channels == 4 else { throw Failure.unsupportedChannels }
            guard (1...1000).contains(spacing) else { throw Failure.invalidSpacing }
            let pixels = width * height
            guard data.count - headerSize == pixels * channels else { throw Failure.invalidPayload }
            let nameBytes = bytes[headerBytes..<(headerSize - 1)]
            guard bytes[headerSize - 1] == 0, !nameBytes.contains(0),
                  let name = String(bytes: nameBytes, encoding: .utf8) else { throw Failure.invalidName }

            // GIMP writes its native mask unchanged both for single-channel v2 and RGBA alpha.
            // https://github.com/GNOME/gimp/blob/master/app/core/gimpbrush-save.c#L61-L91
            let alpha: Data
            if channels == 1 { alpha = Data(bytes[headerSize...]) }
            else { alpha = Data(Swift.stride(from: headerSize + 3, to: bytes.count, by: 4).map { bytes[$0] }) }
            return Brush(name: name, spacingPercent: spacing, width: width, height: height, alpha: alpha)
        }
    }
}
