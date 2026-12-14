import AppKit
import Combine
import CoreGraphics
import CoreText
import Formula
import FormulaUI
import FormulaUIApple
import MathKeyboard
import MathKeyboardApple
import SpaceFeature
import SwiftUI

/// A FormulaUI-backed expression editor for the experimental explicit-surface workflow.
public struct SpaceFormulaEditor: View {
    @Binding private var formula: Formula
    @Binding private var sourceText: String
    private let showsKeyboard: Bool
    private let onSubmit: () -> Void
    @StateObject private var model: SpaceFormulaEditorModel

    private let keyboardDesignHeight: CGFloat = 330
    private let keyboardHeaderBaseHeight: CGFloat = 38

    private var formulaAccessoryHeight: CGFloat {
        max(112, CGFloat(model.layout.plan.bounds.size.height) + 40)
    }

    private var keyboardCompositionHeight: CGFloat {
        keyboardDesignHeight + max(0, formulaAccessoryHeight - keyboardHeaderBaseHeight)
    }

    public init(
        formula: Binding<Formula>,
        sourceText: Binding<String>,
        showsKeyboard: Bool = true,
        onSubmit: @escaping () -> Void
    ) {
        self._formula = formula
        self._sourceText = sourceText
        self.showsKeyboard = showsKeyboard
        self.onSubmit = onSubmit
        _model = StateObject(wrappedValue: try! SpaceFormulaEditorModel(formula: formula.wrappedValue))
    }

