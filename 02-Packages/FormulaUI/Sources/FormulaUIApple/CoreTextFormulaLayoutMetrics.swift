#if canImport(CoreText) && canImport(CoreGraphics)
import CoreGraphics
import CoreText
import Foundation
import FormulaUI

/// A plan and the short-lived platform font resources needed to draw it.
public struct CoreTextFormulaLayout: Sendable {
    public let plan: LayoutPlan
    public let fontResources: CoreTextFontResourceLease

    fileprivate init(plan: LayoutPlan, fontResources: CoreTextFontResourceLease) {
        self.plan = plan
        self.fontResources = fontResources
    }
}

/// CoreText shaping and OpenType MATH metrics for one host-provided font configuration.
/// The caller owns `revision` and must change it when the font or fallback configuration changes.
public final class CoreTextFormulaLayoutMetrics: FormulaLayoutMetrics, @unchecked Sendable {
    public let revision: UInt64
    public let fontIdentity: String
    public let sizeIdentity: String
    public let ascent: Double
    public let descent: Double
    public let mathAxisHeight: Double
    public let fractionRuleThickness: Double
    public let fractionNumeratorGap: Double
    public let fractionDenominatorGap: Double
    public let scriptScale: Double
    public let superscriptShiftUp: Double
    public let subscriptShiftDown: Double
    public let radicalVerticalGap: Double
    public let radicalRuleThickness: Double
    public let radicalExtraAscender: Double
    public let nodeSpacing: Double
    public let emptyBranchAdvance: Double
    public let slotPadding: Double
    public let mathConstants: FormulaMathConstants

    private struct ShapeCacheKey: Hashable {
        let text: String
        let role: LayoutGlyphRole
    }

    private struct CachedShapeResult {
        let run: ResolvedShapedRun
        let fonts: [ResolvedFontIdentity: CTFont]
    }

    private let primaryFont: CTFont
    private let radicalFont: CTFont?
    private let radicalFontIdentity: String?
    private let primaryMathMetrics: OpenTypeMathMetrics
    private let lock = NSRecursiveLock()
    private var isCapturingPlanResources = false
    private var capturedFonts: [ResolvedFontIdentity: CTFont] = [:]
    private var fallbackMathMetrics: [ResolvedFontIdentity: OpenTypeMathMetrics] = [:]
    private var shapeCache: [ShapeCacheKey: CachedShapeResult] = [:]

    public init(
        font: CTFont,
        revision: UInt64,
        radicalGlyphScale: Double = 1,
        radicalVerticalGapScale: Double = 1,
        radicalExtraAscenderScale: Double = 1
    ) {
        primaryFont = font
        self.revision = revision
        fontIdentity = Self.resourceIdentity(for: font)
        if radicalGlyphScale.isFinite, radicalGlyphScale > 0, radicalGlyphScale != 1 {
            let scaledFont = CTFontCreateCopyWithAttributes(
                font, CTFontGetSize(font) * CGFloat(radicalGlyphScale), nil, nil
            )
            radicalFont = scaledFont
            radicalFontIdentity = "\(Self.resourceIdentity(for: scaledFont))|radical-scale-\(radicalGlyphScale)"
        } else {
            radicalFont = nil
            radicalFontIdentity = nil
        }
        sizeIdentity = "\(Self.number(CTFontGetSize(font)))|\(CTFontGetUnitsPerEm(font))upem"
        let size = Double(CTFontGetSize(font))
        ascent = Double(CTFontGetAscent(font))
        descent = Double(CTFontGetDescent(font))
        let math = OpenTypeMathMetrics(font: font)
        primaryMathMetrics = math
        mathAxisHeight = math.axisHeight ?? ascent * 0.25
        fractionRuleThickness = math.fractionRuleThickness ?? max(0.5, size / 20)
        fractionNumeratorGap = math.fractionNumeratorGap ?? size * 0.1
        fractionDenominatorGap = math.fractionDenominatorGap ?? size * 0.1
        scriptScale = Double(math.scriptPercentScaleDown ?? 70) / 100
        superscriptShiftUp = math.superscriptShiftUp ?? ascent * 0.65
        subscriptShiftDown = math.subscriptShiftDown ?? descent + size * 0.1
        radicalVerticalGap = (math.radicalVerticalGap ?? size * 0.1) * max(0, radicalVerticalGapScale)
        radicalRuleThickness = math.radicalRuleThickness ?? fractionRuleThickness
        radicalExtraAscender = (math.radicalExtraAscender ?? size * 0.08) * max(0, radicalExtraAscenderScale)
        nodeSpacing = size * 0.08
        emptyBranchAdvance = size * 0.4
        slotPadding = size * 0.1
        mathConstants = FormulaMathConstants(
            scriptScriptScale: Double(math.scriptScriptPercentScaleDown ?? 55) / 100,
            displayOperatorMinHeight: math.displayOperatorMinHeight ?? size * 1.45,
            superscriptShiftUpCramped: math.superscriptShiftUpCramped ?? superscriptShiftUp * 0.72,
            superscriptBottomMin: math.superscriptBottomMin ?? size * 0.12,
            superscriptBaselineDropMax: math.superscriptBaselineDropMax ?? ascent * 0.45,
            subscriptTopMax: math.subscriptTopMax ?? ascent * 0.5,
            subscriptBaselineDropMin: math.subscriptBaselineDropMin ?? size * 0.05,
            subSuperscriptGapMin: math.subSuperscriptGapMin ?? max(2, fractionRuleThickness * 4),
            superscriptBottomMaxWithSubscript: math.superscriptBottomMaxWithSubscript ?? ascent * 0.5,
            spaceAfterScript: math.spaceAfterScript ?? size * 0.04,
            upperLimitGapMin: math.upperLimitGapMin ?? size * 0.15,
            upperLimitBaselineRiseMin: math.upperLimitBaselineRiseMin ?? size * 0.3,
            lowerLimitGapMin: math.lowerLimitGapMin ?? size * 0.15,
            lowerLimitBaselineDropMin: math.lowerLimitBaselineDropMin ?? size * 0.6,
            fractionNumeratorShiftUp: math.fractionNumeratorShiftUp ?? ascent * 0.6,
            fractionNumeratorDisplayStyleShiftUp: math.fractionNumeratorDisplayStyleShiftUp ?? ascent * 0.85,
            fractionDenominatorShiftDown: math.fractionDenominatorShiftDown ?? ascent * 0.6,
            fractionDenominatorDisplayStyleShiftDown: math.fractionDenominatorDisplayStyleShiftDown ?? ascent * 0.85,
            fractionNumeratorDisplayStyleGap: math.fractionNumeratorDisplayStyleGap ?? fractionNumeratorGap * 3,
            fractionDenominatorDisplayStyleGap: math.fractionDenominatorDisplayStyleGap ?? fractionDenominatorGap * 3,
            radicalDisplayStyleVerticalGap: (math.radicalDisplayStyleVerticalGap ?? radicalVerticalGap * 2) * max(0, radicalVerticalGapScale),
            radicalKernBeforeDegree: math.radicalKernBeforeDegree ?? size * 0.25,
            radicalKernAfterDegree: math.radicalKernAfterDegree ?? -size * 0.5,
            radicalDegreeBottomRaisePercent: Double(math.radicalDegreeBottomRaisePercent ?? 65)
        )
    }

