#if canImport(CoreText) && canImport(CoreGraphics)
import AppKit
import CoreGraphics
import CoreText
import Formula
import FormulaUI
@testable import FormulaUIApple
import Foundation
import ImageIO
import Testing

@Suite("FormulaUI Apple rendering backend", .serialized)
struct FormulaUIAppleTests {
    private let font = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, 20, nil)
    private let request = LayoutRequest(availableWidth: 20_000)
    private let renderer = CoreGraphicsFormulaRenderer()

    @Test func plansAndDrawsFirstSliceFixtures() throws {
        let fixtures: [(String, [FormulaNode])] = [
            ("x + 123", [.symbol("x"), .operation("+"), .number("123")]),
            ("fraction", [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])]),
            ("superscript", [.superscript(base: [.symbol("x")], script: [.number("2")])]),
            ("subscript", [.subscripted(base: [.symbol("x")], script: [.number("i")])]),
            ("small radical", [.squareRoot(radicand: [.symbol("x")])]),
        ]
        for (_, nodes) in fixtures {
            let formula = try Formula(content: nodes)
            let layout = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 7))
            let context = try makeContext()
            context.clear(CGRect(x: 0, y: 0, width: 1024, height: 256))
            try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)
            #expect(layout.plan.layoutBasis.formulaBasis == formula.basis)
            let bitmap = try #require(context.makeImage()?.dataProvider?.data as Data?)
            #expect(bitmap.contains { $0 != 0 }, "renderer should write glyph/rule pixels for this fixture")
        }
    }

    @MainActor
    @Test func sharedAuthoringSurfaceForwardsTypedInputAndSizesFromLayout() throws {
        let formula = try Formula(content: [.symbol("x")])
        let layout = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 21))
        let view = FormulaAuthoringSurfaceNSView()
        var receivedTypedGrapheme = false
        var receivedAddition = false
        var receivedUp = false
        view.update(
            layout: layout,
            formulaBasis: formula.basis,
            caretRect: nil,
            selectionRects: [],
            style: FormulaRenderStyle(),
            onEvent: { event in
                switch event {
                case .typedGrapheme("7"):
                    receivedTypedGrapheme = true
                case .explicitVirtualKey(.insertTypedOperation(.add)):
                    receivedAddition = true
                default:
                    break
                }
            },
            onPointer: { _ in nil },
            onDragSelection: { _, _ in },
            onVerticalMove: { direction in
                if direction == .up { receivedUp = true }
            },
            onSelectAll: {},
            onExtendSelection: { _ in },
            onDeleteForward: {}
        )

        #expect(view.frame.width >= 600)
        #expect(view.frame.height >= 58)
        view.keyDown(with: try keyEvent("7", keyCode: 26))
        view.keyDown(with: try keyEvent("+", keyCode: 24))
        view.keyDown(with: try keyEvent("", keyCode: 126))
        #expect(receivedTypedGrapheme)
        #expect(receivedAddition)
        #expect(receivedUp)
    }

    @MainActor
    @Test func sharedAuthoringSurfaceRejectsInputFromAStaleFormulaBasis() throws {
        let laidOutFormula = try Formula(content: [.symbol("x")])
        let currentFormula = try Formula(content: [.symbol("y")])
        let layout = try makeLayout(
            for: laidOutFormula,
            metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 22)
        )
        let view = FormulaAuthoringSurfaceNSView()
        var receivedInput = false
        view.update(
            layout: layout,
            formulaBasis: currentFormula.basis,
            caretRect: nil,
            selectionRects: [],
            style: FormulaRenderStyle(),
            onEvent: { _ in receivedInput = true },
            onPointer: { _ in nil },
            onDragSelection: { _, _ in },
            onVerticalMove: { _ in },
            onSelectAll: {},
            onExtendSelection: { _ in },
            onDeleteForward: {}
        )

        view.keyDown(with: try keyEvent("1", keyCode: 18))
        #expect(!receivedInput)
    }

    @Test func incompletePlaceholderRendersDashedOutlineFixture() throws {
        let formula = try Formula(content: [.incomplete])
        let layout = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 76))
        #expect(layout.plan.fragments.contains { $0.kind == .incomplete })

        let context = try makeContext()
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1024, height: 256))
        context.translateBy(x: 32, y: 32)
        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)

        let image = try #require(context.makeImage())
        let imageData = try #require(image.dataProvider?.data as Data?)
        #expect(imageData.contains { $0 < 250 }, "the placeholder should draw pixels against the white background")
    }

    @Test func typedCanonicalNodesDrawFromPlanWithoutReshaping() throws {
        let fixtures: [(String, [FormulaNode])] = [
            ("π", [.pi]),
            ("sin(x)", [.sine(argument: [.symbol("x")])]),
            ("cos(π)", [.cosine(argument: [.pi])]),
            ("x ≤ 1", [.condition(.comparison(.lessThanOrEqual, lhs: [.symbol("x")], rhs: [.number("1")]))]),
            ("x ≠ 0", [.condition(.comparison(.notEqual, lhs: [.symbol("x")], rhs: [.number("0")]))]),
            ("(x > 0) ∧ (x < 1)", [.condition(.allOf([
                .condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")])),
                .condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [.number("1")])),
            ]))]),
            ("isDefined(1/x)", [.condition(.isDefined([.number("1"), .operation("/"), .symbol("x")]))]),
        ]

        for (_, nodes) in fixtures {
            let formula = try Formula(content: nodes)
            let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 11)
            let counter = ShapeCallCounter()
            let layout = try metrics.makeLayout { provider in
                try FormulaLayoutEngine.makePlan(
                    for: formula,
                    metrics: CountingLayoutMetrics(base: provider, counter: counter),
                    request: request
                )
            }
            let callsAtPlanCompletion = counter.value
            #expect(callsAtPlanCompletion > 0)
            #expect(layout.plan.caretStops.map(\.position) == formula.logicalPositions())
            #expect(layout.plan.fragments.allSatisfy { $0.shapedRun != nil || $0.kind == .fractionRule || $0.kind == .radical })

            try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: try makeContext())
            #expect(counter.value == callsAtPlanCompletion, "drawing must not call the shaping provider")
        }
    }

    @Test func tallRadicalUsesMathVariantsOrAssemblyAndDrawsFromPlan() throws {
        let formula = try Formula(content: [.squareRoot(radicand: [
            .fraction(numerator: [.number("123")], denominator: [.number("456")]),
        ])])
        let layout = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 7))
        let radical = try #require(layout.plan.fragments.first { $0.kind == .radical }?.radicalAssembly)
        #expect(radical.minimumHeightSatisfied)
        #expect(radical.construction == .variantGlyph || radical.construction == .glyphAssembly)
        #expect(!radical.pieces.isEmpty)
        let baseRadicalGlyph = try #require(CoreTextFormulaLayoutMetrics(font: font, revision: 7)
            .shape("√", role: .radical).glyphs.first?.identifier)
        #expect(radical.pieces.contains { $0.shapedRun.glyphs.first?.identifier != baseRadicalGlyph },
                "a tall radicand should select MATH stretch glyphs rather than scale the base radical")
        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: makeContext())
    }

    @Test func scaledKeyboardRadicalRetainsItsFontResourceForDrawing() throws {
        let metrics = CoreTextFormulaLayoutMetrics(
            font: font,
            revision: 75,
            radicalGlyphScale: 0.82,
            radicalVerticalGapScale: 0.35,
            radicalExtraAscenderScale: 0.25
        )
        let formula = try Formula(content: [.squareRoot(radicand: [.symbol("x")])])
        let layout = try makeLayout(for: formula, metrics: metrics)
        let assembly = try #require(layout.plan.fragments.first { $0.kind == .radical }?.radicalAssembly)
        let fontIdentity = try #require(assembly.pieces.first?.shapedRun.fontRuns.first?.font)

        #expect(fontIdentity.name.contains("|radical-scale-0.82"))
        #expect(layout.fontResources.font(for: fontIdentity) != nil)
        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: makeContext())
    }

    @Test func radicalVinculumMeetsTopInkAndPreservesRadicandOrigin() throws {
        func verify(_ layout: CoreTextFormulaLayout, metrics: CoreTextFormulaLayoutMetrics) throws -> Double {
            let radicalFragment = try #require(layout.plan.fragments.first { $0.kind == .radical })
            let assembly = try #require(radicalFragment.radicalAssembly)
            let topPiece = try #require(assembly.pieces.filter { piece in
                let ink = piece.shapedRun.inkBounds
                return ink.size.width.isFinite && ink.size.height.isFinite
                    && ink.size.width > 0 && ink.size.height > 0
                    && piece.origin.x.isFinite && piece.origin.y.isFinite
                    && ink.minX.isFinite && ink.minY.isFinite && ink.maxX.isFinite && ink.maxY.isFinite
            }.min {
                $0.origin.y + $0.shapedRun.inkBounds.minY < $1.origin.y + $1.shapedRun.inkBounds.minY
            })
            let topInkRight = topPiece.origin.x + topPiece.shapedRun.inkBounds.maxX
            let topInkTop = topPiece.origin.y + topPiece.shapedRun.inkBounds.minY
            #expect(abs(assembly.vinculumBounds.minY - topInkTop)
                <= max(0.5, metrics.radicalRuleThickness / 2),
                "the vinculum top edge must meet the top radical piece ink")
            let ruleStart = assembly.vinculumBounds.minX
            let radicandWidth = assembly.width - assembly.radicandOriginX
            #expect(ruleStart <= topInkRight + 0.001)
            #expect(topInkRight - ruleStart <= metrics.radicalRuleThickness + 0.001)
            #expect(abs(assembly.vinculumBounds.maxX
                - (assembly.radicandOriginX + radicandWidth)) < 0.001)
            return ruleStart
        }

        let stixFont = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, 20, nil)
        let xitsFont = try CoreTextFormulaFont.xitsMath(size: 34)
        let cases: [(CTFont, CoreTextFormulaLayoutMetrics)] = [
            (stixFont, CoreTextFormulaLayoutMetrics(font: stixFont, revision: 73)),
            (xitsFont, CoreTextFormulaLayoutMetrics(font: xitsFont, revision: 74)),
        ]
        var xitsSimpleLayout: CoreTextFormulaLayout?
        for (font, metrics) in cases {
            let simple = try Formula(content: [.squareRoot(radicand: [.symbol("x")])])
            let simpleLayout = try makeLayout(for: simple, metrics: metrics)
            _ = try verify(simpleLayout, metrics: metrics)
            let simpleRadical = try #require(simpleLayout.plan.fragments.first { $0.kind == .radical })
            let simpleAssembly = try #require(simpleRadical.radicalAssembly)
            let xFragment = try #require(simpleLayout.plan.fragments.first {
                $0.shapedRun?.text == "x" && $0.sourcePath.contains(.radicand)
            })
            #expect(abs(xFragment.glyphOrigin.x - (simpleRadical.glyphOrigin.x
                + simpleAssembly.radicandOriginX * simpleRadical.scale)) < 0.001)

            let tall = try Formula(content: [.squareRoot(radicand: [
                .fraction(numerator: [.number("123")], denominator: [.number("456")]),
            ])])
            let tallLayout = try makeLayout(for: tall, metrics: metrics)
            let tallAssembly = try #require(tallLayout.plan.fragments.first { $0.kind == .radical }?.radicalAssembly)
            #expect(tallAssembly.construction == .variantGlyph || tallAssembly.construction == .glyphAssembly)
            _ = try verify(tallLayout, metrics: metrics)
            let tallRadical = try #require(tallLayout.plan.fragments.first { $0.kind == .radical })
            let radicandRegion = try #require(tallLayout.plan.structureRegions.first {
                $0.path == [.item(0), .radicand]
            })
            #expect(abs(radicandRegion.bounds.minX - (tallRadical.glyphOrigin.x
                + tallAssembly.radicandOriginX * tallRadical.scale)) < 0.001)
            if font === xitsFont { xitsSimpleLayout = simpleLayout }
        }

        let layout = try #require(xitsSimpleLayout)
        let context = try makeContext()
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1024, height: 256))
        context.translateBy(x: 32, y: 32)
        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)
        let image = try #require(context.makeImage())
        let imageData = try #require(image.dataProvider?.data as Data?)
        #expect(imageData.contains { $0 < 250 }, "the XITS 34 radical image must contain drawn dark pixels")
    }

    @Test func tallAbsoluteValueUsesXITSMathBarVariantsAndRendersOffscreen() throws {
        let xits = try CoreTextFormulaFont.xitsMath(size: 20)
        let xitsMetrics = CoreTextFormulaLayoutMetrics(font: xits, revision: 20)
        let formula = try Formula(content: [.template(FormulaTemplate(
            kind: .application(.absoluteValue),
            branches: [.init(.argument, content: [
                .fraction(numerator: [.number("12")], denominator: [.number("3")])
            ])]
        ))])
        let layout = try makeLayout(for: formula, metrics: xitsMetrics)
        let bars = layout.plan.fragments.filter { $0.kind == .groupDelimiter }
        let ordinaryBar = try #require(xitsMetrics.shape("|", role: .delimiter).glyphs.first?.identifier)
        #expect(bars.count >= 2)
        #expect(bars.allSatisfy { $0.shapedRun?.glyphs.allSatisfy { $0.identifier != ordinaryBar } == true })
        #expect(layout.plan.caretStops.map(\.position) == formula.logicalPositions())
        let context = try makeContext()
        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)
    }

    @Test func tallMatrixAndPiecewiseDelimitersUsePlanOwnedMathVariants() throws {
        let matrix = try Formula(content: [
            .template(try FormulaTemplate(kind: .parenthesizedMatrix(rows: 2, columns: 1), branches: [
                .init(.matrixCell(row: 0, column: 0), content: [.fraction(numerator: [.number("123")], denominator: [.number("456")])]),
                .init(.matrixCell(row: 1, column: 0), content: [.number("9")]),
            ])),
        ])
        let matrixLayout = try makeLayout(for: matrix, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 7))
        let matrixDelimiters = matrixLayout.plan.fragments.filter { $0.kind == .groupDelimiter }
        #expect(matrixDelimiters.count >= 2)
        #expect(matrixDelimiters.allSatisfy { $0.scale == 1 })
        #expect(matrixDelimiters.contains { $0.shapedRun?.glyphs.count == 1 })
        let baseParenthesis = try #require(CoreTextFormulaLayoutMetrics(font: font, revision: 7)
            .shape("(", role: .delimiter).glyphs.first?.identifier)
        #expect(matrixDelimiters.contains { fragment in
            fragment.shapedRun?.glyphs.contains { $0.identifier != baseParenthesis } == true
        }, "matrix delimiters should use a font MATH variant or assembly piece")
        #expect(matrixLayout.plan.caretStops.map(\.position) == matrix.logicalPositions())
        try renderer.draw(plan: matrixLayout.plan, resources: matrixLayout.fontResources, in: try makeContext())

        let piecewise = try Formula(content: [
            .template(try FormulaTemplate(kind: .piecewise(caseCount: 2), branches: [
                .init(.caseValue(0), content: [.fraction(numerator: [.number("1")], denominator: [.number("2")])]),
                .init(.caseCondition(0), content: [.number("0")]),
                .init(.caseValue(1), content: [.number("1")]),
                .init(.caseCondition(1), content: [.fraction(numerator: [.number("3")], denominator: [.number("4")])]),
            ])),
        ])
        let piecewiseLayout = try makeLayout(for: piecewise, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 7))
        let braces = piecewiseLayout.plan.fragments.filter { $0.kind == .groupDelimiter }
        #expect(!braces.isEmpty)
        #expect(braces.allSatisfy { $0.scale == 1 })
        let baseBrace = try #require(CoreTextFormulaLayoutMetrics(font: font, revision: 7)
            .shape("{", role: .delimiter).glyphs.first?.identifier)
        #expect(braces.contains { fragment in
            fragment.shapedRun?.glyphs.contains { $0.identifier != baseBrace } == true
        }, "piecewise brace should use a font MATH variant or assembly piece")
        #expect(piecewiseLayout.plan.caretStops.map(\.position) == piecewise.logicalPositions())
        try renderer.draw(plan: piecewiseLayout.plan, resources: piecewiseLayout.fontResources, in: try makeContext())
    }

    @Test func emptyPiecewiseTemplateDrawsBraceAndEditablePlaceholders() throws {
        let formula = try Formula(content: [
            .superscript(base: [.symbol("x")], script: [.number("2")]),
            .template(try FormulaTemplate(kind: .piecewise(caseCount: 2))),
        ])
        let appFont = try CoreTextFormulaFont.xitsMath(size: 34)
        let layout = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: appFont, revision: 19))
        let context = try makeContext()
        context.clear(CGRect(x: 0, y: 0, width: 1024, height: 256))

        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)

        #expect(layout.plan.fragments.contains { $0.kind == .groupDelimiter })
        #expect(layout.plan.fragments.filter { $0.kind == .incomplete }.count == 4)
        let imageData = try #require(context.makeImage()?.dataProvider?.data as Data?)
        #expect(imageData.contains { $0 != 0 }, "an empty cases template must still draw its brace/placeholders")
    }

    @Test func verticalMathAssemblyPartsArePlacedBottomToTop() throws {
        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 41)
        let shaped = metrics.shape("(", role: .delimiter)
        let stretch = try #require(metrics.resolveVerticalGlyphStretch(shaped, minimumHeight: 90))
        #expect(stretch.construction == .glyphAssembly)
        #expect(stretch.pieces.count > 1)
        #expect(zip(stretch.pieces, stretch.pieces.dropFirst()).allSatisfy { lower, upper in
            lower.origin.y > upper.origin.y
        }, "OpenType vertical parts are bottom-to-top; in LayoutPlan's y-down space their centers decrease")
        #expect(stretch.pieces.allSatisfy { $0.shapedRun.advance.isFinite && $0.origin.y.isFinite })
    }

    @Test func mathStretchScreenshotsCoverFontSizesAndTargetHeights() throws {
        func render(_ layout: CoreTextFormulaLayout, to path: String) throws {
            let width = max(420, Int(ceil(layout.plan.bounds.size.width + 64)))
            let height = max(260, Int(ceil(layout.plan.bounds.size.height + 64)))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw TestContextError.unavailable
            }
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.translateBy(x: 32, y: 32)
            try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)
            guard let image = context.makeImage(),
                  let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL,
                    "public.png" as CFString, 1, nil) else { throw TestContextError.unavailable }
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }

        for (size, rowCount) in [(14.0, 2), (20.0, 4), (32.0, 6)] {
            let sizedFont = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, size, nil)
            let metrics = CoreTextFormulaLayoutMetrics(font: sizedFont, revision: UInt64(size))
            let delimiter = metrics.shape("(", role: .delimiter)
            let stretch = try #require(metrics.resolveVerticalGlyphStretch(delimiter, minimumHeight: size * Double(rowCount * 2)))
            #expect(stretch.minimumHeightSatisfied)
            if stretch.construction == .glyphAssembly {
                #expect(zip(stretch.pieces, stretch.pieces.dropFirst()).allSatisfy { lower, upper in
                    lower.origin.y > upper.origin.y
                })
            }

            let matrixKind = FormulaTemplateKind.matrix(rows: rowCount, columns: 1, determinant: false)
            let cellBranches = matrixKind.branchOrder.enumerated().map { row, branch in
                FormulaTemplateBranchContent(branch, content: row == 0
                    ? [.fraction(numerator: [.fraction(numerator: [.number("123")], denominator: [.number("4")])],
                                 denominator: [.fraction(numerator: [.number("5")], denominator: [.number("678")])])]
                    : [.superscript(base: [.symbol("x")], script: [.number("2")])])
            }
            let matrix = try Formula(content: [.template(try FormulaTemplate(kind: matrixKind, branches: cellBranches))])
            let layout = try metrics.makeLayout { provider in
                try FormulaLayoutEngine.makePlan(for: matrix, metrics: provider, request: request)
            }
            #expect(layout.plan.caretStops.map(\.position) == matrix.logicalPositions())
            let selectionRects = try layout.plan.selectionGeometry(
                for: FormulaSelection(anchor: matrix.logicalPositions()[0], focus: matrix.logicalPositions().last!),
                formula: matrix, metrics: metrics, request: request
            )
            #expect(!selectionRects.isEmpty)
            for stop in layout.plan.caretStops {
                let caret = try layout.plan.caretGeometry(for: stop.position, formula: matrix, metrics: metrics, request: request)
                let hit = try layout.plan.hitTest(
                    LayoutPoint(x: caret.minX + caret.size.width / 2, y: caret.minY + caret.size.height / 2),
                    formula: matrix, metrics: metrics, request: request
                )
                #expect(matrix.logicalPositions().contains(hit), "hit testing must return a canonical Formula position")
            }

            try render(layout, to: "/private/tmp/eMathica-math-stretch-size-\(Int(size))-rows-\(rowCount).png")

            let root = try Formula(content: [.template(try FormulaTemplate(kind: .indexedRoot, branches: [
                .init(.rootIndex, content: [.number("3")]),
                .init(.radicand, content: [.fraction(
                    numerator: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])],
                    denominator: [.fraction(numerator: [.number("3")], denominator: [.number("4")])]
                )]),
            ]))])
            let rootLayout = try metrics.makeLayout { provider in
                try FormulaLayoutEngine.makePlan(for: root, metrics: provider, request: request)
            }
            let radical = try #require(rootLayout.plan.fragments.first { $0.kind == .radical }?.radicalAssembly)
            #expect(radical.minimumHeightSatisfied)
            #expect(radical.vinculumBounds.size.width > 0)
            #expect(rootLayout.plan.caretStops.map(\.position) == root.logicalPositions())
            try render(rootLayout, to: "/private/tmp/eMathica-math-stretch-root-size-\(Int(size)).png")
        }
    }

    @Test func fontWithoutMathVariantsUsesExplicitUnscaledDelimiterFallback() throws {
        let plainFont = CTFontCreateWithName("Helvetica" as CFString, 20, nil)
        let formula = try Formula(content: [
            .template(try FormulaTemplate(kind: .parenthesizedMatrix(rows: 2, columns: 1), branches: [
                .init(.matrixCell(row: 0, column: 0), content: [.fraction(
                    numerator: [.fraction(numerator: [.number("123")], denominator: [.number("4")])],
                    denominator: [.fraction(numerator: [.number("5")], denominator: [.number("678")])]
                )]),
                .init(.matrixCell(row: 1, column: 0), content: [.number("9")]),
            ])),
        ])
        let layout = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: plainFont, revision: 31))
        #expect(layout.plan.diagnostics.contains { diagnostic in
            if case .stretchyDelimiterUsesFallback(_, "(", _) = diagnostic { true } else { false }
        })
        #expect(layout.plan.fragments.filter { $0.kind == .groupDelimiter }.allSatisfy { $0.scale == 1 })

        // Match the STIX fixture's surface so the fallback screenshot is a fair visual comparison.
        let width = max(640, Int(ceil(layout.plan.bounds.size.width + 64)))
        let height = max(260, Int(ceil(layout.plan.bounds.size.height + 64)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw TestContextError.unavailable
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 32, y: 32)
        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(
                URL(fileURLWithPath: "/private/tmp/eMathica-formula-layout-plain-font-fallback.png") as CFURL,
                "public.png" as CFString, 1, nil
              ) else { throw TestContextError.unavailable }
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    @Test func numberAndCombiningCaretFactsComeFromTheShapedRun() throws {
        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 7)
        let number = try Formula(content: [.number("123456")])
        let numberLayout = try makeLayout(for: number, metrics: metrics)
        let numberRun = try #require(numberLayout.plan.fragments.first { $0.kind == .numberRun }?.shapedRun)
        #expect(numberRun.glyphs.count == 6)
        #expect(numberRun.scalarBoundaryOffsets.count == 7)
        #expect(numberRun.inkBounds.size.width > 0)
        #expect(numberRun.inkBounds.size.height > 0)
        let expectedNumberOffsets = coreTextScalarOffsets("123456", font: font)
        #expect(numberRun.scalarBoundaryOffsets == expectedNumberOffsets)
        let numberStart = try number.position(at: FormulaAddress(location: .sequenceGap(0)))
        let numberStartX = try numberLayout.plan.caretGeometry(
            for: numberStart, formula: number, metrics: metrics, request: request
        ).midX
        for scalarOffset in 1..<6 {
            let position = try number.position(at: FormulaAddress(
                path: [.item(0)], location: .leafOffset(scalarOffset)
            ))
            let x = try numberLayout.plan.caretGeometry(
                for: position, formula: number, metrics: metrics, request: request
            ).midX
            #expect(abs((x - numberStartX) - expectedNumberOffsets[scalarOffset]) < 0.01)
        }
        try renderer.draw(plan: numberLayout.plan, resources: numberLayout.fontResources, in: try makeContext())

        let combining = try Formula(content: [.number("a\u{301}")])
        let combiningLayout = try makeLayout(for: combining, metrics: metrics)
        let combiningRun = try #require(combiningLayout.plan.fragments.first { $0.kind == .numberRun }?.shapedRun)
        #expect(combiningRun.glyphs.count == 1)
        #expect(combiningRun.glyphs.first?.sourceScalars == ShapedScalarRange(0, 2))
        #expect(combiningRun.scalarBoundaryOffsets.count == 3)
        #expect(combiningRun.inkBounds.size.width > 0)
        #expect(combiningRun.inkBounds.size.height > 0)
        #expect(combiningRun.scalarBoundaryOffsets == coreTextScalarOffsets("a\u{301}", font: font))
        #expect(combiningLayout.plan.caretStops.count == 3)
        try renderer.draw(plan: combiningLayout.plan, resources: combiningLayout.fontResources, in: try makeContext())
    }

    @Test func fractionAndScriptGeometryUseProviderMathValues() throws {
        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 7)
        #expect(abs(metrics.mathAxisHeight - 5.16) < 0.02)
        #expect(abs(metrics.fractionRuleThickness - 1.36) < 0.02)

        let fraction = try Formula(content: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])])
        let fractionLayout = try makeLayout(for: fraction, metrics: metrics)
        let rule = try #require(fractionLayout.plan.fragments.first { $0.kind == .fractionRule })
        #expect(abs((fractionLayout.plan.baseline - rule.bounds.midY) - metrics.mathAxisHeight) < 0.01)
        #expect(abs(rule.bounds.size.height - metrics.fractionRuleThickness) < 0.01)

        let superscript = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        let superLayout = try makeLayout(for: superscript, metrics: metrics)
        let superBase = try superscript.position(at: FormulaAddress(path: [.item(0), .scriptBase], location: .sequenceGap(0)))
        let superContent = try superscript.position(at: FormulaAddress(path: [.item(0), .superscriptContent], location: .sequenceGap(0)))
        let superBaseRect = try superLayout.plan.caretGeometry(for: superBase, formula: superscript, metrics: metrics, request: request)
        let superRect = try superLayout.plan.caretGeometry(for: superContent, formula: superscript, metrics: metrics, request: request)
        #expect(abs((superBaseRect.minY + metrics.ascent)
            - (superRect.minY + metrics.ascent * metrics.scriptScale)
            - metrics.superscriptShiftUp) < 0.01)

        let subscripted = try Formula(content: [.subscripted(base: [.symbol("x")], script: [.number("1")])])
        let subLayout = try makeLayout(for: subscripted, metrics: metrics)
        let subBase = try subscripted.position(at: FormulaAddress(path: [.item(0), .scriptBase], location: .sequenceGap(0)))
        let subContent = try subscripted.position(at: FormulaAddress(path: [.item(0), .subscriptContent], location: .sequenceGap(0)))
        let subBaseRect = try subLayout.plan.caretGeometry(for: subBase, formula: subscripted, metrics: metrics, request: request)
        let subRect = try subLayout.plan.caretGeometry(for: subContent, formula: subscripted, metrics: metrics, request: request)
        #expect(abs((subRect.minY + metrics.ascent * metrics.scriptScale)
            - (subBaseRect.minY + metrics.ascent)
            - metrics.subscriptShiftDown) < 0.01)
    }

    @Test func realMathFontMeasuresAndRendersTwoDimensionalTemplateFixtures() throws {
        func makeTemplate(_ kind: FormulaTemplateKind,
                          _ values: [FormulaTemplateBranch: [FormulaNode]]) throws -> FormulaTemplate {
            try FormulaTemplate(kind: kind, branches: kind.branchOrder.map {
                FormulaTemplateBranchContent($0, content: values[$0] ?? [.incomplete])
            })
        }
        let fixtures: [(String, FormulaTemplate)] = [
            ("matrix", try makeTemplate(.matrix(rows: 2, columns: 2, determinant: false), [
                .matrixCell(row: 0, column: 0): [.fraction(
                    numerator: [.fraction(numerator: [.number("123")], denominator: [.number("4")])],
                    denominator: [.fraction(numerator: [.number("5")], denominator: [.number("678")])]
                )],
                .matrixCell(row: 0, column: 1): [.number("1")],
                .matrixCell(row: 1, column: 0): [.number("2")],
                .matrixCell(row: 1, column: 1): [.superscript(base: [.symbol("x")], script: [.number("2")])],
            ])),
            ("piecewise", try makeTemplate(.piecewise(caseCount: 2), [
                .caseValue(0): [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])],
                .caseCondition(0): [.condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")]))],
                .caseValue(1): [.number("0")],
                .caseCondition(1): [.condition(.comparison(.lessThanOrEqual,
                    lhs: [.fraction(numerator: [.number("1")], denominator: [.number("2")])], rhs: [.number("0")]))],
            ])),
            ("bounded-sum", try makeTemplate(.summation(bounded: true), [
                .variable: [.symbol("i")], .lowerBound: [.number("0")],
                .upperBound: [.symbol("n")], .body: [.superscript(base: [.symbol("i")], script: [.number("2")])],
            ])),
            ("derivative", try makeTemplate(.derivative(order: 2, partial: false), [
                .exponent: [.number("2")], .variable: [.symbol("x")],
                .body: [.sine(argument: [.symbol("x")])],
            ])),
            ("log-base", try makeTemplate(.logarithmWithBase, [
                .lower: [.number("2")], .argument: [.symbol("x")],
            ])),
            ("overline", try makeTemplate(.overline, [
                .value: [.fraction(numerator: [.superscript(base: [.symbol("x")], script: [.number("2")])],
                                   denominator: [.number("3")])],
            ])),
            ("indexed-root", try makeTemplate(.indexedRoot, [
                .rootIndex: [.number("3")],
                .radicand: [.fraction(
                    numerator: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])],
                    denominator: [.fraction(numerator: [.number("3")], denominator: [.number("4")])]
                )],
            ])),
            ("cube-root", try makeTemplate(.cubeRoot, [
                .radicand: [.fraction(
                    numerator: [.fraction(numerator: [.number("1")], denominator: [.number("2")])],
                    denominator: [.fraction(numerator: [.number("3")], denominator: [.number("4")])]
                )],
            ])),
            ("limit", try makeTemplate(.limit, [
                .variable: [.symbol("x")], .approach: [.number("0")],
                .body: [.fraction(numerator: [.number("1")], denominator: [.symbol("x")])],
            ])),
            ("bounded-integral", try makeTemplate(.integral(.bounded), [
                .lowerBound: [.number("0")], .upperBound: [.number("1")],
                .body: [.superscript(base: [.symbol("x")], script: [.number("2")])],
                .variable: [.symbol("x")],
            ])),
        ]

        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 29)
        for (name, template) in fixtures {
            let formula = try Formula(content: [.template(template)])
            let layout = try makeLayout(for: formula, metrics: metrics)
            #expect(layout.plan.caretStops.map(\.position) == formula.logicalPositions())
            #expect(!layout.plan.diagnostics.contains { if case .missingCaretGeometry = $0 { true } else { false } })
            if name == "overline" {
                #expect(layout.plan.fragments.contains { $0.kind == .fractionRule && $0.bounds.size.width > 0 })
            }
            #expect(layout.plan.bounds.size.width > 0 && layout.plan.bounds.size.height > metrics.ascent + metrics.descent)
            if name == "indexed-root" || name == "cube-root" {
                let radical = try #require(layout.plan.fragments.first { $0.kind == .radical }?.radicalAssembly)
                #expect(radical.minimumHeightSatisfied)
                #expect(radical.construction == .variantGlyph || radical.construction == .glyphAssembly)
            }

            let width = max(640, Int(ceil(layout.plan.bounds.size.width + 64)))
            let height = max(260, Int(ceil(layout.plan.bounds.size.height + 64)))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw TestContextError.unavailable
            }
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.translateBy(x: 32, y: 32)
            try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)
            guard let image = context.makeImage() else { throw TestContextError.unavailable }
            let url = URL(fileURLWithPath: "/private/tmp/eMathica-formula-layout-\(name).png")
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
                throw TestContextError.unavailable
            }
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
    }

    @Test func fallbackGlyphsDrawWithTheirCapturedFontRuns() throws {
        let formula = try Formula(content: [.symbol("x漢")])
        let layout = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 7))
        let run = try #require(layout.plan.fragments.first?.shapedRun)
        #expect(run.fontRuns.count >= 2)
        #expect(run.fontRuns.contains { $0.font.isFallback })
        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: try makeContext())
    }

    @Test func fontLeaseRejectsAPlanWithAnotherExactLayoutBasis() throws {
        let formula = try Formula(content: [.symbol("x")])
        let first = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 7))
        let second = try makeLayout(for: formula, metrics: CoreTextFormulaLayoutMetrics(font: font, revision: 8))
        #expect(first.plan.layoutBasis != second.plan.layoutBasis)
        #expect(throws: CoreGraphicsFormulaRendererError.layoutBasisMismatch) {
            try renderer.draw(plan: second.plan, resources: first.fontResources, in: makeContext())
        }
    }

    @Test func drawingUsesOnlyPlanAndLeaseInputs() throws {
        let formula = try Formula(content: [.symbol("x"), .operation("+"), .number("123")])
        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 7)
        let layout = try makeLayout(for: formula, metrics: metrics)
        let positions = layout.plan.fragments.compactMap(\.shapedRun).flatMap(\.glyphs).map(\.position)
        let first = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let last = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        let selection = try layout.plan.selectionGeometry(
            for: FormulaSelection(anchor: first, focus: last), formula: formula,
            metrics: metrics, request: request
        )
        let caret = try layout.plan.caretGeometry(
            for: first, formula: formula,
            metrics: metrics, request: request
        )
        try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: try makeContext(),
                          selectionRects: selection, caretRect: caret)
        #expect(layout.plan.fragments.compactMap(\.shapedRun).flatMap(\.glyphs).map(\.position) == positions)
    }

    #if FORMULAUI_APPLE_PERFORMANCE_PROBE
    @Test func releaseDrawPerformanceAtProbeScales() throws {
        print("APPLE_DRAW_PERF,atoms,glyphs,plan_ms,draw_ms,total_ms,probe_baseline_draw_ms")
        for atomCount in [100, 1_000, 5_000] {
            let nodes: [FormulaNode] = (0..<atomCount).map { index in
                switch index % 3 {
                case 0: .symbol("x")
                case 1: .operation("+")
                default: .number("1234")
                }
            }
            let formula = try Formula(content: nodes)
            let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 7)
            var planSamples: [Double] = []
            var drawSamples: [Double] = []
            var glyphCount = 0
            for _ in 0..<5 {
                let planStart = DispatchTime.now().uptimeNanoseconds
                let layout = try makeLayout(for: formula, metrics: metrics)
                let planElapsed = Double(DispatchTime.now().uptimeNanoseconds - planStart) / 1_000_000
                let context = try makeContext()
                let drawStart = DispatchTime.now().uptimeNanoseconds
                try renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context)
                let drawElapsed = Double(DispatchTime.now().uptimeNanoseconds - drawStart) / 1_000_000
                planSamples.append(planElapsed)
                drawSamples.append(drawElapsed)
                glyphCount = layout.plan.fragments.compactMap(\.shapedRun).flatMap(\.glyphs).count
            }
            let planMedian = median(planSamples)
            let drawMedian = median(drawSamples)
            print("APPLE_DRAW_PERF,\(atomCount),\(glyphCount),\(String(format: "%.3f", planMedian)),\(String(format: "%.3f", drawMedian)),\(String(format: "%.3f", planMedian + drawMedian)),\([0.116, 0.785, 3.541][[100, 1_000, 5_000].firstIndex(of: atomCount)!])")
        }
    }

    private func median(_ values: [Double]) -> Double {
        values.sorted()[values.count / 2]
    }
    #endif

    private func makeContext() throws -> CGContext {
        guard let context = CGContext(data: nil, width: 1024, height: 256, bitsPerComponent: 8,
                                     bytesPerRow: 1024 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw TestContextError.unavailable
        }
        return context
    }

    private func makeLayout(for formula: Formula, metrics: CoreTextFormulaLayoutMetrics) throws -> CoreTextFormulaLayout {
        try metrics.makeLayout { provider in
            try FormulaLayoutEngine.makePlan(for: formula, metrics: provider, request: request)
        }
    }

    private func keyEvent(
        _ characters: String,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifierFlags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ))
    }

    private func coreTextScalarOffsets(_ text: String, font: CTFont) -> [Double] {
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        ))
        var utf16Boundaries = [0]
        var count = 0
        for scalar in text.unicodeScalars {
            count += scalar.value > 0xFFFF ? 2 : 1
            utf16Boundaries.append(count)
        }
        return utf16Boundaries.map { Double(CTLineGetOffsetForStringIndex(line, $0, nil)) }
    }

    @Test func openTypeMathTableProvidesExtendedConstantsItalicsAndHorizontalVariants() throws {
        let xits = try CoreTextFormulaFont.xitsMath(size: 20)
        let metrics = CoreTextFormulaLayoutMetrics(font: xits, revision: 91)
        #expect(metrics.mathConstants.scriptScriptScale < metrics.scriptScale)
        #expect(metrics.mathConstants.displayOperatorMinHeight > 20)
        #expect(metrics.mathConstants.radicalDegreeBottomRaisePercent == 70)

        let fRun = metrics.shape("f", role: .symbol)
        let fGlyph = try #require(fRun.fontRuns.first?.glyphs.first)
        let fFont = try #require(fRun.fontRuns.first?.font)
        #expect(metrics.italicsCorrection(for: fGlyph, in: fFont) > 0,
                "italic math f in XITSMath should report positive italics correction")

        let aRun = metrics.shape("a", role: .symbol)
        let aGlyph = try #require(aRun.fontRuns.first?.glyphs.first)
        let aFont = try #require(aRun.fontRuns.first?.font)
        #expect(metrics.topAccentAttachment(for: aGlyph, in: aFont) != nil,
                "XITSMath should provide MathTopAccentAttachment for math symbols")

        let arrowRun = metrics.shape("→", role: .operation)
        let horizontalStretch = metrics.resolveHorizontalGlyphStretch(arrowRun, minimumWidth: 60)
        #expect(horizontalStretch != nil && horizontalStretch?.minimumHeightSatisfied == true,
                "XITSMath should stretch horizontal arrows via MathVariants")
    }

    @Test func vectorStretchesHorizontallyAndLimitedRadicalDrawsGracefully() throws {
        let xits = try CoreTextFormulaFont.xitsMath(size: 20)
        let metrics = CoreTextFormulaLayoutMetrics(font: xits, revision: 92)
        let vectorTemplate = try FormulaTemplate(kind: .vector, branches: [
            .init(.value, content: [.symbol("A"), .symbol("B"), .symbol("C")]),
        ])
        let vectorFormula = try Formula(content: [.template(vectorTemplate)])
        let vectorLayout = try makeLayout(for: vectorFormula, metrics: metrics)
        let arrowFragments = vectorLayout.plan.fragments.filter { $0.kind == .operation && $0.shapedRun?.text == "→" }
        let arrowMinX = arrowFragments.map(\.bounds.minX).min() ?? 0
        let arrowMaxX = arrowFragments.map(\.bounds.maxX).max() ?? 0
        let valueRegion = try #require(vectorLayout.plan.structureRegions.first {
            $0.path == [.item(0), .templateBranch(.value)]
        })
        #expect(arrowMaxX - arrowMinX >= valueRegion.bounds.size.width * 0.9,
                "wide vector should stretch arrow to span ABC")

        let fallbackFont = CTFontCreateWithName("Helvetica" as CFString, 20, nil)
        let fallbackMetrics = CoreTextFormulaLayoutMetrics(font: fallbackFont, revision: 93)
        let tallRadical = try Formula(content: [
            .squareRoot(radicand: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])]),
        ])
        let radicalLayout = try makeLayout(for: tallRadical, metrics: fallbackMetrics)
        #expect(radicalLayout.plan.diagnostics.contains {
            if case .radicalUsesLimitedSingleGlyph = $0 { true } else { false }
        })
        let context = try makeContext()
        try renderer.draw(plan: radicalLayout.plan, resources: radicalLayout.fontResources, in: context)
    }

    @Test func shapingCacheRetainsFontResourcesAndMapsGreekMathItalics() throws {
        let xits = try CoreTextFormulaFont.xitsMath(size: 20)
        let metrics = CoreTextFormulaLayoutMetrics(font: xits, revision: 94)
        let formula = try Formula(content: [
            .symbol("α"), .typedOperation(.add), .symbol("β"), .typedOperation(.add), .symbol("α"),
        ])
        let firstLayout = try makeLayout(for: formula, metrics: metrics)
        let secondLayout = try makeLayout(for: formula, metrics: metrics)
        let context = try makeContext()
        try renderer.draw(plan: firstLayout.plan, resources: firstLayout.fontResources, in: context)
        try renderer.draw(plan: secondLayout.plan, resources: secondLayout.fontResources, in: context)
        let alphaGlyph = try #require(firstLayout.plan.fragments.first?.shapedRun?.fontRuns.first?.glyphs.first)
        #expect(alphaGlyph.identifier > 0)
    }
}

