#if canImport(SwiftUI) && canImport(CoreText) && canImport(CoreGraphics)
import CoreGraphics
import CoreText
import Formula
import FormulaUI
import FormulaUIApple
import MathKeyboard
import SwiftUI

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Draws key legends through the same Formula layout and glyph renderer used by authoring.
/// The projection is presentation-only: it never emits keyboard intents or edits a Formula.
struct MathKeyboardFormulaKeycap: View {
    let key: MathKeyboardKey
    let intent: MathKeyboardIntent?
    let title: String
    let foreground: Color

    var body: some View {
        Canvas { graphics, size in
            guard let content = formulaContent(),
                  let formula = try? Formula(content: content) else { return }

            let pointSize = max(11, min(19, size.height * 0.42))
            guard let font = try? CoreTextFormulaFont.xitsMath(size: pointSize) else { return }
            // The compact key legend needs less clearance around its radical than
            // a full-size authored formula. Keep this adjustment display-only.
            let metrics = CoreTextFormulaLayoutMetrics(
                font: font,
                revision: 1,
                radicalGlyphScale: 0.82,
                radicalVerticalGapScale: 0.35,
                radicalExtraAscenderScale: 0.25
            )
            let request = LayoutRequest(availableWidth: max(1, size.width - 12))

            guard let layout = try? metrics.makeLayout(using: {
                try FormulaLayoutEngine.makePlan(for: formula, metrics: $0, request: request)
            }) else { return }

            let planSize = layout.plan.bounds.size
            guard planSize.width > 0, planSize.height > 0 else { return }
            let scale = min(1, max(1, size.width - 12) / planSize.width, max(1, size.height - 10) / planSize.height)
            guard scale.isFinite, scale > 0 else { return }

            graphics.withCGContext { context in
                context.saveGState()
                // Formula's Core Graphics renderer uses a y-up context. SwiftUI
                // Canvas supplies a flipped context, so restore the math-space
                // orientation before positioning the centered key legend.
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                context.translateBy(
                    x: (size.width - planSize.width * scale) / 2,
                    y: (size.height - planSize.height * scale) / 2
                )
                context.scaleBy(x: scale, y: scale)
                let color = Self.cgColor(foreground)
                let style = FormulaRenderStyle(glyphColor: color, ruleColor: color, caretColor: color)
                try? CoreGraphicsFormulaRenderer().draw(
                    plan: layout.plan,
                    resources: layout.fontResources,
                    in: context,
                    style: style
                )
                context.restoreGState()
            }
        }
        .accessibilityHidden(true)
    }

    private func formulaContent() -> [FormulaNode]? {
        switch key.id {
        case "fraction":
            return [FormulaNode.fraction(numerator: [.symbol("a")], denominator: [.symbol("b")])]
        case "overline":
            return [.symbol("x\u{0305}")]
        case "group-parentheses", "fixed-()", "alpha-group":
            return [
                .operation("("),
                .slot(role: .generic, content: []),
                .operation(")"),
            ]
        case "fixed-π":
            return [.pi]
        default:
            return formulaContent(for: intent)
        }
    }

    private func formulaContent(for intent: MathKeyboardIntent?) -> [FormulaNode]? {
        guard let intent else { return nil }
        switch intent {
        case .insertNumber(let value):
            return [.number(String(value))]
        case .insertSymbol(let symbol):
            return [.symbol(symbol)]
        case .insertPi:
            return [.pi]
        case .insertOperator(let operation):
            return [.operation(operatorGlyph(for: operation) ?? title)]
        case .insertComparison(let comparison):
            return [.operation(comparisonGlyph(for: comparison) ?? title)]
        case .insertFraction:
            // The fixed keypad's division key performs a fraction edit but its
            // legend remains the conventional division glyph.
            if key.id == "fixed-÷" { return [.operation("÷")] }
            return [.fraction(numerator: [.slot(role: .numerator, content: [])],
                              denominator: [.slot(role: .denominator, content: [])])]
        case .insertSquareRoot:
            return [.squareRoot(radicand: [.symbol("x")])]
        case .insertSquare:
            return [.superscript(
                base: [.symbol("x")],
                script: [.number("2")]
            )]
        case .insertSuperscript:
            return [.superscript(
                base: [.symbol("x")],
                script: [.symbol("n")]
            )]
        case .insertSubscript:
            return [.subscripted(
                base: [.symbol("x")],
                script: [.symbol("n")]
            )]
        case .insertFunction(let function):
            switch function {
            case .sine: return [.sine(argument: [.slot(role: .generic, content: [])])]
            case .cosine: return [.cosine(argument: [.slot(role: .generic, content: [])])]
            default: return [.operation(key.title)]
            }
        case .insertGroup(let delimiter):
            let glyphs: (String, String)
            switch delimiter {
            case .parentheses: glyphs = ("(", ")")
            case .brackets: glyphs = ("[", "]")
            case .braces: glyphs = ("{", "}")
            }
            return [.operation(glyphs.0), .slot(role: .generic, content: []), .operation(glyphs.1)]
        case .insertNamedOperation(let named):
            return namedOperationContent(named)
        default:
            // Navigation, host controls, mode switches and unavailable
            // operations are not mathematical key legends.
            return [.operation(title)]
        }
    }

