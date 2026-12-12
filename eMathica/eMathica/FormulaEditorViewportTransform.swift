#if DEBUG
import AppKit
import FormulaUI

/// Host-owned projection between FormulaUI's complete layout geometry and a scrollable document view.
struct FormulaEditorViewportTransform: Equatable {
    let planBounds: LayoutRect
    let viewportSize: CGSize
    let documentSize: CGSize
    let scale: CGFloat
    let documentOrigin: CGPoint

    private static let horizontalInset: CGFloat = 32
    private static let verticalInset: CGFloat = 24

    init?(planBounds: LayoutRect, viewportSize: CGSize, scale: CGFloat) {
        guard viewportSize.width.isFinite, viewportSize.height.isFinite,
              viewportSize.width > 0, viewportSize.height > 0,
              scale.isFinite, scale > 0,
              planBounds.minX.isFinite, planBounds.minY.isFinite,
              planBounds.size.width.isFinite, planBounds.size.height.isFinite,
              planBounds.size.width >= 0, planBounds.size.height >= 0 else { return nil }

        let contentWidth = CGFloat(planBounds.size.width) * scale
        let contentHeight = CGFloat(planBounds.size.height) * scale
        guard contentWidth.isFinite, contentHeight.isFinite else { return nil }

        self.planBounds = planBounds
        self.viewportSize = viewportSize
        self.scale = scale
        let nextDocumentSize = CGSize(
            width: max(viewportSize.width, contentWidth + Self.horizontalInset * 2),
            height: max(viewportSize.height, contentHeight + Self.verticalInset * 2)
        )
        guard nextDocumentSize.width.isFinite, nextDocumentSize.height.isFinite else { return nil }
        documentSize = nextDocumentSize
        // NSView's document coordinates and FormulaUI's layout coordinates are both
        // y-up. Place the complete layout bounds inside the document without flipping
        // y so drawing, hit testing, selection, and caret geometry share one transform.
        let nextDocumentOrigin = CGPoint(
            x: (nextDocumentSize.width - contentWidth) / 2 - CGFloat(planBounds.minX) * scale,
            y: (nextDocumentSize.height - contentHeight) / 2 - CGFloat(planBounds.minY) * scale
        )
        guard nextDocumentOrigin.x.isFinite, nextDocumentOrigin.y.isFinite else { return nil }
        documentOrigin = nextDocumentOrigin
    }

    func documentPoint(from layoutPoint: LayoutPoint) -> CGPoint {
        CGPoint(
            x: documentOrigin.x + CGFloat(layoutPoint.x) * scale,
            y: documentOrigin.y + CGFloat(layoutPoint.y) * scale
        )
    }

    func layoutPoint(fromDocumentPoint point: CGPoint) -> LayoutPoint? {
        layoutPoint(fromViewportPoint: point, scrollOrigin: .zero)
    }

    func viewportPoint(from layoutPoint: LayoutPoint, scrollOrigin: CGPoint) -> CGPoint {
        let point = documentPoint(from: layoutPoint)
        return CGPoint(x: point.x - scrollOrigin.x, y: point.y - scrollOrigin.y)
    }

    func layoutPoint(fromViewportPoint point: CGPoint, scrollOrigin: CGPoint) -> LayoutPoint? {
        let documentPoint = CGPoint(x: point.x + scrollOrigin.x, y: point.y + scrollOrigin.y)
        let x = (documentPoint.x - documentOrigin.x) / scale
        let y = (documentPoint.y - documentOrigin.y) / scale
        guard x.isFinite, y.isFinite else { return nil }
        return LayoutPoint(x: Double(x), y: Double(y))
    }

    func documentRect(from rect: LayoutRect) -> CGRect {
        return CGRect(
            x: documentOrigin.x + CGFloat(rect.minX) * scale,
            y: documentOrigin.y + CGFloat(rect.minY) * scale,
            width: CGFloat(rect.size.width) * scale,
            height: CGFloat(rect.size.height) * scale
        )
    }

    func viewportRect(from rect: LayoutRect, scrollOrigin: CGPoint) -> CGRect {
        documentRect(from: rect).offsetBy(dx: -scrollOrigin.x, dy: -scrollOrigin.y)
    }

    func scrollOrigin(revealing target: CGRect, from currentOrigin: CGPoint) -> CGPoint {
        var x = currentOrigin.x
        var y = currentOrigin.y
        let visibleMaxX = currentOrigin.x + viewportSize.width
        let visibleMaxY = currentOrigin.y + viewportSize.height
        let contentBounds = documentRect(from: planBounds)
        let maximumOrigin = CGPoint(
            x: max(0, documentSize.width - viewportSize.width),
            y: max(0, documentSize.height - viewportSize.height)
        )

        if target.minX < currentOrigin.x {
            // Keep the document's leading inset when revealing a caret at the
            // beginning of the formula; scrolling to the padded caret rect would
            // otherwise move the formula itself partly outside the viewport.
            x = target.minX <= contentBounds.minX ? 0 : target.minX
        } else if target.maxX > visibleMaxX {
            x = target.maxX >= contentBounds.maxX
                ? maximumOrigin.x
                : target.maxX - viewportSize.width
        }
        if target.minY < currentOrigin.y {
            y = target.minY <= contentBounds.minY ? 0 : target.minY
        } else if target.maxY > visibleMaxY {
            y = target.maxY >= contentBounds.maxY
                ? maximumOrigin.y
                : target.maxY - viewportSize.height
        }

        return CGPoint(
            x: min(max(0, x), maximumOrigin.x),
            y: min(max(0, y), maximumOrigin.y)
        )
    }
}
#endif
