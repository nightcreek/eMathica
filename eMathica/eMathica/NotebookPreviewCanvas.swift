import AppKit
import DataFeature
import Formula
import PlaneFeatureApple
import SpaceFeatureApple
import MathKeyboardApple
import Notebook
import SwiftUI

struct NotebookPreviewCanvasBlock: Identifiable {
    let object: NotebookCanvasObject
    let kind: NotebookPreviewCalculator?
    var id: UUID { object.id }
    var formula: Formula? {
        guard case .formula(let value) = object.content else { return nil }
        return value
    }
    var textFormulas: [Formula] {
        guard case .text(let value) = object.content else { return [] }
        return value.paragraphs.compactMap(\.formula)
    }
}

struct NotebookPreviewCanvas: View {
    let blocks: [NotebookPreviewCanvasBlock]
    let canArrange: Bool
    @Binding var visibleOrigin: CGPoint
    @Binding var activeTextBox: UUID?
    let formulaBox: UUID?
    let formulaLine: Int?
    let formulaModel: SpaceFormulaEditorModel?
    let textBinding: (UUID) -> Binding<String>
    let onPlace: (UUID, CGRect, @escaping () -> Void) -> Void
    let onEditFormula: (UUID, Int?, Formula) -> Void
    let onNewFormula: (UUID) -> Void
    let onPlaceNew: (NotebookPreviewCalculator?) -> Void
    let onImportText: () -> Void
    let onCopyFormula: (Formula) -> Void
    let onFormulaUnavailable: () -> Void
    @State private var interaction = NotebookPreviewInteraction()
    @State private var planeWorkspaces: [UUID: PlaneWorkspaceModel] = [:]

    private var focusedCalculator: NotebookPreviewCanvasBlock? {
        blocks.first { $0.id == interaction.editing && $0.kind != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let calculator = focusedCalculator, let kind = calculator.kind {
                HStack {
                    Button("返回笔记", systemImage: "chevron.backward", action: endEditing)
                    Spacer()
                    Text(kind.title + "计算器").font(.headline)
                    Spacer()
                    if kind == .plane {
                        Button("插入笔记", systemImage: "function") {
                            do {
                                guard let copy = try planeWorkspaces[calculator.id]?.copySelectedCommittedFormula() else {
                                    onFormulaUnavailable(); return
                                }
                                onCopyFormula(copy)
                                endEditing()
                            } catch { onFormulaUnavailable() }
                        }
                        .disabled(!canArrange || planeWorkspaces[calculator.id] == nil)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 34)
                Divider()
            }
            GeometryReader { viewport in
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        let width = max(viewport.size.width, (blocks.map { $0.object.transform.x + $0.object.transform.width }.max() ?? 0) + 380)
                        let height = max(viewport.size.height, (blocks.map { $0.object.transform.y + $0.object.transform.height }.max() ?? 0) + (formulaBox == nil ? 280 : 420))
                        Color.clear.frame(width: width, height: height)
                            .contentShape(Rectangle())
                            .onTapGesture { if focusedCalculator == nil { choose(nil) } }
                            .contextMenu {
                                if canArrange && focusedCalculator == nil {
                                    Button("新建文本框", systemImage: "textformat") { onPlaceNew(nil) }
                                    ForEach(NotebookPreviewCalculator.allCases, id: \.self) { kind in
                                        Button(kind.title + "计算器", systemImage: kind.icon) { onPlaceNew(kind) }
                                    }
                                    Divider()
                                    Button("导入文本或 Markdown…", systemImage: "square.and.arrow.down", action: onImportText)
                                }
                            }
                        ForEach(blocks) { block in
                            let expanded = focusedCalculator?.id == block.id
                            let shown = focusedCalculator == nil || expanded
                            NotebookPreviewFloatingObject(block: block, canArrange: canArrange,
                                selected: interaction.selection == block.id, editing: interaction.editing == block.id || formulaBox == block.id,
                                graphSelected: interaction.canNavigateGraph(block.id),
                                focusedFrame: expanded
                                    ? NotebookPreviewPlacement.focusedFrame(viewport: viewport.size, origin: visibleOrigin)
                                    : nil,
                                text: block.kind == nil ? textBinding(block.id) : .constant(""),
                                formulaLine: formulaLine,
                                formulaModel: formulaBox == block.id ? formulaModel : nil,
                                select: { choose(block.id) }, edit: {
                                    if let formula = block.formula {
                                        choose(block.id)
                                        onEditFormula(block.id, nil, formula)
                                    } else { beginEditing(block.id) }
                                },
                                editFormulaLine: { line, formula in onEditFormula(block.id, line, formula) },
                                newFormula: { beginEditing(block.id); onNewFormula(block.id) },
                                finish: endEditing,
                                onPlaneWorkspace: { workspace in planeWorkspaces[block.id] = workspace },
                                place: { frame, finished in onPlace(block.id, frame, finished) })
                            .opacity(shown ? 1 : 0)
                            .allowsHitTesting(shown)
                            .accessibilityHidden(!shown)
                            .zIndex(interaction.selection == block.id ? Double(Int32.max) : Double(block.object.zIndex))
                        }
                    }
                    .coordinateSpace(name: "notebook-preview-canvas")
                    .background {
                        GeometryReader { proxy in
                            let offset = proxy.frame(in: .named("notebook-preview-viewport")).origin
                            Color.clear
                                .onChange(of: offset, initial: true) { _, value in
                                    visibleOrigin = CGPoint(x: max(0, -value.x), y: max(0, -value.y))
                                }
                        }
                    }
                }
                .coordinateSpace(name: "notebook-preview-viewport")
            }

        }
        .onExitCommand(perform: endEditing)
        .onChange(of: blocks.map(\.id)) { _, ids in
            if let id = interaction.selection, !ids.contains(id) { choose(nil) }
        }
    }

    private func choose(_ id: UUID?) {
        guard formulaBox == nil else { return }
        activeTextBox = nil
        if interaction.editing != nil { NSApp.keyWindow?.makeFirstResponder(nil) }
        interaction.select(id)
    }

    private func beginEditing(_ id: UUID) {
        guard formulaBox == nil else { return }
        if let object = blocks.first(where: { $0.id == id })?.object, case .text = object.content {
            activeTextBox = id
        } else {
            activeTextBox = nil
        }
        if interaction.editing != id, interaction.editing != nil { NSApp.keyWindow?.makeFirstResponder(nil) }
        interaction.edit(id)
    }

    private func endEditing() {
        guard formulaBox == nil, interaction.editing != nil else { return }
        activeTextBox = nil
        NSApp.keyWindow?.makeFirstResponder(nil)
        interaction.finish()
    }
}

