import CoreGraphics
import CoreText
import Foundation
import Formula
@testable import FormulaUI
import Testing

@Suite("FormulaUI real metrics contract probe", .serialized)
struct RealMetricsProbeTests {
    private let font = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, 20, nil)

    @Test func identifyFontAndEmitShapingFixtures() throws {
        let fontInfo = FontInfo(font: font)
        print("FONT,postscript=\(fontInfo.postScriptName),version=\(fontInfo.version),size=\(fontInfo.size),unitsPerEm=\(fontInfo.unitsPerEm),mathTable=\(fontInfo.hasMathTable),os=\(ProcessInfo.processInfo.operatingSystemVersionString)")
        #expect(!fontInfo.postScriptName.isEmpty)

        let metrics = CoreTextLayoutMetrics(font: font)
        let strings = ["x", "x+y", "123456", "sin", "αβγ", "≤", "∑∫√", "ffi", "office", "AV", "AVATAR", "To", "a\u{301}"]
        print("SHAPE,text,glyphs,advances,typographic(ascent/descent/leading),ink(x/y/w/h),clusters,prefixOffsets,runFonts,fallback")
        for value in strings {
            let shaped = shape(value, font: font)
            let offsets = prefixOffsets(value, line: shaped.line)
            let fallback = shaped.runFonts.contains { $0 != fontInfo.postScriptName }
            print("SHAPE,\(escaped(value)),\(shaped.glyphCount),\(joined(shaped.advances)),\(decimal(shaped.ascent))/\(decimal(shaped.descent))/\(decimal(shaped.leading)),\(rect(shaped.inkBounds)),\(joined(shaped.clusters)),\(joined(offsets)),\(shaped.runFonts.joined(separator: ";")),\(fallback)")
        }

        let ffi = shape("ffi", font: font)
        let ffiIndividual = ["f", "f", "i"].reduce(0.0) { $0 + metrics.glyphAdvance($1, role: .symbol) }
        print("SHAPING_DELTA,ffi_whole=\(decimal(ffi.advance)),sum_individual=\(decimal(ffiIndividual)),delta=\(decimal(ffi.advance - ffiIndividual)),glyphs=\(ffi.glyphCount)")
        for name in ["STIXTwoText", "TimesNewRomanPSMT", "Georgia"] {
            let textFont = CTFontCreateWithName(name as CFString, 20, nil)
            let ligatureFont = fontWithCommonLigatures(textFont)
            let ligature = shape("ffi", font: ligatureFont, enableLigatures: true)
            let pair = shape("AV", font: textFont)
            let isolatedPair = shape("A", font: textFont).advance + shape("V", font: textFont).advance
            print("TEXT_SHAPING_CHECK,font=\(CTFontCopyPostScriptName(textFont) as String),ffi_glyphs=\(ligature.glyphCount),AV_pair=\(decimal(pair.advance)),AV_isolated_sum=\(decimal(isolatedPair)),AV_delta=\(decimal(pair.advance - isolatedPair)),fallback_runs=\(ligature.runFonts.joined(separator: ";"))")
        }
    }

    @Test func compareFormulaCaretStopsWithCoreTextOffsets() throws {
        let metrics = CoreTextLayoutMetrics(font: font)
        let formula = try Formula(content: [.number("123456")])
        let request = LayoutRequest(availableWidth: 10_000)
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let line = shape("123456", font: font)
        let prefix = prefixOffsets("123456", line: line.line)
        let first = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let last = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let firstX = try plan.caretGeometry(for: first, formula: formula, metrics: metrics, request: request).midX
        let lastX = try plan.caretGeometry(for: last, formula: formula, metrics: metrics, request: request).midX

        print("NUMBER_CARET,index,FormulaPosition,x_relative,CoreText_prefix,drift")
        for scalarOffset in 0...6 {
            let position: FormulaPosition
            if scalarOffset == 0 {
                position = first
            } else if scalarOffset == 6 {
                position = last
            } else {
                position = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(scalarOffset)))
            }
            let x = try plan.caretGeometry(for: position, formula: formula, metrics: metrics, request: request).midX
            let relative = x - firstX
            let coreOffset = prefix[scalarOffset]
            print("NUMBER_CARET,\(scalarOffset),\(position.address.location),\(decimal(relative)),\(decimal(coreOffset)),\(decimal(relative - coreOffset))")
        }
        print("NUMBER_CARET_SUMMARY,formula_width=\(decimal(lastX - firstX)),coretext_width=\(decimal(line.advance)),formula_positions=\(plan.caretStops.count),canonical_edges=true")

        let multiScalar = try Formula(content: [.symbol("ffi")])
        let multiPlan = try FormulaLayoutEngine.makePlan(for: multiScalar, metrics: metrics, request: request)
        let ffiShape = shape("ffi", font: font)
        print("ATOMIC_ATOM,notation=ffi,unicode_scalars=\("ffi".unicodeScalars.count),glyphs=\(ffiShape.glyphCount),formula_caret_stops=\(multiPlan.caretStops.count),interior_positions=none,meaning=atom_boundaries_only")
        let combiningText = "a\u{301}"
        let combiningFormula = try Formula(content: [.number(combiningText)])
        let combiningPlan = try FormulaLayoutEngine.makePlan(for: combiningFormula, metrics: metrics, request: request)
        let combiningShape = shape(combiningText, font: font)
        let resolvedCombining = metrics.shape(combiningText, role: .number)
        #expect(resolvedCombining.scalarBoundaryOffsets == prefixOffsets(combiningText, line: combiningShape.line))
        #expect(resolvedCombining.glyphs.count == 1)
        #expect(resolvedCombining.glyphs.first?.sourceScalars == ShapedScalarRange(0, 2))
        let combiningStart = try combiningFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let combiningInterior = try combiningFormula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(1)))
        let combiningEnd = try combiningFormula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let x0 = try combiningPlan.caretGeometry(for: combiningStart, formula: combiningFormula, metrics: metrics, request: request).midX
        let x1 = try combiningPlan.caretGeometry(for: combiningInterior, formula: combiningFormula, metrics: metrics, request: request).midX
        let x2 = try combiningPlan.caretGeometry(for: combiningEnd, formula: combiningFormula, metrics: metrics, request: request).midX
        print("COMBINING_NUMBER,formula_offsets=\(decimal(x0))/\(decimal(x1))/\(decimal(x2)),CoreText_scalar_prefix=\(joined(prefixOffsets(combiningText, line: combiningShape.line))),resolved_offsets=\(joined(resolvedCombining.scalarBoundaryOffsets)),cluster=\(resolvedCombining.glyphs.map { "\($0.sourceScalars.lowerBound)-\($0.sourceScalars.upperBound)" }.joined(separator: ";")),glyphs=\(combiningShape.glyphCount),classification=raw-number-lexeme-policy-gap")
    }

    @Test func resolvedRunsMathGeometryAndPlanLocalReuse() throws {
        let metrics = CoreTextLayoutMetrics(font: font)
        let request = LayoutRequest(availableWidth: 10_000)
        let formula = try Formula(content: [
            .number("123456"),
            .fraction(numerator: [.symbol("a")], denominator: [.operation("+")]),
            .superscript(base: [.symbol("x")], script: [.number("2")]),
            .squareRoot(radicand: [.number("123")]),
        ])
        metrics.resetCounters()
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let calls = metrics.counters
        #expect(calls.calls == 7) // Six Formula atoms plus one generated radical glyph.
        let number = try #require(plan.fragments.first { $0.sourcePath == [.item(0)] })
        let resolved = try #require(number.shapedRun)
        #expect(resolved.scalarBoundaryOffsets == prefixOffsets("123456", line: shape("123456", font: font).line))
        #expect(resolved.fontRuns.count == 1)
        #expect(resolved.glyphs.count == 6)

        let rule = try #require(plan.fragments.first { $0.kind == .fractionRule })
        let math = MathConstants(font: font)
        #expect(abs((plan.baseline - rule.bounds.midY) - (math.axisHeight ?? -1)) < 0.001)
        #expect(abs(rule.bounds.size.height - (math.fractionRuleThickness ?? -1)) < 0.001)
        let numerator = try #require(plan.fragments.first { $0.sourcePath == [.item(1), .numerator, .item(0)] })
        let denominator = try #require(plan.fragments.first { $0.sourcePath == [.item(1), .denominator, .item(0)] })
        #expect(abs((rule.bounds.minY - numerator.glyphOrigin.y) - (math.fractionNumeratorGapMin ?? -1) - (numerator.shapedRun?.typographicDescent ?? 0)) < 0.001)
        #expect(abs((denominator.glyphOrigin.y - rule.bounds.maxY) - (math.fractionDenominatorGapMin ?? -1) - (denominator.shapedRun?.typographicAscent ?? 0)) < 0.001)

        let superBase = try formula.position(at: FormulaAddress(path: [.item(2), .scriptBase], location: .sequenceGap(0)))
        let superContent = try formula.position(at: FormulaAddress(path: [.item(2), .superscriptContent], location: .sequenceGap(0)))
        let subscripted = try Formula(content: [.subscripted(base: [.symbol("x")], script: [.number("1")])])
        let subPlan = try FormulaLayoutEngine.makePlan(for: subscripted, metrics: metrics, request: request)
        let subBase = try subscripted.position(at: FormulaAddress(path: [.item(0), .scriptBase], location: .sequenceGap(0)))
        let subContent = try subscripted.position(at: FormulaAddress(path: [.item(0), .subscriptContent], location: .sequenceGap(0)))
        let baseCaret = try plan.caretGeometry(for: superBase, formula: formula, metrics: metrics, request: request)
        let superCaret = try plan.caretGeometry(for: superContent, formula: formula, metrics: metrics, request: request)
        let subBaseCaret = try subPlan.caretGeometry(for: subBase, formula: subscripted, metrics: metrics, request: request)
        let subCaret = try subPlan.caretGeometry(for: subContent, formula: subscripted, metrics: metrics, request: request)
        #expect(abs((baseCaret.minY + metrics.ascent) - (superCaret.minY + metrics.ascent * metrics.scriptScale) - metrics.superscriptShiftUp) < 0.001)
        #expect(abs((subCaret.minY + metrics.ascent * metrics.scriptScale) - (subBaseCaret.minY + metrics.ascent) - metrics.subscriptShiftDown) < 0.001)

        let radical = try #require(plan.fragments.first { $0.kind == .radical }?.radicalAssembly)
        #expect(radical.pieces.first?.shapedRun.text == "√")
        #expect(radical.vinculumBounds.size.width > 0)
        #expect(plan.diagnostics.contains { if case .radicalUsesLimitedSingleGlyph = $0 { true } else { false } })
        print("RESOLVED_PLAN,shape_calls=\(calls.calls),formula_atoms=6,formula_number_clusters=\(resolved.glyphs.map { "\($0.sourceScalars.lowerBound)-\($0.sourceScalars.upperBound)" }.joined(separator: ";")),math_axis_delta=\(decimal(plan.baseline-rule.bounds.midY)),super_shift=\(decimal((baseCaret.minY + metrics.ascent)-(superCaret.minY + metrics.ascent * metrics.scriptScale))),sub_shift=\(decimal((subCaret.minY + metrics.ascent * metrics.scriptScale)-(subBaseCaret.minY + metrics.ascent))),radical=limited-single-glyph")
    }

    @Test func buildRealFormulaFixturePlansAndGeometry() throws {
        let metrics = CoreTextLayoutMetrics(font: font)
        let request = LayoutRequest(availableWidth: 10_000)
        let fixtures: [(String, [FormulaNode])] = [
            ("x+123", [.symbol("x"), .operation("+"), .number("123")]),
            ("greek-unicode", [.symbol("α"), .operation("≤"), .symbol("β")]),
            ("named-operator", [.symbol("sin"), .symbol("x")]),
            ("group", [.group(delimiter: .parentheses, content: [.symbol("x"), .operation("+") , .number("1")])]),
            ("fraction", [.fraction(numerator: [.number("a"), .operation("+")], denominator: [.symbol("b")])]),
            ("root-slot", [.squareRoot(radicand: [.slot(role: .radicand, content: [])])]),
            ("superscript", [.superscript(base: [.symbol("x")], script: [.number("2")])]),
            ("subscript", [.subscripted(base: [.symbol("a")], script: [.number("1")])]),
            ("nested", [.fraction(numerator: [.squareRoot(radicand: [.number("123")])], denominator: [.superscript(base: [.symbol("x")], script: [.number("2")])])]),
            ("incomplete", [.incomplete]),
        ]
        print("PLAN,name,width,height,baseline,fragments,carets,regions,diagnostics")
        for (name, nodes) in fixtures {
            let formula = try Formula(content: nodes)
            let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
            print("PLAN,\(name),\(decimal(plan.bounds.size.width)),\(decimal(plan.bounds.size.height)),\(decimal(plan.baseline)),\(plan.fragments.count),\(plan.caretStops.count),\(plan.structureRegions.count),\(plan.diagnostics.count)")
            #expect(plan.formulaBasis == formula.basis)
            #expect(!plan.caretStops.isEmpty)
        }

        let joinedFormula = try Formula(content: [.symbol("AV")])
        let splitFormula = try Formula(content: [.symbol("A"), .symbol("V")])
        let joinedPlan = try FormulaLayoutEngine.makePlan(for: joinedFormula, metrics: metrics, request: request)
        let splitPlan = try FormulaLayoutEngine.makePlan(for: splitFormula, metrics: metrics, request: request)
        let shapedPair = shape("AV", font: font)
        print("FORMULA_RUN,atom_AV_plan=\(decimal(joinedPlan.bounds.size.width)),separate_A_V_plan=\(decimal(splitPlan.bounds.size.width)),CoreText_AV_run=\(decimal(shapedPair.advance)),kerning_pair_delta=\(decimal(shapedPair.advance - (shape("A", font: font).advance + shape("V", font: font).advance))),nodeSpacing=\(decimal(metrics.nodeSpacing))")

        let fraction = try Formula(content: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])])
        let fractionPlan = try FormulaLayoutEngine.makePlan(for: fraction, metrics: metrics, request: request)
        if let rule = fractionPlan.fragments.first(where: { $0.kind == .fractionRule }) {
            let math = MathConstants(font: font)
            print("GEOMETRY,fraction_rule_center_y=\(decimal(rule.bounds.midY)),baseline=\(decimal(fractionPlan.baseline)),axis_offset=\(decimal(fractionPlan.baseline - rule.bounds.midY)),math_axis_height=\(optional(math.axisHeight)),rule_thickness=\(decimal(rule.bounds.size.height)),math_rule_thickness=\(optional(math.fractionRuleThickness))")
        }
        for nodeName in ["√", "(", ")", "x", "2"] {
            let item = shape(nodeName, font: font)
            print("INK,name=\(escaped(nodeName)),advance=\(decimal(item.advance)),ascent=\(decimal(item.ascent)),descent=\(decimal(item.descent)),ink=\(rect(item.inkBounds))")
        }
        let symbolFormula = try Formula(content: [.symbol("x")])
        let symbolPlan = try FormulaLayoutEngine.makePlan(for: symbolFormula, metrics: metrics, request: request)
        let symbolFragment = symbolPlan.fragments[0]
        let symbolInk = shape("x", font: font).inkBounds
        let inkInPlanCoordinates = LayoutRect(
            x: symbolInk.minX,
            y: symbolPlan.baseline - symbolInk.maxY,
            width: symbolInk.width,
            height: symbolInk.height
        )
        let selected = try symbolPlan.selectionGeometry(
            for: FormulaSelection(
                anchor: symbolFormula.position(at: FormulaAddress(location: .sequenceGap(0))),
                focus: symbolFormula.position(at: FormulaAddress(location: .sequenceGap(1)))
            ),
            formula: symbolFormula,
            metrics: metrics,
            request: request
        )
        print("GEOMETRY_TEXT,fragment=\(rect(symbolFragment.bounds)),coretext_ink_in_plan=\(rect(inkInPlanCoordinates)),caret_height=\(decimal(symbolPlan.caretStops[0].caretBounds.size.height)),selection=\(selected.map { rect($0) }.joined(separator: ";"))")
        let math = MathConstants(font: font)
        let superscript = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        let superscriptPlan = try FormulaLayoutEngine.makePlan(for: superscript, metrics: metrics, request: request)
        let superBase = try superscript.position(at: FormulaAddress(path: [.item(0), .scriptBase], location: .sequenceGap(0)))
        let superScript = try superscript.position(at: FormulaAddress(path: [.item(0), .superscriptContent], location: .sequenceGap(0)))
        let superBaseRect = try superscriptPlan.caretGeometry(for: superBase, formula: superscript, metrics: metrics, request: request)
        let superScriptRect = try superscriptPlan.caretGeometry(for: superScript, formula: superscript, metrics: metrics, request: request)
        let superCenterShift = superBaseRect.midY - superScriptRect.midY
        let superBaselineShift = (superBaseRect.minY + metrics.ascent) - (superScriptRect.minY + metrics.ascent * metrics.scriptScale)
        let subscriptFormula = try Formula(content: [.subscripted(base: [.symbol("x")], script: [.number("2")])])
        let subscriptPlan = try FormulaLayoutEngine.makePlan(for: subscriptFormula, metrics: metrics, request: request)
        let subBase = try subscriptFormula.position(at: FormulaAddress(path: [.item(0), .scriptBase], location: .sequenceGap(0)))
        let subScript = try subscriptFormula.position(at: FormulaAddress(path: [.item(0), .subscriptContent], location: .sequenceGap(0)))
        let subBaseRect = try subscriptPlan.caretGeometry(for: subBase, formula: subscriptFormula, metrics: metrics, request: request)
        let subScriptRect = try subscriptPlan.caretGeometry(for: subScript, formula: subscriptFormula, metrics: metrics, request: request)
        let subCenterShift = subScriptRect.midY - subBaseRect.midY
        let subBaselineShift = (subScriptRect.minY + metrics.ascent * metrics.scriptScale) - (subBaseRect.minY + metrics.ascent)
        let superRun = superscriptPlan.fragments.first { $0.sourcePath == [.item(0), .superscriptContent, .item(0)] }
        let subRun = subscriptPlan.fragments.first { $0.sourcePath == [.item(0), .subscriptContent, .item(0)] }
        print("GEOMETRY_SCRIPT,formula_super_baseline_shift=\(decimal(superBaselineShift)),formula_super_caret_center_shift=\(decimal(superCenterShift)),math_super_shift=\(optional(math.superscriptShiftUp)),super_run_baseline=\(decimal(superRun?.glyphOrigin.y ?? -1)),formula_sub_baseline_shift=\(decimal(subBaselineShift)),formula_sub_caret_center_shift=\(decimal(subCenterShift)),math_sub_shift=\(optional(math.subscriptShiftDown)),sub_run_baseline=\(decimal(subRun?.glyphOrigin.y ?? -1))")

        let root = try Formula(content: [.squareRoot(radicand: [.number("x")])])
        let rootPlan = try FormulaLayoutEngine.makePlan(for: root, metrics: metrics, request: request)
        let rootFragment = try #require(rootPlan.fragments.first { $0.kind == .radical })
        let assembly = try #require(rootFragment.radicalAssembly)
        #expect(assembly.construction == .singleGlyph)
        #expect(assembly.minimumHeightSatisfied)
        print("RADICAL,mode=limited-single-glyph,requested_min_height=\(decimal(assembly.requestedMinimumHeight)),maximum_single_glyph_height=\(decimal(assembly.maximumSingleGlyphHeight ?? -1)),minimum_satisfied=\(assembly.minimumHeightSatisfied),glyph_ink_height=\(decimal(assembly.pieces.first?.shapedRun.inkBounds.size.height ?? 0)),vinculum=\(rect(assembly.vinculumBounds)),math_variants_present=\(MathConstants(font: font).hasVariantsTable),generic_assembly=unsupported")

        let tallRoot = try Formula(content: [.squareRoot(radicand: [
            .fraction(numerator: [.number("123")], denominator: [.number("456")])
        ])])
        let tallPlan = try FormulaLayoutEngine.makePlan(for: tallRoot, metrics: metrics, request: request)
        let tallAssembly = try #require(tallPlan.fragments.first { $0.kind == .radical }?.radicalAssembly)
        #expect(!tallAssembly.minimumHeightSatisfied)
        print("RADICAL,tall_requested=\(decimal(tallAssembly.requestedMinimumHeight)),single_glyph_max=\(decimal(tallAssembly.maximumSingleGlyphHeight ?? -1)),minimum_satisfied=\(tallAssembly.minimumHeightSatisfied),renderer_scope=unsupported-outside-single-glyph-height")
    }

    @Test func emitOpenTypeMathConstants() throws {
        let info = MathConstants(font: font)
        guard info.hasTable else {
            print("MATH,no OpenType MATH table")
            return
        }
        print("MATH,unitsPerEm=\(info.unitsPerEm),axisHeight=\(optional(info.axisHeight)),fractionRuleThickness=\(optional(info.fractionRuleThickness)),fractionNumeratorGapMin=\(optional(info.fractionNumeratorGapMin)),fractionDenominatorGapMin=\(optional(info.fractionDenominatorGapMin)),scriptPercentScaleDown=\(info.scriptPercentScaleDown.map(String.init) ?? "nil"),superscriptShiftUp=\(optional(info.superscriptShiftUp)),subscriptShiftDown=\(optional(info.subscriptShiftDown)),radicalVerticalGap=\(optional(info.radicalVerticalGap)),radicalRuleThickness=\(optional(info.radicalRuleThickness)),radicalExtraAscender=\(optional(info.radicalExtraAscender)),radicalVariantsTablePresent=\(info.hasVariantsTable)")
    }

    #if FORMULA_PERFORMANCE_PROBE
    @Test func testPerformanceCharacterization() throws {
        print("PERF,kind,size,nodes,carets,fragments,regions,maxDepth,plan_ms,measuredTreeBuild_ms,place_ms,structuralTraversal_ms,finalization_ms,measuredNodeVisits,shapeCalls,shaping_ms")
        let maximumFlatWidth = FormulaResourceBudget.firstStage.maximumSequenceChildCount
        for size in [100, maximumFlatWidth] {
            try profile(kind: "wide", size: size, nodes: wideNodes(size), repeats: 5)
        }
        for size in [1_000, 5_000] {
            try reportRejectedWide(size)
            try profile(
                kind: "wide-grouped", size: size, nodes: wideGroupedNodes(size),
                repeats: size == 5_000 ? 3 : 5
            )
        }
        let nearMaximumDepth = FormulaResourceBudget.firstStage.maximumStructuralDepth - 1
        for depth in [25, nearMaximumDepth] {
            try profile(kind: "deep", size: depth, nodes: deepNodes(depth), repeats: 5)
        }
        for depth in [50, 100] {
            try reportRejectedDepth(depth)
        }
        for size in [10, 50] {
            try profile(kind: "mixed", size: size, nodes: mixedNodes(size), repeats: 5)
        }
    }

    private func profile(kind: String, size: Int, nodes: [FormulaNode], repeats: Int) throws {
        let formula = try Formula(content: nodes)
        let request = LayoutRequest(availableWidth: 100_000_000)
        let (nodeCount, maxDepth) = formulaShape(nodes)
        let fixed = CountingFixedMetrics()
        let real = CoreTextLayoutMetrics(font: font)
        try profileOne(kind: "\(kind)-fixed", size: size, nodeCount: nodeCount, maxDepth: maxDepth, formula: formula, metrics: fixed, request: request, repeats: repeats)
        try profileOne(kind: "\(kind)-real", size: size, nodeCount: nodeCount, maxDepth: maxDepth, formula: formula, metrics: real, request: request, repeats: repeats)
    }

    private func reportRejectedWide(_ size: Int) throws {
        do {
            _ = try Formula(content: wideNodes(size))
            Issue.record("Formula unexpectedly accepted flat width \(size), above its first-stage sequence-child limit")
        } catch FormulaError.resourceLimitExceeded(limit: .sequenceChildCount, maximum: _, observedAtLeast: _) {
            print("SKIP,PERF,wide,\(size),reason=FormulaResourceBudget.firstStage.maximumSequenceChildCount:\(FormulaResourceBudget.firstStage.maximumSequenceChildCount)")
        }
    }

    private func reportRejectedDepth(_ depth: Int) throws {
        do {
            _ = try Formula(content: deepNodes(depth))
            Issue.record("Formula unexpectedly accepted depth \(depth), above its first-stage structural-depth limit")
        } catch FormulaError.resourceLimitExceeded(limit: .structuralDepth, maximum: _, observedAtLeast: _) {
            print("SKIP,PERF,deep,\(depth),reason=FormulaResourceBudget.firstStage.maximumStructuralDepth:\(FormulaResourceBudget.firstStage.maximumStructuralDepth)")
        }
    }

    private func profileOne(
        kind: String,
        size: Int,
        nodeCount: Int,
        maxDepth: Int,
        formula: Formula,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest,
        repeats: Int
    ) throws {
        var total: [Double] = []
        var measure: [Double] = []
        var place: [Double] = []
        var traversal: [Double] = []
        var finalization: [Double] = []
        var measureCalls: [Double] = []
        var metricCalls: [Double] = []
        var shapingSeconds: [Double] = []
        var lastPlan: LayoutPlan?
        for _ in 0..<repeats {
            if let real = metrics as? CoreTextLayoutMetrics { real.resetCounters() }
            if let fixed = metrics as? CountingFixedMetrics { fixed.resetCounters() }
            let result = try FormulaLayoutEngine.makePlanForPerformanceProbe(for: formula, metrics: metrics, request: request)
            lastPlan = result.plan
            total.append(result.breakdown.totalSeconds)
            measure.append(result.breakdown.initialMeasureSeconds)
            place.append(result.breakdown.placeSeconds)
            traversal.append(result.breakdown.stopEnumerationSeconds)
            finalization.append(result.breakdown.finalizationSeconds)
            measureCalls.append(Double(result.breakdown.totalMeasureNodeCalls))
            if let real = metrics as? CoreTextLayoutMetrics {
                let counts = real.counters
            metricCalls.append(Double(counts.calls))
                shapingSeconds.append(Double(counts.nanoseconds) / 1_000_000_000)
            } else if let fixed = metrics as? CountingFixedMetrics {
                metricCalls.append(Double(fixed.calls))
                shapingSeconds.append(0)
            }
        }
        guard let plan = lastPlan else { return }
        print("PERF,\(kind),\(size),\(nodeCount),\(plan.caretStops.count),\(plan.fragments.count),\(plan.structureRegions.count),\(maxDepth),\(ms(median(total))),\(ms(median(measure))),\(ms(median(place))),\(ms(median(traversal))),\(ms(median(finalization))),\(Int(median(measureCalls))),\(Int(median(metricCalls))),\(ms(median(shapingSeconds)))")
    }
    #endif

    private func wideNodes(_ count: Int) -> [FormulaNode] {
        (0..<count).map { index in
            switch index % 5 {
            case 0: .symbol("x")
            case 1: .operation("+")
            case 2: .number("1234")
            case 3: .symbol("y")
            default: .number("56")
            }
        }
    }

    private func wideGroupedNodes(_ count: Int) -> [FormulaNode] {
        let leaves = wideNodes(count)
        let chunkSize = FormulaResourceBudget.firstStage.maximumSequenceChildCount - 6
        return stride(from: 0, to: leaves.count, by: chunkSize).map { start in
            let end = min(leaves.count, start + chunkSize)
            return .group(delimiter: .parentheses, content: Array(leaves[start..<end]))
        }
    }

    private func deepNodes(_ depth: Int) -> [FormulaNode] {
        var node: FormulaNode = .symbol("x")
        for index in 0..<depth {
            switch index % 4 {
            case 0: node = .squareRoot(radicand: [node])
            case 1: node = .fraction(numerator: [node], denominator: [.number("2")])
            case 2: node = .group(delimiter: .parentheses, content: [node])
            default: node = .superscript(base: [node], script: [.symbol("n")])
            }
        }
        return [node]
    }

    private func mixedNodes(_ count: Int) -> [FormulaNode] {
        (0..<count).map { index in
            .fraction(
                numerator: [.group(delimiter: .parentheses, content: [.number(String(index + 10)), .operation("+")]), .superscript(base: [.symbol("x")], script: [.number("2")])],
                denominator: [.squareRoot(radicand: [.slot(role: .radicand, content: []), .number("123")]), .operation("-"), .subscripted(base: [.symbol("a")], script: [.number("1")])]
            )
        }
    }

    private func formulaShape(_ nodes: [FormulaNode]) -> (nodes: Int, maxDepth: Int) {
        func visit(_ sequence: [FormulaNode], depth: Int) -> (Int, Int) {
            var count = 0
            var maxDepth = depth
            for node in sequence {
                count += 1
                let childSequences: [[FormulaNode]]
                switch node {
                case .fraction(let numerator, let denominator): childSequences = [numerator, denominator]
                case .squareRoot(let radicand): childSequences = [radicand]
                case .group(_, let content), .slot(_, let content): childSequences = [content]
                case .superscript(let base, let script), .subscripted(let base, let script): childSequences = [base, script]
                case .sine(let argument), .cosine(let argument): childSequences = [argument]
                case .condition(let condition):
                    switch condition {
                    case .comparison(_, let lhs, let rhs): childSequences = [lhs, rhs]
                    case .allOf(let conditions): childSequences = [conditions]
                    case .isDefined(let expression): childSequences = [expression]
                    }
                case .symbol, .operation, .number, .pi, .incomplete: childSequences = []
                }
                for child in childSequences {
                    let childResult = visit(child, depth: depth + 1)
                    count += childResult.0
                    maxDepth = max(maxDepth, childResult.1)
                }
            }
            return (count, maxDepth)
        }
        return visit(nodes, depth: 0)
    }
}

