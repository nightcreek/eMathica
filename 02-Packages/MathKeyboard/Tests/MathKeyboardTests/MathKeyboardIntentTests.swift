import Formula
import FormulaUI
import MathKeyboard
import Testing

@Suite struct MathKeyboardIntentTests {
    @Test func numberSymbolOperatorAndConstantRouteToFormulaUI() {
        guard case .formula(.typedGrapheme("2")) = MathKeyboardFormulaUIAdapter.route(.insertNumber("2")) else {
            Issue.record("Digits should enter the FormulaUI number-run path")
            return
        }
        guard case .formula(.explicitVirtualKey(.insertSymbol("x"))) = MathKeyboardFormulaUIAdapter.route(.insertSymbol("x")) else {
            Issue.record("Symbols should use explicit FormulaUI authoring")
            return
        }
        guard case .formula(.explicitVirtualKey(.insertTypedOperation(.multiply))) = MathKeyboardFormulaUIAdapter.route(.insertOperator(.multiply)) else {
            Issue.record("Multiplication glyph should map to a typed Formula operator")
            return
        }
        guard case .formula(.explicitVirtualKey(.insertPi)) = MathKeyboardFormulaUIAdapter.route(.insertPi) else {
            Issue.record("Pi must use its typed FormulaUI command")
            return
        }
    }

    @Test func structuralKeysRouteThroughExistingCommands() {
        #expect(isTemplate(.insertFraction, .fractionTemplate))
        #expect(isTemplate(.insertSquareRoot, .squareRoot))
        #expect(isTemplate(.insertSuperscript, .superscriptTemplate))
        #expect(isTemplate(.insertSubscript, .subscriptTemplate))
        #expect(isTemplate(.insertFunction(.sine), .insertTemplate(.application(.sine))))
        #expect(isTemplate(.insertFunction(.cosine), .insertTemplate(.application(.cosine))))
        #expect(isTemplate(.insertNamedOperation(.cases), .insertTemplate(.piecewise(caseCount: 2))))
        #expect(isTemplate(.insertNamedOperation(.threeCases), .insertTemplate(.piecewise(caseCount: 3))))
        guard case .formula(.moveHorizontal(.left)) = MathKeyboardFormulaUIAdapter.route(.navigate(.left)) else {
            Issue.record("Left navigation should use Formula structural movement")
            return
        }
        guard case .formula(.backspace) = MathKeyboardFormulaUIAdapter.route(.deleteBackward) else {
            Issue.record("Delete should use FormulaUI backspace")
            return
        }
    }

    @Test func extendedKeysRouteAsEditableFormulaStructures() {
        guard case .formula(.explicitVirtualKey(.insertTemplate(.application(.tangent)))) =
                MathKeyboardFormulaUIAdapter.route(.insertFunction(.tangent)),
              case .formula(.explicitVirtualKey(.insertTemplate(.application(.logarithm)))) =
                MathKeyboardFormulaUIAdapter.route(.insertFunction(.logarithm)),
              case .formula(.explicitVirtualKey(.insertTemplate(.matrix(rows: 2, columns: 2, determinant: false)))) =
                MathKeyboardFormulaUIAdapter.route(.insertNamedOperation(.matrix)),
              case .formula(.explicitVirtualKey(.insertTemplate(.integral(.simple)))) =
                MathKeyboardFormulaUIAdapter.route(.insertOperator(.integral)) else {
            Issue.record("Extended keys must enter FormulaUI as typed Formula structures")
            return
        }
        #expect(MathKeyboardKeyCatalog.functionLayer.first(where: { $0.id == "tan" })?.availability == .supported)
        #expect(MathKeyboardKeyCatalog.functionLayer.first(where: { $0.id == "matrix" })?.availability == .supported)
        #expect(MathKeyboardKeyCatalog.setLogicLayer.allSatisfy { $0.availability == .supported && $0.intent != nil })
    }