    /// Builds a Plan and captures only the primary/fallback CTFonts used by that Plan.
    /// The returned lease retains those resources for as long as drawing needs them.
    public func makeLayout(
        using buildPlan: (any FormulaLayoutMetrics) throws -> LayoutPlan
    ) throws -> CoreTextFormulaLayout {
        lock.lock()
        guard !isCapturingPlanResources else {
            lock.unlock()
            throw CoreTextFontResourceError.resourceCaptureAlreadyActive
        }
        defer {
            isCapturingPlanResources = false
            capturedFonts.removeAll(keepingCapacity: false)
            lock.unlock()
        }
        capturedFonts.removeAll(keepingCapacity: true)
        isCapturingPlanResources = true

        let plan = try buildPlan(self)
        guard plan.layoutBasis.fontIdentity == fontIdentity,
              plan.layoutBasis.sizeIdentity == sizeIdentity,
              plan.layoutBasis.metricsRevision == revision else {
            throw CoreTextFontResourceError.layoutBasisMismatch
        }

        let identities = Self.fontIdentities(in: plan)
        var resources: [ResolvedFontIdentity: CTFont] = [:]
        for identity in identities {
            guard let font = capturedFonts[identity],
                  identity.name == Self.resourceIdentity(for: font)
                    || identity.name.hasPrefix(Self.resourceIdentity(for: font) + "|radical-scale-") else {
                throw CoreTextFontResourceError.missingOrChangedResource
            }
            resources[identity] = font
        }
        let lease = CoreTextFontResourceLease(layoutBasis: plan.layoutBasis, fonts: resources)
        return CoreTextFormulaLayout(plan: plan, fontResources: lease)
    }