private struct FontInfo {
    let postScriptName: String
    let version: String
    let size: Double
    let unitsPerEm: Int
    let hasMathTable: Bool

    init(font: CTFont) {
        postScriptName = CTFontCopyPostScriptName(font) as String
        version = (CTFontCopyName(font, kCTFontVersionNameKey) as String?) ?? "unknown"
        size = Double(CTFontGetSize(font))
        unitsPerEm = Int(CTFontGetUnitsPerEm(font))
        hasMathTable = CTFontCopyTable(font, 0x4D415448, CTFontTableOptions(rawValue: 0)) != nil
    }
}

private struct ShapedText {
    let line: CTLine
    let glyphCount: Int
    let advances: [Double]
    let clusters: [Int]
    let runFonts: [String]
    let advance: Double
    let ascent: Double
    let descent: Double
    let leading: Double
    let inkBounds: CGRect
}

private func shape(_ text: String, font: CTFont, enableLigatures: Bool = false) -> ShapedText {
    var attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
    if enableLigatures {
        attributes[NSAttributedString.Key(kCTLigatureAttributeName as String)] = 1
    }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0
    let advance = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var glyphCount = 0
    var advances: [Double] = []
    var clusters: [Int] = []
    var runFonts: [String] = []
    let runs = (CTLineGetGlyphRuns(line) as NSArray) as? [CTRun] ?? []
    for run in runs {
        let count = CTRunGetGlyphCount(run)
        glyphCount += count
        var glyphAdvances = Array(repeating: CGSize.zero, count: count)
        var stringIndices = Array(repeating: CFIndex(0), count: count)
        if count > 0 {
            CTRunGetAdvances(run, CFRange(location: 0, length: 0), &glyphAdvances)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &stringIndices)
        }
        advances.append(contentsOf: glyphAdvances.map { Double($0.width) })
        clusters.append(contentsOf: stringIndices)
        let attrs = CTRunGetAttributes(run) as NSDictionary
        let runFont = attrs[kCTFontAttributeName as String] as! CTFont
        runFonts.append(CTFontCopyPostScriptName(runFont) as String)
        _ = CTRunGetImageBounds(run, context, CFRange(location: 0, length: 0))
    }
    return ShapedText(
        line: line,
        glyphCount: glyphCount,
        advances: advances,
        clusters: clusters,
        runFonts: runFonts,
        advance: advance,
        ascent: Double(ascent),
        descent: Double(descent),
        leading: Double(leading),
        inkBounds: CTLineGetImageBounds(line, context)
    )
}

