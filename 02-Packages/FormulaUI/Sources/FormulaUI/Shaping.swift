/// Unicode scalar offsets used by resolved glyph clusters. Offsets are local to one shaped atom.
public struct ShapedScalarRange: Hashable, Sendable {
    public let lowerBound: Int
    public let upperBound: Int

    public init(_ lowerBound: Int, _ upperBound: Int) {
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }
}

/// Font identity without a dependency on a platform font API.
public struct ResolvedFontIdentity: Hashable, Sendable {
    public let name: String
    public let isFallback: Bool

    public init(name: String, isFallback: Bool = false) {
        self.name = name
        self.isFallback = isFallback
    }
}

/// A resolved glyph in baseline-relative, y-down layout coordinates.
public struct ResolvedGlyph: Hashable, Sendable {
    public let identifier: UInt32
    public let position: LayoutPoint
    public let advance: LayoutSize
    public let sourceScalars: ShapedScalarRange

    public init(identifier: UInt32, position: LayoutPoint, advance: LayoutSize, sourceScalars: ShapedScalarRange) {
        self.identifier = identifier
        self.position = position
        self.advance = advance
        self.sourceScalars = sourceScalars
    }
}

/// Glyphs produced by one resolved font within an atom. One atom may contain multiple runs.
public struct ResolvedFontRun: Hashable, Sendable {
    public let font: ResolvedFontIdentity
    public let sourceScalars: ShapedScalarRange
    public let glyphs: [ResolvedGlyph]

    public init(font: ResolvedFontIdentity, sourceScalars: ShapedScalarRange, glyphs: [ResolvedGlyph]) {
        self.font = font
        self.sourceScalars = sourceScalars
        self.glyphs = glyphs
    }
}

/// Immutable shaping output. Geometry is baseline-relative; scalarBoundaryOffsets has one entry
/// for every Unicode scalar boundary and can contain repeated offsets for combining clusters.
public struct ResolvedShapedRun: Hashable, Sendable {
    public let text: String
    public let advance: Double
    public let typographicAscent: Double
    public let typographicDescent: Double
    public let inkBounds: LayoutRect
    public let fontRuns: [ResolvedFontRun]
    public let scalarBoundaryOffsets: [Double]

    public init(
        text: String,
        advance: Double,
        typographicAscent: Double,
        typographicDescent: Double,
        inkBounds: LayoutRect,
        fontRuns: [ResolvedFontRun],
        scalarBoundaryOffsets: [Double]
    ) {
        self.text = text
        self.advance = advance
        self.typographicAscent = typographicAscent
        self.typographicDescent = typographicDescent
        self.inkBounds = inkBounds
        self.fontRuns = fontRuns
        self.scalarBoundaryOffsets = scalarBoundaryOffsets
    }

    public var glyphs: [ResolvedGlyph] { fontRuns.flatMap(\.glyphs) }
    public var resolvedFontIdentities: [ResolvedFontIdentity] { fontRuns.map(\.font) }
}

public struct ResolvedRadicalPiece: Hashable, Sendable {
    public let shapedRun: ResolvedShapedRun
    public let origin: LayoutPoint

    public init(shapedRun: ResolvedShapedRun, origin: LayoutPoint) {
        self.shapedRun = shapedRun
        self.origin = origin
    }
}

public struct ResolvedVerticalGlyphStretch: Hashable, Sendable {
    public let construction: RadicalConstruction
    public let requestedMinimumHeight: Double
    public let extent: Double
    public let advance: Double
    public let minimumHeightSatisfied: Bool
    /// Glyph baseline origins are relative to the visual center of the complete construction.
    public let pieces: [ResolvedRadicalPiece]

    public init(
        construction: RadicalConstruction,
        requestedMinimumHeight: Double,
        extent: Double,
        advance: Double,
        minimumHeightSatisfied: Bool,
        pieces: [ResolvedRadicalPiece]
    ) {
        self.construction = construction
        self.requestedMinimumHeight = requestedMinimumHeight
        self.extent = extent
        self.advance = advance
        self.minimumHeightSatisfied = minimumHeightSatisfied
        self.pieces = pieces
    }
}

public enum RadicalConstruction: String, Hashable, Sendable {
    case singleGlyph
    case variantGlyph
    case glyphAssembly
}

