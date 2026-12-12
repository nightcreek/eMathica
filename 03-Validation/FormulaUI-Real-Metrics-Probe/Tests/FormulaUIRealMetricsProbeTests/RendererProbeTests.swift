import CoreGraphics
import CoreText
import Foundation
import Formula
@testable import FormulaUI
import Testing

@Suite("FormulaUI first renderer probe", .serialized)
struct FormulaUIFirstRendererProbeTests {
    private let font = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, 20, nil)
    private let request = LayoutRequest(availableWidth: 100_000)

    @Test func planGlyphFactsDriveOffscreenDrawingAndGeometry() throws {
        let fixtures: [(String, [FormulaNode])] = [
            ("x + 123", [.symbol("x"), .operation("+"), .number("123")]),
            ("sin x", [.symbol("sin"), .symbol("x")]),
            ("Greek relation", [.symbol("α"), .operation("≤"), .symbol("β")]),
            ("explicit group", [.group(delimiter: .parentheses, content: [.symbol("x"), .operation("+") , .number("1")])]),
            ("fraction", [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])]),
            ("superscript", [.superscript(base: [.symbol("x")], script: [.number("2")])]),
            ("subscript", [.subscripted(base: [.symbol("x")], script: [.number("i")])]),
            ("nested fraction/root/script", [.fraction(
                numerator: [.squareRoot(radicand: [.symbol("x")])],
                denominator: [.superscript(base: [.symbol("a")], script: [.number("2")])]
            )]),
            ("empty slot", [.slot(role: .generic, content: [])]),
            ("incomplete", [.incomplete]),
            ("number interior", [.number("123456")]),
            ("combining number", [.number("a\u{301}")]),
        ]
        let metrics = CoreTextLayoutMetrics(font: font)
        let renderer = FormulaPlanRenderer()
        let context = try makeBitmapContext(width: 1024, height: 256)

        for (name, nodes) in fixtures {
            let formula = try Formula(content: nodes)
            metrics.resetCounters()
            let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
            let lease = try metrics.makeFontResourceLease(for: plan)
            let first = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
            let last = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
            let caret = try plan.caretGeometry(for: first, formula: formula, metrics: metrics, request: request)
            let selection = try plan.selectionGeometry(
                for: FormulaSelection(anchor: first, focus: last), formula: formula,
                metrics: metrics, request: request
            )
            let shapesBeforeDrawing = metrics.counters.calls
            context.clear(CGRect(x: 0, y: 0, width: 1024, height: 256))
            let audit = try renderer.draw(
                plan: plan, resources: lease, in: context, canvasHeight: 256,
                selectionRects: selection, caretRect: caret
            )
            #expect(metrics.counters.calls == shapesBeforeDrawing, "renderer reshaped \(name)")
            #expect(audit.glyphs == plannedGlyphs(in: plan))
            #expect(audit.caretRect == caret)
            #expect(audit.selectionRects == selection)
            #expect(audit.ruleRects == plannedRules(in: plan))
            #expect(lease.layoutBasis == plan.layoutBasis)
            #expect(audit.glyphs.allSatisfy { lease.font(for: $0.font) != nil })
            if name == "number interior" {
                let numberRun = try #require(plan.fragments.first { $0.kind == .numberRun }?.shapedRun)
                #expect(numberRun.glyphs.count == 6)
                #expect(numberRun.scalarBoundaryOffsets.count == 7)
            }
            if name == "combining number" {
                let numberRun = try #require(plan.fragments.first { $0.kind == .numberRun }?.shapedRun)
                #expect(numberRun.glyphs.count == 1)
                #expect(numberRun.glyphs.first?.sourceScalars == ShapedScalarRange(0, 2))
                #expect(plan.caretStops.count == 3) // Sequence edges plus Formula's one scalar-interior position.
                #expect(audit.glyphs.count == 1)
            }
            if name == "fraction" {
                let rule = try #require(plan.fragments.first { $0.kind == .fractionRule })
                #expect(audit.ruleRects.contains(.init(kind: .fractionRule, bounds: rule.bounds)))
                let math = MathConstants(font: font)
                #expect(abs((plan.baseline - rule.bounds.midY) - (math.axisHeight ?? -1)) < 0.01)
            }
            if name == "superscript" || name == "subscript" {
                let scriptFragment = try #require(plan.fragments.first {
                    $0.sourcePath.contains(name == "superscript" ? .superscriptContent : .subscriptContent)
                })
                #expect(audit.glyphs.contains { abs($0.baselineY - scriptFragment.glyphOrigin.y) < 0.001 })
            }
            if name == "nested fraction/root/script" {
                let radical = try #require(plan.fragments.first { $0.kind == .radical })
                let assembly = try #require(radical.radicalAssembly)
                #expect(assembly.construction == .singleGlyph)
                #expect(assembly.minimumHeightSatisfied)
                #expect(audit.ruleRects.contains { $0.kind == .radicalVinculum })
            }
            print("RENDER_FIXTURE,name=\(name),glyphs=\(audit.glyphs.count),resources=\(lease.resourceCount),shape_calls=\(shapesBeforeDrawing),rules=\(audit.ruleRects.count),caret=\(rect(caret)),selection=\(selection.count)")
        }
    }

    @Test func fallbackRunResolvesEachGlyphWithItsCapturedFontResource() throws {
        let formula = try Formula(content: [.symbol("x漢")])
        let metrics = CoreTextLayoutMetrics(font: font)
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let shaped = try #require(plan.fragments.first?.shapedRun)
        #expect(shaped.fontRuns.count >= 2)
        #expect(shaped.fontRuns.contains { $0.font.isFallback })
        #expect(Set(shaped.fontRuns.map(\.font)).count >= 2)

        let lease = try metrics.makeFontResourceLease(for: plan)
        #expect(lease.resourceCount >= 2)
        let renderer = FormulaPlanRenderer()
        let context = try makeBitmapContext(width: 512, height: 128)
        let shapeCalls = metrics.counters.calls
        let audit = try renderer.draw(plan: plan, resources: lease, in: context, canvasHeight: 128)
        #expect(metrics.counters.calls == shapeCalls)
        #expect(Set(audit.glyphs.map(\.font)).count >= 2)
        #expect(audit.glyphs.contains { $0.font.isFallback })
        for entry in audit.glyphs {
            let resolvedFont = try #require(lease.font(for: entry.font))
            #expect(UInt64(entry.glyphID) < UInt64(CTFontGetGlyphCount(resolvedFont)))
            #expect(coreTextFontResourceKey(resolvedFont) == entry.font.name)
        }
        let fallbackInk = try glyphInkBounds(shaped, resources: lease)
        #expect(abs(fallbackInk.minX - shaped.inkBounds.minX) < 0.75)
        #expect(abs(fallbackInk.minY - shaped.inkBounds.minY) < 0.75)
        #expect(abs(fallbackInk.size.width - shaped.inkBounds.size.width) < 0.75)
        #expect(abs(fallbackInk.size.height - shaped.inkBounds.size.height) < 0.75)
        print("FALLBACK_RENDER,fonts=\(shaped.fontRuns.map { $0.font.name }.joined(separator: ";")),glyphs=\(audit.glyphs.count),lease_resources=\(lease.resourceCount),shape_calls_after_plan=\(shapeCalls),reshapes_during_draw=0,ink_delta=\(rectDelta(fallbackInk, shaped.inkBounds))")
    }

    @Test func inkCaretSelectionAndRadicalGeometryComeFromPlan() throws {
        let metrics = CoreTextLayoutMetrics(font: font)
        let renderer = FormulaPlanRenderer()
        let context = try makeBitmapContext(width: 1024, height: 256)

        let symbol = try Formula(content: [.symbol("x")])
        let plan = try FormulaLayoutEngine.makePlan(for: symbol, metrics: metrics, request: request)
        let lease = try metrics.makeFontResourceLease(for: plan)
        let fragment = try #require(plan.fragments.first { $0.kind == .symbol })
        let run = try #require(fragment.shapedRun)
        let glyph = try #require(run.glyphs.first)
        let glyphFont = try #require(lease.font(for: run.fontRuns[0].font))
        var glyphID = try #require(CGGlyph(exactly: glyph.identifier))
        let glyphInk = CTFontGetBoundingRectsForGlyphs(glyphFont, .horizontal, &glyphID, nil, 1)
        let renderedInk = LayoutRect(
            x: fragment.glyphOrigin.x + (glyph.position.x + Double(glyphInk.minX)) * fragment.scale,
            y: fragment.glyphOrigin.y + glyph.position.y * fragment.scale - Double(glyphInk.maxY) * fragment.scale,
            width: Double(glyphInk.width) * fragment.scale,
            height: Double(glyphInk.height) * fragment.scale
        )
        let planInk = LayoutRect(
            x: fragment.glyphOrigin.x + run.inkBounds.minX * fragment.scale,
            y: fragment.glyphOrigin.y + run.inkBounds.minY * fragment.scale,
            width: run.inkBounds.size.width * fragment.scale,
            height: run.inkBounds.size.height * fragment.scale
        )
        #expect(abs(renderedInk.minX - planInk.minX) < 0.75)
        #expect(abs(renderedInk.minY - planInk.minY) < 0.75)
        #expect(abs(renderedInk.size.width - planInk.size.width) < 0.75)
        #expect(abs(renderedInk.size.height - planInk.size.height) < 0.75)

        let inkContext = try makeBitmapContext(width: 128, height: 128)
        inkContext.clear(CGRect(x: 0, y: 0, width: 128, height: 128))
        _ = try renderer.draw(plan: plan, resources: lease, in: inkContext, canvasHeight: 128)
        let rasterInk = try #require(alphaPixelBounds(in: inkContext))
        let expectedRasterX = CGRect(x: 4 + planInk.minX, y: planInk.minY,
                                     width: planInk.size.width, height: planInk.size.height)
        let topOriginError = abs(rasterInk.minY - expectedRasterX.minY) + abs(rasterInk.maxY - expectedRasterX.maxY)
        let bottomOriginError = abs(128 - rasterInk.maxY - expectedRasterX.minY)
            + abs(128 - rasterInk.minY - expectedRasterX.maxY)
        #expect(abs(rasterInk.minX - expectedRasterX.minX) < 2)
        #expect(abs(rasterInk.maxX - expectedRasterX.maxX) < 2)
        #expect(min(topOriginError, bottomOriginError) < 4)

        let start = try symbol.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try symbol.position(at: FormulaAddress(location: .sequenceGap(1)))
        let caret = try plan.caretGeometry(for: start, formula: symbol, metrics: metrics, request: request)
        let selection = try plan.selectionGeometry(for: FormulaSelection(anchor: start, focus: end),
            formula: symbol, metrics: metrics, request: request)
        let audit = try renderer.draw(plan: plan, resources: lease, in: context, canvasHeight: 256,
            selectionRects: selection, caretRect: caret)
        #expect(audit.caretRect == caret)
        #expect(audit.selectionRects == selection)
        print("INK_RENDER,plan=\(rect(planInk)),fontGlyphBounds=\(rect(renderedInk)),raster=\(rect(rasterInk)),delta=\(rectDelta(planInk, renderedInk)),caret=\(rect(caret)),selection=\(selection.map(rect).joined(separator: ";"))")

        let smallRoot = try Formula(content: [.squareRoot(radicand: [.symbol("x")])])
        let rootPlan = try FormulaLayoutEngine.makePlan(for: smallRoot, metrics: metrics, request: request)
        let rootLease = try metrics.makeFontResourceLease(for: rootPlan)
        let rootAudit = try renderer.draw(plan: rootPlan, resources: rootLease, in: context, canvasHeight: 256)
        let rootFragment = try #require(rootPlan.fragments.first { $0.kind == .radical })
        let assembly = try #require(rootFragment.radicalAssembly)
        let expectedVinculum = LayoutRect(
            x: rootFragment.glyphOrigin.x + assembly.vinculumBounds.minX * rootFragment.scale,
            y: rootFragment.glyphOrigin.y + assembly.vinculumBounds.minY * rootFragment.scale,
            width: assembly.vinculumBounds.size.width * rootFragment.scale,
            height: assembly.vinculumBounds.size.height * rootFragment.scale
        )
        #expect(assembly.construction == .singleGlyph)
        #expect(assembly.minimumHeightSatisfied)
        #expect(rootAudit.ruleRects.contains(.init(kind: .radicalVinculum, bounds: expectedVinculum)))

        let tall = try Formula(content: [.squareRoot(radicand: [
            .fraction(numerator: [.number("123")], denominator: [.number("456")])
        ])])
        let tallPlan = try FormulaLayoutEngine.makePlan(for: tall, metrics: metrics, request: request)
        let tallLease = try metrics.makeFontResourceLease(for: tallPlan)
        #expect(throws: FormulaPlanRendererError.unsupportedRadical) {
            try renderer.draw(plan: tallPlan, resources: tallLease, in: context, canvasHeight: 256)
        }
        #expect(tallPlan.diagnostics.contains {
            if case .radicalUsesLimitedSingleGlyph(_, _, _) = $0 { true } else { false }
        })
        print("RADICAL_RENDER,single_glyph=\(assembly.minimumHeightSatisfied),vinculum=\(rect(expectedVinculum)),tall_root=unsupported_with_diagnostic")
    }

    @Test func planAndFontVersionOrDescriptorIdentityChangesAreDistinct() throws {
        let formula = try Formula(content: [.symbol("x")])
        let baseMetrics = CoreTextLayoutMetrics(font: font)
        let basePlan = try FormulaLayoutEngine.makePlan(for: formula, metrics: baseMetrics, request: request)
        let changedSizeFont = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, 21, nil)
        let changedMetrics = CoreTextLayoutMetrics(font: changedSizeFont)
        let changedPlan = try FormulaLayoutEngine.makePlan(for: formula, metrics: changedMetrics, request: request)
        #expect(basePlan.layoutBasis != changedPlan.layoutBasis)
        #expect(baseMetrics.fontIdentity != changedMetrics.fontIdentity)
        let alternateFace = CTFontCreateWithName("STIXTwoText" as CFString, 20, nil)
        let alternateMetrics = CoreTextLayoutMetrics(font: alternateFace)
        let alternatePlan = try FormulaLayoutEngine.makePlan(for: formula, metrics: alternateMetrics, request: request)
        #expect(baseMetrics.fontIdentity != alternateMetrics.fontIdentity)
        #expect(basePlan.layoutBasis != alternatePlan.layoutBasis)
        let changedResolverMetrics = CoreTextLayoutMetrics(font: font, revision: baseMetrics.revision + 1)
        let changedResolverPlan = try FormulaLayoutEngine.makePlan(for: formula, metrics: changedResolverMetrics, request: request)
        #expect(basePlan.layoutBasis != changedResolverPlan.layoutBasis)
        let baseLease = try baseMetrics.makeFontResourceLease(for: basePlan)
        #expect(throws: FontResourceLeaseError.layoutBasisMismatch) {
            try alternateMetrics.makeFontResourceLease(for: basePlan)
        }
        #expect(baseLease.layoutBasis == basePlan.layoutBasis)
        print("FONT_BASIS,base=\(basePlan.layoutBasis.fontIdentity),resized=\(changedPlan.layoutBasis.fontIdentity),alternate_face=\(alternatePlan.layoutBasis.fontIdentity),fallback_resolver_revision=\(changedResolverPlan.layoutBasis.metricsRevision),stale_on_size_font_identity_or_resolver_revision=true,lease_bound_to_plan=true")
    }

    #if FORMULA_RENDERER_PERFORMANCE_PROBE
    @Test func emitRendererPerformanceAtThreeSizes() throws {
        print("RENDER_PERF,fixture,atoms,glyphs,plan_ms,font_resolve_ms,draw_ms,total_ms,shape_calls")
        for atomCount in [100, 1_000, 5_000] {
            let nodes: [FormulaNode] = (0..<atomCount).map { index in
                switch index % 3 {
                case 0: .symbol("x")
                case 1: .operation("+")
                default: .number("1234")
                }
            }
            let formula = try Formula(content: nodes)
            let metrics = CoreTextLayoutMetrics(font: font)
            let context = try makeBitmapContext(width: 1024, height: 64)
            let renderer = FormulaPlanRenderer()
            var planTimes: [Double] = []
            var resolveTimes: [Double] = []
            var drawTimes: [Double] = []
            var lastGlyphCount = 0
            var lastCalls = 0
            for _ in 0..<3 {
                metrics.resetCounters()
                let planStart = DispatchTime.now().uptimeNanoseconds
                let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
                let planElapsed = Double(DispatchTime.now().uptimeNanoseconds - planStart) / 1_000_000_000
                let resolveStart = DispatchTime.now().uptimeNanoseconds
                let lease = try metrics.makeFontResourceLease(for: plan)
                let resolveElapsed = Double(DispatchTime.now().uptimeNanoseconds - resolveStart) / 1_000_000_000
                context.clear(CGRect(x: 0, y: 0, width: 1024, height: 64))
                let shapeCallsBeforeDraw = metrics.counters.calls
                let drawStart = DispatchTime.now().uptimeNanoseconds
                let audit = try renderer.draw(plan: plan, resources: lease, in: context, canvasHeight: 64)
                let drawElapsed = Double(DispatchTime.now().uptimeNanoseconds - drawStart) / 1_000_000_000
                #expect(metrics.counters.calls == shapeCallsBeforeDraw)
                planTimes.append(planElapsed)
                resolveTimes.append(resolveElapsed)
                drawTimes.append(drawElapsed)
                lastGlyphCount = audit.glyphs.count
                lastCalls = metrics.counters.calls
            }
            let planMedian = median(planTimes)
            let resolveMedian = median(resolveTimes)
            let drawMedian = median(drawTimes)
            print("RENDER_PERF,wide,\(atomCount),\(lastGlyphCount),\(ms(planMedian)),\(ms(resolveMedian)),\(ms(drawMedian)),\(ms(planMedian + resolveMedian + drawMedian)),\(lastCalls)")
        }
    }
    #endif
}