private func fontWithCommonLigatures(_ font: CTFont) -> CTFont {
    let descriptor = CTFontCopyFontDescriptor(font)
    let settings: [[Any]] = [["liga", 1]]
    let updated = CTFontDescriptorCreateCopyWithAttributes(
        descriptor,
        [kCTFontFeatureSettingsAttribute as String: settings] as CFDictionary
    )
    return CTFontCreateWithFontDescriptor(updated, CTFontGetSize(font), nil)
}

private func prefixOffsets(_ text: String, line: CTLine) -> [Double] {
    var boundaries = [0]
    var utf16Index = 0
    for scalar in text.unicodeScalars {
        utf16Index += scalar.value > 0xFFFF ? 2 : 1
        boundaries.append(utf16Index)
    }
    return boundaries.map { index in
        Double(CTLineGetOffsetForStringIndex(line, index, nil))
    }
}

struct MathConstants {
    let hasTable: Bool
    let hasVariantsTable: Bool
    let unitsPerEm: Double
    let scriptPercentScaleDown: Int?
    let axisHeight: Double?
    let fractionRuleThickness: Double?
    let fractionNumeratorGapMin: Double?
    let fractionDenominatorGapMin: Double?
    let superscriptShiftUp: Double?
    let subscriptShiftDown: Double?
    let radicalVerticalGap: Double?
    let radicalRuleThickness: Double?
    let radicalExtraAscender: Double?