    public func shape(_ text: String, role: LayoutGlyphRole) -> ResolvedShapedRun {
        lock.lock()
        defer { lock.unlock() }

        let cacheKey = ShapeCacheKey(text: text, role: role)
        if let cached = shapeCache[cacheKey] {
            if isCapturingPlanResources {
                for (identity, font) in cached.fonts {
                    capturedFonts[identity] = font
                }
            }
            return cached.run
        }

        // Keep Formula's authoring text untouched, but shape mathematical
        // symbols with the italic Unicode math alphabet used by the font.
        // This mirrors the legacy eMathica typography while keeping the
        // conversion strictly inside the presentation adapter.
        let shapingText = Self.shapingText(text, role: role)
        let shapingFont = role == .radical ? radicalFont ?? primaryFont : primaryFont
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: shapingText,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): shapingFont]
        ))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let advance = Double(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let scalars = Array(shapingText.unicodeScalars)
        var utf16Boundaries = [0]
        var utf16Count = 0
        for scalar in scalars {
            utf16Count += scalar.value > 0xFFFF ? 2 : 1
            utf16Boundaries.append(utf16Count)
        }
        let scalarBoundaryOffsets = utf16Boundaries.map { index in
            Double(CTLineGetOffsetForStringIndex(line, index, nil))
        }

        let runs = (CTLineGetGlyphRuns(line) as NSArray) as? [CTRun] ?? []
        let runData: [(CTRun, CTFont, [CGGlyph], [CGPoint], [CGSize], [CFIndex])] = runs.compactMap { run in
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { return nil }
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            var glyphs = Array(repeating: CGGlyph(0), count: count)
            var positions = Array(repeating: CGPoint.zero, count: count)
            var advances = Array(repeating: CGSize.zero, count: count)
            var stringIndices = Array(repeating: CFIndex(0), count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &stringIndices)
            return (run, runFont, glyphs, positions, advances, stringIndices)
        }
        let clusterStarts = Set(runData.flatMap { $0.5.map { Int($0) } }).sorted()

        func scalarOffset(forUTF16 offset: Int) -> Int {
            if let exact = utf16Boundaries.firstIndex(of: offset) { return exact }
            return utf16Boundaries.lastIndex(where: { $0 < offset }) ?? 0
        }

        var fontRuns: [ResolvedFontRun] = []
        var runFonts: [ResolvedFontIdentity: CTFont] = [:]
        for (_, runFont, glyphIDs, positions, glyphAdvances, stringIndices) in runData {
            let baseIdentityName = Self.resourceIdentity(for: runFont)
            let identityName = role == .radical && radicalFont != nil
                ? radicalFontIdentity ?? baseIdentityName
                : baseIdentityName
            let identity = ResolvedFontIdentity(name: identityName, isFallback: identityName != fontIdentity)
            runFonts[identity] = runFont
            if isCapturingPlanResources { capturedFonts[identity] = runFont }

            let glyphs = glyphIDs.indices.map { index -> ResolvedGlyph in
                let startUTF16 = Int(stringIndices[index])
                let nextUTF16 = clusterStarts.first(where: { $0 > startUTF16 }) ?? utf16Count
                let lower = scalarOffset(forUTF16: startUTF16)
                let upper = min(scalars.count, max(lower + 1, scalarOffset(forUTF16: nextUTF16)))
                return ResolvedGlyph(
                    identifier: UInt32(glyphIDs[index]),
                    position: LayoutPoint(x: Double(positions[index].x), y: -Double(positions[index].y)),
                    advance: LayoutSize(width: Double(glyphAdvances[index].width), height: Double(glyphAdvances[index].height)),
                    sourceScalars: ShapedScalarRange(lower, upper)
                )
            }
            let lower = glyphs.map { $0.sourceScalars.lowerBound }.min() ?? 0
            let upper = glyphs.map { $0.sourceScalars.upperBound }.max() ?? scalars.count
            fontRuns.append(ResolvedFontRun(font: identity, sourceScalars: ShapedScalarRange(lower, upper), glyphs: glyphs))
        }

        let ink = CTLineGetImageBounds(line, nil)
        _ = leading
        let shaped = ResolvedShapedRun(
            text: text,
            advance: advance,
            typographicAscent: Double(ascent),
            typographicDescent: Double(descent),
            inkBounds: LayoutRect(x: Double(ink.minX), y: -Double(ink.maxY), width: Double(ink.width), height: Double(ink.height)),
            fontRuns: fontRuns,
            scalarBoundaryOffsets: scalarBoundaryOffsets
        )
        shapeCache[cacheKey] = CachedShapeResult(run: shaped, fonts: runFonts)
        return shaped
    }

    public func italicsCorrection(for glyph: ResolvedGlyph, in fontIdentity: ResolvedFontIdentity) -> Double {
        guard glyph.identifier <= UInt32(UInt16.max) else { return 0 }
        lock.lock()
        defer { lock.unlock() }
        guard let math = mathMetrics(for: fontIdentity) else { return 0 }
        return math.italicsCorrection[UInt16(glyph.identifier)] ?? 0
    }

    public func topAccentAttachment(for glyph: ResolvedGlyph, in fontIdentity: ResolvedFontIdentity) -> Double? {
        guard glyph.identifier <= UInt32(UInt16.max) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let math = mathMetrics(for: fontIdentity) else { return nil }
        return math.topAccentAttachment[UInt16(glyph.identifier)]
    }

    public func resolveHorizontalGlyphStretch(
        _ glyph: ResolvedShapedRun,
        minimumWidth: Double
    ) -> ResolvedVerticalGlyphStretch? {
        guard minimumWidth.isFinite, minimumWidth >= 0,
              glyph.fontRuns.count == 1, glyph.fontRuns[0].glyphs.count == 1,
              let fontRun = glyph.fontRuns.first,
              let baseGlyph = fontRun.glyphs.first else { return nil }
        lock.lock()
        defer { lock.unlock() }

        guard let (font, math) = fontAndMathMetrics(for: fontRun.font),
              let construction = math.variants?.horizontalConstruction(for: UInt16(truncatingIfNeeded: baseGlyph.identifier)) else {
            return nil
        }
        let factor = Double(CTFontGetSize(font)) / Double(max(1, CTFontGetUnitsPerEm(font)))
        guard factor.isFinite, factor > 0 else { return nil }
        let variants = construction.variants.sorted { $0.advance < $1.advance }
        if let selected = variants.first(where: { Double($0.advance) * factor >= minimumWidth }),
           let run = shapedGlyph(selected.glyph, label: glyph.text, font: font, identity: fontRun.font) {
            let extent = Double(selected.advance) * factor
            return ResolvedVerticalGlyphStretch(
                construction: .variantGlyph,
                requestedMinimumHeight: minimumWidth,
                extent: extent,
                advance: run.advance,
                minimumHeightSatisfied: extent >= minimumWidth,
                pieces: [ResolvedRadicalPiece(shapedRun: run, origin: LayoutPoint(x: 0, y: 0))]
            )
        }
        if let assembly = construction.assembly,
           let resolved = resolveHorizontalAssembly(
               assembly, requestedWidth: minimumWidth,
               minimumConnectorOverlap: Double(math.variants?.minimumConnectorOverlap ?? 0) * factor,
               factor: factor, font: font, identity: fontRun.font, label: glyph.text
           ) {
            return resolved
        }
        guard let last = variants.last,
              let run = shapedGlyph(last.glyph, label: glyph.text, font: font, identity: fontRun.font) else { return nil }
        let extent = Double(last.advance) * factor
        return ResolvedVerticalGlyphStretch(
            construction: .variantGlyph,
            requestedMinimumHeight: minimumWidth,
            extent: extent,
            advance: run.advance,
            minimumHeightSatisfied: extent >= minimumWidth,
            pieces: [ResolvedRadicalPiece(shapedRun: run, origin: LayoutPoint(x: 0, y: 0))]
        )
    }

    private func mathMetrics(for identity: ResolvedFontIdentity) -> OpenTypeMathMetrics? {
        fontAndMathMetrics(for: identity)?.1
    }

    private func fontAndMathMetrics(for identity: ResolvedFontIdentity) -> (CTFont, OpenTypeMathMetrics)? {
        if identity.name == fontIdentity {
            return (primaryFont, primaryMathMetrics)
        }
        if let captured = capturedFonts[identity] {
            if let cached = fallbackMathMetrics[identity] {
                return (captured, cached)
            }
            let parsed = OpenTypeMathMetrics(font: captured)
            fallbackMathMetrics[identity] = parsed
            return (captured, parsed)
        }
        return nil
    }

    public func resolveVerticalGlyphStretch(
        _ glyph: ResolvedShapedRun,
        minimumHeight: Double
    ) -> ResolvedVerticalGlyphStretch? {
        guard minimumHeight.isFinite, minimumHeight >= 0,
              glyph.fontRuns.count == 1, glyph.fontRuns[0].glyphs.count == 1,
              let fontRun = glyph.fontRuns.first,
              let baseGlyph = fontRun.glyphs.first else { return nil }
        lock.lock()
        defer { lock.unlock() }

        let font: CTFont
        let math: OpenTypeMathMetrics
        if let resolved = fontAndMathMetrics(for: fontRun.font) {
            font = resolved.0
            math = resolved.1
        } else {
            return nil
        }
        guard let construction = math.variants?.construction(for: UInt16(truncatingIfNeeded: baseGlyph.identifier)) else {
            return nil
        }

        let factor = Double(CTFontGetSize(font)) / Double(max(1, CTFontGetUnitsPerEm(font)))
        guard factor.isFinite, factor > 0 else { return nil }
        let variants = construction.variants.sorted { $0.advance < $1.advance }
        if let selected = variants.first(where: { Double($0.advance) * factor >= minimumHeight }),
           let run = shapedGlyph(selected.glyph, label: glyph.text, font: font, identity: fontRun.font) {
            let extent = Double(selected.advance) * factor
            return ResolvedVerticalGlyphStretch(
                construction: .variantGlyph,
                requestedMinimumHeight: minimumHeight,
                extent: extent,
                advance: run.advance,
                minimumHeightSatisfied: extent >= minimumHeight,
                pieces: [ResolvedRadicalPiece(shapedRun: run, origin: centeredGlyphOrigin(run))]
            )
        }

        if let assembly = construction.assembly,
           let resolved = resolveAssembly(assembly, requestedHeight: minimumHeight,
                                          minimumConnectorOverlap: Double(math.variants?.minimumConnectorOverlap ?? 0) * factor,
                                          factor: factor, font: font, identity: fontRun.font,
                                          label: glyph.text) {
            return resolved
        }

        guard let last = variants.last,
              let run = shapedGlyph(last.glyph, label: glyph.text, font: font, identity: fontRun.font) else { return nil }
        let extent = Double(last.advance) * factor
        return ResolvedVerticalGlyphStretch(
            construction: .variantGlyph,
            requestedMinimumHeight: minimumHeight,
            extent: extent,
            advance: run.advance,
            minimumHeightSatisfied: extent >= minimumHeight,
            pieces: [ResolvedRadicalPiece(shapedRun: run, origin: centeredGlyphOrigin(run))]
        )
    }

    private static func shapingText(_ text: String, role: LayoutGlyphRole) -> String {
        guard role == .symbol else { return text }
        let italicScalars = text.unicodeScalars.map { scalar -> UnicodeScalar in
            let value = scalar.value
            switch value {
            case 0x41...0x5A: // A...Z
                return UnicodeScalar(0x1D434 + value - 0x41)!
            case 0x61...0x67: // a...g
                return UnicodeScalar(0x1D44E + value - 0x61)!
            case 0x68: // Mathematical italic h uses the legacy U+210E character.
                return UnicodeScalar(0x210E)!
            case 0x69...0x7A: // i...z
                return UnicodeScalar(0x1D44E + value - 0x61)!
            case 0x03B1...0x03C9: // α...ω (includes λ -> U+1D706)
                return UnicodeScalar(0x1D6FC + value - 0x03B1)!
            default:
                return scalar
            }
        }
        return String(String.UnicodeScalarView(italicScalars))
    }

    public func resolveRadical(
        minimumHeight: Double,
        radicandAscent: Double,
        radicandDescent: Double,
        radicandWidth: Double,
        radical: ResolvedShapedRun
    ) -> RadicalResolution {
        if let stretch = resolveVerticalGlyphStretch(radical, minimumHeight: minimumHeight),
           let first = stretch.pieces.first {
            let targetAscent = radicandAscent + radicalVerticalGap + radicalRuleThickness + radicalExtraAscender
            let targetDescent = radicandDescent
            let ascent = max(targetAscent, (stretch.extent + targetAscent - targetDescent) / 2)
            let descent = max(targetDescent, stretch.extent - ascent)
            let centeredY = (descent - ascent) / 2
            let pieces = stretch.pieces.map { piece in
                ResolvedRadicalPiece(shapedRun: piece.shapedRun,
                    origin: LayoutPoint(x: piece.origin.x, y: piece.origin.y + centeredY))
            }
            let radicandOriginX = stretch.advance + nodeSpacing
            let ruleStart = radicalRuleStart(pieces: pieces, radicandOriginX: radicandOriginX,
                                             radicalRuleThickness: radicalRuleThickness)
            let ruleY = radicalVinculumY(pieces: pieces, radicandAscent: radicandAscent,
                                         radicalRuleThickness: radicalRuleThickness)
            let assembly = ResolvedRadicalAssembly(
                construction: stretch.construction,
                requestedMinimumHeight: minimumHeight,
                maximumSingleGlyphHeight: nil,
                minimumHeightSatisfied: stretch.minimumHeightSatisfied,
                width: stretch.advance + nodeSpacing + radicandWidth,
                ascent: ascent,
                descent: descent,
                pieces: pieces,
                vinculumBounds: LayoutRect(
                    x: ruleStart,
                    y: ruleY,
                    width: max(0, radicandOriginX + radicandWidth - ruleStart),
                    height: radicalRuleThickness
                ),
                radicandOriginX: radicandOriginX
            )
            _ = first
            if stretch.minimumHeightSatisfied {
                return .assembled(assembly)
            }
            return .limited(assembly, maximumSingleGlyphHeight: stretch.extent)
        }

        let glyphHeight = max(radical.typographicAscent + radical.typographicDescent, radical.inkBounds.size.height)
        let maximum = glyphHeight + radicalExtraAscender
        guard radical.advance > 0 else { return .unsupported(maximumSingleGlyphHeight: maximum) }
        let pieces = [ResolvedRadicalPiece(shapedRun: radical, origin: LayoutPoint(x: 0, y: 0))]
        let radicandOriginX = radical.advance + nodeSpacing
        let ruleStart = radicalRuleStart(pieces: pieces, radicandOriginX: radicandOriginX,
                                         radicalRuleThickness: radicalRuleThickness)
        let ruleY = radicalVinculumY(pieces: pieces, radicandAscent: radicandAscent,
                                     radicalRuleThickness: radicalRuleThickness)
        let assembly = ResolvedRadicalAssembly(
            construction: .singleGlyph,
            requestedMinimumHeight: minimumHeight,
            maximumSingleGlyphHeight: maximum,
            minimumHeightSatisfied: minimumHeight <= maximum,
            width: radical.advance + nodeSpacing + radicandWidth,
            ascent: max(radical.typographicAscent, radicandAscent + radicalVerticalGap + radicalRuleThickness + radicalExtraAscender),
            descent: max(radical.typographicDescent, radicandDescent),
            pieces: pieces,
            vinculumBounds: LayoutRect(
                x: ruleStart,
                y: ruleY,
                width: max(0, radicandOriginX + radicandWidth - ruleStart),
                height: radicalRuleThickness
            ),
            radicandOriginX: radicandOriginX
        )
        return .limited(assembly, maximumSingleGlyphHeight: maximum)
    }

    private func shapedGlyph(
        _ identifier: UInt16,
        label: String,
        font: CTFont,
        identity: ResolvedFontIdentity
    ) -> ResolvedShapedRun? {
        guard UInt64(identifier) < UInt64(CTFontGetGlyphCount(font)) else { return nil }
        var glyph = CGGlyph(identifier)
        var bounds = CGRect.zero
        var advance = CGSize.zero
        _ = CTFontGetBoundingRectsForGlyphs(font, .default, &glyph, &bounds, 1)
        _ = CTFontGetAdvancesForGlyphs(font, .default, &glyph, &advance, 1)
        guard [bounds.minX, bounds.minY, bounds.width, bounds.height,
               advance.width, advance.height].allSatisfy({ $0.isFinite }) else { return nil }
        let glyphValue = ResolvedGlyph(
            identifier: UInt32(identifier), position: LayoutPoint(x: 0, y: 0),
            advance: LayoutSize(width: Double(advance.width), height: Double(advance.height)),
            sourceScalars: ShapedScalarRange(0, label.unicodeScalars.count)
        )
        return ResolvedShapedRun(
            text: label,
            advance: Double(advance.width),
            typographicAscent: Double(CTFontGetAscent(font)),
            typographicDescent: Double(CTFontGetDescent(font)),
            inkBounds: LayoutRect(x: Double(bounds.minX), y: -Double(bounds.maxY),
                                  width: Double(bounds.width), height: Double(bounds.height)),
            fontRuns: [ResolvedFontRun(font: identity,
                sourceScalars: ShapedScalarRange(0, label.unicodeScalars.count), glyphs: [glyphValue])],
            scalarBoundaryOffsets: [0, Double(advance.width)]
        )
    }

    private func centeredGlyphOrigin(_ run: ResolvedShapedRun) -> LayoutPoint {
        LayoutPoint(x: 0, y: -(run.inkBounds.minY + run.inkBounds.maxY) / 2)
    }

    private func resolveAssembly(
        _ source: [OpenTypeMathGlyphPart],
        requestedHeight: Double,
        minimumConnectorOverlap: Double,
        factor: Double,
        font: CTFont,
        identity: ResolvedFontIdentity,
        label: String
    ) -> ResolvedVerticalGlyphStretch? {
        guard !source.isEmpty, requestedHeight.isFinite, requestedHeight >= 0,
              minimumConnectorOverlap.isFinite, minimumConnectorOverlap >= 0 else { return nil }
        let hasExtender = source.contains(where: \.isExtender)
        let repeatCounts = hasExtender ? Array(0...128) : [0]

        for repeatCount in repeatCounts {
            var expanded: [OpenTypeMathGlyphPart] = []
            for part in source {
                if part.isExtender {
                    if repeatCount > 0 { expanded.append(contentsOf: repeatElement(part, count: repeatCount)) }
                } else {
                    expanded.append(part)
                }
            }
            guard !expanded.isEmpty else { continue }
            var runs: [ResolvedShapedRun] = []
            var valid = true
            for part in expanded {
                guard let run = shapedGlyph(part.glyph, label: label, font: font, identity: identity) else {
                    valid = false
                    break
                }
                runs.append(run)
            }
            guard valid else { continue }

            let advances = expanded.map { Double($0.fullAdvance) * factor }
            let caps = zip(expanded, expanded.dropFirst()).map { previous, next in
                min(Double(previous.endConnectorLength), Double(next.startConnectorLength)) * factor
            }
            guard caps.allSatisfy({ $0 + 1e-9 >= minimumConnectorOverlap }) else { continue }
            let totalAdvance = advances.reduce(0, +)
            let minimumExtent = totalAdvance - caps.reduce(0, +)
            let maximumExtent = totalAdvance - minimumConnectorOverlap * Double(caps.count)
            guard maximumExtent + 1e-9 >= requestedHeight else { continue }

            let extent = max(requestedHeight, minimumExtent)
            var overlaps = Array(repeating: minimumConnectorOverlap, count: caps.count)
            var extraOverlap = max(0, totalAdvance - extent - overlaps.reduce(0, +))
            var active = caps.indices.filter { caps[$0] > minimumConnectorOverlap + 1e-9 }
            while extraOverlap > 1e-9 && !active.isEmpty {
                let share = extraOverlap / Double(active.count)
                var consumed = 0.0
                var remaining: [Int] = []
                for index in active {
                    let addition = min(share, caps[index] - overlaps[index])
                    overlaps[index] += addition
                    consumed += addition
                    if caps[index] - overlaps[index] > 1e-9 { remaining.append(index) }
                }
                guard consumed > 1e-9 else { break }
                extraOverlap -= consumed
                active = remaining
            }
            guard extraOverlap <= 1e-6 else { continue }

            var stackOffsets = [0.0]
            for index in 1..<expanded.count {
                stackOffsets.append(stackOffsets[index - 1] + advances[index - 1] - overlaps[index - 1])
            }
            let maximumWidth = runs.map(\.advance).max() ?? 0
            // OpenType vertical GlyphAssembly records are ordered bottom-to-top.
            // LayoutPlan uses y-down coordinates, so the first (bottom) piece starts
            // at the larger y edge and subsequent pieces move toward smaller y.
            let bottom = extent / 2
            let pieces = zip(zip(expanded, runs), stackOffsets).map { entry, offset -> ResolvedRadicalPiece in
                let (part, run) = entry
                let partCenterY = bottom - offset - Double(part.fullAdvance) * factor / 2
                let inkCenterY = (run.inkBounds.minY + run.inkBounds.maxY) / 2
                return ResolvedRadicalPiece(
                    shapedRun: run,
                    origin: LayoutPoint(x: (maximumWidth - run.advance) / 2, y: partCenterY - inkCenterY)
                )
            }
            return ResolvedVerticalGlyphStretch(
                construction: .glyphAssembly,
                requestedMinimumHeight: requestedHeight,
                extent: extent,
                advance: maximumWidth,
                minimumHeightSatisfied: extent + 1e-9 >= requestedHeight,
                pieces: pieces
            )
        }
        return nil
    }

    private func resolveHorizontalAssembly(
        _ source: [OpenTypeMathGlyphPart],
        requestedWidth: Double,
        minimumConnectorOverlap: Double,
        factor: Double,
        font: CTFont,
        identity: ResolvedFontIdentity,
        label: String
    ) -> ResolvedVerticalGlyphStretch? {
        guard !source.isEmpty, requestedWidth.isFinite, requestedWidth >= 0,
              minimumConnectorOverlap.isFinite, minimumConnectorOverlap >= 0 else { return nil }
        let hasExtender = source.contains(where: \.isExtender)
        let repeatCounts = hasExtender ? Array(0...128) : [0]

        for repeatCount in repeatCounts {
            var expanded: [OpenTypeMathGlyphPart] = []
            for part in source {
                if part.isExtender {
                    if repeatCount > 0 { expanded.append(contentsOf: repeatElement(part, count: repeatCount)) }
                } else {
                    expanded.append(part)
                }
            }
            guard !expanded.isEmpty else { continue }
            var runs: [ResolvedShapedRun] = []
            var valid = true
            for part in expanded {
                guard let run = shapedGlyph(part.glyph, label: label, font: font, identity: identity) else {
                    valid = false
                    break
                }
                runs.append(run)
            }
            guard valid else { continue }

            let advances = expanded.map { Double($0.fullAdvance) * factor }
            let caps = zip(expanded, expanded.dropFirst()).map { previous, next in
                min(Double(previous.endConnectorLength), Double(next.startConnectorLength)) * factor
            }
            guard caps.allSatisfy({ $0 + 1e-9 >= minimumConnectorOverlap }) else { continue }
            let totalAdvance = advances.reduce(0, +)
            let minimumExtent = totalAdvance - caps.reduce(0, +)
            let maximumExtent = totalAdvance - minimumConnectorOverlap * Double(caps.count)
            guard maximumExtent + 1e-9 >= requestedWidth else { continue }

            let extent = max(requestedWidth, minimumExtent)
            var overlaps = Array(repeating: minimumConnectorOverlap, count: caps.count)
            var extraOverlap = max(0, totalAdvance - extent - overlaps.reduce(0, +))
            var active = caps.indices.filter { caps[$0] > minimumConnectorOverlap + 1e-9 }
            while extraOverlap > 1e-9 && !active.isEmpty {
                let share = extraOverlap / Double(active.count)
                var consumed = 0.0
                var remaining: [Int] = []
                for index in active {
                    let addition = min(share, caps[index] - overlaps[index])
                    overlaps[index] += addition
                    consumed += addition
                    if caps[index] - overlaps[index] > 1e-9 { remaining.append(index) }
                }
                guard consumed > 1e-9 else { break }
                extraOverlap -= consumed
                active = remaining
            }
            guard extraOverlap <= 1e-6 else { continue }

            var stackOffsets = [0.0]
            for index in 1..<expanded.count {
                stackOffsets.append(stackOffsets[index - 1] + advances[index - 1] - overlaps[index - 1])
            }
            let pieces = zip(runs, stackOffsets).map { run, offset in
                ResolvedRadicalPiece(shapedRun: run, origin: LayoutPoint(x: offset, y: 0))
            }
            return ResolvedVerticalGlyphStretch(
                construction: .glyphAssembly,
                requestedMinimumHeight: requestedWidth,
                extent: extent,
                advance: extent,
                minimumHeightSatisfied: extent + 1e-9 >= requestedWidth,
                pieces: pieces
            )
        }
        return nil
    }

    private static func fontIdentities(in plan: LayoutPlan) -> Set<ResolvedFontIdentity> {
        var identities = Set<ResolvedFontIdentity>()
        func add(_ run: ResolvedShapedRun) { run.fontRuns.forEach { identities.insert($0.font) } }
        for fragment in plan.fragments {
            if let run = fragment.shapedRun { add(run) }
            fragment.radicalAssembly?.pieces.forEach { add($0.shapedRun) }
        }
        return identities
    }

    private static func resourceIdentity(for font: CTFont) -> String {
        let descriptor = CTFontCopyFontDescriptor(font)
        let postScript = CTFontCopyPostScriptName(font) as String
        let fullName = CTFontCopyName(font, kCTFontFullNameKey) as String? ?? postScript
        let version = CTFontCopyName(font, kCTFontVersionNameKey) as String? ?? "unknown"
        let url = (CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL)?.absoluteString ?? "unavailable"
        let variation = stableValue(CTFontDescriptorCopyAttribute(descriptor, kCTFontVariationAttribute))
        let features = stableValue(CTFontDescriptorCopyAttribute(descriptor, kCTFontFeatureSettingsAttribute))
        let traits = CTFontGetSymbolicTraits(font).rawValue
        return "coretext|face=\(postScript)|full=\(fullName)|version=\(version)|resource=\(url)|size=\(number(CTFontGetSize(font)))|upem=\(CTFontGetUnitsPerEm(font))|traits=\(traits)|variation=\(variation)|features=\(features)"
    }

    private static func number(_ value: CGFloat) -> String {
        String(Double(value).bitPattern, radix: 16)
    }

    private static func stableValue(_ value: CFTypeRef?) -> String {
        guard let value else { return "none" }
        if let dictionary = value as? NSDictionary {
            return dictionary.allKeys
                .sorted { String(describing: $0) < String(describing: $1) }
                .map { "\(String(describing: $0)):\(stableValue(dictionary[$0] as AnyObject))" }
                .joined(separator: ",")
        }
        if let array = value as? NSArray {
            return array.map { stableValue($0 as AnyObject) }.joined(separator: ",")
        }
        if let data = value as? Data { return data.base64EncodedString() }
        return String(describing: value)
    }
}