private struct PlannedGlyph: Equatable {
    let font: ResolvedFontIdentity
    let glyphID: UInt32
    let x: Double
    let baselineY: Double
    let advance: LayoutSize
}

private enum PlannedRuleKind: Equatable {
    case fractionRule
    case radicalVinculum
}

private struct PlannedRule: Equatable {
    let kind: PlannedRuleKind
    let bounds: LayoutRect
}

private struct RendererAudit {
    var glyphs: [PlannedGlyph] = []
    var ruleRects: [PlannedRule] = []
    var caretRect: LayoutRect?
    var selectionRects: [LayoutRect] = []
}

private enum FormulaPlanRendererError: Error, Equatable {
    case resourceBasisMismatch
    case missingFontResource(String)
    case glyphIDOutsideFont(UInt32)
    case unsupportedRadical
}

/// Probe renderer: accepts immutable Plan facts plus a platform-side retained CTFont lease.
/// It deliberately contains no CTLine/CTRun/string-to-glyph APIs.
private struct FormulaPlanRenderer {
    func draw(plan: LayoutPlan, resources: CoreTextFontResourceLease, in context: CGContext,
              canvasHeight: Double, horizontalInset: Double = 4,
              selectionRects: [LayoutRect] = [], caretRect: LayoutRect? = nil) throws -> RendererAudit {
        guard resources.layoutBasis == plan.layoutBasis else { throw FormulaPlanRendererError.resourceBasisMismatch }
        var audit = RendererAudit(caretRect: caretRect, selectionRects: selectionRects)
        context.setFillColor(CGColor(gray: 0.1, alpha: 0.3))
        for selection in selectionRects {
            context.fill(cgRect(selection, canvasHeight: canvasHeight, horizontalInset: horizontalInset))
        }

        for fragment in plan.fragments {
            if fragment.kind == .fractionRule {
                context.setFillColor(CGColor(gray: 0.08, alpha: 1))
                context.fill(cgRect(fragment.bounds, canvasHeight: canvasHeight, horizontalInset: horizontalInset))
                audit.ruleRects.append(PlannedRule(kind: .fractionRule, bounds: fragment.bounds))
                continue
            }
            if fragment.kind == .radical {
                guard let assembly = fragment.radicalAssembly,
                      assembly.construction == .singleGlyph,
                      assembly.minimumHeightSatisfied else {
                    throw FormulaPlanRendererError.unsupportedRadical
                }
                for piece in assembly.pieces {
                    let origin = LayoutPoint(
                        x: fragment.glyphOrigin.x + piece.origin.x * fragment.scale,
                        y: fragment.glyphOrigin.y + piece.origin.y * fragment.scale
                    )
                    try draw(shapedRun: piece.shapedRun, origin: origin, scale: fragment.scale,
                             resources: resources, context: context, canvasHeight: canvasHeight,
                             horizontalInset: horizontalInset, audit: &audit)
                }
                let vinculum = LayoutRect(
                    x: fragment.glyphOrigin.x + assembly.vinculumBounds.minX * fragment.scale,
                    y: fragment.glyphOrigin.y + assembly.vinculumBounds.minY * fragment.scale,
                    width: assembly.vinculumBounds.size.width * fragment.scale,
                    height: assembly.vinculumBounds.size.height * fragment.scale
                )
                context.setFillColor(CGColor(gray: 0.08, alpha: 1))
                context.fill(cgRect(vinculum, canvasHeight: canvasHeight, horizontalInset: horizontalInset))
                audit.ruleRects.append(PlannedRule(kind: .radicalVinculum, bounds: vinculum))
                continue
            }
            if let shapedRun = fragment.shapedRun {
                try draw(shapedRun: shapedRun, origin: fragment.glyphOrigin, scale: fragment.scale,
                         resources: resources, context: context, canvasHeight: canvasHeight,
                         horizontalInset: horizontalInset, audit: &audit)
            }
        }

        if let caretRect {
            context.setFillColor(CGColor(gray: 0.05, alpha: 1))
            let caretWidth = max(caretRect.size.width, 1)
            let visibleCaret = LayoutRect(x: caretRect.minX, y: caretRect.minY,
                                          width: caretWidth, height: caretRect.size.height)
            context.fill(cgRect(visibleCaret, canvasHeight: canvasHeight, horizontalInset: horizontalInset))
        }
        return audit
    }