private struct NotebookPreviewFloatingObject: View {
    let block: NotebookPreviewCanvasBlock
    let canArrange: Bool
    let selected: Bool
    let editing: Bool
    let graphSelected: Bool
    let focusedFrame: CGRect?
    @Binding var text: String
    let formulaLine: Int?
    let formulaModel: SpaceFormulaEditorModel?
    let select: () -> Void
    let edit: () -> Void
    let editFormulaLine: (Int, Formula) -> Void
    let newFormula: () -> Void
    let finish: () -> Void
    let onPlaneWorkspace: (PlaneWorkspaceModel?) -> Void
    let place: (CGRect, @escaping () -> Void) -> Void

    @GestureState private var moved: CGSize = .zero
    @GestureState private var resized: CGSize = .zero
    @FocusState private var textFocused: Bool
    @State private var pendingFrame: CGRect?


    private var navigationOnly: Bool { false }

    private var minimum: CGSize {
        if block.formula != nil { return CGSize(width: 64, height: 36) }
        return block.kind == nil ? NotebookPreviewPlacement.textMinimum : NotebookPreviewPlacement.minimum
    }
    private var committed: CGRect { NotebookPreviewPlacement.frame(for: block.object.transform) }
    private var frame: CGRect {
        focusedFrame ?? pendingFrame ?? NotebookPreviewPlacement.resized(
            NotebookPreviewPlacement.moved(committed, by: moved), by: resized, minimum: minimum
        )
    }

