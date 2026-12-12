#if DEBUG
import AppKit
import Combine
import CoreGraphics
import CoreText
import Formula
import FormulaUI
import FormulaUIApple
import MathKeyboard
import MathKeyboardApple
import SwiftUI

/// A small App-owned editing host. It accepts FormulaUI edits but deliberately has no Plane,
/// FunctionDefinition, interpretation, or CAS dependency.
@MainActor
final class FormulaEditorPlaygroundModel: ObservableObject {
    @Published private(set) var formula: Formula
    @Published private(set) var selection: AuthoringSelectionState
    @Published private(set) var layout: CoreTextFormulaLayout
    @Published private(set) var status = "Ready"
    @Published private(set) var renderSurfaceSize = CGSize.zero
    @Published var showsDebug = true
    @Published var viewportScale: CGFloat = 1
    @Published var fontSize: CGFloat = 36

    private var authoring: AuthoringSession
    private var metrics: CoreTextFormulaLayoutMetrics
    private var metricsRevision: UInt64 = 1
    private var metricsFontSize: CGFloat = 36
    private var request: LayoutRequest
    private var navigation = LayoutNavigationState()
    private var history: [Snapshot]
    private var historyIndex = 0

    private struct Snapshot {
        let formula: Formula
        let selection: AuthoringSelectionState
    }