private struct OpenTypeMathMetrics {
    let scriptPercentScaleDown: Int?
    let scriptScriptPercentScaleDown: Int?
    let displayOperatorMinHeight: Double?
    let axisHeight: Double?
    let subscriptShiftDown: Double?
    let subscriptTopMax: Double?
    let subscriptBaselineDropMin: Double?
    let superscriptShiftUp: Double?
    let superscriptShiftUpCramped: Double?
    let superscriptBottomMin: Double?
    let superscriptBaselineDropMax: Double?
    let subSuperscriptGapMin: Double?
    let superscriptBottomMaxWithSubscript: Double?
    let spaceAfterScript: Double?
    let upperLimitGapMin: Double?
    let upperLimitBaselineRiseMin: Double?
    let lowerLimitGapMin: Double?
    let lowerLimitBaselineDropMin: Double?
    let fractionNumeratorShiftUp: Double?
    let fractionNumeratorDisplayStyleShiftUp: Double?
    let fractionDenominatorShiftDown: Double?
    let fractionDenominatorDisplayStyleShiftDown: Double?
    let fractionNumeratorGap: Double?
    let fractionNumeratorDisplayStyleGap: Double?
    let fractionRuleThickness: Double?
    let fractionDenominatorGap: Double?
    let fractionDenominatorDisplayStyleGap: Double?
    let radicalVerticalGap: Double?
    let radicalDisplayStyleVerticalGap: Double?
    let radicalRuleThickness: Double?
    let radicalExtraAscender: Double?
    let radicalKernBeforeDegree: Double?
    let radicalKernAfterDegree: Double?
    let radicalDegreeBottomRaisePercent: Int?
    let italicsCorrection: [UInt16: Double]
    let topAccentAttachment: [UInt16: Double]
    let variants: OpenTypeMathVariants?

