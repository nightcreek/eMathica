import AppKit
import Formula
import FormulaUI
import FormulaUIApple
import MathKeyboard
import MathKeyboardApple
import SpaceFeatureApple
import SwiftUI

struct NotebookPreviewInlineFormula: View {
    @ObservedObject var model: SpaceFormulaEditorModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let ink = (colorScheme == .dark ? NSColor.white : NSColor.black).cgColor
        FormulaAuthoringSurface(
            layout: model.layout, formulaBasis: model.formula.basis,
            caretRect: model.caretRect, selectionRects: model.selectionRects,
            style: FormulaRenderStyle(glyphColor: ink, ruleColor: ink, caretColor: ink),
            onEvent: model.send, onPointer: model.select,
            onDragSelection: model.extendPointerSelection, onVerticalMove: model.moveVertically,
            onSelectAll: model.selectAll, onExtendSelection: model.extendSelection,
            onDeleteForward: model.deleteForward
        )
        .frame(height: max(56, CGFloat(model.layout.plan.bounds.size.height) + 25))
        .overlay(alignment: .bottomLeading) {
            if let pending = model.activeRunText {
                Text(pending).font(.caption.monospaced()).foregroundStyle(.secondary).padding(.leading, 12)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel("正文中的公式输入")
    }
}

struct NotebookPreviewBottomMathKeyboard: View {
    let onIntent: (MathKeyboardIntent) -> Void
    let save: () -> Void
    let cancel: () -> Void

    var body: some View {
        MathKeyboardView(
            topAccessory: AnyView(HStack {
                Spacer()
                Button("取消", action: cancel)
                Button("完成", action: save).buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: [.command])
            }.padding(.horizontal, 18)),
            onCancelEditing: cancel, onIntent: onIntent
        )
        .frame(maxWidth: 1_120)
        .frame(height: 330)
    }
}

struct NotebookPreviewFormulaDisplay: NSViewRepresentable {
    let formula: Formula
    var maxScale: Double = 1.6
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) {
        view.update(formula, dark: colorScheme == .dark, maxScale: maxScale)
    }

    final class Surface: NSView {
        private let renderer = CoreGraphicsFormulaRenderer()
        private var basis: FormulaBasis?
        private var layout: CoreTextFormulaLayout?
        private var ink = NSColor.black.cgColor
        private var maxScale: Double = 1.6

        func update(_ formula: Formula, dark: Bool, maxScale: Double) {
            self.maxScale = maxScale
            if basis != formula.basis {
                basis = formula.basis
                layout = try? CoreTextFormulaLayoutMetrics(font: CoreTextFormulaFont.xitsMath(size: 28), revision: 1)
                    .makeLayout { provider in
                        try FormulaLayoutEngine.makePlan(for: formula, metrics: provider,
                                                         request: LayoutRequest(availableWidth: 16_384))
                    }
            }
            ink = (dark ? NSColor.white : NSColor.black).cgColor
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard let layout, let context = NSGraphicsContext.current?.cgContext else { return }
            let width = max(1, layout.plan.bounds.size.width)
            let height = max(1, layout.plan.bounds.size.height)
            let scale = min(maxScale, max(1, bounds.width - 24) / width, max(1, bounds.height - 18) / height)
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: 12, y: (bounds.height - height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            try? renderer.draw(plan: layout.plan, resources: layout.fontResources, in: context,
                               style: FormulaRenderStyle(glyphColor: ink, ruleColor: ink))
        }
    }
}