    init() throws {
        let initial = try Formula()
        let initialPosition = try initial.position(at: FormulaAddress(location: .sequenceGap(0)))
        let initialSelection = AuthoringSelectionState.caret(initialPosition)
        let font = try CoreTextFormulaFont.xitsMath(size: 36)
        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 1)
        let request = LayoutRequest(availableWidth: 900)
        self.metrics = metrics
        self.request = request
        formula = initial
        selection = initialSelection
        authoring = try AuthoringSession(
            acceptedFormula: initial,
            selection: initialSelection,
            sessionIdentity: AuthoringSessionIdentity(rawValue: "formula-editor-playground"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "playground-formula"),
            shortcutPolicy: .shortcutPriority
        )
        layout = try metrics.makeLayout {
            try FormulaLayoutEngine.makePlan(for: initial, metrics: $0, request: request)
        }
        history = [Snapshot(formula: initial, selection: initialSelection)]
    }

    var structureDebugText: String {
        let address: String
        switch selection {
        case .caret(let position): address = "caret: \(String(reflecting: position.address))"
        case .range(let range): address = "selection: \(String(reflecting: range.anchor.address)) → \(String(reflecting: range.focus.address))"
        }
        let plan = layout.plan
        let fragmentSummary = plan.fragments.enumerated().map { index, fragment in
            let runs = fragment.shapedRun?.fontRuns.map { run in
                let glyphs = run.glyphs.map {
                    "\($0.identifier)@\(Int($0.position.x)),\(Int($0.position.y))"
                }.joined(separator: " ")
                return "\(run.font.name)\(run.font.isFallback ? " [fallback]" : "") {\(glyphs)}"
            }.joined(separator: "; ") ?? "—"
            let ink = fragment.shapedRun.map { String(describing: $0.inkBounds) } ?? "—"
            return "  [\(index)] \(fragment.kind) rect=\(fragment.bounds) origin=\(fragment.glyphOrigin) scale=\(fragment.scale) ink=\(ink) fonts=\(runs)"
        }.joined(separator: "\n")
        return "FormulaBasis: \(formula.basis)\n\(address)\nViewport: \(Int(renderSurfaceSize.width)) × \(Int(renderSurfaceSize.height)) @ \(Int(viewportScale * 100))%\nLayout bounds: \(plan.bounds) · baseline \(plan.baseline)\nFragments: \(plan.fragments.count) · caret stops: \(plan.caretStops.count)\n\(fragmentSummary)\nDiagnostics: \(plan.diagnostics.map(String.init(describing:)).joined(separator: ", "))\nStructure: \(String(reflecting: formula.content))"
    }

    func updateViewportSize(_ size: CGSize) {
        guard size != renderSurfaceSize else { return }
        renderSurfaceSize = size
        let next = LayoutRequest(availableWidth: max(160, Double(size.width)))
        guard next != request else { return }
        request = next
        navigation.formulaOrLayoutBasisChanged()
        rebuildLayout()
    }

    func updateFontMetrics(size: CGFloat) {
        guard size.isFinite, (20...56).contains(size), size != metricsFontSize else { return }
        do {
            metricsRevision &+= 1
            let font = try CoreTextFormulaFont.xitsMath(size: size)
            metrics = CoreTextFormulaLayoutMetrics(font: font, revision: metricsRevision)
            metricsFontSize = size
            navigation.formulaOrLayoutBasisChanged()
            rebuildLayout()
        } catch {
            status = "Font metrics error: \(error)"
        }
    }

    func reportRenderError(_ message: String) {
        status = "Renderer error: \(message)"
    }


    var selectionRects: [LayoutRect] {
        guard case .range(let range) = selection else { return [] }
        return (try? layout.plan.selectionGeometry(for: range, formula: formula, metrics: metrics, request: request)) ?? []
    }

    var caretRect: LayoutRect? {
        guard case .caret(let position) = selection else { return nil }
        return try? layout.plan.caretGeometry(for: position, formula: formula, metrics: metrics, request: request)
    }

    var scrollTargetRect: LayoutRect? {
        let position = selection.rangeEndpoints?.focus ?? selection.caretPosition
        guard let position else { return nil }
        return try? layout.plan.caretGeometry(for: position, formula: formula, metrics: metrics, request: request)
    }

    func receive(_ intent: MathKeyboardIntent) {
        switch MathKeyboardFormulaUIAdapter.route(intent, selection: selection) {
        case .formula(let event): send(event)
        case .verticalNavigation(let direction): moveVertically(direction)
        case .host(.undo): undo()
        case .host(.redo): redo()
        case .host(.confirm):
            send(.boundary(.enter))
            status = "Formula editing confirmed by host"
        case .keyboardState:
            break
        case .unavailable(let reason):
            status = "Unavailable: \(reason)"
        }
        if case .insertNumber = intent {
            send(.boundary(.explicitCommit))
        }
    }

    func send(_ event: FormulaAuthoringInputEvent) {
        do {
            switch try authoring.handle(event) {
            case .proposal(let proposal, let retry):
                let result = try authoring.acceptedFormula.apply(proposal.edit)
                let reply = authoring.receive(.accepted(
                    identity: proposal.identity,
                    sourceBasis: proposal.sourceBasis,
                    result: result
                ))
                guard case .accepted = reply else {
                    status = "FormulaUI host reply rejected"
                    return
                }
                formula = result.formula
                selection = authoring.selection
                navigation.formulaOrLayoutBasisChanged()
                appendHistoryIfChanged()
                rebuildLayout()
                status = "Edit accepted · no semantic interpretation requested"
                if let retry { send(retry) }
            case .selectionChanged:
                selection = authoring.selection
                navigation.selectionChanged()
                rebuildLayout()
            case .noChange, .runCleared, .compositionCleared, .compositionPreview, .preview, .unhandled:
                break
            case .backpressured:
                status = "Input is waiting for the current Formula edit"
            case .sessionClosed:
                status = "Formula editing session closed"
            }
        } catch {
            status = "Formula edit/layout error: \(error)"
        }
    }

    func select(at point: CGPoint, using transform: FormulaEditorViewportTransform?, extending: Bool) {
        guard let transform,
              let layoutPoint = transform.layoutPoint(fromDocumentPoint: point),
              let position = try? layout.plan.hitTest(
                layoutPoint, formula: formula, metrics: metrics, request: request
              ) else { return }
        if extending, let anchor = selection.rangeEndpoints?.anchor ?? selection.caretPosition {
            send(.selectionChange(.range(FormulaSelection(anchor: anchor, focus: position))))
        } else {
            send(.selectionChange(.caret(position)))
        }
    }

    func selectAll() {
        guard let first = formula.logicalPositions().first,
              let last = formula.logicalPositions().last else { return }
        send(.selectionChange(.range(FormulaSelection(anchor: first, focus: last))))
    }

    func move(_ arrow: FormulaEditorArrow, extending: Bool) {
        if authoring.activeRunText != nil { send(.boundary(.tap)) }
        let anchor = selection.rangeEndpoints?.anchor ?? selection.caretPosition
        let focus = selection.rangeEndpoints?.focus ?? selection.caretPosition
        guard let focus else { return }

        if extending {
            let destination = destination(from: focus, arrow: arrow)
            guard let destination, let anchor else { return }
            send(.selectionChange(.range(FormulaSelection(anchor: anchor, focus: destination))))
            return
        }

        if case .range = selection, arrow == .left || arrow == .right {
            let collapsed = arrow == .left ? selection.rangeEndpoints!.anchor : selection.rangeEndpoints!.focus
            send(.selectionChange(.caret(collapsed)))
            return
        }

        switch arrow {
        case .left: send(.moveHorizontal(.left))
        case .right: send(.moveHorizontal(.right))
        case .up: moveVertically(.up)
        case .down: moveVertically(.down)
        }
    }

    func undo() {
        guard historyIndex > 0 else { status = "Nothing to undo"; return }
        historyIndex -= 1
        restore(history[historyIndex], label: "Undone")
    }

    func redo() {
        guard historyIndex + 1 < history.count else { status = "Nothing to redo"; return }
        historyIndex += 1
        restore(history[historyIndex], label: "Redone")
    }

    private func moveVertically(_ direction: FormulaVerticalDirection) {
        guard case .caret(let position) = selection,
              let target = try? navigation.moveVertically(
                from: position, direction: direction, formula: formula,
                plan: layout.plan, metrics: metrics, request: request
              ) else {
            status = "No vertical structural target"
            return
        }
        send(.selectionChange(.caret(target)))
    }

    private func destination(from position: FormulaPosition, arrow: FormulaEditorArrow) -> FormulaPosition? {
        switch arrow {
        case .left: try? formula.logicalNeighbor(of: position, direction: .left)
        case .right: try? formula.logicalNeighbor(of: position, direction: .right)
        case .up, .down:
            try? navigation.moveVertically(
                from: position, direction: arrow == .up ? .up : .down,
                formula: formula, plan: layout.plan, metrics: metrics, request: request
            )
        }
    }

    private func appendHistoryIfChanged() {
        guard history[historyIndex].formula.basis != formula.basis else { return }
        history = Array(history.prefix(historyIndex + 1))
        history.append(Snapshot(formula: formula, selection: selection))
        historyIndex = history.count - 1
    }

    private func restore(_ snapshot: Snapshot, label: String) {
        do {
            _ = try authoring.handle(.hostExternalReplacement(
                formula: snapshot.formula, selection: snapshot.selection
            ))
            formula = snapshot.formula
            selection = authoring.selection
            navigation.formulaOrLayoutBasisChanged()
            rebuildLayout()
            status = label
        } catch {
            status = "History restore failed: \(error)"
        }
    }

    private func rebuildLayout() {
        do {
            layout = try metrics.makeLayout {
                try FormulaLayoutEngine.makePlan(for: formula, metrics: $0, request: request)
            }
            status = status.hasPrefix("Formula edit/layout error") ? "Ready" : status
        } catch {
            status = "Layout diagnostic: \(error)"
        }
    }
}