    private func namedOperationContent(_ named: MathKeyboardNamedOperation) -> [FormulaNode]? {
        switch named {
        case .matrix:
            return matrixTemplate(rows: 2, columns: 2, determinant: false, parenthesized: false)
        case .matrixThreeByThree:
            return matrixTemplate(rows: 3, columns: 3, determinant: false, parenthesized: false)
        case .parenthesizedMatrix:
            return matrixTemplate(rows: 2, columns: 2, determinant: false, parenthesized: true)
        case .determinant:
            return matrixTemplate(rows: 2, columns: 2, determinant: true, parenthesized: false)
        case .cases:
            return piecewiseTemplate(caseCount: 2)
        case .threeCases:
            return piecewiseTemplate(caseCount: 3)
        case .vector:
            return templateNodes(kind: .vector, branches: [
                FormulaTemplateBranchContent(.value, content: [.symbol("x")])
            ])
        case .overline:
            return templateNodes(kind: .overline, branches: [
                FormulaTemplateBranchContent(.value, content: [.symbol("x")])
            ])
        case .binomial:
            return templateNodes(kind: .binomial, branches: [
                FormulaTemplateBranchContent(.upper, content: [.symbol("n")]),
                FormulaTemplateBranchContent(.lower, content: [.symbol("k")]),
            ])
        case .logarithmWithBase:
            return templateNodes(kind: .logarithmWithBase, branches: [
                FormulaTemplateBranchContent(.lower, content: [.symbol("a")]),
                FormulaTemplateBranchContent(.argument, content: [.slot(role: .generic, content: [])]),
            ])
        case .parametric:
            return templateNodes(kind: .parametric(dimensions: 2), branches: [
                FormulaTemplateBranchContent(.component(0), content: [.slot(role: .generic, content: [])]),
                FormulaTemplateBranchContent(.component(1), content: [.slot(role: .generic, content: [])]),
            ])
        case .parametricThreeDimensional:
            return templateNodes(kind: .parametric(dimensions: 3), branches: [
                FormulaTemplateBranchContent(.component(0), content: [.slot(role: .generic, content: [])]),
                FormulaTemplateBranchContent(.component(1), content: [.slot(role: .generic, content: [])]),
                FormulaTemplateBranchContent(.component(2), content: [.slot(role: .generic, content: [])]),
            ])
        case .absoluteValue:
            return [.operation("|"), .symbol("x"), .operation("|")]
        case .floor:
            return [.operation("⌊"), .symbol("x"), .operation("⌋")]
        case .ceiling:
            return [.operation("⌈"), .symbol("x"), .operation("⌉")]
        default:
            return [.operation(title)]
        }
    }

    private func templateNodes(
        kind: FormulaTemplateKind,
        branches: [FormulaTemplateBranchContent]? = nil
    ) -> [FormulaNode]? {
        guard let template = try? FormulaTemplate(kind: kind, branches: branches) else {
            return [.operation(title)]
        }
        return [.template(template)]
    }

    private func matrixTemplate(rows: Int, columns: Int, determinant: Bool, parenthesized: Bool) -> [FormulaNode]? {
        var branches: [FormulaTemplateBranchContent] = []
        for row in 0..<rows {
            for column in 0..<columns {
                branches.append(FormulaTemplateBranchContent(
                    .matrixCell(row: row, column: column),
                    content: [.slot(role: .generic, content: [])]
                ))
            }
        }
        let kind: FormulaTemplateKind = parenthesized
            ? .parenthesizedMatrix(rows: rows, columns: columns)
            : .matrix(rows: rows, columns: columns, determinant: determinant)
        return templateNodes(kind: kind, branches: branches)
    }

    private func piecewiseTemplate(caseCount: Int) -> [FormulaNode]? {
        var branches: [FormulaTemplateBranchContent] = []
        for index in 0..<caseCount {
            branches.append(FormulaTemplateBranchContent(
                .caseValue(index),
                content: [.slot(role: .generic, content: [])]
            ))
            branches.append(FormulaTemplateBranchContent(
                .caseCondition(index),
                content: [.slot(role: .generic, content: [])]
            ))
        }
        return templateNodes(kind: .piecewise(caseCount: caseCount), branches: branches)
    }

    private func operatorGlyph(for operation: MathKeyboardOperator) -> String? {
        switch operation {
        case .add: "+"
        case .subtract: "−"
        case .multiply: "×"
        case .divide: "÷"
        case .decimalPoint: "."
        default: nil
        }
    }

    private func comparisonGlyph(for comparison: FormulaComparisonOperator) -> String? {
        switch comparison {
        case .equal: "="
        case .lessThan: "<"
        case .lessThanOrEqual: "≤"
        case .greaterThan: ">"
        case .greaterThanOrEqual: "≥"
        case .notEqual: "≠"
        }
    }

    private static func cgColor(_ color: Color) -> CGColor {
        #if os(macOS)
        NSColor(color).cgColor
        #elseif canImport(UIKit)
        UIColor(color).cgColor
        #else
        CGColor(gray: 0.95, alpha: 1)
        #endif
    }
}
#endif
