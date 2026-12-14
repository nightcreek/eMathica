#if canImport(AppKit) && canImport(SwiftUI)
import AppKit
import Formula
import FormulaUI
import SwiftUI

/// Interactive macOS presentation for one host-owned Formula snapshot.
///
/// The surface draws only the supplied FormulaUI layout and translates pointer/key
/// activity into callbacks. The host remains responsible for editing, history,
/// semantic interpretation, and accepting each Formula change.
@MainActor
public struct FormulaAuthoringSurface: NSViewRepresentable {
    public typealias NSViewType = NSView

    public let layout: CoreTextFormulaLayout
    public let formulaBasis: FormulaBasis
    public let caretRect: LayoutRect?
    public let selectionRects: [LayoutRect]
    public let style: FormulaRenderStyle
    public let onEvent: (FormulaAuthoringInputEvent) -> Void
    public let onPointer: (CGPoint) -> FormulaPosition?
    public let onDragSelection: (CGPoint, FormulaPosition) -> Void
    public let onVerticalMove: (FormulaVerticalDirection) -> Void
    public let onSelectAll: () -> Void
    public let onExtendSelection: (FormulaHorizontalDirection) -> Void
    public let onDeleteForward: () -> Void
    private let focusesOnMount: Bool
    private let onPhysicalKey: ((NSEvent) -> Bool)?

    public init(
        layout: CoreTextFormulaLayout,
        formulaBasis: FormulaBasis,
        caretRect: LayoutRect?,
        selectionRects: [LayoutRect],
        style: FormulaRenderStyle = FormulaRenderStyle(),
        onEvent: @escaping (FormulaAuthoringInputEvent) -> Void,
        onPointer: @escaping (CGPoint) -> FormulaPosition?,
        onDragSelection: @escaping (CGPoint, FormulaPosition) -> Void,
        onVerticalMove: @escaping (FormulaVerticalDirection) -> Void,
        onSelectAll: @escaping () -> Void,
        onExtendSelection: @escaping (FormulaHorizontalDirection) -> Void,
        onDeleteForward: @escaping () -> Void,
        focusesOnMount: Bool = false,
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
        self.focusesOnMount = focusesOnMount
        self.onPhysicalKey = onPhysicalKey
    }

    public func makeNSView(context: Context) -> NSView {
        let view = FormulaAuthoringSurfaceNSView()
        view.focusesOnMount = focusesOnMount
        update(view)
        return view
    }

    public func updateNSView(_ view: NSView, context: Context) {
        guard let view = view as? FormulaAuthoringSurfaceNSView else { return }
        update(view)
    }

    private func update(_ view: FormulaAuthoringSurfaceNSView) {
        view.update(
            layout: layout,
            formulaBasis: formulaBasis,
            caretRect: caretRect,
            selectionRects: selectionRects,
            style: style,
            onEvent: onEvent,
            onPointer: onPointer,
            onDragSelection: onDragSelection,
            onVerticalMove: onVerticalMove,
            onSelectAll: onSelectAll,
            onExtendSelection: onExtendSelection,
            onDeleteForward: onDeleteForward,
            onPhysicalKey: onPhysicalKey
        )
    }
}
#endif