/// A single-glyph resolution is explicitly limited: it does not claim to stretch the radical sign.
public struct ResolvedRadicalAssembly: Hashable, Sendable {
    public let construction: RadicalConstruction
    public let requestedMinimumHeight: Double
    public let maximumSingleGlyphHeight: Double?
    public let minimumHeightSatisfied: Bool
    public let width: Double
    public let ascent: Double
    public let descent: Double
    public let pieces: [ResolvedRadicalPiece]
    public let vinculumBounds: LayoutRect
    public let radicandOriginX: Double

    public init(
        construction: RadicalConstruction,
        requestedMinimumHeight: Double,
        maximumSingleGlyphHeight: Double? = nil,
        minimumHeightSatisfied: Bool = true,
        width: Double,
        ascent: Double,
        descent: Double,
        pieces: [ResolvedRadicalPiece],
        vinculumBounds: LayoutRect,
        radicandOriginX: Double? = nil
    ) {
        self.construction = construction
        self.requestedMinimumHeight = requestedMinimumHeight
        self.maximumSingleGlyphHeight = maximumSingleGlyphHeight
        self.minimumHeightSatisfied = minimumHeightSatisfied
        self.width = width
        self.ascent = ascent
        self.descent = descent
        self.pieces = pieces
        self.vinculumBounds = vinculumBounds
        self.radicandOriginX = radicandOriginX ?? vinculumBounds.minX
    }
}

package func radicalRuleStart(pieces: [ResolvedRadicalPiece], radicandOriginX: Double,
                      radicalRuleThickness: Double) -> Double {
    guard radicandOriginX.isFinite, radicandOriginX >= 0,
          radicalRuleThickness.isFinite, radicalRuleThickness >= 0 else { return radicandOriginX }
    let topPiece = pieces.filter { piece in
        let ink = piece.shapedRun.inkBounds
        return piece.origin.x.isFinite && piece.origin.y.isFinite
            && ink.minX.isFinite && ink.minY.isFinite && ink.maxX.isFinite && ink.maxY.isFinite
            && ink.size.width.isFinite && ink.size.height.isFinite
            && ink.size.width > 0 && ink.size.height > 0
            && (piece.origin.y + ink.minY).isFinite
            && (piece.origin.x + ink.maxX).isFinite
    }.min { lhs, rhs in
        lhs.origin.y + lhs.shapedRun.inkBounds.minY < rhs.origin.y + rhs.shapedRun.inkBounds.minY
    }
    guard let topPiece else { return radicandOriginX }
    let inkRight = topPiece.origin.x + topPiece.shapedRun.inkBounds.maxX
    guard inkRight.isFinite else { return radicandOriginX }
    let start = max(0, min(inkRight - radicalRuleThickness * 0.5, radicandOriginX))
    return start.isFinite && start >= 0 ? start : radicandOriginX
}

package func radicalVinculumY(pieces: [ResolvedRadicalPiece], radicandAscent: Double,
                              radicalRuleThickness: Double) -> Double {
    let topInkTop = pieces.compactMap { piece -> Double? in
        let ink = piece.shapedRun.inkBounds
        let top = piece.origin.y + ink.minY
        guard piece.origin.y.isFinite, ink.minY.isFinite, ink.maxY.isFinite,
              ink.size.width.isFinite, ink.size.height.isFinite,
              ink.size.width > 0, ink.size.height > 0, top.isFinite else { return nil }
        return top
    }.min()
    guard let topInkTop, radicandAscent.isFinite, radicalRuleThickness.isFinite else {
        return -radicandAscent - radicalRuleThickness
    }
    // Keep the rule's top edge at the piece ink top, or higher than the radicand ascent boundary.
    return min(topInkTop, -radicandAscent)
}

public enum RadicalResolution: Hashable, Sendable {
    case unsupported(maximumSingleGlyphHeight: Double)
    case limited(ResolvedRadicalAssembly, maximumSingleGlyphHeight: Double)
    case assembled(ResolvedRadicalAssembly)
}

/// Extended OpenType MATH / TeX layout constants derived from the active font metrics.
public struct FormulaMathConstants: Hashable, Sendable {
    public let scriptScriptScale: Double
    public let displayOperatorMinHeight: Double
    public let superscriptShiftUpCramped: Double
    public let superscriptBottomMin: Double
    public let superscriptBaselineDropMax: Double
    public let subscriptTopMax: Double
    public let subscriptBaselineDropMin: Double
    public let subSuperscriptGapMin: Double
    public let superscriptBottomMaxWithSubscript: Double
    public let spaceAfterScript: Double
    public let upperLimitGapMin: Double
    public let upperLimitBaselineRiseMin: Double
    public let lowerLimitGapMin: Double
    public let lowerLimitBaselineDropMin: Double
    public let fractionNumeratorShiftUp: Double
    public let fractionNumeratorDisplayStyleShiftUp: Double
    public let fractionDenominatorShiftDown: Double
    public let fractionDenominatorDisplayStyleShiftDown: Double
    public let fractionNumeratorDisplayStyleGap: Double
    public let fractionDenominatorDisplayStyleGap: Double
    public let radicalDisplayStyleVerticalGap: Double
    public let radicalKernBeforeDegree: Double
    public let radicalKernAfterDegree: Double
    public let radicalDegreeBottomRaisePercent: Double