    public var body: some View {
        Group {
            if showsKeyboard {
                GeometryReader { geometry in
                    let renderedWidth = max(1, min(1_120, geometry.size.width - 16))
                    let scale = renderedWidth / 1_120
                    ZStack(alignment: .bottomLeading) {
                        MathKeyboardView(
                            panelMaterialStrength: 0.28,
                            topAccessory: AnyView(formulaPreview),
                            topAccessoryHeight: formulaAccessoryHeight,
                            onIntent: model.receiveKeyboardIntent
                        )
                        .frame(width: 1_120, height: keyboardCompositionHeight)
                        .scaleEffect(scale, anchor: .bottomLeading)
                        .frame(width: renderedWidth, height: keyboardCompositionHeight * scale, alignment: .bottomLeading)
                    }
                    .frame(width: renderedWidth, height: keyboardCompositionHeight * scale, alignment: .bottomLeading)
                    .clipped()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Match Plane's 330-point keyboard body and 38-point header baseline.
                // The accessory grows with FormulaUI's actual layout for tall structures.
                .frame(height: keyboardCompositionHeight)
            } else {
                formulaPreview
                    .frame(maxWidth: 1_120)
                    .frame(height: formulaAccessoryHeight)
            }
        }
        .onChange(of: sourceText) { _, value in
            if let parsed = try? SpaceSurfaceExpressionParser.parse(value) {
                formula = parsed.formula
            }
        }
        .onChange(of: formula) { _, value in
            if value.content != model.formula.content {
                model.replaceFormula(value)
            }
        }
        .onChange(of: model.formula) { _, value in
            formula = value
            sourceText = SpaceFormulaInfixDescription.make(from: value) ?? "Structured Formula"
        }
    }

    private var formulaPreview: some View {
        HStack(spacing: 10) {
            FormulaAuthoringSurface(
                layout: model.layout,
                formulaBasis: model.formula.basis,
                caretRect: model.caretRect,
                selectionRects: model.selectionRects,
                style: FormulaRenderStyle(
                    glyphColor: NSColor.labelColor.cgColor,
                    ruleColor: NSColor.labelColor.cgColor,
                    selectionColor: NSColor.selectedTextBackgroundColor.withAlphaComponent(0.3).cgColor,
                    caretColor: NSColor.labelColor.cgColor
                ),
                onEvent: model.send,
                onPointer: model.select,
                onDragSelection: model.extendPointerSelection,
                onVerticalMove: model.moveVertically,
                onSelectAll: model.selectAll,
                onExtendSelection: model.extendSelection,
                onDeleteForward: model.deleteForward
            )
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Structured formula editor")
            .accessibilityValue(model.accessibilityValue)
            .accessibilityHint("Type or use the math keyboard. Use Left and Right to move the caret; Shift plus Left or Right selects formula structure.")
            .overlay(alignment: .bottomLeading) {
                if let preview = model.activeRunText, !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                        .offset(y: 14)
                        .accessibilityLabel("Pending input: \(preview)")
                }
            }
            Button("Plot", action: submit)
                .keyboardShortcut(.return, modifiers: [.command])
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func submit() {
        model.send(.boundary(.explicitCommit))
        formula = model.formula
        sourceText = SpaceFormulaInfixDescription.make(from: model.formula) ?? sourceText
        onSubmit()
    }
}

enum SpaceFormulaInfixDescription {
    static func make(from formula: Formula) -> String? {
        render(formula.content)
    }

    private static func render(_ nodes: [FormulaNode]) -> String? {
        var result = ""
        for node in nodes {
            guard let rendered = render(node) else { return nil }
            result += rendered
        }
        return result
    }

    private static func render(_ node: FormulaNode) -> String? {
        switch node {
        case .symbol(let name): return name
        case .number(let value): return value
        case .pi: return "pi"
        case .operation(let value): return operation(value)
        case .typedOperation(let value): return operation(value)
        case .sine(let argument): return renderApplication("sin", argument)
        case .cosine(let argument): return renderApplication("cos", argument)
        case .fraction(let numerator, let denominator):
            guard let numerator = render(numerator), let denominator = render(denominator) else { return nil }
            return "(\(numerator))/(\(denominator))"
        case .squareRoot(let radicand): return renderApplication("sqrt", radicand)
        case .group(let delimiter, let content):
            guard delimiter == .parentheses, let rendered = render(content) else { return nil }
            // FormulaUI retains authored grouping in the AST. Drop a wrapper around
            // one atom or another group: its inner parentheses already preserve any
            // precedence, and retaining both makes projection/reparse grow forever.
            if content.count == 1, let only = content.first,
               isAtomic(only) || isGroup(only) {
                return rendered
            }
            return "(\(rendered))"
        case .superscript(let base, let script):
            guard let base = render(base), let script = render(script) else { return nil }
            return "(\(base))^(\(script))"
        case .scripts(let base, let subScript, let supScript):
            guard subScript == nil, let supScript,
                  let renderedBase = render(base), let renderedScript = render(supScript) else { return nil }
            return "(\(renderedBase))^(\(renderedScript))"
        case .template(let template):
            if template.kind == .logarithmWithBase,
               let base = template.content(for: .lower),
               let argument = template.content(for: .argument),
               let renderedBase = render(base),
               let renderedArgument = render(argument) {
                return "log(\(renderedBase), \(renderedArgument))"
            }
            if case .application(let function) = template.kind,
               function == .minimum || function == .maximum,
               let first = template.content(for: .component(0)),
               let second = template.content(for: .component(1)),
               let renderedFirst = render(first),
               let renderedSecond = render(second) {
                return "\(function == .minimum ? "min" : "max")(\(renderedFirst), \(renderedSecond))"
            }
            guard case .application(let function) = template.kind,
                  function == .sine || function == .cosine || function == .tangent || function == .hyperbolicSine || function == .hyperbolicCosine || function == .hyperbolicTangent || function == .arctangent || function == .exponential || function == .naturalLog || function == .absoluteValue || function == .floor || function == .ceiling || function == .sign,
                  let argument = template.content(for: .argument) else { return nil }
            let name: String
            switch function {
            case .sine: name = "sin"
            case .cosine: name = "cos"
            case .tangent: name = "tan"
            case .hyperbolicSine: name = "sinh"
            case .hyperbolicCosine: name = "cosh"
            case .hyperbolicTangent: name = "tanh"
            case .arctangent: name = "arctan"
            case .exponential: name = "exp"
            case .naturalLog: name = "ln"
            case .absoluteValue: name = "abs"
            case .floor: name = "floor"
            case .ceiling: name = "ceil"
            case .sign: name = "sgn"
            default: return nil
            }
            return renderApplication(name, argument)
        case .condition, .subscripted, .slot, .incomplete:
            return nil
        }
    }

    private static func renderApplication(_ name: String, _ argument: [FormulaNode]) -> String? {
        guard let argument = render(argument) else { return nil }
        return "\(name)(\(argument))"
    }

    private static func operation(_ token: String) -> String? {
        guard ["+", "-", "*", "/"].contains(token) else { return nil }
        return " \(token) "
    }

    private static func operation(_ value: FormulaOperator) -> String? {
        switch value {
        case .add: return operation("+")
        case .subtract: return operation("-")
        case .multiply: return operation("*")
        case .divide: return operation("/")
        default: return nil
        }
    }

    private static func isAtomic(_ node: FormulaNode) -> Bool {
        switch node {
        case .symbol, .number, .pi, .sine, .cosine, .squareRoot, .fraction:
            return true
        case .template(let template):
            if template.kind == .logarithmWithBase {
                return template.content(for: .lower).map(render) != nil
                    && template.content(for: .argument).map(render) != nil
            }
            guard case .application(let function) = template.kind else { return false }
            return function == .sine || function == .cosine || function == .tangent || function == .hyperbolicSine || function == .hyperbolicCosine || function == .hyperbolicTangent || function == .arctangent || function == .exponential || function == .naturalLog || function == .absoluteValue || function == .floor || function == .ceiling || function == .sign || function == .minimum || function == .maximum
        case .group(_, let content):
            return content.count == 1 && content.first.map(isAtomic) == true
        case .operation, .typedOperation, .condition, .subscripted, .superscript, .scripts, .slot, .incomplete:
            return false
        }
    }

    private static func isGroup(_ node: FormulaNode) -> Bool {
        if case .group = node { return true }
        return false
    }
}

enum SpacePointerSelection {
    static func expandCompleteScriptSelection(
        _ selection: FormulaSelection,
        in formula: Formula,
        nodePaths: [[FormulaPathComponent]]
    ) -> FormulaSelection {
        let positions = formula.logicalPositions()
        let ranks = Dictionary(uniqueKeysWithValues: positions.enumerated().map { ($1, $0) })
        guard let normalized = try? formula.normalize(selection),
              let lowerRank = ranks[normalized.lower],
              let upperRank = ranks[normalized.upper] else {
            return selection
        }

        var scriptBranches: [[FormulaPathComponent]: Set<FormulaPathComponent>] = [:]
        var nodeRanges: [[FormulaPathComponent]: ClosedRange<Int>] = [:]
        for (rank, position) in positions.enumerated() {
            for (componentIndex, component) in position.address.path.enumerated() {
                switch component {
                case .scriptBase, .superscriptContent, .subscriptContent:
                    let ownerPath = Array(position.address.path.prefix(componentIndex))
                    scriptBranches[ownerPath, default: []].insert(component)
                case .item:
                    let nodePath = Array(position.address.path.prefix(componentIndex + 1))
                    if let existing = nodeRanges[nodePath] {
                        nodeRanges[nodePath] = min(existing.lowerBound, rank)...max(existing.upperBound, rank)
                    } else {
                        nodeRanges[nodePath] = rank...rank
                    }
                default:
                    break
                }
            }
        }

        let completeScriptPaths = nodePaths.filter { nodePath in
            guard let branches = scriptBranches[nodePath],
                  branches.contains(.scriptBase),
                  branches.contains(.superscriptContent) || branches.contains(.subscriptContent),
                  let range = nodeRanges[nodePath] else {
                return false
            }
            guard lowerRank <= range.lowerBound else { return false }
            // A pointer at the end of a nested final child can land one logical
            // stop before its parent's trailing sequence gap. Treat that as the
            // complete outer script, while still requiring its final child edge.
            guard upperRank < range.upperBound else { return true }
            guard upperRank + 1 == range.upperBound else { return false }
            let scriptBranch: FormulaPathComponent = branches.contains(.superscriptContent)
                ? .superscriptContent
                : .subscriptContent
            let scriptPath = nodePath + [scriptBranch]
            let focusPath = positions[upperRank].address.path
            return focusPath.starts(with: scriptPath)
                && focusPath.dropFirst(scriptPath.count).contains { component in
                    if case .item = component { return true }
                    return false
                }
        }
        guard let nodePath = completeScriptPaths.min(by: { $0.count < $1.count }),
              case .item(let itemIndex)? = nodePath.last else { return selection }

        let parentPath = Array(nodePath.dropLast())
        guard let before = try? formula.position(at: FormulaAddress(
            path: parentPath,
            location: .sequenceGap(itemIndex)
        )), let after = try? formula.position(at: FormulaAddress(
            path: parentPath,
            location: .sequenceGap(itemIndex + 1)
        )) else {
            return selection
        }
        return normalized.isForward
            ? FormulaSelection(anchor: before, focus: after)
            : FormulaSelection(anchor: after, focus: before)
    }
}

@MainActor
public final class SpaceFormulaEditorModel: ObservableObject {
    @Published public private(set) var formula: Formula
    @Published public private(set) var layout: CoreTextFormulaLayout
    @Published public private(set) var activeRunText: String?
    @Published public private(set) var caretRect: LayoutRect?
    @Published public private(set) var selectionRects: [LayoutRect] = []
    var accessibilityValue: String {
        if let activeRunText, !activeRunText.isEmpty {
            return "Pending input: \(activeRunText)"
        }
        return SpaceFormulaInfixDescription.make(from: formula)
            ?? "Structured formula with \(formula.content.count) components"
    }

    private var authoring: AuthoringSession
    private let metrics: CoreTextFormulaLayoutMetrics
    private let request: LayoutRequest
    private var navigation = LayoutNavigationState()
    private var undoStack: [Formula] = []
    private var redoStack: [Formula] = []
    private let historyLimit = 100

    public init(formula: Formula) throws {
        self.formula = formula
        let font = try CoreTextFormulaFont.xitsMath(size: 28)
        let initialMetrics = CoreTextFormulaLayoutMetrics(font: font, revision: 1)
        let initialRequest = LayoutRequest(availableWidth: 1_000)
        let selection = AuthoringSelectionState.caret(
            try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        )
        authoring = try AuthoringSession(
            acceptedFormula: formula,
            selection: selection,
            sessionIdentity: AuthoringSessionIdentity(rawValue: "space-surface-formula-editor"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "explicit-surface-expression"),
            shortcutPolicy: .shortcutPriority
        )
        let initialLayout = try initialMetrics.makeLayout {
            try FormulaLayoutEngine.makePlan(for: formula, metrics: $0, request: initialRequest)
        }
        metrics = initialMetrics
        request = initialRequest
        layout = initialLayout
        updateCaret()
    }

    public func send(_ event: FormulaAuthoringInputEvent) {
        if case .moveHorizontal(_) = event { navigation.horizontalMoveCompleted() }
        do {
            switch try authoring.handle(event) {
            case .proposal(let proposal, let retry):
                let previousFormula = authoring.acceptedFormula
                let result = try authoring.acceptedFormula.apply(proposal.edit)
                let reply = authoring.receive(.accepted(
                    identity: proposal.identity,
                    sourceBasis: proposal.sourceBasis,
                    result: result
                ))
                guard case .accepted = reply else { return }
                undoStack.append(previousFormula)
                if undoStack.count > historyLimit { undoStack.removeFirst() }
                redoStack.removeAll(keepingCapacity: true)
                formula = result.formula
                navigation.formulaOrLayoutBasisChanged()
                activeRunText = authoring.activeRunText
                try rebuildLayout()
                if let retry { send(retry) }
            case .selectionChanged:
                activeRunText = authoring.activeRunText
                updateCaret()
            case .preview(let text), .compositionPreview(let text):
                activeRunText = text
            case .runCleared, .compositionCleared:
                activeRunText = nil
            case .noChange, .unhandled, .backpressured, .sessionClosed:
                break
            }
        } catch {
            activeRunText = String(describing: error)
        }
    }

    /// Snapshot the current run as notation without consuming its keystrokes or altering undo.
    func draftPreviewFormula() -> Formula? {
        guard activeRunText != nil else { return formula }
        var probe = authoring
        guard case .proposal(let proposal, _) = try? probe.handle(.boundary(.explicitCommit)) else { return nil }
        return try? probe.acceptedFormula.apply(proposal.edit).formula
    }

    public func receiveKeyboardIntent(_ intent: MathKeyboardIntent) {
        switch MathKeyboardFormulaUIAdapter.route(intent, selection: authoring.selection) {
        case .formula(let event): send(event)
        case .verticalNavigation(let direction): moveVertically(direction)
        case .host(.confirm): send(.boundary(.enter))
        case .host(.undo): undo()
        case .host(.redo): redo()
        case .unavailable(let reason): activeRunText = String(describing: reason)
        case .host, .keyboardState: break
        }
    }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(formula)
        installFormula(previous)
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(formula)
        installFormula(next)
    }

    public func select(_ point: CGPoint) -> FormulaPosition? {
        navigation.tapCompleted()
        if activeRunText != nil { send(.boundary(.tap)) }
        let layoutPoint = LayoutPoint(
            x: Double(point.x - 12),
            y: layout.plan.bounds.maxY - Double(point.y - 12)
        )
        guard let position = try? layout.plan.hitTest(
            layoutPoint,
            formula: formula,
            metrics: metrics,
            request: request
        ) else { return nil }
        send(.selectionChange(.caret(position)))
        return position
    }

    public func extendPointerSelection(to point: CGPoint, anchor: FormulaPosition) {
        let layoutPoint = LayoutPoint(
            x: Double(point.x - 12),
            y: layout.plan.bounds.maxY - Double(point.y - 12)
        )
        guard let focus = try? layout.plan.hitTest(
            layoutPoint,
            formula: formula,
            metrics: metrics,
            request: request
        ) else { return }
        if focus == anchor {
            send(.selectionChange(.caret(anchor)))
        } else {
            let selection = SpacePointerSelection.expandCompleteScriptSelection(
                FormulaSelection(anchor: anchor, focus: focus),
                in: formula,
                nodePaths: layout.plan.structureRegions
                    .filter { $0.kind == .node }
                    .map(\.path)
            )
            send(.selectionChange(.range(selection)))
        }
    }

    public func moveVertically(_ direction: FormulaVerticalDirection) {
        if authoring.activeRunText != nil {
            send(.boundary(.enter))
        }
        guard case .caret(let position) = authoring.selection else { return }
        do {
            guard let destination = try navigation.moveVertically(
                from: position,
                direction: direction,
                formula: formula,
                plan: layout.plan,
                metrics: metrics,
                request: request
            ) else { return }
            send(.selectionChange(.caret(destination)))
        } catch {
            activeRunText = String(describing: error)
        }
    }

    public func selectAll() {
        do {
            let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
            let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
            navigation.tapCompleted()
            send(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
        } catch {
            activeRunText = String(describing: error)
        }
    }

    public func extendSelection(_ direction: FormulaHorizontalDirection) {
        if authoring.activeRunText != nil {
            send(.boundary(.enter))
        }
        let anchor: FormulaPosition
        let focus: FormulaPosition
        switch authoring.selection {
        case .caret(let position):
            anchor = position
            focus = position
        case .range(let selection):
            anchor = selection.anchor
            focus = selection.focus
        }
        do {
            navigation.horizontalMoveCompleted()
            guard let next = try formula.logicalNeighbor(of: focus, direction: direction) else { return }
            if next == anchor {
                send(.selectionChange(.caret(anchor)))
            } else {
                send(.selectionChange(.range(FormulaSelection(anchor: anchor, focus: next))))
            }
        } catch {
            activeRunText = String(describing: error)
        }
    }

    public func deleteForward() {
        if authoring.activeRunText != nil {
            send(.boundary(.enter))
        }
        if case .range = authoring.selection {
            send(.backspace)
            return
        }
        guard case .caret(let anchor) = authoring.selection,
              let focus = try? formula.logicalNeighbor(of: anchor, direction: .right),
              focus != anchor else { return }
        send(.selectionChange(.range(FormulaSelection(anchor: anchor, focus: focus))))
        send(.backspace)
    }

    func replaceFormula(_ newFormula: Formula) {
        guard newFormula.content != formula.content else { return }
        undoStack.removeAll(keepingCapacity: true)
        redoStack.removeAll(keepingCapacity: true)
        installFormula(newFormula)
    }

    private func installFormula(_ newFormula: Formula) {
        do {
            let selection = AuthoringSelectionState.caret(
                try newFormula.position(at: FormulaAddress(location: .sequenceGap(newFormula.content.count)))
            )
            authoring = try AuthoringSession(
                acceptedFormula: newFormula,
                selection: selection,
                sessionIdentity: AuthoringSessionIdentity(rawValue: "space-surface-formula-editor"),
                objectIdentity: AuthoringObjectIdentity(rawValue: "explicit-surface-expression"),
                shortcutPolicy: .shortcutPriority
            )
            formula = newFormula
            navigation.formulaOrLayoutBasisChanged()
            activeRunText = nil
            try rebuildLayout()
        } catch {
            activeRunText = String(describing: error)
        }
    }

    private func rebuildLayout() throws {
        layout = try metrics.makeLayout {
            try FormulaLayoutEngine.makePlan(for: formula, metrics: $0, request: request)
        }
        updateCaret()
    }

    private func updateCaret() {
        switch authoring.selection {
        case .caret(let position):
            selectionRects = []
            caretRect = try? layout.plan.caretGeometry(
                for: position,
                formula: formula,
                metrics: metrics,
                request: request
            )
        case .range(let selection):
            caretRect = nil
            selectionRects = (try? layout.plan.selectionGeometry(
                for: selection,
                formula: formula,
                metrics: metrics,
                request: request
            )) ?? []
        }
    }
}