    @Test func allCatalogKeysHaveFormulaUIRoutesWhileNonEditingCapabilitiesStaySeparate() {
        let keys = MathKeyboardKeyCatalog.fixed
            + MathKeyboardKeyCatalog.functionLayer
            + MathKeyboardKeyCatalog.operatorLayer
            + MathKeyboardKeyCatalog.setLogicLayer
            + MathKeyboardKeyCatalog.alphabetKeys(.latin)
            + MathKeyboardKeyCatalog.alphabetKeys(.greek)

        for key in keys {
            guard let intent = key.intent,
                  case .formula = MathKeyboardFormulaUIAdapter.route(intent) else {
                Issue.record("Key \(key.id) is missing a FormulaUI edit route")
                continue
            }
            #expect(key.availability == .supported)
            for variant in key.variants {
                guard let variantIntent = variant.intent,
                      case .formula = MathKeyboardFormulaUIAdapter.route(variantIntent) else {
                    Issue.record("Variant \(key.id)/\(variant.id) is missing a FormulaUI edit route")
                    continue
                }
                #expect(variant.availability == .supported)
            }
        }
        // Recognition remains a host/frontend capability; vertical movement has its own layout route.
        guard case .keyboardState = MathKeyboardFormulaUIAdapter.route(.beginHandwriting),
              case .verticalNavigation(.up) = MathKeyboardFormulaUIAdapter.route(.navigate(.up)),
              case .verticalNavigation(.down) = MathKeyboardFormulaUIAdapter.route(.navigate(.down)) else {
            Issue.record("Handwriting and vertical structural navigation must keep explicit non-text routes")
            return
        }
        guard case .formula(.explicitVirtualKey(.groupTemplate(.parentheses))) = MathKeyboardFormulaUIAdapter.route(.insertGroup(.parentheses)) else {
            Issue.record("Parentheses must use the typed FormulaUI group command")
            return
        }
        #expect(MathKeyboardKeyCatalog.fixed.first(where: { $0.id == "fixed-()" })?.availability == .supported)
    }

