import Notebook
import SwiftUI

enum NotebookCanvasInkTool: Hashable {
    case pen, eraser, lasso
}

/// The host owns the page revision and commits at most one transaction per gesture.
nonisolated enum NotebookCanvasInk {
    static func newObject(points: [CGPoint], zIndex: Int, style selectedStyle: NotebookCanvasStrokeStyle? = nil)
        throws -> NotebookCanvasObject {
        guard let first = points.first else { throw NotebookCanvasError.invalidStroke }
        let style = try selectedStyle ?? NotebookBrushPreset.pen.style()
        let width = style.width
        let minX = points.reduce(first.x) { min($0, $1.x) } - width
        let maxX = points.reduce(first.x) { max($0, $1.x) } + width
        let minY = points.reduce(first.y) { min($0, $1.y) } - width
        let maxY = points.reduce(first.y) { max($0, $1.y) } + width
        let transform = try NotebookCanvasTransform(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let samples = try points.enumerated().map { i, p in
            let local = try transform.localPoint(fromPage: NotebookCanvasPoint(x: p.x, y: p.y))
            return try NotebookStrokePoint(x: local.x, y: local.y, timestamp: Double(i))
        }
        let stroke = try NotebookStyledStroke(points: samples, style: style, order: 0)
        return NotebookCanvasObject(transform: transform, zIndex: zIndex,
                                    content: .handwriting(try NotebookHandwritingContent(strokes: [stroke])))
    }

    static func points(_ stroke: NotebookStyledStroke, in object: NotebookCanvasObject) -> [CGPoint] {
        stroke.points.compactMap {
            guard let p = try? object.transform.pagePoint(fromLocal: NotebookCanvasPoint(x: $0.x, y: $0.y)) else { return nil }
            return CGPoint(x: p.x, y: p.y)
        }
    }

    private static func pathSegments(_ points: [CGPoint]) -> [(CGPoint, CGPoint)] {
        if points.count == 1, let p = points.first { return [(p, p)] }
        return Array(zip(points, points.dropFirst()))
    }

    private static func distanceSquared(_ p: CGPoint, to a: CGPoint, _ b: CGPoint) -> CGFloat {
        let x = b.x - a.x, y = b.y - a.y
        let n = x*x + y*y
        let t = n > 0 ? min(1, max(0, ((p.x-a.x)*x + (p.y-a.y)*y) / n)) : 0
        let dx = p.x - (a.x + t*x), dy = p.y - (a.y + t*y)
        return dx*dx + dy*dy
    }

    private static func near(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, radius: CGFloat) -> Bool {
        guard max(a.x,b.x) + radius >= min(c.x,d.x), max(c.x,d.x) + radius >= min(a.x,b.x),
              max(a.y,b.y) + radius >= min(c.y,d.y), max(c.y,d.y) + radius >= min(a.y,b.y) else { return false }
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x-p.x)*(r.y-p.y) - (q.y-p.y)*(r.x-p.x)
        }
        let ac = side(a,b,c), ad = side(a,b,d), ca = side(c,d,a), cb = side(c,d,b)
        if ((ac < 0 && ad > 0) || (ac > 0 && ad < 0)),
           ((ca < 0 && cb > 0) || (ca > 0 && cb < 0)) { return true }
        let r2 = radius * radius
        return distanceSquared(a,to:c,d) <= r2 || distanceSquared(b,to:c,d) <= r2
            || distanceSquared(c,to:a,b) <= r2 || distanceSquared(d,to:a,b) <= r2
    }

    static func erasing(path: [CGPoint], from page: NotebookPage) throws -> NotebookPage? {
        let sweep = pathSegments(path)
        guard !sweep.isEmpty else { return nil }
        var result = page
        var changed = false
        for object in page.canvas.objects {
            guard case .handwriting(let ink) = object.content else { continue }
            let remaining = ink.strokes.filter { stroke in
                let radius = 12 + stroke.style.width / 2
                return !pathSegments(points(stroke, in: object)).contains { a, b in
                    sweep.contains { c, d in near(a,b,c,d,radius:radius) }
                }
            }
            if remaining.count != ink.strokes.count {
                changed = true
                if remaining.isEmpty { result = try result.removingCanvasObject(id: object.id) }
                else { result = try result.replacingCanvasObject(object.replacingHandwriting(.init(strokes: remaining))) }
            }
        }
        return changed ? result : nil
    }

    static func lasso(path: [CGPoint], objects: [NotebookCanvasObject],
                      visibleBlocks: Set<UUID> = []) -> Set<UUID> {
        guard path.count >= 3 else { return [] }
        var polygon = Path()
        polygon.addLines(path); polygon.closeSubpath()
        var selection: Set<UUID> = []
        var groups: Set<UUID> = []
        for object in objects {
            let hit: Bool
            if case .handwriting(let ink) = object.content {
                hit = ink.strokes.contains { stroke in
                    points(stroke, in: object).contains { polygon.contains($0, eoFill: true) }
                }
            } else if visibleBlocks.contains(object.id),
                      let localCenter = try? NotebookCanvasPoint(x: 0.5, y: 0.5),
                      let center = try? object.transform.pagePoint(fromLocal: localCenter) {
                hit = polygon.contains(CGPoint(x: center.x, y: center.y), eoFill: true)
            } else { hit = false }
            if hit {
                selection.insert(object.id)
                if let groupID = object.groupID { groups.insert(groupID) }
            }
        }
        for object in objects where object.groupID.map(groups.contains) == true {
            selection.insert(object.id)
        }
        return selection
    }

    static func selectionBounds(ids: Set<UUID>, objects: [NotebookCanvasObject]) -> CGRect? {
        var result: CGRect?
        for object in objects where ids.contains(object.id) {
            guard let bounds = try? object.transform.pageBounds() else { continue }
            let rect = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height)
            result = result?.union(rect) ?? rect
        }
        return result
    }

    static func clampedMove(_ delta: CGSize, inside bounds: CGRect) -> CGSize {
        guard delta.width.isFinite, delta.height.isFinite else { return .zero }
        return CGSize(width: max(delta.width, -max(0, bounds.minX)),
                      height: max(delta.height, -max(0, bounds.minY)))
    }

    static func moving(ids: Set<UUID>, by offset: CGSize, on page: NotebookPage) throws -> NotebookPage? {
        guard !ids.isEmpty, let bounds = selectionBounds(ids: ids, objects: page.canvas.objects) else { return nil }
        let delta = clampedMove(offset, inside: bounds)
        guard delta != .zero else { return nil }
        return try page.transformingCanvasObjects(ids: ids, around: NotebookCanvasPoint(x: 0, y: 0),
                                                   translation: NotebookCanvasPoint(x: delta.width, y: delta.height))
    }

}