    public init(
        scriptScriptScale: Double,
        displayOperatorMinHeight: Double,
        superscriptShiftUpCramped: Double,
        superscriptBottomMin: Double,
        superscriptBaselineDropMax: Double,
        subscriptTopMax: Double,
        subscriptBaselineDropMin: Double,
        subSuperscriptGapMin: Double,
        superscriptBottomMaxWithSubscript: Double,
        spaceAfterScript: Double,
        upperLimitGapMin: Double,
        upperLimitBaselineRiseMin: Double,
        lowerLimitGapMin: Double,
        lowerLimitBaselineDropMin: Double,
        fractionNumeratorShiftUp: Double,
        fractionNumeratorDisplayStyleShiftUp: Double,
        fractionDenominatorShiftDown: Double,
        fractionDenominatorDisplayStyleShiftDown: Double,
        fractionNumeratorDisplayStyleGap: Double,
        fractionDenominatorDisplayStyleGap: Double,
        radicalDisplayStyleVerticalGap: Double,
        radicalKernBeforeDegree: Double,
        radicalKernAfterDegree: Double,
        radicalDegreeBottomRaisePercent: Double
    ) {
        self.scriptScriptScale = scriptScriptScale
        self.displayOperatorMinHeight = displayOperatorMinHeight
        self.superscriptShiftUpCramped = superscriptShiftUpCramped
        self.superscriptBottomMin = superscriptBottomMin
        self.superscriptBaselineDropMax = superscriptBaselineDropMax
        self.subscriptTopMax = subscriptTopMax
        self.subscriptBaselineDropMin = subscriptBaselineDropMin
        self.subSuperscriptGapMin = subSuperscriptGapMin
        self.superscriptBottomMaxWithSubscript = superscriptBottomMaxWithSubscript
        self.spaceAfterScript = spaceAfterScript
        self.upperLimitGapMin = upperLimitGapMin
        self.upperLimitBaselineRiseMin = upperLimitBaselineRiseMin
        self.lowerLimitGapMin = lowerLimitGapMin
        self.lowerLimitBaselineDropMin = lowerLimitBaselineDropMin
        self.fractionNumeratorShiftUp = fractionNumeratorShiftUp
        self.fractionNumeratorDisplayStyleShiftUp = fractionNumeratorDisplayStyleShiftUp
        self.fractionDenominatorShiftDown = fractionDenominatorShiftDown
        self.fractionDenominatorDisplayStyleShiftDown = fractionDenominatorDisplayStyleShiftDown
        self.fractionNumeratorDisplayStyleGap = fractionNumeratorDisplayStyleGap
        self.fractionDenominatorDisplayStyleGap = fractionDenominatorDisplayStyleGap
        self.radicalDisplayStyleVerticalGap = radicalDisplayStyleVerticalGap
        self.radicalKernBeforeDegree = radicalKernBeforeDegree
        self.radicalKernAfterDegree = radicalKernAfterDegree
        self.radicalDegreeBottomRaisePercent = radicalDegreeBottomRaisePercent
    }
}

/// Platform-neutral shaping and mathematical layout inputs. Providers must bump revision when
/// any result changes. A radical provider must report limited or unsupported rather than implying
/// that its base glyph is an arbitrary-height assembly.
public protocol FormulaLayoutMetrics: Sendable {
    var revision: UInt64 { get }
    var fontIdentity: String { get }
    var sizeIdentity: String { get }
    var ascent: Double { get }
    var descent: Double { get }
    var mathAxisHeight: Double { get }
    var fractionRuleThickness: Double { get }
    var fractionNumeratorGap: Double { get }
    var fractionDenominatorGap: Double { get }
    var scriptScale: Double { get }
    var superscriptShiftUp: Double { get }
    var subscriptShiftDown: Double { get }
    var radicalVerticalGap: Double { get }
    var radicalRuleThickness: Double { get }
    var radicalExtraAscender: Double { get }
    var nodeSpacing: Double { get }
    var emptyBranchAdvance: Double { get }
    var slotPadding: Double { get }
    var mathConstants: FormulaMathConstants { get }
    func shape(_ text: String, role: LayoutGlyphRole) -> ResolvedShapedRun
    func resolveVerticalGlyphStretch(
        _ glyph: ResolvedShapedRun,
        minimumHeight: Double
    ) -> ResolvedVerticalGlyphStretch?
    func resolveHorizontalGlyphStretch(
        _ glyph: ResolvedShapedRun,
        minimumWidth: Double
    ) -> ResolvedVerticalGlyphStretch?
    func italicsCorrection(for glyph: ResolvedGlyph, in font: ResolvedFontIdentity) -> Double
    func topAccentAttachment(for glyph: ResolvedGlyph, in font: ResolvedFontIdentity) -> Double?
    func resolveRadical(
        minimumHeight: Double,
        radicandAscent: Double,
        radicandDescent: Double,
        radicandWidth: Double,
        radical: ResolvedShapedRun
    ) -> RadicalResolution
}