    @Test func prototypeLayerGridCountsAndLongPressVariantsArePresent() throws {
        #expect(MathKeyboardKeyCatalog.functionLayer.count == 24)
        #expect(MathKeyboardKeyCatalog.operatorLayer.count == 24)
        #expect(MathKeyboardKeyCatalog.setLogicLayer.count == 24)
        #expect(Array(MathKeyboardKeyCatalog.functionLayer.map(\.id).suffix(6)) == [
            "group-parentheses", "matrix", "cases", "parametric", "vector", "overline",
        ])
        #expect(Array(MathKeyboardKeyCatalog.operatorLayer.suffix(7).map(\.id)) == [
            "partial-derivative", "gradient", "infinity", "perpendicular", "parallel", "angle", "degree",
        ])
        #expect(MathKeyboardKeyCatalog.setLogicLayer.contains { $0.id == "logic-□̅" })

        let functionVariants = Dictionary(uniqueKeysWithValues: MathKeyboardKeyCatalog.functionLayer.map { ($0.id, Set($0.variants.map(\.id))) })
        #expect(functionVariants["matrix"] == ["matrix-3x3", "matrix-parenthesized", "determinant"])
        #expect(functionVariants["cases"] == ["cases-3"])
        #expect(functionVariants["parametric"] == ["parametric-3d"])
        #expect(functionVariants["sin"] == ["arcsin", "sinh"])

        let operatorVariants = Dictionary(uniqueKeysWithValues: MathKeyboardKeyCatalog.operatorLayer.map { ($0.id, Set($0.variants.map(\.id))) })
        #expect(operatorVariants["integral"] == ["integral-bounded", "double-integral", "triple-integral", "contour-integral"])
        #expect(operatorVariants["sum"] == ["sum-bare", "sum-single-limit"])
        #expect(operatorVariants["derivative"] == ["derivative-second", "derivative-nth"])

        let logicMembership = try #require(MathKeyboardKeyCatalog.setLogicLayer.first { $0.id == "logic-∈" })
        #expect(logicMembership.variants.map(\.id) == ["not-in", "contains"])
        let cartesianProduct = try #require(MathKeyboardKeyCatalog.setLogicLayer.first { $0.id == "logic-×" })
        #expect(cartesianProduct.intent == .insertOperator(.cartesianProduct))
    }

    @Test func wrapperIntentsRemainTypedFormulaUICommandsForSelections() throws {
        let formula = try Formula(content: [.symbol("x"), .operation("+"), .number("1")])
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(3)))
        let selection = AuthoringSelectionState.range(FormulaSelection(anchor: start, focus: end))
        guard case .formula(.explicitVirtualKey(.fractionTemplate)) = MathKeyboardFormulaUIAdapter.route(.insertFraction, selection: selection),
              case .formula(.explicitVirtualKey(.squareRoot)) = MathKeyboardFormulaUIAdapter.route(.insertSquareRoot, selection: selection),
              case .formula(.explicitVirtualKey(.insertTemplate(.application(.sine)))) = MathKeyboardFormulaUIAdapter.route(.insertFunction(.sine), selection: selection),
              case .formula(.explicitVirtualKey(.groupTemplate(.parentheses))) = MathKeyboardFormulaUIAdapter.route(.insertGroup(.parentheses), selection: selection) else {
            Issue.record("Keyboard wrapper keys should pass typed commands to FormulaUI without touching Formula structure")
            return
        }
        guard case .formula(.explicitVirtualKey(.superscriptTemplate)) = MathKeyboardFormulaUIAdapter.route(.insertSuperscript, selection: selection) else {
            Issue.record("Superscript should pass its typed FormulaUI command for selection wrapping")
            return
        }
        guard case .unavailable(.structuralSelectionPolicyMissing) = MathKeyboardFormulaUIAdapter.route(.insertComparison(.lessThan), selection: selection) else {
            Issue.record("A condition constructor without a single expression wrapper target must preserve and reject the selection")
            return
        }
    }

    @Test func alphabetAndShiftAffectOnlyTypedSymbolIntent() throws {
        var state = MathKeyboardState()
        state.apply(.switchLayer(.alphabet))
        state.apply(.setShiftState(.oneShot))
        let latinQ = try #require(MathKeyboardKeyCatalog.alphabetKeys(.latin).first { $0.id == "letter-q" })
        #expect(MathKeyboardKeyCatalog.intent(for: latinQ, in: state) == .insertSymbol("Q"))

        state.apply(.switchAlphabet(.greek))
        let greekAlpha = try #require(MathKeyboardKeyCatalog.alphabetKeys(.greek).first { $0.id == "greek-a" })
        #expect(MathKeyboardKeyCatalog.intent(for: greekAlpha, in: state) == .insertSymbol("Α"))
        #expect(MathKeyboardKeyCatalog.title(for: greekAlpha, in: state) == "Α")
        #expect(MathKeyboardKeyCatalog.title(for: greekAlpha, in: state).unicodeScalars.map(\.value) == [0x0391])
        guard case .keyboardState = MathKeyboardFormulaUIAdapter.route(.setShiftState(.off)) else {
            Issue.record("Shift changes are keyboard-only state")
            return
        }
    }

    @Test func everyAlphabetLegendMatchesItsResolvedIntentIncludingGreekScript() {
        for alphabet in [MathKeyboardAlphabet.latin, .greek] {
            var state = MathKeyboardState(layer: .alphabet, alphabet: alphabet)
            for key in MathKeyboardKeyCatalog.alphabetKeys(alphabet) {
                guard case .insertSymbol(let symbol)? = key.intent else { continue }
                #expect(MathKeyboardKeyCatalog.title(for: key, in: state) == symbol)
                #expect(MathKeyboardKeyCatalog.intent(for: key, in: state) == .insertSymbol(symbol))
                state.apply(.setShiftState(.capsLock))
                guard case .insertSymbol(let shifted)? = MathKeyboardKeyCatalog.intent(for: key, in: state) else {
                    Issue.record("Shifted alphabet key \(key.id) lost its symbol intent")
                    continue
                }
                #expect(MathKeyboardKeyCatalog.title(for: key, in: state) == shifted)
                if alphabet == .greek, key.id != "greek-q" {
                    #expect(shifted.unicodeScalars.allSatisfy { (0x0370...0x03FF).contains($0.value) }, "\(key.id) must remain a Greek Unicode symbol")
                }
                state.apply(.setShiftState(.off))
            }
        }
    }

    @Test func divisionAndSlashBothRequestFractionStructure() {
        #expect(MathKeyboardKeyCatalog.fixed.first(where: { $0.id == "fixed-÷" })?.intent == .insertFraction)
        guard case .formula(.explicitVirtualKey(.fractionTemplate)) = MathKeyboardFormulaUIAdapter.route(.insertOperator(.divide)),
              case .formula(.explicitVirtualKey(.fractionTemplate)) = MathKeyboardFormulaUIAdapter.route(.insertSymbol("/")) else {
            Issue.record("Division and slash must both request the structured fraction template")
            return
        }
    }

    @Test func everyCatalogKeyAndVariantAvoidsLegacyOpaqueOperationInsertion() {
        let keys = MathKeyboardKeyCatalog.fixed + MathKeyboardKeyCatalog.functionLayer
            + MathKeyboardKeyCatalog.operatorLayer + MathKeyboardKeyCatalog.setLogicLayer
            + MathKeyboardKeyCatalog.alphabetKeys(.latin) + MathKeyboardKeyCatalog.alphabetKeys(.greek)
        for key in keys {
            if let intent = key.intent {
                #expect(!routesThroughLegacyOperation(intent), "\(key.id) must not emit opaque operation text")
            }
            for variant in key.variants {
                if let intent = variant.intent {
                    #expect(!routesThroughLegacyOperation(intent), "\(key.id)/\(variant.id) must not emit opaque operation text")
                }
            }
        }
        #expect(MathKeyboardKeyCatalog.setLogicLayer.first { $0.id == "logic-∀" }?.intent == .insertQuantifier(.universal))
        #expect(MathKeyboardKeyCatalog.setLogicLayer.first { $0.id == "logic-∃" }?.intent == .insertQuantifier(.existential))
    }

    @Test func hostActionsAndKeyboardStateRemainSeparate() {
        guard case .host(.undo) = MathKeyboardFormulaUIAdapter.route(.undo),
              case .host(.redo) = MathKeyboardFormulaUIAdapter.route(.redo),
              case .host(.confirm) = MathKeyboardFormulaUIAdapter.route(.confirm) else {
            Issue.record("Undo, redo, and confirm are host actions")
            return
        }
        var state = MathKeyboardState()
        state.apply(.switchLayer(.operators))
        state.apply(.setHandedness(.left))
        state.apply(.switchAlphabet(.greek))
        #expect(state.layer == .operators)
        #expect(state.handedness == .left)
        #expect(state.alphabet == .greek)
        for intent in [
            MathKeyboardIntent.switchLayer(.alphabet), .switchAlphabet(.latin),
            .setShiftState(.oneShot), .setHandedness(.right), .beginHandwriting
        ] {
            guard case .keyboardState = MathKeyboardFormulaUIAdapter.route(intent) else {
                Issue.record("Keyboard presentation state must not enter Formula authoring")
                return
            }
        }
    }

    @Test func handwritingConfirmIsKeyboardStateAndCannotInjectAFormula() {
        guard case .keyboardState = MathKeyboardFormulaUIAdapter.route(.beginHandwriting),
              case .keyboardState = MathKeyboardFormulaUIAdapter.route(.handwriting(.confirm)) else {
            Issue.record("Handwriting shell controls must not synthesize Formula content")
            return
        }
        var state = MathKeyboardState()
        state.apply(.beginHandwriting)
        state.setHandwritingHasInk(true)
        state.apply(.handwriting(.confirm))
        #expect(state.layer == .handwriting)
        #expect(state.handwritingHasInk)
    }

    private func isTemplate(_ intent: MathKeyboardIntent, _ command: ExplicitFormulaKeyCommand) -> Bool {
        guard case .formula(.explicitVirtualKey(let actual)) = MathKeyboardFormulaUIAdapter.route(intent) else { return false }
        return switch (actual, command) {
        case (.fractionTemplate, .fractionTemplate), (.squareRoot, .squareRoot),
             (.superscriptTemplate, .superscriptTemplate), (.subscriptTemplate, .subscriptTemplate),
             (.sineTemplate, .sineTemplate), (.cosineTemplate, .cosineTemplate): true
        case (.insertTemplate(let lhs), .insertTemplate(let rhs)): lhs == rhs
        default: false
        }
    }

    private func routesThroughLegacyOperation(_ intent: MathKeyboardIntent) -> Bool {
        guard case .formula(.explicitVirtualKey(let command)) = MathKeyboardFormulaUIAdapter.route(intent) else { return false }
        if case .insertOperation = command { return true }
        return false
    }
}