    init(font: CTFont) {
        let upem = Double(CTFontGetUnitsPerEm(font))
        unitsPerEm = upem
        guard let data = CTFontCopyTable(font, 0x4D415448, CTFontTableOptions(rawValue: 0)) else {
            hasTable = false
            hasVariantsTable = false
            scriptPercentScaleDown = nil
            axisHeight = nil
            fractionRuleThickness = nil
            fractionNumeratorGapMin = nil
            fractionDenominatorGapMin = nil
            superscriptShiftUp = nil
            subscriptShiftDown = nil
            radicalVerticalGap = nil
            radicalRuleThickness = nil
            radicalExtraAscender = nil
            return
        }
        hasTable = true
        let bytes = [UInt8](Data(referencing: data))
        func u16(_ offset: Int) -> Int? {
            guard offset >= 0, offset + 1 < bytes.count else { return nil }
            return (Int(bytes[offset]) << 8) | Int(bytes[offset + 1])
        }
        func i16(_ offset: Int) -> Int? { u16(offset).map { $0 >= 0x8000 ? $0 - 0x10000 : $0 } }
        func u32(_ offset: Int) -> Int? {
            guard offset >= 0, offset + 3 < bytes.count else { return nil }
            return (Int(bytes[offset]) << 24) | (Int(bytes[offset + 1]) << 16) | (Int(bytes[offset + 2]) << 8) | Int(bytes[offset + 3])
        }
        let constantsOffset = u16(4) ?? 0
        let variantsOffset = u16(8) ?? 0
        hasVariantsTable = variantsOffset > 0
        let parsedScriptScale = u16(constantsOffset)
        func valueRecord(_ index: Int) -> Double? {
            i16(constantsOffset + 8 + index * 4).map { Double($0) / upem * Double(CTFontGetSize(font)) }
        }
        // MathValueRecord numbering starts after the four leading uint16 constants.
        let parsedAxisHeight = valueRecord(1)
        let parsedSuperscriptShiftUp = valueRecord(7)
        let parsedSubscriptShiftDown = valueRecord(4)
        let parsedNumeratorGap = valueRecord(32)
        let parsedRuleThickness = valueRecord(34)
        let parsedDenominatorGap = valueRecord(35)
        let parsedRadicalGap = valueRecord(45)
        let parsedRadicalRule = valueRecord(47)
        let parsedRadicalAscender = valueRecord(48)
        scriptPercentScaleDown = parsedScriptScale
        axisHeight = parsedAxisHeight
        superscriptShiftUp = parsedSuperscriptShiftUp
        subscriptShiftDown = parsedSubscriptShiftDown
        fractionNumeratorGapMin = parsedNumeratorGap
        fractionRuleThickness = parsedRuleThickness
        fractionDenominatorGapMin = parsedDenominatorGap
        radicalVerticalGap = parsedRadicalGap
        radicalRuleThickness = parsedRadicalRule
        radicalExtraAscender = parsedRadicalAscender
        _ = u32
    }
}