public extension FormulaLayoutMetrics {
    /// Compatibility convenience derived from the canonical resolved shaping result.
    func glyphAdvance(_ text: String, role: LayoutGlyphRole) -> Double { shape(text, role: role).advance }

    var mathConstants: FormulaMathConstants {
        FormulaMathConstants(
            scriptScriptScale: max(0.4, scriptScale * 0.8),
            displayOperatorMinHeight: (ascent + descent) * 1.4,
            superscriptShiftUpCramped: superscriptShiftUp * 0.75,
            superscriptBottomMin: ascent * 0.2,
            superscriptBaselineDropMax: ascent * 0.45,
            subscriptTopMax: ascent * 0.8,
            subscriptBaselineDropMin: descent * 0.5,
            subSuperscriptGapMin: max(1, fractionRuleThickness * 2),
            superscriptBottomMaxWithSubscript: ascent * 0.8,
            spaceAfterScript: 0,
            upperLimitGapMin: nodeSpacing * 1.5,
            upperLimitBaselineRiseMin: ascent * 0.4,
            lowerLimitGapMin: nodeSpacing * 1.5,
            lowerLimitBaselineDropMin: ascent * 0.6,
            fractionNumeratorShiftUp: ascent * 0.7,
            fractionNumeratorDisplayStyleShiftUp: ascent,
            fractionDenominatorShiftDown: ascent * 0.6,
            fractionDenominatorDisplayStyleShiftDown: ascent * 0.9,
            fractionNumeratorDisplayStyleGap: fractionNumeratorGap,
            fractionDenominatorDisplayStyleGap: fractionDenominatorGap,
            radicalDisplayStyleVerticalGap: radicalVerticalGap * 1.5,
            radicalKernBeforeDegree: nodeSpacing * 2,
            radicalKernAfterDegree: -nodeSpacing * 4,
            radicalDegreeBottomRaisePercent: 65
        )
    }

    /// Providers without OpenType MATH variants keep the ordinary glyph and let LayoutPlan
    /// apply its explicit, non-destructive fallback policy.
    func resolveVerticalGlyphStretch(
        _ glyph: ResolvedShapedRun,
        minimumHeight: Double
    ) -> ResolvedVerticalGlyphStretch? { nil }

    func resolveHorizontalGlyphStretch(
        _ glyph: ResolvedShapedRun,
        minimumWidth: Double
    ) -> ResolvedVerticalGlyphStretch? { nil }

    func italicsCorrection(for glyph: ResolvedGlyph, in font: ResolvedFontIdentity) -> Double { 0 }

    func topAccentAttachment(for glyph: ResolvedGlyph, in font: ResolvedFontIdentity) -> Double? { nil }
}

/// Deterministic metrics and synthetic glyph identities for algorithm tests.
public struct FixedLayoutMetrics: FormulaLayoutMetrics, Hashable, Sendable {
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
    public let standardGlyphAdvance: Double
    public let narrowGlyphAdvance: Double