private enum TestContextError: Error {
    case unavailable
}

private final class ShapeCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record() {
        lock.lock()
        storage += 1
        lock.unlock()
    }
}

private struct CountingLayoutMetrics: FormulaLayoutMetrics {
    let base: any FormulaLayoutMetrics
    let counter: ShapeCallCounter

    var revision: UInt64 { base.revision }
    var fontIdentity: String { base.fontIdentity }
    var sizeIdentity: String { base.sizeIdentity }
    var ascent: Double { base.ascent }
    var descent: Double { base.descent }
    var mathAxisHeight: Double { base.mathAxisHeight }
    var fractionRuleThickness: Double { base.fractionRuleThickness }
    var fractionNumeratorGap: Double { base.fractionNumeratorGap }
    var fractionDenominatorGap: Double { base.fractionDenominatorGap }
    var scriptScale: Double { base.scriptScale }
    var superscriptShiftUp: Double { base.superscriptShiftUp }
    var subscriptShiftDown: Double { base.subscriptShiftDown }
    var radicalVerticalGap: Double { base.radicalVerticalGap }
    var radicalRuleThickness: Double { base.radicalRuleThickness }
    var radicalExtraAscender: Double { base.radicalExtraAscender }
    var nodeSpacing: Double { base.nodeSpacing }
    var emptyBranchAdvance: Double { base.emptyBranchAdvance }
    var slotPadding: Double { base.slotPadding }

    func shape(_ text: String, role: LayoutGlyphRole) -> ResolvedShapedRun {
        counter.record()
        return base.shape(text, role: role)
    }

    func resolveRadical(
        minimumHeight: Double,
        radicandAscent: Double,
        radicandDescent: Double,
        radicandWidth: Double,
        radical: ResolvedShapedRun
    ) -> RadicalResolution {
        base.resolveRadical(
            minimumHeight: minimumHeight,
            radicandAscent: radicandAscent,
            radicandDescent: radicandDescent,
            radicandWidth: radicandWidth,
            radical: radical
        )
    }
}
#endif