    var body: some View {
        content
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .clipped()
            .allowsHitTesting(editing || navigationOnly)
            .overlay {
                if !editing && !navigationOnly {
                    Color.clear.contentShape(Rectangle())
                        .gesture(TapGesture(count: 2).exclusively(before: TapGesture()).onEnded {
                            switch $0 {
                            case .first: edit()
                            case .second: select()
                            }
                        })
                        .accessibilityHidden(true)
                        .contextMenu { arrangeMenu }
                }
            }
            .overlay {
                if navigationOnly {
                    NotebookPreviewDoubleClickSurface(enabled: canArrange, edit: edit)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if selected && focusedFrame == nil {
                    RoundedRectangle(cornerRadius: block.kind == nil ? 3 : 8)
                        .strokeBorder(editing ? Color.accentColor : Color.accentColor.opacity(0.65),
                                      lineWidth: editing ? 2 : 1)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) { if selected && !editing { grip(horizontal: true) } }
            .overlay(alignment: .bottom) { if selected && !editing { grip(horizontal: true) } }
            .overlay(alignment: .leading) { if selected && !editing { grip(horizontal: false) } }
            .overlay(alignment: .trailing) { if selected && !editing { grip(horizontal: false) } }
            .overlay(alignment: .bottomTrailing) {
                if selected && !editing {
                    RoundedRectangle(cornerRadius: 2).fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .padding(5)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("notebook-preview-canvas"))
                            .updating($resized) { value, state, _ in if canArrange { state = value.translation } }
                            .onEnded { value in commit(NotebookPreviewPlacement.resized(committed, by: value.translation, minimum: minimum)) })
                        .accessibilityLabel("调整对象尺寸")
                }
            }
            .onChange(of: editing, initial: true) { _, active in
                if block.kind == nil { textFocused = active }
            }
            .onExitCommand(perform: finish)
            .offset(x: frame.minX, y: frame.minY)
    }

    @ViewBuilder private var content: some View {
        if let kind = block.kind {
            NotebookPreviewCalculatorHost(kind: kind, editing: editing, onPlaneWorkspace: onPlaneWorkspace)
                .frame(width: frame.width, height: frame.height)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else if let formula = block.formula {
            if let formulaModel { NotebookPreviewInlineFormula(model: formulaModel) }
            else {
                NotebookPreviewFormulaDisplay(formula: formula)
                    .accessibilityLabel("公式块")
                    .accessibilityAction(named: Text("编辑公式"), edit)
            }
        } else if !block.textFormulas.isEmpty || formulaModel != nil {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 6) {
                        if editing {
                            TextEditor(text: $text)
                                .font(.body)
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: max(54, min(138, CGFloat(text.components(separatedBy: "\n").count + 1) * 20)))
                                .disabled(formulaModel != nil || !canArrange)
                                .accessibilityLabel("文本框正文")
                        } else if !text.isEmpty {
                            Text(text).font(.body).padding(.horizontal, 5)
                        }
                        ForEach(Array(block.textFormulas.enumerated()), id: \.offset) { line, formula in
                            if let formulaModel, formulaLine == line {
                                NotebookPreviewInlineFormula(model: formulaModel).id("activeFormula")
                            } else if editing && formulaModel == nil {
                                Button { editFormulaLine(line, formula) } label: {
                                    NotebookPreviewFormulaDisplay(formula: formula, maxScale: 1)
                                        .frame(height: 62).allowsHitTesting(false)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("编辑正文公式")
                            } else {
                                NotebookPreviewFormulaDisplay(formula: formula, maxScale: 1)
                                    .frame(height: 62)
                            }
                        }
                        if let formulaModel, formulaLine == nil {
                            NotebookPreviewInlineFormula(model: formulaModel).id("activeFormula")
                        }
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .onChange(of: formulaModel != nil, initial: true) { _, active in
                    if active { Task { @MainActor in await Task.yield(); proxy.scrollTo("activeFormula", anchor: .center) } }
                }
            }
        } else if editing {
            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(5)
                .focused($textFocused)
                .task { textFocused = true }
                .disabled(!canArrange)
                .accessibilityLabel("文本框正文")
        } else {
            Text(text.isEmpty ? "双击输入文字" : text)
                .font(.body)
                .foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityAction(named: Text("编辑"), edit)
        }
    }

    @ViewBuilder private var arrangeMenu: some View {
        Button("编辑", action: edit)
        if block.kind == nil && block.formula == nil {
            Button("在此框插入公式", systemImage: "function", action: newFormula)
        }
        if let kind = block.kind {
            Button("打开计算器", systemImage: "arrow.up.left.and.arrow.down.right", action: edit)
        }
    }

    private func grip(horizontal: Bool) -> some View {
        Color.clear.frame(width: horizontal ? nil : 8, height: horizontal ? 8 : nil)
            .contentShape(Rectangle())
            .contextMenu { arrangeMenu }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("notebook-preview-canvas"))
                .updating($moved) { value, state, _ in if canArrange { state = value.translation } }
                .onEnded { value in commit(NotebookPreviewPlacement.moved(committed, by: value.translation)) })
            .accessibilityHidden(true)
    }

    private func commit(_ rect: CGRect) {
        guard canArrange, rect != committed else { return }
        pendingFrame = rect
        place(rect) { pendingFrame = nil }
    }
}