    private func draw(shapedRun: ResolvedShapedRun, origin: LayoutPoint, scale: Double,
                      resources: CoreTextFontResourceLease, context: CGContext, canvasHeight: Double,
                      horizontalInset: Double, audit: inout RendererAudit) throws {
        for fontRun in shapedRun.fontRuns {
            guard let font = resources.font(for: fontRun.font) else {
                throw FormulaPlanRendererError.missingFontResource(fontRun.font.name)
            }
            var glyphIDs: [CGGlyph] = []
            var positions: [CGPoint] = []
            for glyph in fontRun.glyphs {
                guard let glyphID = CGGlyph(exactly: glyph.identifier),
                      UInt64(glyphID) < UInt64(CTFontGetGlyphCount(font)) else {
                    throw FormulaPlanRendererError.glyphIDOutsideFont(glyph.identifier)
                }
                glyphIDs.append(glyphID)
                positions.append(CGPoint(x: glyph.position.x, y: -glyph.position.y))
                audit.glyphs.append(PlannedGlyph(
                    font: fontRun.font,
                    glyphID: glyph.identifier,
                    x: origin.x + glyph.position.x * scale,
                    baselineY: origin.y + glyph.position.y * scale,
                    advance: LayoutSize(width: glyph.advance.width * scale, height: glyph.advance.height * scale)
                ))
            }
            guard !glyphIDs.isEmpty else { continue }
            context.saveGState()
            context.translateBy(x: horizontalInset + origin.x, y: canvasHeight - origin.y)
            context.scaleBy(x: scale, y: scale)
            glyphIDs.withUnsafeBufferPointer { glyphBuffer in
                positions.withUnsafeBufferPointer { positionBuffer in
                    if let glyphs = glyphBuffer.baseAddress, let points = positionBuffer.baseAddress {
                        CTFontDrawGlyphs(font, glyphs, points, glyphIDs.count, context)
                    }
                }
            }
            context.restoreGState()
        }
    }
}