private final class MetricCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storedCalls = 0
    private var storedNanoseconds: UInt64 = 0
    func record(nanoseconds: UInt64) { lock.lock(); storedCalls += 1; storedNanoseconds += nanoseconds; lock.unlock() }
    func reset() { lock.lock(); storedCalls = 0; storedNanoseconds = 0; lock.unlock() }
    var snapshot: (calls: Int, nanoseconds: UInt64) { lock.lock(); defer { lock.unlock() }; return (storedCalls, storedNanoseconds) }
}

struct CoreTextLayoutMetrics: FormulaLayoutMetrics, @unchecked Sendable {
    let revision: UInt64
    let fontIdentity: String
    let sizeIdentity: String
    let ascent: Double
    let descent: Double
    let mathAxisHeight: Double
    let fractionRuleThickness: Double
    let fractionNumeratorGap: Double
    let fractionDenominatorGap: Double
    let scriptScale: Double
    let superscriptShiftUp: Double
    let subscriptShiftDown: Double
    let radicalVerticalGap: Double
    let radicalRuleThickness: Double
    let radicalExtraAscender: Double
    let nodeSpacing: Double
    let emptyBranchAdvance: Double
    let slotPadding: Double
    private let font: CTFont
    private let counter = MetricCounter()
    private let fontRegistry = CoreTextFontResourceRegistry()

