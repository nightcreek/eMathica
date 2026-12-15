import Foundation

/// Static approximation of unspiked GIMP generated brushes.
/// Layout: https://developer.gimp.org/core/standards/vbr/
nonisolated enum NotebookVBRBrushImport {
    enum Failure: LocalizedError, Equatable {
        case invalid, unsupported

        var errorDescription: String? {
            switch self {
            case .invalid: "VBR 笔刷参数不完整或超出范围。"
            case .unsupported: "目前只支持 VBR 1.0 或 1.5 中不带星芒的圆形、方形和菱形笔尖。"
            }
        }
    }

    private enum Shape: String { case circle, square, diamond }

    static func read(at url: URL) throws -> NotebookBrushTipSource {
        guard url.isFileURL, url.pathExtension.lowercased() == "vbr" else { throw Failure.invalid }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw Failure.invalid }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let part = try handle.read(upToCount: 4097 - bytes.count), !part.isEmpty {
            bytes.append(part)
            guard bytes.count <= 4096 else { throw Failure.invalid }
        }
        return try decode(bytes)
    }

    static func decode(_ data: Data) throws -> NotebookBrushTipSource {
        guard data.count <= 4096, let source = String(data: data, encoding: .utf8) else { throw Failure.invalid }
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .newlines)
        let lines = normalized.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count >= 3, lines[0] == "GIMP-VBR", lines[2].utf8.count <= 255 else { throw Failure.invalid }
        let v15 = lines[1] == "1.5"
        guard v15 || lines[1] == "1.0" else { throw Failure.unsupported }
        guard lines.count == (v15 ? 10 : 8) else { throw Failure.invalid }
        let shape: Shape
        if v15 {
            guard let value = Shape(rawValue: lines[3]), Int(lines[6]) == 2 else { throw Failure.unsupported }
            shape = value
        } else { shape = .circle }
        guard let spacing = Double(lines[v15 ? 4 : 3]), (1...1000).contains(spacing),
              let radius = Double(lines[v15 ? 5 : 4]), (0.5...256).contains(radius),
              let hardness = Double(lines[v15 ? 7 : 5]), (0...1).contains(hardness),
              let aspect = Double(lines[v15 ? 8 : 6]), (1...20).contains(aspect),
              let angle = Double(lines[v15 ? 9 : 7]), (0...360).contains(angle) else { throw Failure.invalid }

        let theta = angle * .pi / 180
        let c = cos(theta), s = sin(theta)
        let short = radius / aspect
        func extent(_ a: Double, _ b: Double) -> Double {
            switch shape {
            case .circle: hypot(a, b)
            case .square: abs(a) + abs(b)
            case .diamond: max(abs(a), abs(b))
            }
        }
        let width = Int(ceil(extent(c * radius, s * short) * 2)) | 1
        let height = Int(ceil(extent(s * radius, c * short) * 2)) | 1
        var mask = Data()
        mask.reserveCapacity(width * height)
        for y in 0..<height {
            for x in 0..<width {
                var coverage = 0.0
                for dy in [-0.25, 0.25] {
                    for dx in [-0.25, 0.25] {
                        let px = Double(x - width / 2) + dx
                        let py = Double(y - height / 2) + dy
                        let u = (c * px - s * py) / radius
                        let v = (s * px + c * py) / short
                        let d: Double
                        switch shape {
                        case .circle: d = hypot(u, v)
                        case .square: d = max(abs(u), abs(v))
                        case .diamond: d = abs(u) + abs(v)
                        }
                        guard d < 1 else { continue }
                        let t = hardness == 1 ? 1 : min(1, (1 - d) / (1 - hardness))
                        coverage += t * t * (3 - 2 * t)
                    }
                }
                mask.append(UInt8((coverage * 63.75).rounded()))
            }
        }
        guard mask.contains(where: { $0 > 0 }) else { throw Failure.invalid }
        return .init(name: lines[2], spacingPercent: Int(spacing.rounded()), width: width, height: height, alpha: mask)
    }
}