@Test func minusPlusVariantUsesTypedOperatorRatherThanSymbolFallback() {
    let key = MathKeyboardKeyCatalog.operatorLayer.first { $0.id == "pm" }!
    let variant = key.variants.first { $0.id == "mp" }!
    guard case .insertOperator(.minusPlus)? = variant.intent,
          case .formula(.explicitVirtualKey(.insertTypedOperation(.minusPlus))) =
            MathKeyboardFormulaUIAdapter.route(variant.intent!) else {
        Issue.record("The ∓ variant must preserve its operator identity through FormulaUI")
        return
    }
}

@Test func keyboardMatrixKeyProducesEditableFormulaUIEdit() throws {
        let matrixKey = try #require(MathKeyboardKeyCatalog.functionLayer.first { $0.id == "matrix" })
        guard let intent = matrixKey.intent,
              case .formula(let event) = MathKeyboardFormulaUIAdapter.route(intent) else {
            Issue.record("The matrix key must route to a FormulaUI edit event")
            return
        }

        let formula = try Formula(content: [.symbol("x")])
        let caret = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        var session = try AuthoringSession(
            acceptedFormula: formula,
            selection: .caret(caret),
            sessionIdentity: AuthoringSessionIdentity(rawValue: "keyboard-integration"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "formula"),
            shortcutPolicy: .shortcutPriority
        )
        guard case .proposal(let proposal, _) = try session.handle(event) else {
            Issue.record("FormulaUI must return a structural proposal for the keyboard matrix key")
            return
        }
        let inserted = try formula.apply(proposal.edit)
        guard case .template(let matrix)? = inserted.formula.content.last else {
            Issue.record("The keyboard/FormulaUI edit must create a typed Formula template")
            return
        }
        #expect(matrix.kind == .matrix(rows: 2, columns: 2, determinant: false))
        #expect(matrix.branches.count == 4)
        let firstCell = try inserted.formula.position(at: FormulaAddress(
            path: [.item(1), .templateBranch(.matrixCell(row: 0, column: 0))],
            location: .sequenceGap(0)
        ))
        let cellEdit = try inserted.formula.apply(.insert([.symbol("a")], at: firstCell))
        guard case .template(let editedMatrix)? = cellEdit.formula.content.last else {
            Issue.record("A keyboard-created matrix branch must stay directly editable")
            return
        }
        #expect(editedMatrix.content(for: .matrixCell(row: 0, column: 0)) == [.symbol("a")])
        #expect(editedMatrix.content(for: .matrixCell(row: 1, column: 1)) == [.incomplete])
}