    init(font: CTFont) {
        let upem = Double(CTFontGetUnitsPerEm(font))
        let fontSize = Double(CTFontGetSize(font))
        guard upem > 0,
              let table = CTFontCopyTable(font, 0x4D415448, CTFontTableOptions(rawValue: 0)) else {
            scriptPercentScaleDown = nil
            scriptScriptPercentScaleDown = nil
            displayOperatorMinHeight = nil
            axisHeight = nil
            subscriptShiftDown = nil
            subscriptTopMax = nil
            subscriptBaselineDropMin = nil
            superscriptShiftUp = nil
            superscriptShiftUpCramped = nil
            superscriptBottomMin = nil
            superscriptBaselineDropMax = nil
            subSuperscriptGapMin = nil
            superscriptBottomMaxWithSubscript = nil
            spaceAfterScript = nil
            upperLimitGapMin = nil
            upperLimitBaselineRiseMin = nil
            lowerLimitGapMin = nil
            lowerLimitBaselineDropMin = nil
            fractionNumeratorShiftUp = nil
            fractionNumeratorDisplayStyleShiftUp = nil
            fractionDenominatorShiftDown = nil
            fractionDenominatorDisplayStyleShiftDown = nil
            fractionNumeratorGap = nil
            fractionNumeratorDisplayStyleGap = nil
            fractionRuleThickness = nil
            fractionDenominatorGap = nil
            fractionDenominatorDisplayStyleGap = nil
            radicalVerticalGap = nil
            radicalDisplayStyleVerticalGap = nil
            radicalRuleThickness = nil
            radicalExtraAscender = nil
            radicalKernBeforeDegree = nil
            radicalKernAfterDegree = nil
            radicalDegreeBottomRaisePercent = nil
            italicsCorrection = [:]
            topAccentAttachment = [:]
            variants = nil
            return
        }
        let bytes = [UInt8](Data(referencing: table))
        let reader = OpenTypeMathReader(bytes: bytes)
        let constantsOffset = reader.u16(4).flatMap { $0 > 0 ? Int($0) : nil }
        func mathValue(_ index: Int) -> Double? {
            constantsOffset.flatMap { offset in
                reader.i16(offset + 8 + index * 4).map { Double($0) / upem * fontSize }
            }
        }
        scriptPercentScaleDown = constantsOffset.flatMap { reader.i16($0) }
        scriptScriptPercentScaleDown = constantsOffset.flatMap { reader.i16($0 + 2) }
        displayOperatorMinHeight = constantsOffset.flatMap { reader.u16($0 + 6).map { Double($0) / upem * fontSize } }
        axisHeight = mathValue(1)
        subscriptShiftDown = mathValue(4)
        subscriptTopMax = mathValue(5)
        subscriptBaselineDropMin = mathValue(6)
        superscriptShiftUp = mathValue(7)
        superscriptShiftUpCramped = mathValue(8)
        superscriptBottomMin = mathValue(9)
        superscriptBaselineDropMax = mathValue(10)
        subSuperscriptGapMin = mathValue(11)
        superscriptBottomMaxWithSubscript = mathValue(12)
        spaceAfterScript = mathValue(13)
        upperLimitGapMin = mathValue(14)
        upperLimitBaselineRiseMin = mathValue(15)
        lowerLimitGapMin = mathValue(16)
        lowerLimitBaselineDropMin = mathValue(17)
        fractionNumeratorShiftUp = mathValue(28)
        fractionNumeratorDisplayStyleShiftUp = mathValue(29)
        fractionDenominatorShiftDown = mathValue(30)
        fractionDenominatorDisplayStyleShiftDown = mathValue(31)
        fractionNumeratorGap = mathValue(32)
        fractionNumeratorDisplayStyleGap = mathValue(33)
        fractionRuleThickness = mathValue(34)
        fractionDenominatorGap = mathValue(35)
        fractionDenominatorDisplayStyleGap = mathValue(36)
        radicalVerticalGap = mathValue(45)
        radicalDisplayStyleVerticalGap = mathValue(46)
        radicalRuleThickness = mathValue(47)
        radicalExtraAscender = mathValue(48)
        radicalKernBeforeDegree = mathValue(49)
        radicalKernAfterDegree = mathValue(50)
        radicalDegreeBottomRaisePercent = constantsOffset.flatMap { reader.i16($0 + 8 + 51 * 4) }

        let factor = fontSize / upem
        let glyphInfoOffset = reader.u16(6).flatMap { $0 > 0 ? Int($0) : nil }
        italicsCorrection = Self.parseGlyphMathValues(
            reader: reader, glyphInfoOffset: glyphInfoOffset, subtableFieldOffset: 0, factor: factor
        )
        topAccentAttachment = Self.parseGlyphMathValues(
            reader: reader, glyphInfoOffset: glyphInfoOffset, subtableFieldOffset: 2, factor: factor
        )
        variants = OpenTypeMathVariants(bytes: bytes)
    }