    init(font: CTFont, revision: UInt64 = 1) {
        self.font = font
        self.revision = revision
        let info = FontInfo(font: font)
        fontIdentity = coreTextFontResourceKey(font)
        sizeIdentity = "\(info.version)-\(decimal(info.size))pt"
        ascent = Double(CTFontGetAscent(font))
        descent = Double(CTFontGetDescent(font))
        let math = MathConstants(font: font)
        mathAxisHeight = math.axisHeight ?? ascent * 0.25
        fractionRuleThickness = math.fractionRuleThickness ?? max(0.5, info.size / 20)
        fractionNumeratorGap = math.fractionNumeratorGapMin ?? info.size * 0.1
        fractionDenominatorGap = math.fractionDenominatorGapMin ?? info.size * 0.1
        scriptScale = Double(math.scriptPercentScaleDown ?? 70) / 100
        superscriptShiftUp = math.superscriptShiftUp ?? ascent * 0.65
        subscriptShiftDown = math.subscriptShiftDown ?? descent + info.size * 0.1
        radicalVerticalGap = math.radicalVerticalGap ?? info.size * 0.1
        radicalRuleThickness = math.radicalRuleThickness ?? fractionRuleThickness
        radicalExtraAscender = math.radicalExtraAscender ?? info.size * 0.08
        nodeSpacing = info.size * 0.08
        emptyBranchAdvance = info.size * 0.4
        slotPadding = info.size * 0.1
        fontRegistry.register(ResolvedFontIdentity(name: fontIdentity), font: font)
    }