    public init(
        revision: UInt64 = 1,
        fontIdentity: String = "fixed-test-font",
        sizeIdentity: String = "fixed-test-size",
        ascent: Double = 8,
        descent: Double = 2,
        mathAxisHeight: Double = 2.5,
        fractionRuleThickness: Double = 1,
        fractionNumeratorGap: Double = 2,
        fractionDenominatorGap: Double = 2,
        scriptScale: Double = 0.7,
        superscriptShiftUp: Double = 6.5,
        subscriptShiftDown: Double = 3.5,
        radicalVerticalGap: Double = 2,
        radicalRuleThickness: Double = 1,
        radicalExtraAscender: Double = 1,
        nodeSpacing: Double = 1,
        emptyBranchAdvance: Double = 8,
        slotPadding: Double = 2,
        standardGlyphAdvance: Double = 8,
        narrowGlyphAdvance: Double = 5
    ) {
        self.revision = revision
        self.fontIdentity = fontIdentity
        self.sizeIdentity = sizeIdentity
        self.ascent = ascent
        self.descent = descent
        self.mathAxisHeight = mathAxisHeight
        self.fractionRuleThickness = fractionRuleThickness
        self.fractionNumeratorGap = fractionNumeratorGap
        self.fractionDenominatorGap = fractionDenominatorGap
        self.scriptScale = scriptScale
        self.superscriptShiftUp = superscriptShiftUp
        self.subscriptShiftDown = subscriptShiftDown
        self.radicalVerticalGap = radicalVerticalGap
        self.radicalRuleThickness = radicalRuleThickness
        self.radicalExtraAscender = radicalExtraAscender
        self.nodeSpacing = nodeSpacing
        self.emptyBranchAdvance = emptyBranchAdvance
        self.slotPadding = slotPadding
        self.standardGlyphAdvance = standardGlyphAdvance
        self.narrowGlyphAdvance = narrowGlyphAdvance
    }

    public func shape(_ text: String, role: LayoutGlyphRole) -> ResolvedShapedRun {
        let scalars = Array(text.unicodeScalars)
        var cursor = 0.0
        var glyphs: [ResolvedGlyph] = []
        var offsets = [0.0]
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            let width = "il.,:;!'|()[]{}".unicodeScalars.contains(scalar) ? narrowGlyphAdvance : standardGlyphAdvance
            if index + 1 < scalars.count, scalars[index + 1] == "\u{301}" {
                let clusterEnd = index + 2
                glyphs.append(ResolvedGlyph(identifier: scalar.value, position: LayoutPoint(x: cursor, y: 0),
                    advance: LayoutSize(width: width, height: 0), sourceScalars: ShapedScalarRange(index, clusterEnd)))
                glyphs.append(ResolvedGlyph(identifier: 0x301, position: LayoutPoint(x: cursor, y: 0),
                    advance: LayoutSize(width: 0, height: 0), sourceScalars: ShapedScalarRange(index, clusterEnd)))
                offsets.append(cursor)
                cursor += width
                offsets.append(cursor)
                index += 2
            } else {
                let mark = scalar == "\u{301}"
                let glyphWidth = mark ? 0 : width
                glyphs.append(ResolvedGlyph(identifier: scalar.value, position: LayoutPoint(x: cursor, y: 0),
                    advance: LayoutSize(width: glyphWidth, height: 0), sourceScalars: ShapedScalarRange(index, index + 1)))
                cursor += glyphWidth
                offsets.append(cursor)
                index += 1
            }
        }
        let height = ascent + descent
        let run = ResolvedFontRun(
            font: ResolvedFontIdentity(name: fontIdentity),
            sourceScalars: ShapedScalarRange(0, scalars.count),
            glyphs: glyphs
        )
        let shaped = ResolvedShapedRun(
            text: text,
            advance: cursor,
            typographicAscent: ascent,
            typographicDescent: descent,
            inkBounds: LayoutRect(x: 0, y: -ascent, width: cursor, height: height),
            fontRuns: scalars.isEmpty ? [] : [run],
            scalarBoundaryOffsets: offsets
        )
        _ = role
        return shaped
    }

    public func resolveRadical(
        minimumHeight: Double,
        radicandAscent: Double,
        radicandDescent: Double,
        radicandWidth: Double,
        radical: ResolvedShapedRun
    ) -> RadicalResolution {
        let maximum = radical.typographicAscent + radical.typographicDescent + radicalExtraAscender
        guard radical.advance > 0 else { return .unsupported(maximumSingleGlyphHeight: maximum) }
        let pieces = [ResolvedRadicalPiece(shapedRun: radical, origin: LayoutPoint(x: 0, y: 0))]
        let radicandOriginX = radical.advance + nodeSpacing
        let ruleStart = radicalRuleStart(pieces: pieces, radicandOriginX: radicandOriginX,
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
                y: -radicandAscent - radicalVerticalGap - radicalRuleThickness,
                width: max(0, radicandOriginX + radicandWidth - ruleStart),
                height: radicalRuleThickness
            ),
            radicandOriginX: radicandOriginX
        )
        return .limited(assembly, maximumSingleGlyphHeight: maximum)
    }
}
