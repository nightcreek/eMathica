#if canImport(AppKit) && canImport(SwiftUI)
import AppKit
import Formula
import FormulaUI

@MainActor
final class FormulaAuthoringSurfaceNSView: NSView {
    private let renderer = CoreGraphicsFormulaRenderer()
    private var layout: CoreTextFormulaLayout?
    private var formulaBasis: FormulaBasis?
    private var caretRect: LayoutRect?
    private var selectionRects: [LayoutRect] = []
    private var style = FormulaRenderStyle()
    private var onEvent: ((FormulaAuthoringInputEvent) -> Void)?
    private var onPointer: ((CGPoint) -> FormulaPosition?)?
    private var onDragSelection: ((CGPoint, FormulaPosition) -> Void)?
    private var dragAnchor: FormulaPosition?
    private var onVerticalMove: ((FormulaVerticalDirection) -> Void)?
    private var onSelectAll: (() -> Void)?
    private var onExtendSelection: ((FormulaHorizontalDirection) -> Void)?
    private var onDeleteForward: (() -> Void)?

    var focusesOnMount = false
    private var didRequestInitialFocus = false
    private var onPhysicalKey: ((NSEvent) -> Bool)?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard focusesOnMount, !didRequestInitialFocus, let mountedWindow = window else { return }
        didRequestInitialFocus = true
        // SwiftUI may finish installing view responders after this callback.
        DispatchQueue.main.async { [weak self, weak mountedWindow] in
            guard let self, let mountedWindow, self.window === mountedWindow,
                  mountedWindow.firstResponder !== self, self.isCurrentLayout else { return }
            mountedWindow.makeFirstResponder(self)
        }
    }

    func update(
        layout: CoreTextFormulaLayout,
        formulaBasis: FormulaBasis,
        caretRect: LayoutRect?,
        selectionRects: [LayoutRect],
        style: FormulaRenderStyle,
        onEvent: @escaping (FormulaAuthoringInputEvent) -> Void,
        onPointer: @escaping (CGPoint) -> FormulaPosition?,
        onDragSelection: @escaping (CGPoint, FormulaPosition) -> Void,
        onVerticalMove: @escaping (FormulaVerticalDirection) -> Void,
        onSelectAll: @escaping () -> Void,
        onExtendSelection: @escaping (FormulaHorizontalDirection) -> Void,
        onDeleteForward: @escaping () -> Void,
        onPhysicalKey: ((NSEvent) -> Bool)? = nil
    ) {
        self.layout = layout
        self.formulaBasis = formulaBasis
        self.caretRect = caretRect
        self.selectionRects = selectionRects
        self.style = style
        self.onEvent = onEvent
        self.onPointer = onPointer
        self.onDragSelection = onDragSelection
        self.onVerticalMove = onVerticalMove
        self.onSelectAll = onSelectAll
        self.onExtendSelection = onExtendSelection
        self.onDeleteForward = onDeleteForward
        self.onPhysicalKey = onPhysicalKey
        let height = max(58, layout.plan.bounds.size.height + 24)
        setFrameSize(NSSize(width: max(600, layout.plan.bounds.size.width + 32), height: height))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isCurrentLayout, let layout, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: 12, y: 12)
        do {
            try renderer.draw(
                plan: layout.plan,
                resources: layout.fontResources,
                in: context,
                style: style,
                selectionRects: selectionRects,
                caretRect: caretRect
            )
        } catch {
            // A plan/resource mismatch is an invalid presentation frame; do not draw
            // fragments with unrelated font metrics.
        }
        context.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        guard isCurrentLayout else { return }
        window?.makeFirstResponder(self)
        dragAnchor = onPointer?(convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        guard isCurrentLayout, let dragAnchor else { return }
        onDragSelection?(convert(event.locationInWindow, from: nil), dragAnchor)
    }

    override func mouseUp(with event: NSEvent) {
        dragAnchor = nil
    }

    override func keyDown(with event: NSEvent) {
        guard isCurrentLayout else { return }
        if onPhysicalKey?(event) == true { return }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "a" {
            onSelectAll?()
            return
        }
        if event.modifierFlags.contains(.shift), event.keyCode == 123 {
            onExtendSelection?(.left)
            return
        }
        if event.modifierFlags.contains(.shift), event.keyCode == 124 {
            onExtendSelection?(.right)
            return
        }
        if event.keyCode == 117 { onDeleteForward?(); return }
        if event.keyCode == 51 { onEvent?(.backspace); return }
        if event.keyCode == 123 { onEvent?(.moveHorizontal(.left)); return }
        if event.keyCode == 124 { onEvent?(.moveHorizontal(.right)); return }
        if event.keyCode == 126 { onVerticalMove?(.up); return }
        if event.keyCode == 125 { onVerticalMove?(.down); return }
        if onPhysicalKey != nil && !event.modifierFlags.intersection([.command, .control]).isEmpty {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 36 { onEvent?(.boundary(.enter)); return }
        guard let characters = event.characters, !characters.isEmpty else { return }
        for character in characters {
            switch character {
            case " ": onEvent?(.boundary(.space))
            case "+": onEvent?(.explicitVirtualKey(.insertTypedOperation(.add)))
            case "-", "−": onEvent?(.explicitVirtualKey(.insertTypedOperation(.subtract)))
            case "*", "×", "·": onEvent?(.explicitVirtualKey(.insertTypedOperation(.multiply)))
            case "/", "÷": onEvent?(.explicitVirtualKey(.fractionTemplate))
            case "^": onEvent?(.explicitVirtualKey(.superscriptTemplate))
            case "_": onEvent?(.explicitVirtualKey(.subscriptTemplate))
            case "(": onEvent?(.explicitVirtualKey(.groupTemplate(.parentheses)))
            case "[": onEvent?(.explicitVirtualKey(.groupTemplate(.brackets)))
            case "{": onEvent?(.explicitVirtualKey(.groupTemplate(.braces)))
            case ")", "]", "}": onEvent?(.moveHorizontal(.right))
            case "=": onEvent?(.explicitVirtualKey(.comparisonTemplate(.equal)))
            case "<": onEvent?(.explicitVirtualKey(.comparisonTemplate(.lessThan)))
            case ">": onEvent?(.explicitVirtualKey(.comparisonTemplate(.greaterThan)))
            case "≤": onEvent?(.explicitVirtualKey(.comparisonTemplate(.lessThanOrEqual)))
            case "≥": onEvent?(.explicitVirtualKey(.comparisonTemplate(.greaterThanOrEqual)))
            case "≠": onEvent?(.explicitVirtualKey(.comparisonTemplate(.notEqual)))
            case "π": onEvent?(.explicitVirtualKey(.insertPi))
            case "±": onEvent?(.explicitVirtualKey(.insertTypedOperation(.plusMinus)))
            case "!": onEvent?(.explicitVirtualKey(.insertTypedOperation(.factorial)))
            case "∞": onEvent?(.explicitVirtualKey(.insertTypedOperation(.infinity)))
            case "√": onEvent?(.explicitVirtualKey(.squareRoot))
            default: onEvent?(.typedGrapheme(character))
            }
        }
    }

    private var isCurrentLayout: Bool {
        guard let layout, let formulaBasis else { return false }
        return layout.plan.layoutBasis.formulaBasis == formulaBasis
    }
}
#endif