    func shape(_ text: String, role: LayoutGlyphRole) -> ResolvedShapedRun {
        let started = DispatchTime.now().uptimeNanoseconds
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        ))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let advance = Double(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let scalars = Array(text.unicodeScalars)
        var utf16Boundaries = [0]
        var utf16Count = 0
        for scalar in scalars {
            utf16Count += scalar.value > 0xFFFF ? 2 : 1
            utf16Boundaries.append(utf16Count)
        }
        func scalarOffset(forUTF16 offset: Int) -> Int {
            if let exact = utf16Boundaries.firstIndex(of: offset) { return exact }
            return utf16Boundaries.lastIndex(where: { $0 < offset }) ?? 0
        }
        var boundaryOffsets = utf16Boundaries.map { utf16Index -> Double in
            Double(CTLineGetOffsetForStringIndex(line, utf16Index, nil))
        }
        if boundaryOffsets.count != scalars.count + 1 { boundaryOffsets = Array(repeating: 0, count: scalars.count + 1) }

        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let requestedName = CTFontCopyPostScriptName(font) as String
        let runs = (CTLineGetGlyphRuns(line) as NSArray) as? [CTRun] ?? []
        var fontRuns: [ResolvedFontRun] = []
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphIDs = Array(repeating: CGGlyph(0), count: count)
            var positions = Array(repeating: CGPoint.zero, count: count)
            var advances = Array(repeating: CGSize.zero, count: count)
            var stringIndices = Array(repeating: CFIndex(0), count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphIDs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &stringIndices)
            let distinctStarts = Array(Set(stringIndices.map { Int($0) })).sorted()
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName as String] as! CTFont
            let runName = CTFontCopyPostScriptName(runFont) as String
            let identity = ResolvedFontIdentity(name: coreTextFontResourceKey(runFont), isFallback: runName != requestedName)
            fontRegistry.register(identity, font: runFont)
            let glyphs = (0..<count).map { index -> ResolvedGlyph in
                let startUTF16 = Int(stringIndices[index])
                let nextUTF16 = distinctStarts.first(where: { $0 > startUTF16 }) ?? utf16Count
                let lower = scalarOffset(forUTF16: startUTF16)
                let upper = max(lower + 1, scalarOffset(forUTF16: nextUTF16))
                return ResolvedGlyph(
                    identifier: UInt32(glyphIDs[index]),
                    position: LayoutPoint(x: Double(positions[index].x), y: -Double(positions[index].y)),
                    advance: LayoutSize(width: Double(advances[index].width), height: Double(advances[index].height)),
                    sourceScalars: ShapedScalarRange(lower, min(scalars.count, upper))
                )
            }
            let lower = glyphs.map { $0.sourceScalars.lowerBound }.min() ?? 0
            let upper = glyphs.map { $0.sourceScalars.upperBound }.max() ?? scalars.count
            fontRuns.append(ResolvedFontRun(font: identity, sourceScalars: ShapedScalarRange(lower, upper), glyphs: glyphs))
        }
        let ink = CTLineGetImageBounds(line, context)
        let result = ResolvedShapedRun(
            text: text,
            advance: advance,
            typographicAscent: Double(ascent),
            typographicDescent: Double(descent),
            inkBounds: LayoutRect(x: Double(ink.minX), y: -Double(ink.maxY), width: Double(ink.width), height: Double(ink.height)),
            fontRuns: fontRuns,
            scalarBoundaryOffsets: boundaryOffsets
        )
        counter.record(nanoseconds: DispatchTime.now().uptimeNanoseconds - started)
        _ = role
        return result
    }

    func resolveRadical(minimumHeight: Double, radicandAscent: Double, radicandDescent: Double,
                        radicandWidth: Double, radical: ResolvedShapedRun) -> RadicalResolution {
        let maximum = max(radical.typographicAscent + radical.typographicDescent, radical.inkBounds.size.height) + radicalExtraAscender
        guard radical.advance > 0 else { return .unsupported(maximumSingleGlyphHeight: maximum) }
        let assembly = ResolvedRadicalAssembly(
            construction: .singleGlyph,
            requestedMinimumHeight: minimumHeight,
            maximumSingleGlyphHeight: maximum,
            minimumHeightSatisfied: minimumHeight <= maximum,
            width: radical.advance + nodeSpacing + radicandWidth,
            ascent: max(radical.typographicAscent, radicandAscent + radicalVerticalGap + radicalRuleThickness + radicalExtraAscender),
            descent: max(radical.typographicDescent, radicandDescent),
            pieces: [ResolvedRadicalPiece(shapedRun: radical, origin: LayoutPoint(x: 0, y: 0))],
            vinculumBounds: LayoutRect(x: radical.advance + nodeSpacing,
                y: -radicandAscent - radicalVerticalGap - radicalRuleThickness,
                width: radicandWidth, height: radicalRuleThickness)
        )
        // STIX MATH variants are present, but this probe does not decode/assemble MathVariants glyphs.
        return .limited(assembly, maximumSingleGlyphHeight: maximum)
    }

    var counters: (calls: Int, nanoseconds: UInt64) { counter.snapshot }
    func resetCounters() { counter.reset() }

    func makeFontResourceLease(for plan: LayoutPlan) throws -> CoreTextFontResourceLease {
        guard plan.layoutBasis.fontIdentity == fontIdentity,
              plan.layoutBasis.sizeIdentity == sizeIdentity,
              plan.layoutBasis.metricsRevision == revision else {
            throw FontResourceLeaseError.layoutBasisMismatch
        }
        let identities = Self.fontIdentities(in: plan)
        var resolved: [ResolvedFontIdentity: CTFont] = [:]
        for identity in identities {
            guard let font = fontRegistry.font(for: identity),
                  coreTextFontResourceKey(font) == identity.name else {
                throw FontResourceLeaseError.missingOrChangedResource(identity.name)
            }
            resolved[identity] = font
        }
        return CoreTextFontResourceLease(layoutBasis: plan.layoutBasis, fonts: resolved)
    }

    private static func fontIdentities(in plan: LayoutPlan) -> Set<ResolvedFontIdentity> {
        var identities = Set<ResolvedFontIdentity>()
        func add(_ shapedRun: ResolvedShapedRun) {
            shapedRun.fontRuns.forEach { identities.insert($0.font) }
        }
        for fragment in plan.fragments {
            if let shapedRun = fragment.shapedRun { add(shapedRun) }
            fragment.radicalAssembly?.pieces.forEach { add($0.shapedRun) }
        }
        return identities
    }
}

