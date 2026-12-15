import Notebook
import SwiftUI

nonisolated enum NotebookBrushPreset: String, CaseIterable {
    case pen, pencil, highlighter

    var title: String {
        switch self {
        case .pen: "钢笔"
        case .pencil: "铅笔"
        case .highlighter: "荧光笔"
        }
    }

    var icon: String {
        switch self {
        case .pen: "pencil.tip"
        case .pencil: "pencil"
        case .highlighter: "highlighter"
        }
    }

    func style() throws -> NotebookCanvasStrokeStyle {
        switch self {
        case .pen:
            try .init(color: NotebookCanvasColor(red: 0.42, green: 0.39, blue: 0.92), width: 3)
        case .pencil:
            try .init(color: NotebookCanvasColor(red: 0.48, green: 0.47, blue: 0.52), width: 1.8, opacity: 0.76)
        case .highlighter:
            try .init(color: NotebookCanvasColor(red: 0.99, green: 0.75, blue: 0.13), width: 15,
                      opacity: 0.4, brush: .highlighter)
        }
    }
}

nonisolated enum NotebookBrushAdjustment {
    static let widthRange = 1.0...96.0
    static let opacityRange = 0.05...1.0

    static func style(_ original: NotebookCanvasStrokeStyle, width: Double? = nil,
                      opacity: Double? = nil, color: NotebookCanvasColor? = nil) throws -> NotebookCanvasStrokeStyle {
        let newWidth = width ?? original.width
        let newOpacity = opacity ?? original.opacity
        guard (width == nil || widthRange.contains(newWidth)),
              (opacity == nil || opacityRange.contains(newOpacity)) else { throw NotebookCanvasError.invalidStyle }
        return try .init(color: color ?? original.color, width: newWidth, opacity: newOpacity,
                         brush: original.brush, tip: original.tip)
    }
}

nonisolated enum NotebookBrushStamp {
    static func style(for brush: NotebookBrushTipSource) throws -> NotebookCanvasStrokeStyle {
        guard brush.width > 0, brush.height > 0,
              brush.width <= NotebookGBRBrushImport.maximumDimension,
              brush.height <= NotebookGBRBrushImport.maximumDimension,
              brush.alpha.count == brush.width * brush.height else { throw NotebookCanvasError.invalidStyle }
        let scale = min(1, 128.0 / Double(max(brush.width, brush.height)))
        let width = max(1, Int((Double(brush.width) * scale).rounded()))
        let height = max(1, Int((Double(brush.height) * scale).rounded()))
        var alpha = Data()
        alpha.reserveCapacity(width * height)
        for y in 0..<height {
            let a = y * brush.height / height
            let b = (y + 1) * brush.height / height
            for x in 0..<width {
                let c = x * brush.width / width
                let d = (x + 1) * brush.width / width
                var sum = 0
                for srcY in a..<b {
                    for srcX in c..<d { sum += Int(brush.alpha[srcY * brush.width + srcX]) }
                }
                alpha.append(UInt8(sum / ((b-a) * (d-c))))
            }
        }
        let tip = try NotebookBrushTip(width: width, height: height, spacingPercent: brush.spacingPercent, alpha: alpha)
        return try .init(color: NotebookCanvasColor(red: 0.42, green: 0.39, blue: 0.92),
                         width: min(64, max(2, Double(max(brush.width, brush.height)))), tip: tip)
    }

    static func bitmap(_ tip: NotebookBrushTip, style: NotebookCanvasStrokeStyle) -> CGImage? {
        var pixels = Data()
        pixels.reserveCapacity(tip.alpha.count * 4)
        for mask in tip.alpha {
            let alpha = Double(mask) * style.color.alpha * style.opacity
            pixels.append(UInt8((style.color.red * alpha).rounded()))
            pixels.append(UInt8((style.color.green * alpha).rounded()))
            pixels.append(UInt8((style.color.blue * alpha).rounded()))
            pixels.append(UInt8(alpha.rounded()))
        }
        guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(width: tip.width, height: tip.height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: tip.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    static func stampPoints(_ points: [CGPoint], step requestedStep: CGFloat) -> [CGPoint] {
        guard let first = points.first else { return [] }
        let segments = zip(points, points.dropFirst()).map { a, b in
            (a: a, b: b, length: hypot(b.x - a.x, b.y - a.y))
        }
        let distance = segments.reduce(0) { $0 + $1.length }
        guard distance.isFinite, requestedStep.isFinite else { return [] }
        let step = max(0.75, requestedStep, distance / 2047)
        var untilStamp = step
        var result = [first]
        for (a, b, length) in segments where length > 0 {
            var offset = untilStamp
            while offset <= length && result.count < 2048 {
                let fraction = offset / length
                result.append(CGPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction))
                offset += step
            }
            untilStamp = offset - length
        }
        return result
    }
}