struct FormulaEditorPlaygroundView: View {
    @StateObject private var model: FormulaEditorPlaygroundModel

    init() {
        _model = StateObject(wrappedValue: try! FormulaEditorPlaygroundModel())
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Formula Editor Playground").font(.title2.weight(.semibold))
                Spacer()
                Button("Select all", action: model.selectAll)
                Button("Undo", action: model.undo)
                Button("Redo", action: model.redo)
                Toggle("Debug", isOn: $model.showsDebug).toggleStyle(.checkbox).fixedSize()
            }
            if model.showsDebug {
                HStack(spacing: 10) {
                    Text("Zoom \(Int(model.viewportScale * 100))%")
                        .font(.caption.monospacedDigit())
                    Slider(value: $model.viewportScale, in: 0.5...2)
                        .frame(width: 140)
                    Text("Font \(Int(model.fontSize))pt")
                        .font(.caption.monospacedDigit())
                    Slider(value: $model.fontSize, in: 20...56)
                        .frame(width: 140)
                        .onChange(of: model.fontSize) { _, size in model.updateFontMetrics(size: size) }
                    Spacer()
                    Text("Scroll both ways · no wrapping")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            GeometryReader { proxy in
                FormulaEditorSurface(
                    layout: model.layout,
                    formula: model.formula,
                    selectionRects: model.selectionRects,
                    caretRect: model.caretRect,
                    scrollTargetRect: model.scrollTargetRect,
                    viewportSize: proxy.size,
                    viewportScale: model.viewportScale,
                    onPointer: { point, transform, extending in model.select(at: point, using: transform, extending: extending) },
                    onArrow: { arrow, extending in model.move(arrow, extending: extending) },
                    onIntent: { model.receive($0) },
                    onRenderError: model.reportRenderError
                )
                .frame(width: proxy.size.width, height: proxy.size.height)
                .onAppear { model.updateViewportSize(proxy.size) }
                .onChange(of: proxy.size) { _, size in model.updateViewportSize(size) }
            }
            .frame(maxWidth: .infinity, minHeight: 180, maxHeight: .infinity)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
            .accessibilityIdentifier("formula-editor-surface")

            HStack {
                Text(model.status).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("Formula authoring only · Plane/CAS not connected")
                    .font(.caption2.monospaced()).foregroundStyle(.secondary)
            }

            MathKeyboardView(topAccessory: AnyView(EmptyView())) { model.receive($0) }
                .frame(height: 300)
        }
        .padding(16)
        .frame(minWidth: 1120, minHeight: 760)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.showsDebug {
                ScrollView {
                    Text(model.structureDebugText)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(height: 130)
                .background(.quaternary.opacity(0.25))
            }
        }
    }
}