    private static func parseGlyphMathValues(
        reader: OpenTypeMathReader,
        glyphInfoOffset: Int?,
        subtableFieldOffset: Int,
        factor: Double
    ) -> [UInt16: Double] {
        guard let glyphInfoOffset,
              let relativeOffset = reader.u16(glyphInfoOffset + subtableFieldOffset),
              relativeOffset > 0 else { return [:] }
        let subtableStart = glyphInfoOffset + Int(relativeOffset)
        guard let coverageRelative = reader.u16(subtableStart),
              let count = reader.u16(subtableStart + 2),
              count <= 16384,
              reader.contains(subtableStart + 4, count: Int(count) * 4),
              let glyphs = reader.coverageGlyphs(at: subtableStart + Int(coverageRelative)),
              glyphs.count == Int(count) else { return [:] }
        var map: [UInt16: Double] = [:]
        map.reserveCapacity(Int(count))
        for index in 0..<Int(count) {
            if let raw = reader.i16(subtableStart + 4 + index * 4) {
                map[glyphs[index]] = Double(raw) * factor
            }
        }
        return map
    }
}

private struct OpenTypeMathGlyphVariant {
    let glyph: UInt16
    let advance: UInt16
}

private struct OpenTypeMathGlyphPart {
    let glyph: UInt16
    let startConnectorLength: UInt16
    let endConnectorLength: UInt16
    let fullAdvance: UInt16
    let isExtender: Bool
}