struct NotebookLassoPreview: Equatable {
    let selection: Set<UUID>
    let offset: CGSize
}

struct NotebookCanvasInkLayer: View {
    let objects: [NotebookCanvasObject]
    let mode: NotebookCanvasInkTool?
    let enabled: Bool
    let brushStyle: NotebookCanvasStrokeStyle?
    let onStroke: ([CGPoint]) -> Void
    let onErase: ([CGPoint]) -> Void
    let visibleBlocks: Set<UUID>
    @Binding var movePreview: NotebookLassoPreview?
    let onMove: (Set<UUID>, CGSize) -> Void

    @State private var trail: [CGPoint] = []
    @State private var selected: Set<UUID> = []
    @GestureState private var dragging = false

    var body: some View {
        Canvas { context, _ in
            for object in objects.sorted(by: { $0.zIndex < $1.zIndex }) {
                guard case .handwriting(let ink) = object.content else { continue }
                for stroke in ink.strokes.sorted(by: { $0.order < $1.order }) {
                    let style = stroke.style
                    let offset = movePreview.flatMap { $0.selection.contains(object.id) ? $0.offset : nil } ?? .zero
                    let points = NotebookCanvasInk.points(stroke, in: object).map {
                        CGPoint(x: $0.x + offset.width, y: $0.y + offset.height)
                    }
                    if mode == .lasso && selected.contains(object.id) {
                        draw(points, context: context, color: .accentColor.opacity(0.4), width: style.width + 6)
                    }
                    drawStroke(points, context: context, style: style)
                }
            }
            switch mode {
            case .pen:
                if let style = brushStyle ?? (try? NotebookBrushPreset.pen.style()) { drawStroke(trail, context: context, style: style) }
            case .eraser:
                if let p = trail.last {
                    context.stroke(Path(ellipseIn: CGRect(x: p.x-12, y: p.y-12, width: 24, height: 24)),
                                   with: .color(.secondary), lineWidth: 1)
                }
            case .lasso:
                if let bounds = selectionBounds {
                    let delta = movePreview?.offset ?? .zero
                    let box = bounds.insetBy(dx: -5, dy: -5).offsetBy(dx: delta.width, dy: delta.height)
                    context.stroke(Path(roundedRect: box, cornerRadius: 5), with: .color(.accentColor),
                                   style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                }
                if trail.count > 1 {
                    var path = Path()
                    path.addLines(trail); path.closeSubpath()
                    context.fill(path, with: .color(.accentColor.opacity(0.10)), style: FillStyle(eoFill: true))
                    context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [5,4]))
                }
            case nil: break
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                if mode == .lasso, let bounds = selectionBounds,
                   bounds.insetBy(dx: -5, dy: -5).contains(value.startLocation) {
                    movePreview = NotebookLassoPreview(selection: selected,
                        offset: NotebookCanvasInk.clampedMove(value.translation, inside: bounds))
                    return
                }
                if trail.isEmpty { trail = [value.startLocation] }
                if trail.count < 2047, trail.last != value.location { trail.append(value.location) }
            }
            .onEnded { value in
                var points = trail.isEmpty ? [value.startLocation] : trail
                if points.last != value.location { points.append(value.location) }
                trail.removeAll()
                movePreview = nil
                guard enabled else { return }
                if mode == .lasso, let bounds = selectionBounds,
                   bounds.insetBy(dx: -5, dy: -5).contains(value.startLocation) {
                    if abs(value.translation.width) + abs(value.translation.height) >= 2 {
                        onMove(selected, value.translation)
                    }
                    return
                }
                switch mode {
                case .pen: onStroke(points)
                case .eraser: onErase(points)
                case .lasso: selected = NotebookCanvasInk.lasso(path: points, objects: objects, visibleBlocks: visibleBlocks)
                case nil: break
                }
            })
        .allowsHitTesting(enabled && mode != nil)
        .onChange(of: mode) { _, _ in trail.removeAll(); selected.removeAll(); movePreview = nil }
        .onChange(of: objects.map(\.id)) { _, ids in selected.formIntersection(ids) }
        .onChange(of: dragging) { _, active in if !active { trail.removeAll(); movePreview = nil } }
        .accessibilityHidden(true)
    }

    private var selectionBounds: CGRect? {
        NotebookCanvasInk.selectionBounds(ids: selected, objects: objects)
    }

    private func drawStroke(_ points: [CGPoint], context: GraphicsContext, style: NotebookCanvasStrokeStyle) {
        guard !points.isEmpty else { return }
        if let tip = style.tip, let bitmap = NotebookBrushStamp.bitmap(tip, style: style) {
            let dominant = CGFloat(max(tip.width, tip.height))
            let width = style.width * Double(tip.width) / dominant
            let height = style.width * Double(tip.height) / dominant
            let image = Image(decorative: bitmap, scale: 1)
            for point in NotebookBrushStamp.stampPoints(points, step: style.width * Double(tip.spacingPercent) / 100) {
                context.draw(image, in: CGRect(x: point.x - width / 2, y: point.y - height / 2,
                                               width: width, height: height))
            }
        } else {
            let inkColor = Color(red: style.color.red, green: style.color.green, blue: style.color.blue)
                .opacity(style.opacity * style.color.alpha)
            draw(points, context: context, color: inkColor, width: style.width)
        }
    }

    private func draw(_ points: [CGPoint], context: GraphicsContext, color: Color, width: Double) {
        guard let first = points.first else { return }
        if points.count == 1 {
            context.fill(Path(ellipseIn: CGRect(x: first.x - width/2, y: first.y - width/2,
                                               width: width, height: width)), with: .color(color))
        } else {
            var path = Path()
            path.addLines(points)
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
    }
}
