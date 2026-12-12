#if canImport(CoreText) && canImport(CoreGraphics)
import CoreGraphics
import CoreText
import FormulaUI

/// Plain drawing colors; geometry remains entirely Plan-owned.
public struct FormulaRenderStyle {
    public var glyphColor: CGColor
    public var ruleColor: CGColor
    public var selectionColor: CGColor
    public var caretColor: CGColor

    public init(
        glyphColor: CGColor = CGColor(gray: 0.05, alpha: 1),
        ruleColor: CGColor = CGColor(gray: 0.05, alpha: 1),
        selectionColor: CGColor = CGColor(red: 0.20, green: 0.48, blue: 0.92, alpha: 0.24),
        caretColor: CGColor = CGColor(gray: 0.05, alpha: 1)
    ) {
        self.glyphColor = glyphColor
        self.ruleColor = ruleColor
        self.selectionColor = selectionColor
        self.caretColor = caretColor
    }
}
public enum CoreGraphicsFormulaRendererError: Error, Equatable {
    case layoutBasisMismatch
    case missingFontResource
    case invalidGlyphIdentifier
    case unsupportedRadical
}

/// Draws immutable LayoutPlan facts without text shaping or font substitution.
public struct CoreGraphicsFormulaRenderer {
    public init() {}

    public func draw(
        plan: LayoutPlan,
        resources: CoreTextFontResourceLease,
        in context: CGContext,
        style: FormulaRenderStyle = FormulaRenderStyle(),
        selectionRects: [LayoutRect] = [],
        caretRect: LayoutRect? = nil
    ) throws {
        guard resources.layoutBasis == plan.layoutBasis else {
            throw CoreGraphicsFormulaRendererError.layoutBasisMismatch
        }
        try validate(plan: plan, resources: resources)

        let height = plan.bounds.maxY
        for rect in selectionRects {
            context.setFillColor(style.selectionColor)
            context.fill(cgRect(rect, canvasHeight: height))
        }

        for fragment in plan.fragments {
            if fragment.kind == .fractionRule {
                context.setFillColor(style.ruleColor)
                context.fill(cgRect(fragment.bounds, canvasHeight: height))
                continue
            }
            if fragment.kind == .incomplete || fragment.kind == .emptyBranchPlaceholder {
                guard fragment.bounds.size.width > 0, fragment.bounds.size.height > 0 else { continue }
                let rect = cgRect(fragment.bounds, canvasHeight: height).insetBy(dx: 0.5, dy: 0.5)
                guard rect.width > 0, rect.height > 0 else { continue }
                context.saveGState()
                context.setStrokeColor(style.ruleColor.copy(alpha: 0.35) ?? style.ruleColor)
                context.setLineWidth(1)
                context.setLineDash(phase: 0, lengths: [4, 3])
                context.stroke(rect)
                context.restoreGState()
                continue
            }
            if let assembly = fragment.radicalAssembly {
                for piece in assembly.pieces {
                    let origin = LayoutPoint(
                        x: fragment.glyphOrigin.x + piece.origin.x * fragment.scale,
                        y: fragment.glyphOrigin.y + piece.origin.y * fragment.scale
                    )
                    draw(piece.shapedRun, origin: origin, scale: fragment.scale,
                         resources: resources, context: context, canvasHeight: height, color: style.glyphColor)
                }
                let vinculum = LayoutRect(
                    x: fragment.glyphOrigin.x + assembly.vinculumBounds.minX * fragment.scale,
                    y: fragment.glyphOrigin.y + assembly.vinculumBounds.minY * fragment.scale,
                    width: assembly.vinculumBounds.size.width * fragment.scale,
                    height: assembly.vinculumBounds.size.height * fragment.scale
                )
                context.setFillColor(style.ruleColor)
                context.fill(cgRect(vinculum, canvasHeight: height))
                continue
            }
            if let shapedRun = fragment.shapedRun {
                draw(shapedRun, origin: fragment.glyphOrigin, scale: fragment.scale,
                     resources: resources, context: context, canvasHeight: height, color: style.glyphColor)
            }
        }

        if let caretRect {
            context.setFillColor(style.caretColor)
            let caret = LayoutRect(x: caretRect.minX, y: caretRect.minY,
                                   width: max(1, caretRect.size.width), height: caretRect.size.height)
            context.fill(cgRect(caret, canvasHeight: height))
        }
    }

    private func validate(plan: LayoutPlan, resources: CoreTextFontResourceLease) throws {
        for fragment in plan.fragments {
            if let assembly = fragment.radicalAssembly {
                guard !assembly.pieces.isEmpty else {
                    throw CoreGraphicsFormulaRendererError.unsupportedRadical
                }
            }
            if let run = fragment.shapedRun { try validate(run, resources: resources) }
            for piece in fragment.radicalAssembly?.pieces ?? [] {
                try validate(piece.shapedRun, resources: resources)
            }
        }
    }

    private func validate(_ run: ResolvedShapedRun, resources: CoreTextFontResourceLease) throws {
        for fontRun in run.fontRuns {
            guard let font = resources.font(for: fontRun.font) else {
                throw CoreGraphicsFormulaRendererError.missingFontResource
            }
            let glyphCount = UInt64(CTFontGetGlyphCount(font))
            guard fontRun.glyphs.allSatisfy({ UInt64($0.identifier) < glyphCount }) else {
                throw CoreGraphicsFormulaRendererError.invalidGlyphIdentifier
            }
        }
    }

    private func draw(
        _ run: ResolvedShapedRun,
        origin: LayoutPoint,
        scale: Double,
        resources: CoreTextFontResourceLease,
        context: CGContext,
        canvasHeight: Double,
        color: CGColor
    ) {
        for fontRun in run.fontRuns {
            guard let font = resources.font(for: fontRun.font) else { continue }
            let glyphs = fontRun.glyphs.map { CGGlyph($0.identifier) }
            let positions = fontRun.glyphs.map { glyph in
                CGPoint(x: glyph.position.x, y: -glyph.position.y)
            }
            guard !glyphs.isEmpty else { continue }
            context.saveGState()
            context.translateBy(x: origin.x, y: canvasHeight - origin.y)
            context.scaleBy(x: scale, y: scale)
            context.setFillColor(color)
            glyphs.withUnsafeBufferPointer { glyphBuffer in
                positions.withUnsafeBufferPointer { positionBuffer in
                    if let glyphPointer = glyphBuffer.baseAddress, let positionPointer = positionBuffer.baseAddress {
                        CTFontDrawGlyphs(font, glyphPointer, positionPointer, glyphs.count, context)
                    }
                }
            }
            context.restoreGState()
        }
    }

    private func cgRect(_ rect: LayoutRect, canvasHeight: Double) -> CGRect {
        CGRect(x: rect.minX, y: canvasHeight - rect.maxY, width: rect.size.width, height: rect.size.height)
    }
}
#endif