private struct OpenTypeMathConstruction {
    let variants: [OpenTypeMathGlyphVariant]
    let assembly: [OpenTypeMathGlyphPart]?
}

/// Bounded decoder for vertical and horizontal OpenType MATH MathVariants.
/// Every offset is relative to its parent table per the OpenType MATH specification.
private struct OpenTypeMathVariants {
    let minimumConnectorOverlap: UInt16
    private let verticalConstructions: [UInt16: OpenTypeMathConstruction]
    private let horizontalConstructions: [UInt16: OpenTypeMathConstruction]

    func construction(for glyph: UInt16) -> OpenTypeMathConstruction? { verticalConstructions[glyph] }
    func horizontalConstruction(for glyph: UInt16) -> OpenTypeMathConstruction? { horizontalConstructions[glyph] }

    init?(bytes: [UInt8]) {
        let reader = OpenTypeMathReader(bytes: bytes)
        guard let variantsOffset = reader.u16(8), variantsOffset > 0,
              let minimumOverlap = reader.u16(Int(variantsOffset)),
              let verticalCoverageOffset = reader.u16(Int(variantsOffset) + 2),
              let horizontalCoverageOffset = reader.u16(Int(variantsOffset) + 4),
              let verticalCount = reader.u16(Int(variantsOffset) + 6),
              let horizontalCount = reader.u16(Int(variantsOffset) + 8),
              verticalCount <= 4096, horizontalCount <= 4096 else { return nil }
        let arrayStart = Int(variantsOffset) + 10
        guard reader.contains(arrayStart, count: Int(verticalCount) * 2 + Int(horizontalCount) * 2) else { return nil }

        let vertical = Self.parseConstructions(
            reader: reader, variantsStart: Int(variantsOffset),
            coverageOffset: Int(verticalCoverageOffset),
            arrayStart: arrayStart, count: Int(verticalCount)
        ) ?? [:]
        let horizontal = Self.parseConstructions(
            reader: reader, variantsStart: Int(variantsOffset),
            coverageOffset: Int(horizontalCoverageOffset),
            arrayStart: arrayStart + Int(verticalCount) * 2, count: Int(horizontalCount)
        ) ?? [:]
        guard !vertical.isEmpty || !horizontal.isEmpty else { return nil }
        minimumConnectorOverlap = minimumOverlap
        verticalConstructions = vertical
        horizontalConstructions = horizontal
    }