struct FormulaEditorSurface: NSViewRepresentable {
    let layout: CoreTextFormulaLayout
    let formula: Formula
    let selectionRects: [LayoutRect]
    let caretRect: LayoutRect?
    let scrollTargetRect: LayoutRect?
    let viewportSize: CGSize
    let viewportScale: CGFloat
    let onPointer: (CGPoint, FormulaEditorViewportTransform?, Bool) -> Void
    let onArrow: (FormulaEditorArrow, Bool) -> Void
    let onIntent: (MathKeyboardIntent) -> Void
    let onRenderError: (String) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        let documentView = FormulaEditorRenderNSView()
        documentView.wantsLayer = true
        documentView.layer?.backgroundColor = NSColor.clear.cgColor
        scrollView.documentView = documentView
        update(scrollView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        update(scrollView)
    }

    private func update(_ scrollView: NSScrollView) {
        guard let documentView = scrollView.documentView as? FormulaEditorRenderNSView else { return }
        documentView.update(
            layout: layout,
            formula: formula,
            selectionRects: selectionRects,
            caretRect: caretRect,
            scrollTargetRect: scrollTargetRect,
            viewportSize: scrollView.contentView.bounds.size.width > 0
                ? scrollView.contentView.bounds.size : viewportSize,
            viewportScale: viewportScale,
            onPointer: onPointer,
            onArrow: onArrow,
            onIntent: onIntent,
            onRenderError: onRenderError
        )
        if let transform = documentView.viewportTransform {
            documentView.setFrameSize(transform.documentSize)
        }
        documentView.ensureScrollTargetIsVisible(in: scrollView)
        documentView.needsDisplay = true
    }
}

@MainActor
final class FormulaEditorRenderNSView: NSView {
    var formulaLayout: CoreTextFormulaLayout?
    var formula: Formula?
    var selectionRects: [LayoutRect] = []
    var caretRect: LayoutRect?
    var scrollTargetRect: LayoutRect?
    var viewportTransform: FormulaEditorViewportTransform?
    var onPointer: ((CGPoint, FormulaEditorViewportTransform?, Bool) -> Void)?
    var onArrow: ((FormulaEditorArrow, Bool) -> Void)?
    var onIntent: ((MathKeyboardIntent) -> Void)?
    var onRenderError: ((String) -> Void)?

