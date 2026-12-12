#if canImport(CoreGraphics)
import CanvasCore
import CoreGraphics
import CoreText
import Foundation

/// Minimal drawing style for sampled polylines and isolated samples.
public struct CanvasCurveStyle {
    public let color: CGColor
    public let lineWidth: CGFloat
    public let pointRadius: CGFloat
    public let dashPattern: [CGFloat]

    /// Creates a finite positive stroke and isolated-point size.
    public init(
        color: CGColor,
        lineWidth: CGFloat = 1,
        pointRadius: CGFloat = 1.5,
        dashPattern: [CGFloat] = []
    ) throws {
        guard lineWidth.isFinite, pointRadius.isFinite, lineWidth > 0, pointRadius > 0 else {
            throw CanvasCoreGraphicsError.invalidStyle
        }
        self.color = color
        self.lineWidth = lineWidth
        self.pointRadius = pointRadius
        self.dashPattern = dashPattern
    }
}

/// Errors raised by the minimal CoreGraphics drawing adapter.
public enum CanvasCoreGraphicsError: Error, Equatable {
    case invalidStyle
}

/// Draws only immutable Canvas paths and never reads or writes Plane state.
public enum CoreGraphicsCurveRenderer {
    /// Draws each path independently and clips pixels to the presentation viewport.
    public static func draw(_ curve: CanvasProjectedCurve, in context: CGContext, style: CanvasCurveStyle) {
        context.saveGState()
        defer { context.restoreGState() }
        let size = curve.viewport.size
        // Canvas screen coordinates use a top-left origin; CGContext commonly uses y-up user space.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.setStrokeColor(style.color)
        context.setFillColor(style.color)
        context.setLineWidth(style.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if !style.dashPattern.isEmpty {
            context.setLineDash(phase: 0, lengths: style.dashPattern)
        }

        for path in curve.paths {
            switch path {
            case .empty:
                continue
            case .isolatedPoint(let point):
                guard point.x >= 0, point.x <= size.width,
                      point.y >= 0, point.y <= size.height else { continue }
                let radius = style.pointRadius
                context.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            case .polyline(let points):
                let cgPath = CGMutablePath()
                for (start, end) in zip(points, points.dropFirst()) {
                    guard let clipped = clipSegment(from: start, to: end, width: size.width, height: size.height) else {
                        continue
                    }
                    // Start each clipped edge independently so an offscreen gap never gains
                    // a connecting line when a source polyline re-enters the viewport.
                    cgPath.move(to: CGPoint(x: clipped.start.x, y: clipped.start.y))
                    cgPath.addLine(to: CGPoint(x: clipped.end.x, y: clipped.end.y))
                }
                context.addPath(cgPath)
                context.strokePath()
            }
        }
    }

    /// Clips a finite screen-space edge before CoreGraphics sees potentially enormous values.
    /// Normalizing first keeps differences finite even when projected coordinates approach
    /// `Double.greatestFiniteMagnitude`.
    private static func clipSegment(
        from start: CanvasPoint,
        to end: CanvasPoint,
        width: Double,
        height: Double
    ) -> (start: CGPoint, end: CGPoint)? {
        let scale = max(
            max(max(abs(start.x), abs(start.y)), max(abs(end.x), abs(end.y))),
            max(max(width, height), 1)
        )
        let x0 = start.x / scale
        let y0 = start.y / scale
        let x1 = end.x / scale
        let y1 = end.y / scale
        let dx = x1 - x0
        let dy = y1 - y0
        let xMaximum = width / scale
        let yMaximum = height / scale
        var lower = 0.0
        var upper = 1.0

        func clip(_ p: Double, _ q: Double) -> Bool {
            if p == 0 { return q >= 0 }
            let ratio = q / p
            if p < 0 {
                guard ratio <= upper else { return false }
                lower = max(lower, ratio)
            } else {
                guard ratio >= lower else { return false }
                upper = min(upper, ratio)
            }
            return true
        }

        guard clip(-dx, x0), clip(dx, xMaximum - x0),
              clip(-dy, y0), clip(dy, yMaximum - y0), lower <= upper else {
            return nil
        }

        let clippedStartX = min(max((x0 + lower * dx) * scale, 0), width)
        let clippedStartY = min(max((y0 + lower * dy) * scale, 0), height)
        let clippedEndX = min(max((x0 + upper * dx) * scale, 0), width)
        let clippedEndY = min(max((y0 + upper * dy) * scale, 0), height)
        guard clippedStartX.isFinite, clippedStartY.isFinite,
              clippedEndX.isFinite, clippedEndY.isFinite else { return nil }
        return (
            CGPoint(x: clippedStartX, y: clippedStartY),
            CGPoint(x: clippedEndX, y: clippedEndY)
        )
    }
}

/// Minimal presentation styling for viewport-derived axes, grid, ticks, and labels.
public struct CanvasAxesGridStyle {
    public let axisColor: CGColor
    public let gridColor: CGColor
    public let labelColor: CGColor
    public let labelFont: CTFont
    public let showsPositiveAxisArrowheads: Bool
    public let showsAxes: Bool
    public let showsGrid: Bool
    public let showsTickLabels: Bool