private func plannedGlyphs(in plan: LayoutPlan) -> [PlannedGlyph] {
    var result: [PlannedGlyph] = []
    func append(_ run: ResolvedShapedRun, origin: LayoutPoint, scale: Double) {
        for fontRun in run.fontRuns {
            result += fontRun.glyphs.map {
                PlannedGlyph(font: fontRun.font, glyphID: $0.identifier,
                    x: origin.x + $0.position.x * scale,
                    baselineY: origin.y + $0.position.y * scale,
                    advance: LayoutSize(width: $0.advance.width * scale, height: $0.advance.height * scale))
            }
        }
    }
    for fragment in plan.fragments {
        if let run = fragment.shapedRun {
            append(run, origin: fragment.glyphOrigin, scale: fragment.scale)
        }
        if let assembly = fragment.radicalAssembly {
            for piece in assembly.pieces {
                let origin = LayoutPoint(x: fragment.glyphOrigin.x + piece.origin.x * fragment.scale,
                                         y: fragment.glyphOrigin.y + piece.origin.y * fragment.scale)
                append(piece.shapedRun, origin: origin, scale: fragment.scale)
            }
        }
    }
    return result
}

private func plannedRules(in plan: LayoutPlan) -> [PlannedRule] {
    var result: [PlannedRule] = []
    for fragment in plan.fragments {
        if fragment.kind == .fractionRule {
            result.append(PlannedRule(kind: .fractionRule, bounds: fragment.bounds))
        } else if fragment.kind == .radical, let assembly = fragment.radicalAssembly {
            result.append(PlannedRule(kind: .radicalVinculum, bounds: LayoutRect(
                x: fragment.glyphOrigin.x + assembly.vinculumBounds.minX * fragment.scale,
                y: fragment.glyphOrigin.y + assembly.vinculumBounds.minY * fragment.scale,
                width: assembly.vinculumBounds.size.width * fragment.scale,
                height: assembly.vinculumBounds.size.height * fragment.scale
            )))
        }
    }
    return result
}