    private let renderer = CoreGraphicsFormulaRenderer()
    private var isDraggingSelection = false

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    func update(
        layout: CoreTextFormulaLayout,
        formula: Formula,
        selectionRects: [LayoutRect],
        caretRect: LayoutRect?,
        scrollTargetRect: LayoutRect?,
        viewportSize: CGSize,
        viewportScale: CGFloat,
        onPointer: @escaping (CGPoint, FormulaEditorViewportTransform?, Bool) -> Void,
        onArrow: @escaping (FormulaEditorArrow, Bool) -> Void,
        onIntent: @escaping (MathKeyboardIntent) -> Void,
        onRenderError: @escaping (String) -> Void
    ) {
        formulaLayout = layout
        self.formula = formula
        self.selectionRects = selectionRects
        self.caretRect = caretRect
        self.scrollTargetRect = scrollTargetRect
        viewportTransform = FormulaEditorViewportTransform(
            planBounds: layout.plan.bounds,
            viewportSize: viewportSize,
            scale: viewportScale
        )
        self.onPointer = onPointer
        self.onArrow = onArrow
        self.onIntent = onIntent
        self.onRenderError = onRenderError
    }

    func ensureScrollTargetIsVisible(in scrollView: NSScrollView) {
        guard let scrollTargetRect, let viewportTransform else { return }
        let rect = viewportTransform.documentRect(from: scrollTargetRect)
            .insetBy(dx: -12 * viewportTransform.scale, dy: -8 * viewportTransform.scale)
        let contentView = scrollView.contentView
        let currentOrigin = contentView.bounds.origin
        let nextOrigin = viewportTransform.scrollOrigin(revealing: rect, from: currentOrigin)
        guard abs(nextOrigin.x - currentOrigin.x) > 0.5 || abs(nextOrigin.y - currentOrigin.y) > 0.5 else { return }
        contentView.scroll(to: nextOrigin)
        scrollView.reflectScrolledClipView(contentView)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let formulaLayout, let context = NSGraphicsContext.current?.cgContext else { return }
        guard let transform = viewportTransform else { return }
        context.saveGState()
        context.translateBy(x: transform.documentOrigin.x, y: transform.documentOrigin.y)
        context.scaleBy(x: transform.scale, y: transform.scale)
        let ink = NSColor.labelColor.cgColor
        do {
            try renderer.draw(
                plan: formulaLayout.plan,
                resources: formulaLayout.fontResources,
                in: context,
                style: FormulaRenderStyle(
                    glyphColor: ink,
                    ruleColor: ink,
                    selectionColor: NSColor.selectedTextBackgroundColor.withAlphaComponent(0.35).cgColor,
                    caretColor: ink
                ),
                selectionRects: selectionRects,
                caretRect: caretRect
            )
        } catch {
            onRenderError?(String(describing: error))
        }
        context.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isDraggingSelection = true
        onPointer?(convert(event.locationInWindow, from: nil), viewportTransform, false)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDraggingSelection else { return super.mouseDragged(with: event) }
        onPointer?(convert(event.locationInWindow, from: nil), viewportTransform, true)
    }

    override func mouseUp(with event: NSEvent) { isDraggingSelection = false }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags
        if modifiers.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" {
            onIntent?(modifiers.contains(.shift) ? .redo : .undo)
            return
        }
        if let arrow = FormulaEditorArrow(keyCode: event.keyCode) {
            onArrow?(arrow, modifiers.contains(.shift))
            return
        }
        if event.keyCode == 51 { onIntent?(.deleteBackward); return }
        if event.keyCode == 36 { onIntent?(.confirm); return }
        guard let text = event.charactersIgnoringModifiers, text.count == 1, let character = text.first else {
            return super.keyDown(with: event)
        }
        switch character {
        case "0"..."9": onIntent?(.insertNumber(character))
        case "x", "y", "z": onIntent?(.insertSymbol(String(character)))
        case "+": onIntent?(.insertOperator(.add))
        case "-": onIntent?(.insertOperator(.subtract))
        case "*": onIntent?(.insertOperator(.multiply))
        case "/": onIntent?(.insertOperator(.divide))
        case "(": onIntent?(.insertGroup(.parentheses))
        default: super.keyDown(with: event)
        }
    }
}

enum FormulaEditorArrow: Equatable {
    case left, right, up, down
    init?(keyCode: UInt16) {
        switch keyCode {
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        default: return nil
        }
    }
}

private extension AuthoringSelectionState {
    var caretPosition: FormulaPosition? { if case .caret(let position) = self { position } else { nil } }
    var rangeEndpoints: FormulaSelection? { if case .range(let value) = self { value } else { nil } }
}
#endif