final class CoreTextFontResourceLease: @unchecked Sendable {
    let layoutBasis: LayoutBasis
    private let fonts: [ResolvedFontIdentity: CTFont]

    fileprivate init(layoutBasis: LayoutBasis, fonts: [ResolvedFontIdentity: CTFont]) {
        self.layoutBasis = layoutBasis
        self.fonts = fonts
    }

    func font(for identity: ResolvedFontIdentity) -> CTFont? { fonts[identity] }
    var resourceCount: Int { fonts.count }
}

enum FontResourceLeaseError: Error, Equatable {
    case layoutBasisMismatch
    case missingOrChangedResource(String)
}

private final class CoreTextFontResourceRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var fonts: [ResolvedFontIdentity: CTFont] = [:]

    func register(_ identity: ResolvedFontIdentity, font: CTFont) {
        lock.lock()
        fonts[identity] = font
        lock.unlock()
    }

    func font(for identity: ResolvedFontIdentity) -> CTFont? {
        lock.lock()
        defer { lock.unlock() }
        return fonts[identity]
    }
}

func coreTextFontResourceKey(_ font: CTFont) -> String {
    let postScript = CTFontCopyPostScriptName(font) as String
    let fullName = (CTFontCopyName(font, kCTFontFullNameKey) as String?) ?? postScript
    let version = (CTFontCopyName(font, kCTFontVersionNameKey) as String?) ?? "unknown"
    let size = String(format: "%.6f", Double(CTFontGetSize(font)))
    let unitsPerEm = CTFontGetUnitsPerEm(font)
    let url = (CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL)?.absoluteString ?? "unavailable"
    let variation = stableDescriptorValue(CTFontCopyAttribute(font, kCTFontVariationAttribute))
    let features = stableDescriptorValue(CTFontCopyAttribute(font, kCTFontFeatureSettingsAttribute))
    let traits = CTFontGetSymbolicTraits(font).rawValue
    return "ctfont|ps=\(postScript)|full=\(fullName)|version=\(version)|size=\(size)|upem=\(unitsPerEm)|traits=\(traits)|url=\(url)|variation=\(variation)|features=\(features)"
}

private func stableDescriptorValue(_ value: CFTypeRef?) -> String {
    guard let value else { return "none" }
    if let dictionary = value as? NSDictionary {
        return dictionary.allKeys
            .sorted { String(describing: $0) < String(describing: $1) }
            .map { "\(String(describing: $0)):\(stableValue(dictionary[$0] as Any))" }
            .joined(separator: ",")
    }
    if let array = value as? NSArray {
        return array.map { stableValue($0) }.joined(separator: ",")
    }
    return stableValue(value)
}

private func stableValue(_ value: Any) -> String {
    if let url = value as? URL { return url.absoluteString }
    if let data = value as? Data { return data.base64EncodedString() }
    return String(describing: value)
}

private struct CountingFixedMetrics: FormulaLayoutMetrics, @unchecked Sendable {
    private let fixed = FixedLayoutMetrics()
    private let counter = MetricCounter()
    var revision: UInt64 { fixed.revision }
    var fontIdentity: String { fixed.fontIdentity }
    var sizeIdentity: String { fixed.sizeIdentity }
    var ascent: Double { fixed.ascent }
    var descent: Double { fixed.descent }
    var mathAxisHeight: Double { fixed.mathAxisHeight }
    var fractionRuleThickness: Double { fixed.fractionRuleThickness }
    var fractionNumeratorGap: Double { fixed.fractionNumeratorGap }
    var fractionDenominatorGap: Double { fixed.fractionDenominatorGap }
    var scriptScale: Double { fixed.scriptScale }
    var superscriptShiftUp: Double { fixed.superscriptShiftUp }
    var subscriptShiftDown: Double { fixed.subscriptShiftDown }
    var radicalVerticalGap: Double { fixed.radicalVerticalGap }
    var radicalRuleThickness: Double { fixed.radicalRuleThickness }
    var radicalExtraAscender: Double { fixed.radicalExtraAscender }
    var nodeSpacing: Double { fixed.nodeSpacing }
    var emptyBranchAdvance: Double { fixed.emptyBranchAdvance }
    var slotPadding: Double { fixed.slotPadding }
    func shape(_ text: String, role: LayoutGlyphRole) -> ResolvedShapedRun {
        counter.record(nanoseconds: 0)
        return fixed.shape(text, role: role)
    }
    func resolveRadical(minimumHeight: Double, radicandAscent: Double, radicandDescent: Double,
                        radicandWidth: Double, radical: ResolvedShapedRun) -> RadicalResolution {
        fixed.resolveRadical(minimumHeight: minimumHeight, radicandAscent: radicandAscent,
            radicandDescent: radicandDescent, radicandWidth: radicandWidth, radical: radical)
    }
    var calls: Int { counter.snapshot.calls }
    func resetCounters() { counter.reset() }
}

private func escaped(_ value: String) -> String { value.replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n") }
private func joined(_ values: [Double]) -> String { values.map { decimal($0) }.joined(separator: ";") }
private func joined(_ values: [Int]) -> String { values.map(String.init).joined(separator: ";") }
private func rect(_ value: CGRect) -> String { "\(decimal(value.origin.x))/\(decimal(value.origin.y))/\(decimal(value.width))/\(decimal(value.height))" }
private func rect(_ value: LayoutRect) -> String { "\(decimal(value.minX))/\(decimal(value.minY))/\(decimal(value.size.width))/\(decimal(value.size.height))" }
private func decimal(_ value: Double, _ precision: Int = 3) -> String { String(format: "%.*f", precision, value) }
private func optional(_ value: Double?) -> String { value.map { decimal($0) } ?? "nil" }
private func ms(_ value: Double) -> String { decimal(value * 1_000) }
private func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