private func glyphInkBounds(_ run: ResolvedShapedRun, resources: CoreTextFontResourceLease) throws -> LayoutRect {
    var rectangles: [LayoutRect] = []
    for fontRun in run.fontRuns {
        let font = try #require(resources.font(for: fontRun.font))
        for glyph in fontRun.glyphs {
            var glyphID = try #require(CGGlyph(exactly: glyph.identifier))
            let bounds = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyphID, nil, 1)
            rectangles.append(LayoutRect(
                x: glyph.position.x + Double(bounds.minX),
                y: glyph.position.y - Double(bounds.maxY),
                width: Double(bounds.width),
                height: Double(bounds.height)
            ))
        }
    }
    guard let first = rectangles.first else { return LayoutRect(x: 0, y: 0, width: 0, height: 0) }
    let minX = rectangles.map(\.minX).min() ?? first.minX
    let minY = rectangles.map(\.minY).min() ?? first.minY
    let maxX = rectangles.map(\.maxX).max() ?? first.maxX
    let maxY = rectangles.map(\.maxY).max() ?? first.maxY
    return LayoutRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}

private func makeBitmapContext(width: Int, height: Int) throws -> CGContext {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw RendererProbeSetupError.bitmapContextUnavailable
    }
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    return context
}

private func alphaPixelBounds(in context: CGContext) -> CGRect? {
    guard let image = context.makeImage(),
          let data = image.dataProvider?.data,
          let bytes = CFDataGetBytePtr(data) else { return nil }
    var minX = image.width
    var minY = image.height
    var maxX = -1
    var maxY = -1
    for y in 0..<image.height {
        for x in 0..<image.width {
            let offset = y * image.bytesPerRow + x * 4
            if (0..<4).contains(where: { bytes[offset + $0] != 0 }) {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
    }
    guard maxX >= minX, maxY >= minY else { return nil }
    return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

private func cgRect(_ rect: LayoutRect, canvasHeight: Double, horizontalInset: Double) -> CGRect {
    CGRect(x: horizontalInset + rect.minX, y: canvasHeight - rect.maxY,
           width: rect.size.width, height: rect.size.height)
}

private enum RendererProbeSetupError: Error {
    case bitmapContextUnavailable
}

private func rect(_ value: LayoutRect) -> String {
    String(format: "%.3f/%.3f/%.3f/%.3f", value.minX, value.minY, value.size.width, value.size.height)
}

private func rect(_ value: CGRect) -> String {
    String(format: "%.3f/%.3f/%.3f/%.3f", value.minX, value.minY, value.width, value.height)
}

private func rectDelta(_ lhs: LayoutRect, _ rhs: LayoutRect) -> String {
    String(format: "%.3f/%.3f/%.3f/%.3f", lhs.minX-rhs.minX, lhs.minY-rhs.minY,
           lhs.size.width-rhs.size.width, lhs.size.height-rhs.size.height)
}

private func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
private func ms(_ seconds: Double) -> String { String(format: "%.3f", seconds * 1_000) }