    public init(
        axisColor: CGColor,
        gridColor: CGColor,
        labelColor: CGColor,
        labelFont: CTFont,
        showsPositiveAxisArrowheads: Bool = false,
        showsAxes: Bool = true,
        showsGrid: Bool = true,
        showsTickLabels: Bool = true
    ) {
        self.axisColor = axisColor
        self.gridColor = gridColor
        self.labelColor = labelColor
        self.labelFont = labelFont
        self.showsPositiveAxisArrowheads = showsPositiveAxisArrowheads
        self.showsAxes = showsAxes
        self.showsGrid = showsGrid
        self.showsTickLabels = showsTickLabels
    }
}

/// Draws pre-derived axis/grid geometry and labels; all tick math remains in CanvasCore.
public enum CoreGraphicsAxesGridRenderer {
    public static func draw(_ presentation: CanvasAxesGridPresentation, in context: CGContext, style: CanvasAxesGridStyle) {
        let size = presentation.viewport.size
        context.saveGState()
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.setLineCap(.butt)

        if style.showsGrid {
            context.setStrokeColor(style.gridColor)
            context.setLineWidth(presentation.policy.gridLineWidth)
            for line in presentation.verticalGridLines where !line.coincidesWithVisibleAxis {
                context.move(to: CGPoint(x: line.screenCoordinate, y: 0))
                context.addLine(to: CGPoint(x: line.screenCoordinate, y: size.height))
            }
            for line in presentation.horizontalGridLines where !line.coincidesWithVisibleAxis {
                context.move(to: CGPoint(x: 0, y: line.screenCoordinate))
                context.addLine(to: CGPoint(x: size.width, y: line.screenCoordinate))
            }
            context.strokePath()
        }

        if style.showsAxes {
            context.setStrokeColor(style.axisColor)
            context.setLineWidth(presentation.policy.axisLineWidth)
            if let y = presentation.xAxisScreenY {
                context.move(to: CGPoint(x: 0, y: y))
                context.addLine(to: CGPoint(x: size.width, y: y))
            }
            if let x = presentation.yAxisScreenX {
                context.move(to: CGPoint(x: x, y: 0))
                context.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.strokePath()

            context.setLineWidth(presentation.policy.axisLineWidth)
            for tick in presentation.xTicks where presentation.xAxisScreenY != nil {
                guard let y = presentation.xAxisScreenY else { continue }
                context.move(to: CGPoint(x: tick.screenCoordinate, y: y - presentation.policy.tickLength))
                context.addLine(to: CGPoint(x: tick.screenCoordinate, y: y + presentation.policy.tickLength))
            }
            for tick in presentation.yTicks where presentation.yAxisScreenX != nil {
                guard let x = presentation.yAxisScreenX else { continue }
                context.move(to: CGPoint(x: x - presentation.policy.tickLength, y: tick.screenCoordinate))
                context.addLine(to: CGPoint(x: x + presentation.policy.tickLength, y: tick.screenCoordinate))
            }
            context.strokePath()

            if style.showsPositiveAxisArrowheads {
                let length: CGFloat = 14
                let halfWidth: CGFloat = 4.5
                context.setFillColor(style.axisColor)
                if let y = presentation.xAxisScreenY, size.width > length + 8 {
                    let tip = CGPoint(x: size.width - 5, y: y)
                    context.move(to: tip)
                    context.addLine(to: CGPoint(x: tip.x - length, y: y - halfWidth))
                    context.addLine(to: CGPoint(x: tip.x - length, y: y + halfWidth))
                    context.closePath()
                    context.fillPath()
                }
                if let x = presentation.yAxisScreenX, size.height > length + 8 {
                    let tip = CGPoint(x: x, y: 5)
                    context.move(to: tip)
                    context.addLine(to: CGPoint(x: x - halfWidth, y: tip.y + length))
                    context.addLine(to: CGPoint(x: x + halfWidth, y: tip.y + length))
                    context.closePath()
                    context.fillPath()
                }
            }
        }
        context.restoreGState()

        if style.showsAxes && style.showsTickLabels {
            // CoreText uses the CGContext's y-up baseline. Positions were precomputed in top-left screen space.
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: 0, width: size.width, height: size.height))
            context.setFillColor(style.labelColor)
            for tick in presentation.xTicks + presentation.yTicks {
                guard let label = tick.label, !label.isEmpty else { continue }
                let attributed = NSAttributedString(string: label, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): style.labelFont])
                let line = CTLineCreateWithAttributedString(attributed)
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                context.textPosition = CGPoint(x: tick.labelAnchor.x - width / 2, y: size.height - tick.labelAnchor.y)
                CTLineDraw(line, context)
            }
            context.restoreGState()
        }
    }
}
#endif
