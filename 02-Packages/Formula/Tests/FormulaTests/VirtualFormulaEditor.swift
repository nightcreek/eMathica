import Formula

/// Test-only input driver. Formula remains the sole editable structure authority.
struct VirtualFormulaEditor {
    private(set) var formula: Formula
    private(set) var caret: FormulaPosition?
    private(set) var selection: FormulaSelection?
    private(set) var lastMapping: FormulaPositionMapping?

    init(content: [FormulaNode] = []) throws {
        formula = try Formula(content: content)
        caret = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        selection = nil
        lastMapping = nil
    }

    mutating func placeCaret(at address: FormulaAddress) throws {
        caret = try formula.position(at: address)
        selection = nil
    }

    @discardableResult
    mutating func select(
        anchor: FormulaAddress,
        focus: FormulaAddress
    ) throws -> FormulaNormalizedSelection {
        let range = FormulaSelection(
            anchor: try formula.position(at: anchor),
            focus: try formula.position(at: focus)
        )
        let normalized = try formula.normalize(range)
        selection = range
        caret = nil
        return normalized
    }

    mutating func type(_ fragment: [FormulaNode]) throws {
        let result: FormulaEditResult
        if let selection {
            result = try formula.apply(.replace(selection, with: fragment))
        } else if let caret {
            result = try formula.apply(.insert(fragment, at: caret))
        } else {
            throw VirtualFormulaEditorError.noCaretOrSelection
        }
        accept(result)
    }

    mutating func type(_ fragment: [FormulaNode], at position: FormulaPosition) throws {
        let result = try formula.apply(.insert(fragment, at: position))
        accept(result)
    }

    mutating func deleteSelection() throws {
        guard let selection else { throw VirtualFormulaEditorError.noSelection }
        let result = try formula.apply(.delete(selection))
        accept(result)
    }

    mutating func fillSlot(with fragment: [FormulaNode]) throws {
        guard let caret else { throw VirtualFormulaEditorError.noCaretOrSelection }
        let result = try formula.apply(.fillSlot(at: caret, with: fragment))
        accept(result)
    }

    @discardableResult
    mutating func move(_ direction: FormulaHorizontalDirection) throws -> FormulaPosition? {
        guard let caret else { throw VirtualFormulaEditorError.noCaretOrSelection }
        let destination = try formula.logicalNeighbor(of: caret, direction: direction)
        if let destination {
            self.caret = destination
            selection = nil
        }
        return destination
    }

    func verticalTarget(_ direction: FormulaVerticalDirection) throws -> FormulaVerticalTarget? {
        guard let caret else { throw VirtualFormulaEditorError.noCaretOrSelection }
        return try formula.verticalTarget(from: caret, direction: direction)
    }

    func position(at address: FormulaAddress) throws -> FormulaPosition {
        try formula.position(at: address)
    }

    private mutating func accept(_ result: FormulaEditResult) {
        lastMapping = result.mapping
        formula = result.formula
        caret = result.caret
        selection = nil
    }
}

enum VirtualFormulaEditorError: Error {
    case noCaretOrSelection
    case noSelection
}
