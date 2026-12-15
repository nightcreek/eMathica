import AppKit
import DataFeature
import Formula
import PlaneFeatureApple
import ProductUIApple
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
    var table: NotebookTableContent? {
        guard case .table(let value) = object.content else { return nil }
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
    let inkTool: NotebookCanvasInkTool?
    let canvasObjects: [NotebookCanvasObject]
    let brushStyle: NotebookCanvasStrokeStyle?
    let onStroke: ([CGPoint]) -> Void
    let onErase: ([CGPoint]) -> Void
    let onMoveSelection: (Set<UUID>, CGSize) -> Void
    @State private var lassoPreview: NotebookLassoPreview?
    let formulaBox: UUID?
    let formulaLine: Int?
    let formulaCaret: NotebookPreviewPlacement.TextCaret?
    let onCaret: (UUID, NotebookPreviewPlacement.TextCaret) -> Void
    let formulaModel: SpaceFormulaEditorModel?
    let textBinding: (UUID, Int) -> Binding<String>
    let onPlace: (UUID, CGRect, @escaping () -> Void) -> Void
    let onEditFormula: (UUID, Int?, Formula) -> Void
    let onPlaceNew: (NotebookPreviewCalculator?) -> Void
    let onImportText: () -> Void
    let onImportVisualFile: () -> Void
    let onTableCellEdit: (UUID, Int, Int, NotebookTableCell, String) -> Void
    let mediaStore: NotebookMediaFileStore?
    @Binding var isEditingSpace: Bool
    let openSpace: (NotebookModuleInstanceID) async throws -> NotebookSpaceEditingDraft
    let saveSpace: (NotebookSpaceEditingDraft) async throws -> Void
    let onSpaceError: (String) -> Void
    let onDeleteObject: (UUID) -> Void
    let onToggleTextLock: (UUID, Bool) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var calculatorRegistry = NotebookEmbeddedCalculatorRegistry()
    @State private var interaction = NotebookPreviewInteraction()
    @State private var planeWorkspaces: [UUID: PlaneWorkspaceModel] = [:]
    @State private var showsCalculatorChrome = true
    @State private var showsOuterCalculatorKeyboard = false
    @State private var spaceKeyboardRelay = SpaceEmbeddedMathKeyboardRelay()
    @State private var editorWindowSize: CGSize?
    @State private var spaceDraft: NotebookSpaceEditingDraft?
    @State private var spaceTransition = false
    @State private var spaceLoadTask: Task<Void, Never>?
    @State private var spaceSaveError: String?
    @State private var spaceIsPlotting = false
    @GestureState private var editorResizeDelta: CGSize = .zero

    private var focusedCalculator: NotebookPreviewCanvasBlock? {
        blocks.first { $0.id == interaction.editing && $0.kind != nil }
    }

    var body: some View {
        let focusAnimation: Animation? = reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)

        GeometryReader { viewport in
            ZStack {
                // Underlying Notebook canvas — stays visible and heavily blurred while a calculator is being edited.
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        let width = max(viewport.size.width, (canvasObjects.map { $0.transform.x + $0.transform.width }.max() ?? 0) + 380)
                        let height = max(viewport.size.height, (canvasObjects.map { $0.transform.y + $0.transform.height }.max() ?? 0) + (formulaBox == nil ? 280 : 420))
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
                                    Button("导入文本或表格…", systemImage: "square.and.arrow.down", action: onImportText)
                                    Button("导入图片或 PDF…", systemImage: "photo", action: onImportVisualFile)
                                        .disabled(mediaStore == nil)
                                }
                            }
                        ForEach(blocks) { block in
                            let isFocusedCalculator = focusedCalculator?.id == block.id
                            NotebookPreviewFloatingObject(
                                block: block,
                                canArrange: canArrange,
                                selected: interaction.selection == block.id,
                                editing: !block.object.isTextEditingLocked && ((!isFocusedCalculator && interaction.editing == block.id) || formulaBox == block.id),
                                graphSelected: interaction.canNavigateGraph(block.id),
                                focusedFrame: nil,
                                calculatorRegistry: calculatorRegistry,
                                text: block.kind == nil ? textBinding(block.id, 0) : .constant(""),
                                textSegmentBinding: { textBinding(block.id, $0) },
                                mediaStore: mediaStore,
                                formulaLine: formulaLine,
                                formulaCaret: formulaBox == block.id ? formulaCaret : nil,
                                onCaret: { onCaret(block.id, $0) },
                                formulaModel: formulaBox == block.id ? formulaModel : nil,
                                select: { choose(block.id) },
                                edit: {
                                    if let formula = block.formula {
                                        choose(block.id)
                                        onEditFormula(block.id, nil, formula)
                                    } else { beginEditing(block.id) }
                                },
                                editFormulaLine: { line, formula in onEditFormula(block.id, line, formula) },
                                onTableCellEdit: { row, column, expected, value in
                                    onTableCellEdit(block.id, row, column, expected, value)
                                },
                                finish: endEditing,
                                onPlaneWorkspace: { workspace in planeWorkspaces[block.id] = workspace },
                                onDelete: { deleteBlock(block.id) },
                                onToggleTextLock: {
                                    if interaction.editing == block.id { endEditing() }
                                    onToggleTextLock(block.id, !block.object.isTextEditingLocked)
                                },
                                place: { frame, finished in onPlace(block.id, frame, finished) }
                            )
                            .offset(lassoPreview.flatMap { $0.selection.contains(block.id) ? $0.offset : nil } ?? .zero)
                            .opacity(isFocusedCalculator ? 0.25 : 1)
                            .zIndex(interaction.selection == block.id ? Double(Int32.max) : Double(block.object.zIndex))
                        }
                        NotebookCanvasInkLayer(objects: canvasObjects, mode: inkTool,
                            enabled: canArrange && focusedCalculator == nil,
                            brushStyle: brushStyle, onStroke: onStroke, onErase: onErase,
                            visibleBlocks: Set(blocks.map(\.id)), movePreview: $lassoPreview,
                            onMove: onMoveSelection)
                            .frame(width: width, height: height)
                            .zIndex(Double(Int32.max) + 1)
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
                .blur(radius: focusedCalculator != nil ? 24 : 0)
                .scaleEffect(focusedCalculator != nil ? 0.985 : 1.0)
                .allowsHitTesting(focusedCalculator == nil)
                .animation(focusAnimation, value: focusedCalculator?.id)

                // Centered floating feathered-edge calculator editor overlay
                if let calculator = focusedCalculator, let kind = calculator.kind {
                    let outerKeyboardHeight: CGFloat = (kind == .plane && showsOuterCalculatorKeyboard) ? 280 : 0
                    let maxOverlayWidth = max(480, viewport.size.width - 56)
                    let maxOverlayHeight = max(320, viewport.size.height - 64 - outerKeyboardHeight)
                    let defaultWidth = min(maxOverlayWidth, 1080)
                    let defaultHeight = min(maxOverlayHeight, 720)
                    let baseSize = editorWindowSize ?? CGSize(width: defaultWidth, height: defaultHeight)
                    let overlayWidth = min(maxOverlayWidth, max(480, baseSize.width + editorResizeDelta.width * 2))
                    let overlayHeight = min(maxOverlayHeight, max(320, baseSize.height + editorResizeDelta.height * 2))

                    Rectangle()
                        .fill(
                            colorScheme == .dark
                                ? Color.black.opacity(0.36)
                                : Color.white.opacity(0.28)
                        )
                        .background(.ultraThinMaterial.opacity(0.55))
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture(perform: endEditing)
                        .transition(.opacity)

                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Button(action: endEditing) {
                                Label("返回笔记", systemImage: "chevron.backward")
                                    .font(.callout.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)

                            Button {
                                withAnimation(focusAnimation) {
                                    showsCalculatorChrome.toggle()
                                }
                            } label: {
                                Label(
                                    showsCalculatorChrome ? "隐藏工具栏" : "显示工具栏",
                                    systemImage: showsCalculatorChrome ? "rectangle.inset.filled" : "rectangle"
                                )
                                .font(.callout.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .help(showsCalculatorChrome ? "隐藏计算器内部工具栏与面板" : "显示计算器内部工具栏与面板")

                            Spacer()

                            HStack(spacing: 6) {
                                Image(systemName: kind.icon)
                                    .foregroundStyle(kind.accentColor)
                                Text(kind.title + "计算器")
                                    .font(.headline)
                            }

                            Spacer()

                            HStack(spacing: 8) {
                                if kind != .data {
                                    Button {
                                        withAnimation(focusAnimation) {
                                            showsOuterCalculatorKeyboard.toggle()
                                        }
                                    } label: {
                                        Label(
                                            showsOuterCalculatorKeyboard ? "收起键盘" : "数学键盘",
                                            systemImage: showsOuterCalculatorKeyboard ? "keyboard.chevron.compact.down" : "keyboard"
                                        )
                                        .font(.callout.weight(.medium))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.regular)
                                    .disabled(kind == .space && !spaceKeyboardRelay.isConnected)
                                }

                                Button(role: .destructive) {
                                    deleteBlock(calculator.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                        .font(.callout.weight(.medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                                .disabled(!canArrange || kind == .space)
                                .help("删除此计算器")
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.10), radius: 14, y: 6)
                        .frame(width: overlayWidth)

                        ZStack(alignment: .bottomTrailing) {
                            NotebookPreviewCalculatorHost(
                                objectID: calculator.id,
                                kind: kind,
                                editing: true,
                                registry: calculatorRegistry,
                                onPlaneWorkspace: { workspace in planeWorkspaces[calculator.id] = workspace },
                                spaceSession: spaceDraft?.session
                            )
                            .environment(\.calculatorHidesChrome, !showsCalculatorChrome)
                            .environment(\.calculatorUsesExternalKeyboard, true)
                            .allowsHitTesting(!spaceTransition)
                            .disabled(spaceTransition)
                            .environment(\.spaceExternalMathKeyboardRelay, kind == .space ? spaceKeyboardRelay : nil)
                            .environment(\.spaceExternalMathKeyboardInset,
                                         kind == .space && showsOuterCalculatorKeyboard && spaceKeyboardRelay.isConnected ? 280 : 0)
                            .frame(width: overlayWidth, height: max(260, overlayHeight - 56))
                            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                            .mask(NotebookFeatheredEdgeMask(cornerRadius: 26, featherWidth: 16))
                            .shadow(
                                color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.16),
                                radius: 34,
                                x: 0,
                                y: 14
                            )

                            // Bottom-right drag handle to resize the floating calculator window freely
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background(.regularMaterial, in: Circle())
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
                                )
                                .padding(14)
                                .contentShape(Circle())
                                .gesture(
                                    DragGesture(minimumDistance: 2)
                                        .updating($editorResizeDelta) { value, state, _ in
                                            state = value.translation
                                        }
                                        .onEnded { value in
                                            let nextWidth = min(maxOverlayWidth, max(480, baseSize.width + value.translation.width * 2))
                                            let nextHeight = min(maxOverlayHeight, max(320, baseSize.height + value.translation.height * 2))
                                            editorWindowSize = CGSize(width: nextWidth, height: nextHeight)
                                        }
                                )
                                .help("拖动调整计算器窗口大小")
                                .accessibilityLabel("调整计算器窗口大小")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding(.bottom, outerKeyboardHeight)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(Double(Int32.max) - 1)

                    // Shared outer large math keyboard at the bottom of the Notebook window
                    if kind == .plane || (kind == .space && spaceKeyboardRelay.isConnected) {
                        let keyboardWidth = max(480, min(1_120, viewport.size.width - 32))
                        MathKeyboardView(
                            panelMaterialStrength: 0.28,
                            topAccessory: nil,
                            onCancelEditing: {
                                withAnimation(focusAnimation) {
                                    showsOuterCalculatorKeyboard = false
                                }
                                if kind == .space { spaceKeyboardRelay.cancel() }
                            },
                            onIntent: { intent in
                                guard !spaceTransition, focusedCalculator?.id == calculator.id else { return }
                                if kind == .space { spaceKeyboardRelay.send(intent) }
                                else { planeWorkspaces[calculator.id]?.receiveExternalKeyboardIntent(intent) }
                            }
                        )
                        .frame(width: keyboardWidth, height: 268, alignment: .bottom)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 12)
                        .offset(y: showsOuterCalculatorKeyboard ? 0 : 310)
                        .opacity(showsOuterCalculatorKeyboard ? 1 : 0)
                        .allowsHitTesting(showsOuterCalculatorKeyboard)
                        .accessibilityHidden(!showsOuterCalculatorKeyboard)
                        .animation(focusAnimation, value: showsOuterCalculatorKeyboard)
                        .zIndex(Double(Int32.max))
                    }
                }
            }
            .animation(focusAnimation, value: focusedCalculator?.id)
        }
        .onDeleteCommand {
            if inkTool == nil, canArrange, interaction.editing == nil, formulaBox == nil, let selectedID = interaction.selection {
                deleteBlock(selectedID)
            }
        }
        .onExitCommand(perform: endEditing)
        .onChange(of: inkTool) { _, tool in
            if tool != nil, focusedCalculator == nil { choose(nil) }
        }
        .alert("3D 正在绘图", isPresented: $spaceIsPlotting) {
            Button("好", role: .cancel) {}
        } message: {
            Text("等这次绘图完成后，再点「返回笔记」。目前没有退出或保存旧图。")
        }
        .alert("内嵌 3D 未保存", isPresented: Binding(
            get: { spaceSaveError != nil }, set: { if !$0 { spaceSaveError = nil } }
        )) {
            Button("继续编辑", role: .cancel) {}
            Button("放弃此次更改并返回", role: .destructive) {
                spaceDraft = nil
                isEditingSpace = false
                finishEditing()
            }
        } message: {
            Text(spaceSaveError ?? "")
        }
        .onChange(of: blocks.map(\.id)) { _, ids in
            if let id = interaction.selection, !ids.contains(id) { choose(nil) }
        }
        .onDisappear {
            spaceLoadTask?.cancel()
            isEditingSpace = false
            spaceKeyboardRelay.deactivate()
            calculatorRegistry.removeAll()
        }
    }

    private func choose(_ id: UUID?) {
        guard formulaBox == nil, !isEditingSpace, !spaceTransition else { return }
        activeTextBox = id.flatMap { id in
            guard let object = blocks.first(where: { $0.id == id })?.object,
                  case .text(let value) = object.content,
                  !value.isEditingLocked, value.markdownSource == nil else { return nil }
            return id
        }
        if interaction.editing != nil { NSApp.keyWindow?.makeFirstResponder(nil) }
        interaction.select(id)
    }

    private func beginEditing(_ id: UUID) {
        guard formulaBox == nil, !spaceTransition, !isEditingSpace else { return }
        if let block = blocks.first(where: { $0.id == id }), block.kind == .space,
           case .embeddedCalculator(let moduleID) = block.object.content {
            spaceTransition = true
            spaceLoadTask = Task { @MainActor in
                defer { spaceTransition = false; spaceLoadTask = nil }
                do {
                    let draft = try await openSpace(moduleID)
                    try Task.checkCancellation()
                    activeTextBox = nil
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    spaceDraft = draft
                    isEditingSpace = true
                    interaction.edit(id)
                } catch is CancellationError {
                    return
                } catch {
                    onSpaceError("无法打开内嵌 3D：\(error.localizedDescription)")
                }
            }
            return
        }
        if let object = blocks.first(where: { $0.id == id })?.object {
            if object.isTextEditingLocked { choose(id); return }
            if case .media = object.content { choose(id); return }
            if case .text = object.content { activeTextBox = id }
            else { activeTextBox = nil }
        } else {
            activeTextBox = nil
        }
        if interaction.editing != id, interaction.editing != nil { NSApp.keyWindow?.makeFirstResponder(nil) }
        interaction.edit(id)
    }

    private func deleteBlock(_ id: UUID) {
        guard canArrange, !isEditingSpace, !spaceTransition else { return }
        if interaction.editing == id {
            endEditing()
        }
        if interaction.selection == id {
            choose(nil)
        }
        planeWorkspaces.removeValue(forKey: id)
        calculatorRegistry.remove(id: id)
        onDeleteObject(id)
    }

    private func endEditing() {
        guard formulaBox == nil, interaction.editing != nil, !spaceTransition else { return }
        if let draft = spaceDraft {
            spaceTransition = true
            NSApp.keyWindow?.makeFirstResponder(nil)
            Task { @MainActor in
                defer { spaceTransition = false }
                do {
                    try await saveSpace(draft)
                    spaceDraft = nil
                    isEditingSpace = false
                    finishEditing()
                } catch SpaceEmbeddedCaptureError.plotInProgress {
                    spaceIsPlotting = true
                } catch {
                    spaceSaveError = error.localizedDescription
                }
            }
        } else {
            finishEditing()
        }
    }

    private func finishEditing() {
        showsOuterCalculatorKeyboard = false
        spaceKeyboardRelay.deactivate()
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
    let calculatorRegistry: NotebookEmbeddedCalculatorRegistry
    @Binding var text: String
    let textSegmentBinding: (Int) -> Binding<String>
    let mediaStore: NotebookMediaFileStore?
    let formulaLine: Int?
    let formulaCaret: NotebookPreviewPlacement.TextCaret?
    let onCaret: (NotebookPreviewPlacement.TextCaret) -> Void
    let formulaModel: SpaceFormulaEditorModel?
    let select: () -> Void
    let edit: () -> Void
    let editFormulaLine: (Int, Formula) -> Void
    let onTableCellEdit: (Int, Int, NotebookTableCell, String) -> Void
    let finish: () -> Void
    let onPlaneWorkspace: (PlaneWorkspaceModel?) -> Void
    let onDelete: () -> Void
    let onToggleTextLock: () -> Void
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
            .overlay(alignment: .topTrailing) {
                if selected && !editing && canArrange {
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Color.red.opacity(0.88), in: Circle())
                            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                    .help("删除此对象")
                    .accessibilityLabel("删除对象")
                }
            }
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
            NotebookPreviewCalculatorHost(
                objectID: block.id,
                kind: kind,
                editing: editing,
                registry: calculatorRegistry,
                onPlaneWorkspace: onPlaneWorkspace
            )
            .frame(width: frame.width, height: frame.height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else if case .media(let media) = block.object.content, let mediaStore {
            NotebookPreviewVisualMediaView(resource: media, store: mediaStore)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let table = block.table {
            NotebookCSVTableView(table: table, editing: editing && canArrange, commitCell: onTableCellEdit)
        } else if let formula = block.formula {
            if let formulaModel { NotebookPreviewInlineFormula(model: formulaModel) }
            else {
                NotebookPreviewFormulaDisplay(formula: formula)
                    .accessibilityLabel("公式块")
                    .accessibilityAction(named: Text("编辑公式"), edit)
            }
        } else if case .text(let value) = block.object.content, value.markdownSource != nil {
            if editing {
                TextEditor(text: $text)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(5)
                    .focused($textFocused)
                    .disabled(!canArrange)
                    .accessibilityLabel("Markdown 源码")
            } else {
                NotebookMarkdownPreview(source: text)
                    .accessibilityAction(named: Text("编辑 Markdown 源码"), edit)
            }
        } else if !block.textFormulas.isEmpty || formulaModel != nil {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 6) {
                        let formulas = block.textFormulas
                        ForEach(0..<(2 * formulas.count + 1), id: \.self) { row in
                            let line = row / 2
                            if row.isMultiple(of: 2) {
                                let segment = textSegmentBinding(line)
                                if let formulaModel, let caret = formulaCaret, caret.segment == line,
                                   caret.text == segment.wrappedValue {
                                    let split = caret.text.index(caret.text.startIndex, offsetBy: caret.offset)
                                    Text(String(caret.text[..<split])).font(.body).padding(.horizontal, 5)
                                    NotebookPreviewInlineFormula(model: formulaModel).id("activeFormula")
                                    Text(String(caret.text[split...])).font(.body).padding(.horizontal, 5)
                                } else if editing {
                                    textEditor(segment, segment: line)
                                        .font(.body)
                                        .scrollContentBackground(.hidden)
                                        .frame(minHeight: max(38, min(138, CGFloat(segment.wrappedValue.components(separatedBy: "\n").count + 1) * 20)))
                                        .disabled(formulaModel != nil || !canArrange)
                                        .accessibilityLabel("文本框正文 \(line + 1)")
                                } else if !segment.wrappedValue.isEmpty {
                                    Text(segment.wrappedValue).font(.body).padding(.horizontal, 5)
                                }
                            } else if let formulaModel, formulaLine == line {
                                NotebookPreviewInlineFormula(model: formulaModel).id("activeFormula")
                            } else if editing && formulaModel == nil {
                                Button { editFormulaLine(line, formulas[line]) } label: {
                                    NotebookPreviewFormulaDisplay(formula: formulas[line], maxScale: 1)
                                        .frame(height: 62).allowsHitTesting(false)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("编辑正文公式")
                            } else {
                                NotebookPreviewFormulaDisplay(formula: formulas[line], maxScale: 1)
                                    .frame(height: 62)
                            }
                        }
                        if let formulaModel, formulaLine == nil, formulaCaret == nil {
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
            textEditor($text, segment: 0)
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

    @ViewBuilder private func textEditor(_ value: Binding<String>, segment: Int) -> some View {
        if #available(macOS 15.0, *) {
            NotebookCaretTextEditor(text: value, segment: segment, onCaret: onCaret)
        } else {
            TextEditor(text: value)
        }
    }

    @ViewBuilder private var arrangeMenu: some View {
        Button("编辑", action: edit).disabled(block.object.isTextEditingLocked)
        if case .text(let value) = block.object.content {
            Button(value.isEditingLocked ? "解锁文字编辑" : "锁定文字编辑",
                   systemImage: value.isEditingLocked ? "lock.open" : "lock",
                   action: onToggleTextLock)
                .disabled(!canArrange)
        }
        if let kind = block.kind {
            Button("打开\(kind.title)计算器", systemImage: "arrow.up.left.and.arrow.down.right", action: edit)
        }
        Divider()
        Button("删除", systemImage: "trash", role: .destructive, action: onDelete)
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

/// Softly feathers the outer edge of the centered floating calculator container so it blends smoothly
/// into the heavily blurred Notebook backdrop underneath.
private struct NotebookFeatheredEdgeMask: View {
    let cornerRadius: CGFloat
    let featherWidth: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.white)
            .padding(featherWidth * 0.5)
            .blur(radius: featherWidth * 0.45)
    }
}

@available(macOS 15.0, *)
private struct NotebookCaretTextEditor: View {
    @Binding var text: String
    let segment: Int
    let onCaret: (NotebookPreviewPlacement.TextCaret) -> Void
    @State private var selection: TextSelection?

    var body: some View {
        TextEditor(text: $text, selection: $selection)
            .onChange(of: selection) { _, _ in publishCaret() }
            .onChange(of: text) { _, _ in publishCaret() }
    }

    private func publishCaret() {
        guard let selection, case .selection(let range) = selection.indices,
              let index = range.upperBound.samePosition(in: text),
              index <= text.endIndex else { return }
        onCaret(.init(segment: segment, offset: text.distance(from: text.startIndex, to: index), text: text))
    }
}
