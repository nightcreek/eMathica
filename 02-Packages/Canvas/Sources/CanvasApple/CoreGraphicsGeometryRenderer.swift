#if canImport(CoreGraphics)
import CanvasCore
import CoreGraphics
import Foundation

public struct CanvasGeometryStyle {
    public let color: CGColor
    public let lineWidth: CGFloat
    public let pointRadius: CGFloat

    public init(color: CGColor, lineWidth: CGFloat = 1.5, pointRadius: CGFloat = 3) throws {
        guard lineWidth.isFinite, pointRadius.isFinite, lineWidth > 0, pointRadius > 0 else {
            throw CanvasCoreGraphicsError.invalidStyle
        }
        self.color = color
        self.lineWidth = lineWidth
        self.pointRadius = pointRadius
    }
}

/// Draws already-projected geometry display primitives without inspecting their mathematical sources.
public enum CoreGraphicsGeometryRenderer {
    public static func draw(_ geometry: CanvasProjectedGeometry, in context: CGContext, style: CanvasGeometryStyle) {
        let size = geometry.viewport.size
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.setStrokeColor(style.color)
        context.setFillColor(style.color)
        context.setLineWidth(style.lineWidth)

        for item in geometry.items {
            switch item.shape {
            case .point(let point, _), .pointMarker(let point, _):
                drawPoint(point, size: size, context: context, radius: style.pointRadius)
            case let .circle(center, radiusX, radiusY, _, _):
                let rect = CGRect(
                    x: center.x - radiusX,
                    y: center.y - radiusY,
                    width: radiusX * 2,
                    height: radiusY * 2
                )
                guard rect.origin.x.isFinite, rect.origin.y.isFinite,
                      rect.width.isFinite, rect.height.isFinite,
                      rect.width > 0, rect.height > 0 else { continue }
                context.strokeEllipse(in: rect)
            case .unavailable:
                continue
            }
        }
    }

    private static func drawPoint(_ point: CanvasPoint, size: CanvasSize, context: CGContext, radius: CGFloat) {
        guard point.x.isFinite, point.y.isFinite,
              point.x >= -radius, point.x <= size.width + radius,
              point.y >= -radius, point.y <= size.height + radius else { return }
        context.fillEllipse(in: CGRect(
            x: point.x - radius,
            y: point.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
    }
}
#endif
