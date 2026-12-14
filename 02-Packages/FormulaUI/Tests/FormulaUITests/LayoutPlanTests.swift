import Foundation
import Formula
import FormulaUI
import Testing

@Suite("FormulaUI LayoutPlan core")
struct LayoutPlanTests {
    private let metrics = FixedLayoutMetrics()
    private let request = LayoutRequest(availableWidth: 500)

    @Test func xPlusNumberExposesOnlyFormulaCanonicalCaretStops() throws {
        let formula = try Formula(content: [.symbol("x"), .operation("+"), .number("123")])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let expected: [FormulaAddress] = [
            FormulaAddress(location: .sequenceGap(0)),
            FormulaAddress(location: .sequenceGap(1)),
            FormulaAddress(location: .sequenceGap(2)),
            FormulaAddress(path: [.item(2)], location: .leafOffset(1)),
            FormulaAddress(path: [.item(2)], location: .leafOffset(2)),
            FormulaAddress(location: .sequenceGap(3)),
        ]
        #expect(plan.caretStops.map(\.position.address) == expected)
        #expect(plan.caretStops.allSatisfy { $0.position.basis == formula.basis })
        for address in expected {
            #expect(try formula.position(at: address).basis == plan.formulaBasis)
        }
    }

    @Test func nestedSupportedStructuresProduceBranchStopsAndRegions() throws {
        let formula = try Formula(content: [
            .fraction(
                numerator: [.group(delimiter: .parentheses, content: [.number("12")])],
                denominator: [.squareRoot(radicand: [.slot(role: .radicand, content: [])])]
            ),
            .superscript(base: [.symbol("x")], script: [.number("2")]),
            .subscripted(base: [.symbol("y")], script: [.slot(role: .subscriptIndex, content: [])]),
            .incomplete,
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        #expect(!plan.caretStops.isEmpty)
        #expect(plan.caretStops.allSatisfy { (try? formula.position(at: $0.position.address)) == $0.position })
        #expect(plan.structureRegions.contains { $0.path.contains(.numerator) })
        #expect(plan.structureRegions.contains { $0.path.contains(.denominator) })
        #expect(plan.structureRegions.contains { $0.path.contains(.radicand) })
        #expect(plan.structureRegions.contains { $0.path.contains(.superscriptContent) })
        #expect(plan.structureRegions.contains { $0.path.contains(.subscriptContent) })
        #expect(plan.diagnostics.contains { if case .incompleteNode = $0 { true } else { false } })
        #expect(!plan.diagnostics.contains { if case .missingCaretGeometry = $0 { true } else { false } })
    }

    @Test func longAndTallLayoutsRetainCompleteUnwrappedGeometryForHostViewports() throws {
        let longContent = (0..<48).flatMap { _ in
            [FormulaNode.symbol("x"), .typedOperation(.add)]
        } + [.number("1")]
        let longFormula = try Formula(content: longContent)
        let narrowRequest = LayoutRequest(availableWidth: 180)
        let longPlan = try FormulaLayoutEngine.makePlan(for: longFormula, metrics: metrics, request: narrowRequest)
        #expect(longPlan.bounds.size.width > narrowRequest.availableWidth)
        #expect(Set(longPlan.caretStops.map(\.visualLine)).count == 1, "the host scrolls long formulas without introducing math line wraps")
        #expect(longPlan.caretStops.map(\.position) == longFormula.logicalPositions())

        func nestedFraction(_ depth: Int) -> FormulaNode {
            guard depth > 0 else { return .number("1") }
            return .fraction(numerator: [nestedFraction(depth - 1)], denominator: [.number("2")])
        }

        let matrixKind = FormulaTemplateKind.matrix(rows: 12, columns: 2, determinant: false)
        let matrix = try Formula(content: [
            .template(try FormulaTemplate(kind: matrixKind, branches: matrixKind.branchOrder.map { branch in
                FormulaTemplateBranchContent(branch, content: [nestedFraction(3)])
            })),
        ])
        let matrixPlan = try FormulaLayoutEngine.makePlan(for: matrix, metrics: metrics, request: narrowRequest)
        #expect(matrixPlan.bounds.size.height > 400, "a tall matrix keeps its full layout geometry for vertical scrolling")
        #expect(matrixPlan.caretStops.map(\.position) == matrix.logicalPositions())
        #expect(matrixPlan.caretStops.allSatisfy {
            $0.caretBounds.minX.isFinite && $0.caretBounds.minY.isFinite
                && $0.caretBounds.size.width.isFinite && $0.caretBounds.size.height.isFinite
                && $0.caretBounds.size.width >= 0 && $0.caretBounds.size.height >= 0
        })

        let matrixPositions = matrix.logicalPositions()
        let selection = FormulaSelection(
            anchor: try #require(matrixPositions.first),
            focus: try #require(matrixPositions.last)
        )
        let selectionGeometry = try matrixPlan.selectionGeometry(
            for: selection, formula: matrix, metrics: metrics, request: narrowRequest
        )
        #expect(!selectionGeometry.isEmpty, "selection geometry must remain available across offscreen branches")
        #expect(selectionGeometry.allSatisfy {
            $0.minX.isFinite && $0.minY.isFinite && $0.size.width.isFinite && $0.size.height.isFinite
                && $0.size.width >= 0 && $0.size.height >= 0
        })
    }

    @Test func absoluteValueUsesTwoDelimitersWithoutChangingAuthoringPositions() throws {
        for argument: [FormulaNode] in [[], [.symbol("z"), .operation("+"), .number("1")]] {
            let formula = try Formula(content: [.template(FormulaTemplate(
                kind: .application(.absoluteValue), branches: [.init(.argument, content: argument)]
            ))])
            let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
            let bars = plan.fragments.filter { $0.kind == .groupDelimiter }
            #expect(bars.map { $0.shapedRun?.text } == ["|", "|"])
            #expect(bars.first?.bounds.minX != bars.last?.bounds.minX)
            #expect(plan.caretStops.map(\.position) == formula.logicalPositions())
            #expect(plan.caretStops.contains { $0.position.address.path == [.item(0), .templateBranch(.argument)] })
        }
    }

    @Test func typedBuiltInsAndConditionBranchesUseOnlyCanonicalPositions() throws {
        let formula = try Formula(content: [
            .pi,
            .sine(argument: [.symbol("x")]),
            .cosine(argument: [.pi]),
            .condition(.comparison(.lessThanOrEqual, lhs: [.symbol("x")], rhs: [.number("1")])),
            .condition(.allOf([
                .condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")])),
                .condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [.number("1")])),
            ])),
            .condition(.isDefined([.number("1"), .operation("/"), .symbol("x")])),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)

        #expect(plan.fragments.contains { $0.kind == .symbol && $0.shapedRun?.text == "π" })
        #expect(plan.fragments.contains { $0.kind == .functionName && $0.shapedRun?.text == "sin" })
        #expect(plan.fragments.contains { $0.kind == .functionName && $0.shapedRun?.text == "cos" })
        #expect(plan.fragments.contains { $0.kind == .comparisonOperator && $0.shapedRun?.text == "≤" })
        #expect(plan.fragments.contains { $0.kind == .conditionSeparator && $0.shapedRun?.text == "∧" })
        #expect(plan.fragments.contains { $0.kind == .conditionName && $0.shapedRun?.text == "isDefined" })
        #expect(plan.caretStops.map(\.position) == formula.logicalPositions())
        #expect(plan.caretStops.allSatisfy {
            $0.position.basis == formula.basis
                && (try? formula.position(at: $0.position.address)) == $0.position
        })
        #expect(!plan.diagnostics.contains { if case .missingCaretGeometry = $0 { true } else { false } })

        let piBounds = try #require(plan.fragments.first { $0.kind == .symbol && $0.shapedRun?.text == "π" }?.bounds)
        let piSelection = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(location: .sequenceGap(0))),
            focus: formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        ), formula: formula, metrics: metrics, request: request)
        #expect(piSelection.contains(piBounds))

        let sineBranch = try #require(plan.structureRegions.first { $0.path == [.item(1), .sineArgument] })
        let sineHit = try plan.hitTest(
            LayoutPoint(x: sineBranch.bounds.midX, y: sineBranch.bounds.midY),
            formula: formula, metrics: metrics, request: request
        )
        #expect(sineHit.address.path.hasPrefix([.item(1), .sineArgument]))

        let cosineBranch = try #require(plan.structureRegions.first { $0.path == [.item(2), .cosineArgument] })
        let cosineHit = try plan.hitTest(
            LayoutPoint(x: cosineBranch.bounds.midX, y: cosineBranch.bounds.midY),
            formula: formula, metrics: metrics, request: request
        )
        #expect(cosineHit.address.path.hasPrefix([.item(2), .cosineArgument]))

        let lhsRegion = try #require(plan.structureRegions.first { $0.path == [.item(3), .conditionLeft] })
        let rhsRegion = try #require(plan.structureRegions.first { $0.path == [.item(3), .conditionRight] })
        let lhsHit = try plan.hitTest(
            LayoutPoint(x: lhsRegion.bounds.midX, y: lhsRegion.bounds.midY),
            formula: formula, metrics: metrics, request: request
        )
        let rhsHit = try plan.hitTest(
            LayoutPoint(x: rhsRegion.bounds.midX, y: rhsRegion.bounds.midY),
            formula: formula, metrics: metrics, request: request
        )
        #expect(lhsHit.address.path.hasPrefix([.item(3), .conditionLeft]))
        #expect(rhsHit.address.path.hasPrefix([.item(3), .conditionRight]))

        let operatorFragment = try #require(plan.fragments.first {
            $0.kind == .comparisonOperator && $0.shapedRun?.text == "≤"
        })
        let operatorHit = try plan.hitTest(
            LayoutPoint(x: operatorFragment.bounds.midX, y: operatorFragment.bounds.midY),
            formula: formula, metrics: metrics, request: request
        )
        #expect(try formula.position(at: operatorHit.address) == operatorHit)
        #expect(operatorHit.address.path.hasPrefix([.item(3)]))

        let firstAllOfChild = try #require(plan.structureRegions.first {
            $0.path == [.item(4), .conditionItems, .item(0)]
        })
        let secondAllOfChild = try #require(plan.structureRegions.first {
            $0.path == [.item(4), .conditionItems, .item(1)]
        })
        #expect(firstAllOfChild.bounds.minX < secondAllOfChild.bounds.minX)
        let allOfHit = try plan.hitTest(
            LayoutPoint(x: secondAllOfChild.bounds.midX, y: secondAllOfChild.bounds.midY),
            formula: formula, metrics: metrics, request: request
        )
        #expect(allOfHit.address.path.hasPrefix([.item(4), .conditionItems, .item(1)]))

        let isDefinedRegion = try #require(plan.structureRegions.first {
            $0.path == [.item(5), .conditionExpression]
        })
        let definedHit = try plan.hitTest(
            LayoutPoint(x: isDefinedRegion.bounds.midX, y: isDefinedRegion.bounds.midY),
            formula: formula, metrics: metrics, request: request
        )
        #expect(definedHit.address.path.hasPrefix([.item(5), .conditionExpression]))
    }

    @Test func keyboardTemplateFamiliesRenderAndExposeEveryNestedCaretStop() throws {
        let kinds: [FormulaTemplateKind] = [
            .application(.tangent), .application(.minimum), .logarithmWithBase, .indexedRoot,
            .cubeRoot, .binomial, .matrix(rows: 2, columns: 2, determinant: false),
            .parenthesizedMatrix(rows: 2, columns: 2), .matrix(rows: 2, columns: 2, determinant: true),
            .piecewise(caseCount: 3), .parametric(dimensions: 3), .vector, .overline,
            .setBuilder, .powerSet, .integral(.bounded), .integral(.double),
            .summation(bounded: true), .product(bounded: false), .limit,
            .derivative(order: 0, partial: false), .gradientApplication, .power(.reciprocal),
            .quantifier(.uniqueExistential),
        ]
        for kind in kinds {
            let formula = try Formula(content: [.template(try FormulaTemplate(kind: kind))])
            let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
            #expect(plan.fragments.contains { $0.shapedRun?.text != nil }, "\(kind) must produce visible notation")
            #expect(plan.caretStops.map(\.position.address) == formula.logicalPositions().map(\.address))
            #expect(!plan.diagnostics.contains { if case .missingCaretGeometry = $0 { true } else { false } })
            #expect(plan.structureRegions.contains { $0.path.contains { if case .templateBranch = $0 { true } else { false } } })
        }

        let nested = try Formula(content: [
            .template(try FormulaTemplate(kind: .matrix(rows: 2, columns: 2, determinant: false), branches: [
                .init(.matrixCell(row: 0, column: 0), content: [.template(try FormulaTemplate(kind: .quantifier(.universal)))]),
                .init(.matrixCell(row: 0, column: 1), content: [.symbol("x")]),
                .init(.matrixCell(row: 1, column: 0), content: [.number("1")]),
                .init(.matrixCell(row: 1, column: 1), content: [.incomplete]),
            ])),
        ])
        let nestedPlan = try FormulaLayoutEngine.makePlan(for: nested, metrics: metrics, request: request)
        #expect(!nestedPlan.diagnostics.contains { if case .missingCaretGeometry = $0 { true } else { false } })
        #expect(nestedPlan.caretStops.count == nested.logicalPositions().count)
    }

    @Test func overlineUsesRuleAndPreservesValueBranchGeometry() throws {
        let kind = FormulaTemplateKind.overline
        let formula = try Formula(content: [.template(try FormulaTemplate(kind: kind, branches: [
            .init(.value, content: [.symbol("x")]),
        ]))])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        #expect(!plan.fragments.contains { $0.shapedRun?.text.contains("overline") == true })
        let rules = plan.fragments.filter { $0.kind == .fractionRule }
        let rule = try #require(rules.first)
        #expect(rules.count == 1)
        #expect(rule.bounds.size.width > 0)
        let value = try #require(plan.fragments.first {
            $0.shapedRun?.text == "x"
        })
        #expect(rule.bounds.maxY <= value.bounds.minY - metrics.radicalVerticalGap + 0.001)

        let valuePath: [FormulaPathComponent] = [.item(0), .templateBranch(.value)]
        let valuePositions = formula.logicalPositions().filter { $0.address.path.starts(with: valuePath) }
        #expect(!valuePositions.isEmpty)
        #expect(valuePositions.allSatisfy { position in plan.caretStops.contains { $0.position == position } })
        let valueRegion = try #require(plan.structureRegions.first { $0.path == valuePath })
        let hit = try plan.hitTest(LayoutPoint(x: valueRegion.bounds.midX, y: valueRegion.bounds.midY),
                                   formula: formula, metrics: metrics, request: request)
        #expect(hit.address.path.starts(with: valuePath))

        let emptyFormula = try Formula(content: [.template(try FormulaTemplate(kind: kind, branches: [
            .init(.value, content: []),
        ]))])
        let emptyPlan = try FormulaLayoutEngine.makePlan(for: emptyFormula, metrics: metrics, request: request)
        let emptyRule = try #require(emptyPlan.fragments.first { $0.kind == .fractionRule })
        #expect(emptyRule.bounds.size.width > 0)
        #expect(emptyPlan.caretStops.map(\.position) == emptyFormula.logicalPositions())
        #expect(emptyPlan.diagnostics.contains {
            if case .emptyRequiredBranch(let path) = $0 { path == [.item(0), .templateBranch(.value)] } else { false }
        })
    }

    @Test func piecewiseRowsShareLeadingEdgeRegardlessOfExpressionWidth() throws {
        let template = try FormulaTemplate(kind: .piecewise(caseCount: 3), branches: [
            .init(.caseValue(0), content: [.symbol("x")]),
            .init(.caseCondition(0), content: [.symbol("x"), .operation("<"), .number("1")]),
            .init(.caseValue(1), content: [.superscript(base: [.symbol("x")], script: [.number("2")])]),
            .init(.caseCondition(1), content: [.number("1"), .operation("<"), .symbol("x"), .operation("<"), .number("2")]),
            .init(.caseValue(2), content: [.symbol("x"), .operation("+"), .number("123456")]),
            .init(.caseCondition(2), content: [.symbol("x"), .operation(">"), .number("2")]),
        ])
        let formula = try Formula(content: [.template(template)])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let leadingEdges = try (0..<3).map { row in
            let address = FormulaAddress(path: [.item(0), .templateBranch(.caseValue(row))],
                                         location: .sequenceGap(0))
            return try #require(plan.caretStops.first { $0.position.address == address }).caretBounds.midX
        }
        #expect(leadingEdges.allSatisfy { abs($0 - leadingEdges[0]) < 0.001 })
        let commas = plan.fragments.filter { $0.shapedRun?.text == "," }
        #expect(commas.count == 3)
        #expect(Set(commas.map { $0.glyphOrigin.x }).count == 1)
        #expect(plan.caretStops.map(\.position) == formula.logicalPositions())
    }

    @Test func mathematicalTemplateCompositionsUseTwoDimensionalBranchGeometry() throws {
        func plan(_ kind: FormulaTemplateKind) throws -> (Formula, LayoutPlan) {
            let formula = try Formula(content: [.template(try FormulaTemplate(kind: kind))])
            return (formula, try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request))
        }
        func branchCenterY(_ branch: FormulaTemplateBranch, in formula: Formula, plan: LayoutPlan) throws -> Double {
            let prefix: [FormulaPathComponent] = [.item(0), .templateBranch(branch)]
            let stop = try #require(plan.caretStops.first { $0.position.address.path.starts(with: prefix) })
            return stop.caretBounds.midY
        }

        let (powerFormula, power) = try plan(.power(.general))
        #expect(try branchCenterY(.exponent, in: powerFormula, plan: power)
            < branchCenterY(.base, in: powerFormula, plan: power))

        let (logFormula, logarithm) = try plan(.logarithmWithBase)
        #expect(try branchCenterY(.lower, in: logFormula, plan: logarithm)
            > branchCenterY(.argument, in: logFormula, plan: logarithm))

        let (binomialFormula, binomial) = try plan(.binomial)
        #expect(try branchCenterY(.upper, in: binomialFormula, plan: binomial)
            < branchCenterY(.lower, in: binomialFormula, plan: binomial))

        let piecewiseFormula = try Formula(content: [
            .template(try FormulaTemplate(kind: .piecewise(caseCount: 2))),
        ])
        let piecewise = try FormulaLayoutEngine.makePlan(for: piecewiseFormula, metrics: metrics, request: request)
        #expect(try branchCenterY(.caseValue(0), in: piecewiseFormula, plan: piecewise)
            < branchCenterY(.caseValue(1), in: piecewiseFormula, plan: piecewise))
        #expect(try abs(branchCenterY(.caseValue(0), in: piecewiseFormula, plan: piecewise)
            - branchCenterY(.caseCondition(0), in: piecewiseFormula, plan: piecewise)) < 1)

        let commas = piecewise.fragments.filter { $0.shapedRun?.text == "," }
            .sorted { $0.glyphOrigin.y < $1.glyphOrigin.y }
        #expect(commas.count == 2)
        for (row, comma) in commas.enumerated() {
            let base = try #require(piecewise.structureRegions.first { $0.path == [.item(0), .templateBranch(.caseValue(row))] })
            let rule = try #require(piecewise.structureRegions.first { $0.path == [.item(0), .templateBranch(.caseCondition(row))] })
            #expect(base.bounds.midX < comma.bounds.midX && comma.bounds.midX < rule.bounds.midX)
        }
        #expect(piecewise.caretStops.map(\.position) == piecewiseFormula.logicalPositions())

        let (limitFormula, limit) = try plan(.limit)
        #expect(try branchCenterY(.variable, in: limitFormula, plan: limit)
            > branchCenterY(.body, in: limitFormula, plan: limit))

        let (sumFormula, sum) = try plan(.summation(bounded: true))
        #expect(try branchCenterY(.upperBound, in: sumFormula, plan: sum)
            < branchCenterY(.body, in: sumFormula, plan: sum))
        #expect(try branchCenterY(.lowerBound, in: sumFormula, plan: sum)
            > branchCenterY(.body, in: sumFormula, plan: sum))

        let (integralFormula, integral) = try plan(.integral(.bounded))
        #expect(try branchCenterY(.upperBound, in: integralFormula, plan: integral)
            < branchCenterY(.body, in: integralFormula, plan: integral))
        #expect(try branchCenterY(.lowerBound, in: integralFormula, plan: integral)
            > branchCenterY(.body, in: integralFormula, plan: integral))

        let (derivativeFormula, derivative) = try plan(.derivative(order: 2, partial: false))
        #expect(try branchCenterY(.exponent, in: derivativeFormula, plan: derivative)
            < branchCenterY(.variable, in: derivativeFormula, plan: derivative))
        #expect(derivative.fragments.contains { $0.kind == .fractionRule })

        let combinedScripts = try Formula(content: [
            .subscripted(base: [.superscript(base: [.symbol("x")], script: [.number("2")])], script: [.symbol("i")]),
        ])
        let combinedPlan = try FormulaLayoutEngine.makePlan(for: combinedScripts, metrics: metrics, request: request)
        let superscriptStop = try #require(combinedPlan.caretStops.first {
            $0.position.address.path.contains(.superscriptContent)
        })
        let subscriptStop = try #require(combinedPlan.caretStops.first {
            $0.position.address.path.contains(.subscriptContent)
        })
        #expect(abs(superscriptStop.x - subscriptStop.x) < 0.01)
        #expect(combinedPlan.caretStops.map(\.position.address) == combinedScripts.logicalPositions().map(\.address))

        let matrixFormula = try Formula(content: [
            .template(try FormulaTemplate(kind: .matrix(rows: 2, columns: 1, determinant: false), branches: [
                .init(.matrixCell(row: 0, column: 0), content: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])]),
                .init(.matrixCell(row: 1, column: 0), content: [.number("123")]),
            ])),
        ])
        let matrix = try FormulaLayoutEngine.makePlan(for: matrixFormula, metrics: metrics, request: request)
        let delimiters = matrix.fragments.filter { $0.kind == .groupDelimiter }
        #expect(delimiters.count == 2)
        #expect(delimiters.allSatisfy { $0.scale == 1 })
        #expect(matrix.diagnostics.contains {
            if case .stretchyDelimiterUsesFallback = $0 { true } else { false }
        })
    }

    @Test func logarithmBaseStartsAfterNameAndArgumentStartsAfterBase() throws {
        let formula = try Formula(content: [.template(try FormulaTemplate(kind: .logarithmWithBase))])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let log = try #require(plan.fragments.first {
            $0.kind == .operation && $0.shapedRun?.text == "log"
        })
        let lower = try #require(plan.structureRegions.first {
            $0.path == [.item(0), .templateBranch(.lower)]
        })
        let argument = try #require(plan.structureRegions.first {
            $0.path == [.item(0), .templateBranch(.argument)]
        })
        let tolerance = 0.000_001
        #expect(lower.bounds.minX >= log.bounds.maxX - tolerance)
        #expect(argument.bounds.minX >= lower.bounds.maxX - tolerance)
    }

    @Test func allTypedComparisonOperatorsUseShapedOperatorFragments() throws {
        let relations: [(FormulaComparisonOperator, String)] = [
            (.equal, "="), (.notEqual, "≠"), (.lessThan, "<"),
            (.lessThanOrEqual, "≤"), (.greaterThan, ">"), (.greaterThanOrEqual, "≥"),
        ]
        for (relation, text) in relations {
            let formula = try Formula(content: [
                .condition(.comparison(relation, lhs: [.symbol("x")], rhs: [.number("1")]))
            ])
            let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
            let operatorFragment = try #require(plan.fragments.first {
                $0.kind == .comparisonOperator && $0.shapedRun?.text == text
            })
            #expect(operatorFragment.shapedRun != nil)
            let hit = try plan.hitTest(
                LayoutPoint(x: operatorFragment.bounds.midX, y: operatorFragment.bounds.midY),
                formula: formula, metrics: metrics, request: request
            )
            #expect(try formula.position(at: hit.address) == hit)
            #expect(plan.structureRegions.contains { $0.path == [.item(0), .conditionLeft] })
            #expect(plan.structureRegions.contains { $0.path == [.item(0), .conditionRight] })
        }
    }

    @Test func typedSelectionIncludesStructuralLabelsAndSeparatorsAtTheirAnchors() throws {
        let formula = try Formula(content: [
            .sine(argument: [.symbol("x")]),
            .condition(.comparison(.lessThan, lhs: [.symbol("a")], rhs: [.symbol("b")])),
            .condition(.allOf([
                .condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")])),
                .condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [.number("1")])),
            ])),
            .condition(.isDefined([.symbol("x")])),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)

        let sineArgument = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(path: [.item(0), .sineArgument], location: .sequenceGap(0))),
            focus: formula.position(at: FormulaAddress(path: [.item(0), .sineArgument], location: .sequenceGap(1)))
        ), formula: formula, metrics: metrics, request: request)
        let sineName = try #require(plan.fragments.first { $0.kind == .functionName && $0.shapedRun?.text == "sin" })
        #expect(!sineArgument.contains(sineName.bounds))

        let sineWhole = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(location: .sequenceGap(0))),
            focus: formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        ), formula: formula, metrics: metrics, request: request)
        #expect(sineWhole.contains {
            $0.minX <= sineName.bounds.minX && $0.maxX >= sineName.bounds.maxX
                && $0.minY <= sineName.bounds.minY && $0.maxY >= sineName.bounds.maxY
        })

        let comparisonSelection = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(path: [.item(1), .conditionLeft], location: .sequenceGap(0))),
            focus: formula.position(at: FormulaAddress(path: [.item(1), .conditionRight], location: .sequenceGap(1)))
        ), formula: formula, metrics: metrics, request: request)
        let lessThan = try #require(plan.fragments.first { $0.kind == .comparisonOperator && $0.shapedRun?.text == "<" })
        #expect(comparisonSelection.contains(lessThan.bounds))
        let lhsOnly = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(path: [.item(1), .conditionLeft], location: .sequenceGap(0))),
            focus: formula.position(at: FormulaAddress(path: [.item(1), .conditionLeft], location: .sequenceGap(1)))
        ), formula: formula, metrics: metrics, request: request)
        #expect(!lhsOnly.contains(lessThan.bounds))

        let allOfSelection = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(path: [.item(2), .conditionItems], location: .sequenceGap(0))),
            focus: formula.position(at: FormulaAddress(path: [.item(2), .conditionItems], location: .sequenceGap(2)))
        ), formula: formula, metrics: metrics, request: request)
        let conjunction = try #require(plan.fragments.first { $0.kind == .conditionSeparator })
        #expect(allOfSelection.contains(conjunction.bounds))
        let firstChildOnly = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(path: [.item(2), .conditionItems], location: .sequenceGap(0))),
            focus: formula.position(at: FormulaAddress(path: [.item(2), .conditionItems], location: .sequenceGap(1)))
        ), formula: formula, metrics: metrics, request: request)
        #expect(!firstChildOnly.contains(conjunction.bounds))

        let wholeAllOf = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(location: .sequenceGap(2))),
            focus: formula.position(at: FormulaAddress(location: .sequenceGap(3)))
        ), formula: formula, metrics: metrics, request: request)
        #expect(wholeAllOf.contains(conjunction.bounds))

        let definedExpression = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(path: [.item(3), .conditionExpression], location: .sequenceGap(0))),
            focus: formula.position(at: FormulaAddress(path: [.item(3), .conditionExpression], location: .sequenceGap(1)))
        ), formula: formula, metrics: metrics, request: request)
        let definedName = try #require(plan.fragments.first { $0.kind == .conditionName })
        #expect(!definedExpression.contains(definedName.bounds))
        let wholeDefined = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(location: .sequenceGap(3))),
            focus: formula.position(at: FormulaAddress(location: .sequenceGap(4)))
        ), formula: formula, metrics: metrics, request: request)
        #expect(wholeDefined.contains {
            $0.minX <= definedName.bounds.minX && $0.maxX >= definedName.bounds.maxX
                && $0.minY <= definedName.bounds.minY && $0.maxY >= definedName.bounds.maxY
        })
    }

    @Test func emptyTypedBranchesRemainVisibleAndNavigable() throws {
        let formula = try Formula(content: [
            .sine(argument: []),
            .cosine(argument: []),
            .condition(.comparison(.equal, lhs: [], rhs: [])),
            .condition(.allOf([])),
            .condition(.isDefined([])),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        #expect(plan.diagnostics.contains { if case .emptyRequiredBranch(path: [.item(0), .sineArgument]) = $0 { true } else { false } })
        #expect(plan.diagnostics.contains { if case .emptyRequiredBranch(path: [.item(1), .cosineArgument]) = $0 { true } else { false } })
        #expect(plan.diagnostics.contains { if case .emptyRequiredBranch(path: [.item(2), .conditionLeft]) = $0 { true } else { false } })
        #expect(plan.diagnostics.contains { if case .emptyRequiredBranch(path: [.item(2), .conditionRight]) = $0 { true } else { false } })
        #expect(plan.diagnostics.contains { if case .emptyAllOfPlaceholder(path: [.item(3)]) = $0 { true } else { false } })
        #expect(plan.diagnostics.contains { if case .emptyRequiredBranch(path: [.item(4), .conditionExpression]) = $0 { true } else { false } })
        #expect(plan.fragments.contains { $0.kind == .emptyBranchPlaceholder && $0.shapedRun?.text == "□" })
        #expect(!plan.fragments.contains { $0.shapedRun?.text == "true" })
        #expect(plan.caretStops.map(\.position) == formula.logicalPositions())

        let emptyAllOf = try plan.selectionGeometry(for: FormulaSelection(
            anchor: formula.position(at: FormulaAddress(location: .sequenceGap(3))),
            focus: formula.position(at: FormulaAddress(location: .sequenceGap(4)))
        ), formula: formula, metrics: metrics, request: request)
        let emptyPlaceholder = try #require(plan.fragments.first { $0.kind == .emptyBranchPlaceholder })
        #expect(emptyAllOf.contains(emptyPlaceholder.bounds))

        for path in [
            [FormulaPathComponent.item(0), .sineArgument],
            [.item(1), .cosineArgument],
            [.item(2), .conditionLeft],
            [.item(2), .conditionRight],
            [.item(3), .conditionItems],
            [.item(4), .conditionExpression],
        ] {
            let branch = try #require(plan.structureRegions.first { $0.path == path })
            let hit = try plan.hitTest(
                LayoutPoint(x: branch.bounds.midX, y: branch.bounds.midY),
                formula: formula, metrics: metrics, request: request
            )
            #expect(hit.address.path.hasPrefix(path))
        }
        #expect(try plan.verticalCandidate(
            from: formula.position(at: FormulaAddress(path: [.item(2), .conditionLeft], location: .sequenceGap(0))),
            direction: .down, preferredX: nil, formula: formula, metrics: metrics, request: request
        ) == nil)
    }

    @Test func numberInteriorAndStructureRegionsDriveHitTesting() throws {
        let formula = try Formula(content: [
            .number("123"),
            .fraction(numerator: [.symbol("a")], denominator: [.symbol("b")]),
            .superscript(base: [.symbol("x")], script: [.symbol("2")]),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)

        let offset1 = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(1)))
        let offset2 = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(2)))
        let offset1X = try plan.caretGeometry(for: offset1, formula: formula, metrics: metrics, request: request).midX
        let offset2X = try plan.caretGeometry(for: offset2, formula: formula, metrics: metrics, request: request).midX
        #expect(try plan.hitTest(LayoutPoint(x: offset1X, y: plan.baseline), formula: formula, metrics: metrics, request: request) == offset1)
        #expect(try plan.hitTest(LayoutPoint(x: offset2X, y: plan.baseline), formula: formula, metrics: metrics, request: request) == offset2)

        let numeratorRegion = try #require(plan.structureRegions.first { $0.path == [.item(1), .numerator] })
        let numeratorHit = try plan.hitTest(
            LayoutPoint(x: numeratorRegion.bounds.midX, y: numeratorRegion.bounds.midY),
            formula: formula,
            metrics: metrics,
            request: request
        )
        #expect(numeratorHit.address.path.hasPrefix([.item(1), .numerator]))

        let denominatorRegion = try #require(plan.structureRegions.first { $0.path == [.item(1), .denominator] })
        let denominatorHit = try plan.hitTest(
            LayoutPoint(x: denominatorRegion.bounds.midX, y: denominatorRegion.bounds.midY),
            formula: formula,
            metrics: metrics,
            request: request
        )
        #expect(denominatorHit.address.path.hasPrefix([.item(1), .denominator]))

        let baseRegion = try #require(plan.structureRegions.first { $0.path == [.item(2), .scriptBase] })
        let baseHit = try plan.hitTest(
            LayoutPoint(x: baseRegion.bounds.midX, y: baseRegion.bounds.midY),
            formula: formula,
            metrics: metrics,
            request: request
        )
        #expect(baseHit.address.path.hasPrefix([.item(2), .scriptBase]))
        let scriptRegion = try #require(plan.structureRegions.first { $0.path == [.item(2), .superscriptContent] })
        let scriptHit = try plan.hitTest(
            LayoutPoint(x: scriptRegion.bounds.midX, y: scriptRegion.bounds.midY),
            formula: formula,
            metrics: metrics,
            request: request
        )
        #expect(scriptHit.address.path.hasPrefix([.item(2), .superscriptContent]))
    }

    @Test func noRegionHitTestUsesLineAndClampsFormulaEdges() throws {
        let formula = try Formula(content: [.symbol("a"), .operation("+"), .symbol("b")])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let afterFirst = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(3)))
        #expect(try plan.hitTest(LayoutPoint(x: 4, y: plan.baseline), formula: formula, metrics: metrics, request: request) == start)
        #expect(try plan.hitTest(LayoutPoint(x: 8, y: plan.baseline), formula: formula, metrics: metrics, request: request) == afterFirst)
        #expect(try plan.hitTest(LayoutPoint(x: -100, y: plan.baseline), formula: formula, metrics: metrics, request: request) == start)
        #expect(try plan.hitTest(LayoutPoint(x: 10_000, y: plan.baseline), formula: formula, metrics: metrics, request: request) == end)
    }

    @Test func noRegionHitTestUsesLogicalOrderForEquidistantStops() throws {
        let formula = try Formula(content: [.symbol("a"), .operation("+"), .symbol("b")])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let first = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let second = try formula.position(at: FormulaAddress(location: .sequenceGap(2)))
        let firstX = try plan.caretGeometry(for: first, formula: formula, metrics: metrics, request: request).midX
        let secondX = try plan.caretGeometry(for: second, formula: formula, metrics: metrics, request: request).midX
        let midpoint = (firstX + secondX) / 2

        #expect(try plan.hitTest(
            LayoutPoint(x: midpoint, y: plan.baseline + 1_000),
            formula: formula,
            metrics: metrics,
            request: request
        ) == first)
    }

    @Test func rootEmptySlotAndScriptBranchesHaveLegalCaretStops() throws {
        let formula = try Formula(content: [
            .squareRoot(radicand: [.slot(role: .radicand, content: [])]),
            .superscript(base: [.symbol("x")], script: [.symbol("2")]),
            .subscripted(base: [.symbol("y")], script: [.symbol("i")]),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let slot = try formula.position(at: FormulaAddress(
            path: [.item(0), .radicand, .item(0), .slotContent],
            location: .sequenceGap(0)
        ))
        #expect(try plan.caretGeometry(for: slot, formula: formula, metrics: metrics, request: request).size.height > 0)
        #expect(plan.caretStops.contains { $0.position == slot })
        let slotRegion = try #require(plan.structureRegions.first { $0.path == [.item(0), .radicand, .item(0), .slotContent] })
        let slotHit = try plan.hitTest(
            LayoutPoint(x: slotRegion.bounds.midX, y: slotRegion.bounds.midY),
            formula: formula,
            metrics: metrics,
            request: request
        )
        #expect(slotHit == slot)

        let superScriptCaret = try formula.position(at: FormulaAddress(path: [.item(1), .superscriptContent], location: .sequenceGap(0)))
        let subScriptCaret = try formula.position(at: FormulaAddress(path: [.item(2), .subscriptContent], location: .sequenceGap(0)))
        #expect(plan.caretStops.contains { $0.position == superScriptCaret })
        #expect(plan.caretStops.contains { $0.position == subScriptCaret })
    }

    @Test func radicalRuleUsesInkTerminalWithoutMovingRadicand() throws {
        let formula = try Formula(content: [.squareRoot(radicand: [.symbol("x")])])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let radical = try #require(plan.fragments.first { $0.kind == .radical })
        let assembly = try #require(radical.radicalAssembly)
        let radicand = try #require(plan.fragments.first { $0.shapedRun?.text == "x" })
        let ruleStart = assembly.vinculumBounds.minX
        let radicandWidth = metrics.shape("x", role: .symbol).advance

        #expect(abs(radicand.glyphOrigin.x
            - (radical.glyphOrigin.x + assembly.radicandOriginX * radical.scale)) < 0.001)
        #expect(ruleStart >= 0)
        #expect(assembly.vinculumBounds.size.width > 0)
        #expect(abs(assembly.vinculumBounds.maxX - (assembly.radicandOriginX + radicandWidth)) < 0.001)
        #expect(assembly.vinculumBounds.minX <= assembly.radicandOriginX)
    }

    @Test func verticalTargetsUseFormulaCandidatesAndRetainPreferredX() throws {
        let formula = try Formula(content: [
            .fraction(numerator: [.number("123")], denominator: [.symbol("x")]),
            .superscript(base: [.symbol("y")], script: [.number("2")]),
            .subscripted(base: [.symbol("z")], script: [.symbol("i")]),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let numeratorCaret = try formula.position(at: FormulaAddress(path: [.item(0), .numerator, .item(0)], location: .leafOffset(2)))
        var navigation = LayoutNavigationState()
        let initialX = try plan.caretGeometry(for: numeratorCaret, formula: formula, metrics: metrics, request: request).midX
        let downResult = try navigation.moveVertically(
            from: numeratorCaret,
            direction: .down,
            formula: formula,
            plan: plan,
            metrics: metrics,
            request: request
        )
        let down = try #require(downResult)
        #expect(down.address.path.hasPrefix([.item(0), .denominator]))
        #expect(navigation.preferredX == initialX)
        let upResult = try navigation.moveVertically(
            from: down,
            direction: .up,
            formula: formula,
            plan: plan,
            metrics: metrics,
            request: request
        )
        let up = try #require(upResult)
        #expect(up.address.path.hasPrefix([.item(0), .numerator]))
        #expect(navigation.preferredX == initialX)
        navigation.horizontalMoveCompleted()
        #expect(navigation.preferredX == nil)

        _ = try navigation.moveVertically(from: numeratorCaret, direction: .down, formula: formula, plan: plan, metrics: metrics, request: request)
        navigation.tapCompleted()
        #expect(navigation.preferredX == nil)
        _ = try navigation.moveVertically(from: numeratorCaret, direction: .down, formula: formula, plan: plan, metrics: metrics, request: request)
        navigation.selectionChanged()
        #expect(navigation.preferredX == nil)

        let widerMetrics = FixedLayoutMetrics(revision: 2, standardGlyphAdvance: 10)
        let widerPlan = try FormulaLayoutEngine.makePlan(for: formula, metrics: widerMetrics, request: request)
        _ = try navigation.moveVertically(from: numeratorCaret, direction: .down, formula: formula, plan: widerPlan, metrics: widerMetrics, request: request)
        #expect(navigation.preferredX == (try widerPlan.caretGeometry(for: numeratorCaret, formula: formula, metrics: widerMetrics, request: request).midX))
        #expect(navigation.preferredX != initialX)

        let base = try formula.position(at: FormulaAddress(path: [.item(1), .scriptBase], location: .sequenceGap(0)))
        #expect(try plan.verticalCandidate(from: base, direction: .up, preferredX: nil, formula: formula, metrics: metrics, request: request)?.address.path.hasPrefix([.item(1), .superscriptContent]) == true)
        let subBase = try formula.position(at: FormulaAddress(path: [.item(2), .scriptBase], location: .sequenceGap(0)))
        #expect(try plan.verticalCandidate(from: subBase, direction: .down, preferredX: nil, formula: formula, metrics: metrics, request: request)?.address.path.hasPrefix([.item(2), .subscriptContent]) == true)
    }

    @Test func selectionGeometryCoversPartialNumberAndNestedBranches() throws {
        let row = try Formula(content: [.symbol("x"), .operation("+"), .number("123")])
        let rowPlan = try FormulaLayoutEngine.makePlan(for: row, metrics: metrics, request: request)
        let rowSelection = FormulaSelection(
            anchor: try row.position(at: FormulaAddress(location: .sequenceGap(0))),
            focus: try row.position(at: FormulaAddress(location: .sequenceGap(2)))
        )
        let sameSequence = try rowPlan.selectionGeometry(
            for: rowSelection, formula: row, metrics: metrics, request: request
        )
        #expect(!sameSequence.isEmpty)
        #expect(sameSequence.contains { $0.size.width > 0 })

        let formula = try Formula(content: [
            .number("123"),
            .fraction(numerator: [.symbol("a")], denominator: [.squareRoot(radicand: [.symbol("b")])]),
            .symbol("z"),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let one = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(1)))
        let three = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(3)))
        let partialNumber = try plan.selectionGeometry(
            for: FormulaSelection(anchor: one, focus: three), formula: formula, metrics: metrics, request: request
        )
        #expect(partialNumber.count == 1)
        #expect(partialNumber[0].size.width > 0)

        let numerator = try formula.position(at: FormulaAddress(path: [.item(1), .numerator], location: .sequenceGap(0)))
        let denominatorEnd = try formula.position(at: FormulaAddress(path: [.item(1), .denominator, .item(0), .radicand], location: .sequenceGap(1)))
        let crossBranches = try plan.selectionGeometry(
            for: FormulaSelection(anchor: numerator, focus: denominatorEnd), formula: formula, metrics: metrics, request: request
        )
        #expect(!crossBranches.isEmpty)

        let outerStart = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let afterFraction = try formula.position(at: FormulaAddress(location: .sequenceGap(2)))
        let outerToNested = try plan.selectionGeometry(
            for: FormulaSelection(anchor: outerStart, focus: afterFraction), formula: formula, metrics: metrics, request: request
        )
        #expect(outerToNested.contains { $0.size.width > 0 })
    }

    @Test func stalePlansRejectFormulaAndGeometryBasisChanges() throws {
        let formula = try Formula(content: [.symbol("x")])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let point = LayoutPoint(x: 0, y: plan.baseline)
        let updated = try Formula(content: [.symbol("y")])
        #expect(throws: LayoutPlanError.stalePlan) {
            try plan.hitTest(point, formula: updated, metrics: metrics, request: request)
        }
        let updatedCaret = try updated.position(at: FormulaAddress(location: .sequenceGap(0)))
        #expect(throws: LayoutPlanError.stalePlan) {
            try plan.verticalCandidate(from: updatedCaret, direction: .down, preferredX: nil, formula: updated, metrics: metrics, request: request)
        }
        #expect(throws: LayoutPlanError.stalePlan) {
            try plan.hitTest(point, formula: formula, metrics: FixedLayoutMetrics(revision: 2), request: request)
        }
        #expect(throws: LayoutPlanError.stalePlan) {
            try plan.hitTest(point, formula: formula, metrics: FixedLayoutMetrics(fontIdentity: "other-font"), request: request)
        }
        #expect(throws: LayoutPlanError.stalePlan) {
            try plan.hitTest(point, formula: formula, metrics: FixedLayoutMetrics(sizeIdentity: "other-size"), request: request)
        }
        #expect(throws: LayoutPlanError.stalePlan) {
            try plan.hitTest(point, formula: formula, metrics: metrics, request: LayoutRequest(availableWidth: 499))
        }
        #expect(throws: LayoutPlanError.stalePlan) {
            try plan.hitTest(point, formula: formula, metrics: metrics, request: LayoutRequest(availableWidth: 500, policyRevision: 2))
        }
        #expect(throws: LayoutPlanError.stalePlan) {
            try plan.hitTest(point, formula: formula, metrics: metrics, request: LayoutRequest(availableWidth: 500, writingDirection: .rightToLeft))
        }
    }

    @Test func authoringAcceptInvalidatesOldPlanThenRelayoutResolvesNewCaret() throws {
        let formula = try Formula()
        let oldPlan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let hit = try oldPlan.hitTest(LayoutPoint(x: 0, y: oldPlan.baseline), formula: formula, metrics: metrics, request: request)
        var session = try AuthoringSession(
            acceptedFormula: formula,
            selection: .caret(hit),
            sessionIdentity: AuthoringSessionIdentity(rawValue: "layout-session"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "layout-object"),
            shortcutPolicy: .shortcutPriority
        )
        _ = try session.handle(.typedGrapheme("x"))
        guard case .proposal(let proposal, _) = try session.handle(.boundary(.explicitCommit)) else {
            Issue.record("typed x should seal into one Formula proposal")
            return
        }
        let result = try session.acceptedFormula.apply(proposal.edit)
        guard case .accepted = session.receive(.accepted(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            result: result
        )) else {
            Issue.record("host acceptance should install the Formula edit")
            return
        }
        #expect(session.acceptedFormula.content == [.symbol("x")])
        #expect(throws: LayoutPlanError.stalePlan) {
            try oldPlan.hitTest(LayoutPoint(x: 0, y: oldPlan.baseline), formula: session.acceptedFormula, metrics: metrics, request: request)
        }

        let newPlan = try FormulaLayoutEngine.makePlan(for: session.acceptedFormula, metrics: metrics, request: request)
        guard case .caret(let caret) = session.selection else {
            Issue.record("accepted edit must leave a canonical caret")
            return
        }
        #expect(try newPlan.caretGeometry(for: caret, formula: session.acceptedFormula, metrics: metrics, request: request).size.height > 0)
    }

    @Test func fractionUsesMathAxisAndIndependentMathGaps() throws {
        let metrics = FixedLayoutMetrics(
            mathAxisHeight: 3,
            fractionRuleThickness: 2,
            fractionNumeratorGap: 4,
            fractionDenominatorGap: 5
        )
        let formula = try Formula(content: [.fraction(numerator: [.number("12")], denominator: [.symbol("x")])])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let rule = try #require(plan.fragments.first { $0.kind == .fractionRule })
        let numerator = try #require(plan.fragments.first { $0.sourcePath == [.item(0), .numerator, .item(0)] })
        let denominator = try #require(plan.fragments.first { $0.sourcePath == [.item(0), .denominator, .item(0)] })
        #expect(abs(rule.bounds.midY - (plan.baseline - metrics.mathAxisHeight)) < 0.0001)
        #expect(abs((rule.bounds.minY - numerator.glyphOrigin.y) - metrics.fractionNumeratorGap - (numerator.shapedRun?.typographicDescent ?? 0)) < 0.0001)
        #expect(abs((denominator.glyphOrigin.y - rule.bounds.maxY) - metrics.fractionDenominatorGap - (denominator.shapedRun?.typographicAscent ?? 0)) < 0.0001)
    }

    @Test func scriptCaretBaselinesUseIndependentMathShifts() throws {
        let metrics = FixedLayoutMetrics(scriptScale: 0.6, superscriptShiftUp: 8, subscriptShiftDown: 3)
        let formula = try Formula(content: [
            .superscript(base: [.symbol("x")], script: [.symbol("2")]),
            .subscripted(base: [.symbol("y")], script: [.symbol("i")]),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        func stop(_ path: [FormulaPathComponent]) throws -> LayoutRect {
            try plan.caretGeometry(
                for: formula.position(at: FormulaAddress(path: path, location: .sequenceGap(0))),
                formula: formula, metrics: metrics, request: request
            )
        }
        let superBase = try stop([.item(0), .scriptBase])
        let superScript = try stop([.item(0), .superscriptContent])
        let subBase = try stop([.item(1), .scriptBase])
        let subScript = try stop([.item(1), .subscriptContent])
        #expect(abs((superBase.minY + metrics.ascent) - (superScript.minY + metrics.ascent * metrics.scriptScale) - metrics.superscriptShiftUp) < 0.0001)
        #expect(abs((subScript.minY + metrics.ascent * metrics.scriptScale) - (subBase.minY + metrics.ascent) - metrics.subscriptShiftDown) < 0.0001)
    }

    @Test func planStoresResolvedRunsAndUsesShapedScalarCaretOffsets() throws {
        let formula = try Formula(content: [
            .symbol("AV"), .number("123456"), .number("a\u{301}"),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let atom = try #require(plan.fragments.first { $0.sourcePath == [.item(0)] })
        #expect(atom.shapedRun?.text == "AV")
        #expect(atom.shapedRun?.glyphs.count == 2)
        #expect(atom.shapedRun?.resolvedFontIdentities == [ResolvedFontIdentity(name: metrics.fontIdentity)])

        let number = try #require(plan.fragments.first { $0.sourcePath == [.item(1)] })
        #expect(number.shapedRun?.text == "123456")
        for offset in 1...5 {
            let position = try formula.position(at: FormulaAddress(path: [.item(1)], location: .leafOffset(offset)))
            let expectedX = number.glyphOrigin.x + (number.shapedRun?.scalarBoundaryOffsets[offset] ?? -100) * number.scale
            #expect(abs((try plan.caretGeometry(for: position, formula: formula, metrics: metrics, request: request)).midX - expectedX) < 0.0001)
        }
        #expect(plan.caretStops.contains { $0.position == (try? formula.position(at: FormulaAddress(location: .sequenceGap(1)))) })
        #expect(plan.caretStops.contains { $0.position == (try? formula.position(at: FormulaAddress(location: .sequenceGap(2)))) })

        let combining = try #require(plan.fragments.first { $0.sourcePath == [.item(2)] })
        #expect(combining.shapedRun?.scalarBoundaryOffsets == [0, 0, 8])
        #expect(combining.shapedRun?.glyphs.allSatisfy { $0.sourceScalars == ShapedScalarRange(0, 2) } == true)
        let middle = try formula.position(at: FormulaAddress(path: [.item(2)], location: .leafOffset(1)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(3)))
        let middleX = try plan.caretGeometry(for: middle, formula: formula, metrics: metrics, request: request).midX
        let endX = try plan.caretGeometry(for: end, formula: formula, metrics: metrics, request: request).midX
        #expect(abs((middleX - combining.glyphOrigin.x) - 0) < 0.0001)
        #expect(abs((endX - combining.glyphOrigin.x) - 8) < 0.0001)
    }

    @Test func measuredTreeShapesEachAtomOnlyOnceAndRadicalReportsLimitedCapability() throws {
        let counter = ShapeCallCounter()
        let metrics = CountingShapeMetrics(base: FixedLayoutMetrics(), counter: counter)
        let formula = try Formula(content: [
            .symbol("AV"), .number("123"),
            .fraction(numerator: [.operation("+")], denominator: [.symbol("x")]),
            .squareRoot(radicand: [.group(delimiter: .parentheses, content: [.symbol("y")])]),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        #expect(counter.snapshot == ["AV": 1, "123": 1, "+": 1, "x": 1, "√": 1, "(": 1, ")": 1, "y": 1])
        #expect(plan.fragments.compactMap(\.shapedRun).contains { $0.text == "AV" })
        #expect(plan.fragments.first { $0.kind == .radical }?.radicalAssembly?.pieces.first?.shapedRun.text == "√")
        #expect(plan.diagnostics.contains { if case .radicalUsesLimitedSingleGlyph = $0 { true } else { false } })
    }

    @Test func wideLargeOperatorLimitsDoNotOverlapBody() throws {
        let sumTemplate = try FormulaTemplate(kind: .summation(bounded: true), branches: [
            .init(.lowerBound, content: [.number("123456")]),
            .init(.upperBound, content: [.symbol("n"), .typedOperation(.add), .symbol("m")]),
            .init(.body, content: [.symbol("a")]),
            .init(.variable, content: [.symbol("i")]),
        ])
        let formula = try Formula(content: [.template(sumTemplate)])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let upperStop = try #require(plan.caretStops.first {
            $0.position.address.path == [.item(0), .templateBranch(.upperBound)]
        })
        let lowerRegion = try #require(plan.structureRegions.first {
            $0.path == [.item(0), .templateBranch(.lowerBound)]
        })
        let bodyRegion = try #require(plan.structureRegions.first {
            $0.path == [.item(0), .templateBranch(.body)]
        })
        #expect(upperStop.x >= 0)
        #expect(lowerRegion.bounds.maxX < bodyRegion.bounds.minX,
                "wide summation bounds must push body to the right instead of overlapping")
    }

    @Test func tallBaseAndCombinedScriptsPreventVerticalOverlap() throws {
        let tallBase = FormulaNode.fraction(numerator: [.symbol("a")], denominator: [.symbol("b")])
        let formula = try Formula(content: [
            .subscripted(base: [.superscript(base: [tallBase], script: [.number("2")])], script: [.symbol("i")]),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let superRegion = try #require(plan.structureRegions.first {
            $0.path.contains(.superscriptContent)
        })
        let subRegion = try #require(plan.structureRegions.first {
            $0.path.contains(.subscriptContent)
        })
        #expect(superRegion.bounds.maxY < subRegion.bounds.minY,
                "combined superscript and subscript must maintain subSuperscriptGapMin separation")
        let numeratorRegion = try #require(plan.structureRegions.first {
            $0.path.contains(.numerator)
        })
        #expect(superRegion.bounds.minY <= numeratorRegion.bounds.minY + metrics.mathConstants.superscriptBaselineDropMax,
                "tall fraction base should lift superscript via superscriptBaselineDropMax")
    }

    @Test func nestedFractionsShrinkViaTexStylesAndClampAtScriptScript() throws {
        func nestedFraction(_ depth: Int) -> FormulaNode {
            guard depth > 0 else { return .symbol("x") }
            return .fraction(numerator: [nestedFraction(depth - 1)], denominator: [.number("2")])
        }
        let formula = try Formula(content: [nestedFraction(3)])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let leafScales = plan.fragments
            .filter { $0.kind == .symbol && $0.shapedRun?.text == "x" }
            .map(\.scale)
        #expect(leafScales.count == 1)
        #expect(abs((leafScales.first ?? 0) - metrics.mathConstants.scriptScriptScale) < 0.0001)
    }

    @Test func texSpacingDistinguishesMultiplicationUnaryMinusAndRelations() throws {
        let implicitMul = try Formula(content: [.number("2"), .symbol("x")])
        let implicitPlan = try FormulaLayoutEngine.makePlan(for: implicitMul, metrics: metrics, request: request)
        let two = try #require(implicitPlan.fragments.first { $0.kind == .numberRun })
        let x = try #require(implicitPlan.fragments.first { $0.kind == .symbol })
        #expect(abs(x.bounds.minX - two.bounds.maxX) < 0.0001, "2x should have zero TeX spacing")

        let unaryMinus = try Formula(content: [.typedOperation(.subtract), .symbol("x")])
        let unaryPlan = try FormulaLayoutEngine.makePlan(for: unaryMinus, metrics: metrics, request: request)
        let minus = try #require(unaryPlan.fragments.first { $0.kind == .operation })
        let ux = try #require(unaryPlan.fragments.first { $0.kind == .symbol })
        #expect(abs(ux.bounds.minX - minus.bounds.maxX) < 0.0001, "unary -x should have zero TeX spacing")

        let addition = try Formula(content: [.symbol("a"), .typedOperation(.add), .symbol("b")])
        let addPlan = try FormulaLayoutEngine.makePlan(for: addition, metrics: metrics, request: request)
        let addA = try #require(addPlan.fragments.first { $0.sourcePath == [.item(0)] })
        let plus = try #require(addPlan.fragments.first { $0.sourcePath == [.item(1)] })
        let addGap = plus.bounds.minX - addA.bounds.maxX

        let equation = try Formula(content: [.symbol("a"), .operation("="), .symbol("b")])
        let eqPlan = try FormulaLayoutEngine.makePlan(for: equation, metrics: metrics, request: request)
        let eqA = try #require(eqPlan.fragments.first { $0.sourcePath == [.item(0)] })
        let eq = try #require(eqPlan.fragments.first { $0.sourcePath == [.item(1)] })
        let eqGap = eq.bounds.minX - eqA.bounds.maxX

        #expect(addGap > 0)
        #expect(eqGap > addGap, "relation = spacing (5mu) must exceed binary + spacing (4mu)")
    }

    @Test func lineWrappingBreaksAtOperatorsAndSupportsPerLineHitTesting() throws {
        let formula = try Formula(content: [
            .symbol("a"), .typedOperation(.add), .symbol("b"),
            .typedOperation(.add), .symbol("c"), .typedOperation(.add), .symbol("d"),
        ])
        let wrapRequest = LayoutRequest(availableWidth: 42, lineWrapping: true)
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: wrapRequest)
        let visualLines = Set(plan.caretStops.map(\.visualLine))
        #expect(visualLines.count >= 2, "lineWrapping should break long expressions across multiple visual lines")
        #expect(plan.bounds.size.width <= wrapRequest.availableWidth)
        #expect(plan.caretStops.map(\.position) == formula.logicalPositions())

        let firstLineHit = try plan.hitTest(LayoutPoint(x: 2, y: 2), formula: formula, metrics: metrics, request: wrapRequest)
        let lastLineHit = try plan.hitTest(
            LayoutPoint(x: plan.bounds.maxX - 1, y: plan.bounds.maxY - 2),
            formula: formula, metrics: metrics, request: wrapRequest
        )
        #expect(firstLineHit == formula.logicalPositions().first)
        #expect(lastLineHit == formula.logicalPositions().last)

        let unwrappedRequest = LayoutRequest(availableWidth: 42, lineWrapping: false)
        #expect(throws: LayoutPlanError.stalePlan) {
            _ = try plan.hitTest(LayoutPoint(x: 2, y: 2), formula: formula, metrics: metrics, request: unwrappedRequest)
        }
    }

    @Test func unifiedScriptsNodeLayoutsAndHitTestsBothScriptBranches() throws {
        let formula = try Formula(content: [
            .scripts(base: [.symbol("x")], subscriptScript: [.symbol("i")], superscriptScript: [.number("2")]),
        ])
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let supRegion = try #require(plan.structureRegions.first { $0.path == [.item(0), .superscriptContent] })
        let subRegion = try #require(plan.structureRegions.first { $0.path == [.item(0), .subscriptContent] })
        #expect(supRegion.bounds.maxY < subRegion.bounds.minY)
        let hitSup = try plan.hitTest(
            LayoutPoint(x: supRegion.bounds.midX, y: supRegion.bounds.midY),
            formula: formula, metrics: metrics, request: request
        )
        #expect(hitSup.address.path == [.item(0), .superscriptContent])
    }
}

private final class ShapeCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [String: Int] = [:]
    func record(_ text: String) { lock.lock(); calls[text, default: 0] += 1; lock.unlock() }
    var snapshot: [String: Int] { lock.lock(); defer { lock.unlock() }; return calls }
}

private struct CountingShapeMetrics: FormulaLayoutMetrics, @unchecked Sendable {
    let base: FixedLayoutMetrics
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
        counter.record(text)
        return base.shape(text, role: role)
    }
    func resolveRadical(minimumHeight: Double, radicandAscent: Double, radicandDescent: Double,
                        radicandWidth: Double, radical: ResolvedShapedRun) -> RadicalResolution {
        base.resolveRadical(minimumHeight: minimumHeight, radicandAscent: radicandAscent,
            radicandDescent: radicandDescent, radicandWidth: radicandWidth, radical: radical)
    }
}

private extension Array where Element == FormulaPathComponent {
    func hasPrefix(_ prefix: [FormulaPathComponent]) -> Bool {
        count >= prefix.count && zip(prefix, self).allSatisfy { $0 == $1 }
    }
}