    private static func parseConstructions(
        reader: OpenTypeMathReader,
        variantsStart: Int,
        coverageOffset: Int,
        arrayStart: Int,
        count: Int
    ) -> [UInt16: OpenTypeMathConstruction]? {
        guard count > 0, coverageOffset > 0,
              let coverageGlyphs = reader.coverageGlyphs(at: variantsStart + coverageOffset),
              coverageGlyphs.count == count else { return nil }
        var parsed: [UInt16: OpenTypeMathConstruction] = [:]
        for index in 0..<count {
            guard let relativeOffset = reader.u16(arrayStart + index * 2), relativeOffset > 0 else { continue }
            let constructionStart = variantsStart + Int(relativeOffset)
            guard let assemblyOffset = reader.u16(constructionStart),
                  let variantCount = reader.u16(constructionStart + 2), variantCount <= 4096,
                  reader.contains(constructionStart + 4, count: Int(variantCount) * 4) else { continue }
            var glyphVariants: [OpenTypeMathGlyphVariant] = []
            for variantIndex in 0..<Int(variantCount) {
                let recordOffset = constructionStart + 4 + variantIndex * 4
                guard let glyph = reader.u16(recordOffset), let advance = reader.u16(recordOffset + 2) else { continue }
                glyphVariants.append(OpenTypeMathGlyphVariant(glyph: glyph, advance: advance))
            }
            let assembly: [OpenTypeMathGlyphPart]?
            if assemblyOffset == 0 {
                assembly = nil
            } else {
                let assemblyStart = constructionStart + Int(assemblyOffset)
                guard let partCount = reader.u16(assemblyStart + 4), partCount > 0, partCount <= 256,
                      reader.contains(assemblyStart + 6, count: Int(partCount) * 10) else { continue }
                var parts: [OpenTypeMathGlyphPart] = []
                for partIndex in 0..<Int(partCount) {
                    let partOffset = assemblyStart + 6 + partIndex * 10
                    guard let glyph = reader.u16(partOffset),
                          let start = reader.u16(partOffset + 2),
                          let end = reader.u16(partOffset + 4),
                          let advance = reader.u16(partOffset + 6),
                          let flags = reader.u16(partOffset + 8) else { continue }
                    parts.append(OpenTypeMathGlyphPart(glyph: glyph, startConnectorLength: start,
                        endConnectorLength: end, fullAdvance: advance, isExtender: (flags & 1) != 0))
                }
                guard parts.count == Int(partCount) else { continue }
                assembly = parts
            }
            parsed[coverageGlyphs[index]] = OpenTypeMathConstruction(variants: glyphVariants, assembly: assembly)
        }
        return parsed
    }
}

private struct OpenTypeMathReader {
    let bytes: [UInt8]

    func contains(_ offset: Int, count: Int) -> Bool {
        offset >= 0 && count >= 0 && offset <= bytes.count && count <= bytes.count - offset
    }

    func u16(_ offset: Int) -> UInt16? {
        guard contains(offset, count: 2) else { return nil }
        return (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    func i16(_ offset: Int) -> Int? {
        u16(offset).map { $0 >= 0x8000 ? Int($0) - 0x10000 : Int($0) }
    }

    func coverageGlyphs(at offset: Int) -> [UInt16]? {
        guard let format = u16(offset) else { return nil }
        switch format {
        case 1:
            guard let count = u16(offset + 2), count <= 8192,
                  contains(offset + 4, count: Int(count) * 2) else { return nil }
            return (0..<Int(count)).compactMap { u16(offset + 4 + $0 * 2) }
        case 2:
            guard let count = u16(offset + 2), count <= 8192,
                  contains(offset + 4, count: Int(count) * 6) else { return nil }
            var indexed: [(Int, UInt16)] = []
            for index in 0..<Int(count) {
                let record = offset + 4 + index * 6
                guard let start = u16(record), let end = u16(record + 2), let coverageIndex = u16(record + 4),
                      end >= start, Int(end - start) < 8192 else { return nil }
                for glyph in start...end {
                    indexed.append((Int(coverageIndex) + Int(glyph - start), glyph))
                }
            }
            indexed.sort { $0.0 < $1.0 }
            guard indexed.enumerated().allSatisfy({ $0.offset == $0.element.0 }) else { return nil }
            return indexed.map(\.1)
        default:
            return nil
        }
    }
}

public final class CoreTextFontResourceLease: @unchecked Sendable {
    public let layoutBasis: LayoutBasis
    fileprivate let fonts: [ResolvedFontIdentity: CTFont]

    fileprivate init(layoutBasis: LayoutBasis, fonts: [ResolvedFontIdentity: CTFont]) {
        self.layoutBasis = layoutBasis
        self.fonts = fonts
    }

    func font(for identity: ResolvedFontIdentity) -> CTFont? { fonts[identity] }
}

public enum CoreTextFontResourceError: Error, Equatable {
    case layoutBasisMismatch
    case missingOrChangedResource
    case resourceCaptureAlreadyActive
}
#endif
