import Foundation
import DocumentModel
import DocumentRuntime
import Formula
import FormulaUI
import Notebook
import ProductUI
import ProductUIApple
import SpaceFeatureApple
import SwiftUI
import UniformTypeIdentifiers

/// Notebook document host. The page is the one shared space for text and calculators.
struct NotebookPreviewView: View {
    @Environment(\.audioNotebookBackend) private var backend
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editor: NotebookWorkspaceEditingSession?
    @State private var committed: NotebookWorkspaceEditingState?
    @State private var selected: NotebookPageID?
    @State private var drafts: [UUID: [Int: String]] = [:]
    @State private var canvasOrigin: CGPoint = .zero
    @State private var showsPages = false
    @State private var busy = false
    @State private var error: String?
    @State private var formulaRequest: FormulaRequest?
    @State private var activeTextBox: UUID?
    @State private var inkTool: NotebookCanvasInkTool?
    @State private var textCaret: (UUID, NotebookPreviewPlacement.TextCaret)?
    @State private var importingText = false
    private enum ImportKind { case text, visual, brush }
    @State private var importKind: ImportKind = .text
    @State private var brushPreset: NotebookBrushPreset = .pen
    @State private var savedBrushes: [NotebookBrushLibrary.Entry] = []
    @State private var selectedBrushID: UUID?
    @State private var brushPendingRemoval: NotebookBrushLibrary.Entry?
    @State private var confirmsBrushRemoval = false
    @State private var showsBrushPanel = false
    @State private var brushWidth: Double?
    @State private var brushOpacity: Double?
    @State private var brushColor: NotebookCanvasColor?
    @State private var mediaStore: NotebookMediaFileStore?
    @State private var spaceResources: NotebookSpaceResourceStore?
    @State private var isEditingSpace = false
    private static let markdownType = UTType(filenameExtension: "md") ?? .plainText

    private struct FormulaRequest: Identifiable {
        let id = UUID()
        let page: NotebookPageID
        let objectID: UUID
        let line: Int?
        let caret: NotebookPreviewPlacement.TextCaret?
        let standalone: Bool
        let original: Formula
        let model: SpaceFormulaEditorModel
        let basis: DocumentCallbackBasis
    }

    private var pages: [NotebookPage] { committed?.snapshot.content.pages ?? [] }
    private var page: NotebookPage? { pages.first { $0.id == selected } }
    private var dirty: Bool { !drafts.isEmpty || formulaRequest != nil || isEditingSpace }

    private var objects: [NotebookPreviewCanvasBlock] {
        guard let workspace = committed?.snapshot.content, let page else { return [] }
        return page.canvas.objects.compactMap { object in
            switch object.content {
            case .text, .formula, .table:
                return NotebookPreviewCanvasBlock(object: object, kind: nil)
            case .media(let media) where media.access == .embedded && (media.kind == .image || media.kind == .pdf):
                return NotebookPreviewCanvasBlock(object: object, kind: nil)
            case .embeddedCalculator(let id):
                guard let instance = workspace.moduleInstance(id: id),
                      let kind = NotebookPreviewCalculator(id: instance.moduleType) else { return nil }
                return NotebookPreviewCanvasBlock(object: object, kind: kind)
            default: return nil
            }
        }
    }

    private var workspaceBackgroundColor: Color {
        if colorScheme == .dark {
            Color(red: 0.067, green: 0.082, blue: 0.110)
        } else {
            Color(red: 0.965, green: 0.972, blue: 0.982)
        }
    }

    var body: some View {
        let keyboardAnimation: Animation? = reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.88)

        CalculatorWorkspaceShell(
            showsObjects: showsPages,
            showsInspector: false,
            objectsWidth: 248,
            objectsAccessibilityLabel: "页面列表",
            objectsAccessibilityIdentifier: "notebook-pages-panel"
        ) {
            Group {
                if let page {
                    NotebookPreviewCanvas(
                        blocks: objects,
                        canArrange: !busy && formulaRequest == nil,
                        visibleOrigin: $canvasOrigin,
                        activeTextBox: $activeTextBox,
                        inkTool: inkTool,
                        canvasObjects: page.canvas.objects,
                        brushStyle: currentBrushStyle,
                        onStroke: { points in run { try await writeInk(points) } },
                        onErase: { points in run { try await eraseInk(points) } },
                        onMoveSelection: { ids, delta in run { try await moveSelection(ids, by: delta) } },
                        formulaBox: formulaRequest?.objectID,
                        formulaLine: formulaRequest?.line,
                        formulaCaret: formulaRequest?.caret,
                        onCaret: { id, caret in if activeTextBox == id { textCaret = (id, caret) } },
                        formulaModel: formulaRequest?.model,
                        textBinding: binding(for:segment:),
                        onPlace: place,
                        onEditFormula: { id, line, formula in beginFormula(id: id, line: line, original: formula) },
                        onPlaceNew: { kind in run { try await insert(kind) } },
                        onImportText: { if !dirty { openImporter(.text) } },
                        onImportVisualFile: { if !dirty { openImporter(.visual) } },
                        onTableCellEdit: { id, row, column, expected, value in
                            run { try await editTableCell(id: id, row: row, column: column, expected: expected, value: value) }
                        },
                        mediaStore: mediaStore,
                        isEditingSpace: $isEditingSpace,
                        openSpace: openSpace,
                        saveSpace: saveSpace,
                        onSpaceError: { error = $0 },
                        onDeleteObject: { objectID in run { try await deleteObject(id: objectID) } },
                        onToggleTextLock: { id, locked in
                            run { try await changeTextLock(id: id, locked: locked) }
                        }
                    )
                    .id(page.id)
                    .padding(.top, 64)
                } else if busy {
                    ProgressView("正在打开 Notebook…")
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(workspaceBackgroundColor)
            .overlay(alignment: .bottomLeading) {
                if let error {
                    HStack(spacing: 10) {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.orange)
                        if editor == nil {
                            Button("重试") { run { try await open() } }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        Button {
                            self.error = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("关闭提示")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .padding(16)
                    .padding(.bottom, formulaRequest == nil ? 0 : 330)
                }
            }
        } toolbar: {
            WorkspaceTopToolbar(configuration: notebookToolbarConfiguration) { itemID in
                if itemID == "notebook-ink-pen" { brushPanel }
            }
        } objectsContent: {
            pagesPanelContent
        } inspectorContent: {
            EmptyView()
        } bottomBar: {
            ZStack(alignment: .bottom) {
                if let request = formulaRequest {
                    NotebookPreviewBottomMathKeyboard(
                        onIntent: request.model.receiveKeyboardIntent,
                        save: { run { try await saveFormula(request) } },
                        cancel: cancelFormula
                    )
                    .disabled(busy)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(keyboardAnimation, value: formulaRequest?.id)
        }
        .navigationTitle(page?.title ?? "Notebook")
        .onExitCommand { if formulaRequest != nil { cancelFormula() } else { inkTool = nil } }
        .onChange(of: activeTextBox) { _, id in if textCaret?.0 != id { textCaret = nil } }
        .background {
            Group {
                Button("保存文字") {
                    run { try await saveText() }
                }
                .keyboardShortcut("s")
                .disabled(drafts.isEmpty || busy || formulaRequest != nil)

                Button("数学键盘") {
                    insertFormulaIntoSelectedText()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!canInsertTextFormula)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        .alert("移除笔刷？", isPresented: $confirmsBrushRemoval, presenting: brushPendingRemoval) { entry in
            Button("移除", role: .destructive) { run { try await removeBrush(id: entry.id) } }
            Button("取消", role: .cancel) {}
        } message: { entry in
            Text("从本机笔刷库移除「\(entry.name)」。已经画好的笔迹不受影响。")
        }
        .fileImporter(isPresented: $importingText, allowedContentTypes: importTypes) { result in
            let kind = importKind
            run {
                let url = try result.get()
                switch kind {
                case .text: try await insertImportedText(at: url)
                case .visual: try await insertImportedVisualFile(at: url)
                case .brush: try await importBrush(at: url)
                }
            }
        }
        .task {
            if editor == nil && !busy { run { try await open() } }
        }
    }

    private var pagesPanelContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("页面")
                    .font(.headline)
                Spacer()
                Button {
                    run { try await addPage() }
                } label: {
                    Image(systemName: "plus")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .disabled(editor == nil || busy || dirty)
                .help("新建页面")
                .accessibilityLabel("新建页面")
            }

            if !drafts.isEmpty {
                HStack(spacing: 6) {
                    Text("文字草稿未保存")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("保存") {
                        run { try await saveText() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                    .disabled(busy || formulaRequest != nil)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(pages, id: \.id) { item in
                        let isSelected = item.id == selected
                        Button {
                            if !busy && !dirty { select(item.id) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                Text(item.title)
                                    .font(.body.weight(isSelected ? .medium : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(isSelected ? Color.accentColor : .primary)
                        .disabled(busy || dirty)
                    }
                }
            }
            .frame(maxHeight: 340)
        }
    }

    private var notebookToolbarConfiguration: WorkspaceToolbarConfiguration {
        let calculatorItems = NotebookPreviewCalculator.allCases.map { kind in
            WorkspaceToolbarMenuItem(
                id: "notebook-insert-\(kind.moduleType)",
                systemImage: kind.icon,
                label: "\(kind.title)计算器",
                isEnabled: page != nil && !busy && formulaRequest == nil,
                action: { run { try await insert(kind) } }
            )
        }

        return WorkspaceToolbarConfiguration(
            leading: [
                .panelToggle(
                    id: "notebook-pages-toggle",
                    systemImage: "sidebar.left",
                    label: "页面",
                    isActive: showsPages,
                    action: { showsPages.toggle() }
                ),
                .menu(WorkspaceToolbarMenu(
                    id: "notebook-file-menu",
                    systemImage: "folder",
                    label: "页面与文档",
                    style: .circle,
                    items: [
                        WorkspaceToolbarMenuItem(
                            id: "notebook-new-page",
                            systemImage: "doc.badge.plus",
                            label: "新建页面",
                            isEnabled: editor != nil && !busy && !dirty,
                            action: { run { try await addPage() } }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "notebook-save-text",
                            systemImage: "checkmark.circle",
                            label: "保存文字",
                            isEnabled: !drafts.isEmpty && !busy && formulaRequest == nil,
                            action: { run { try await saveText() } }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "notebook-discard-drafts",
                            systemImage: "arrow.counterclockwise",
                            label: "丢弃文字草稿",
                            isEnabled: !drafts.isEmpty && !busy && formulaRequest == nil,
                            action: { drafts.removeAll() }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "notebook-import-text",
                            systemImage: "square.and.arrow.down",
                            label: "导入文本、表格或公式…",
                            isEnabled: page != nil && !busy && !dirty,
                            action: { openImporter(.text) }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "notebook-reload",
                            systemImage: "arrow.clockwise",
                            label: "从磁盘重读",
                            isEnabled: editor != nil && !busy && !dirty,
                            action: { run { try await reload() } }
                        ),
                    ]
                )),
            ],
            center: [
                .menu(WorkspaceToolbarMenu(
                    id: "notebook-text-tools",
                    systemImage: "textformat",
                    label: "文本工具",
                    style: .circle,
                    items: [
                        WorkspaceToolbarMenuItem(
                            id: "notebook-insert-text",
                            systemImage: "textformat",
                            label: "新建文本框",
                            isEnabled: page != nil && !busy && formulaRequest == nil,
                            action: { run { try await insert(nil) } }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "notebook-insert-formula",
                            systemImage: "function",
                            label: "插入公式",
                            isEnabled: canInsertTextFormula,
                            action: insertFormulaIntoSelectedText
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "notebook-insert-markdown",
                            systemImage: "doc.text",
                            label: "导入文本、表格或公式…",
                            isEnabled: page != nil && !busy && !dirty,
                            action: { openImporter(.text) }
                        ),
                    ]
                )),
                .button(.init(id: "notebook-image-tools", systemImage: "photo", label: "图片工具",
                    isEnabled: page != nil && mediaStore != nil && !busy && !dirty,
                    action: { openImporter(.visual) })),
                .menu(WorkspaceToolbarMenu(
                    id: "notebook-calculator-tools",
                    systemImage: "square.grid.2x2",
                    label: "交互图标工具",
                    style: .circle,
                    items: calculatorItems
                )),
                .button(.init(id: "notebook-ink-pen", systemImage: "pencil.tip", label: "手写笔工具",
                    isActive: showsBrushPanel, isEnabled: page != nil && !busy && !dirty,
                    panelAlignment: .trailing, action: { showsBrushPanel.toggle() })),
                inkButton(.eraser, icon: "eraser", title: "橡皮工具"),
                inkButton(.lasso, icon: "lasso", title: "圈选工具"),
            ],
            trailing: [
                .undoButton(
                    id: "notebook-undo",
                    isEnabled: !busy && !dirty && committed?.canUndo == true,
                    action: { run { try await history(undo: true) } }
                ),
                .redoButton(
                    id: "notebook-redo",
                    isEnabled: !busy && !dirty && committed?.canRedo == true,
                    action: { run { try await history(undo: false) } }
                ),
            ],
            leadingAccessibilityLabel: "页面与文档操作",
            centerAccessibilityLabel: "Notebook 工具",
            trailingAccessibilityLabel: "撤销与重做"
        )
    }

    private var importTypes: [UTType] {
        switch importKind {
        case .visual: NotebookVisualFileImport.pickerTypes
        case .brush: [UTType(filenameExtension: "gbr") ?? .data, UTType(filenameExtension: "vbr") ?? .data, .png]
        case .text:
            [.plainText, Self.markdownType, .commaSeparatedText, .tabSeparatedText]
                + NotebookMathMLFileImport.pickerTypes + NotebookODTFileImport.pickerTypes
                + NotebookLaTeXFileImport.pickerTypes + NotebookODPFileImport.pickerTypes
        }
    }

    private func openImporter(_ kind: ImportKind) {
        importKind = kind
        importingText = true
    }

    private var baseBrushStyle: NotebookCanvasStrokeStyle? {
        if let entry = savedBrushes.first(where: { $0.id == selectedBrushID }) { return entry.style }
        return try? brushPreset.style()
    }

    private var currentBrushStyle: NotebookCanvasStrokeStyle? {
        guard let base = baseBrushStyle else { return nil }
        return try? NotebookBrushAdjustment.style(base, width: brushWidth, opacity: brushOpacity, color: brushColor)
    }

    private var brushPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("笔刷").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(NotebookBrushPreset.allCases, id: \.self) { preset in
                        brushChoice(preset.title, icon: preset.icon, selected: selectedBrushID == nil && brushPreset == preset) {
                            brushPreset = preset
                            selectBrush(id: nil)
                        }
                    }
                    ForEach(savedBrushes) { entry in
                        brushChoice(entry.name, icon: "seal", selected: selectedBrushID == entry.id) {
                            selectBrush(id: entry.id)
                        }
                    }
                }
            }
            .frame(height: min(CGFloat(savedBrushes.count + 3) * 24, 126))
            Divider()
            let width = Binding(get: { brushWidth ?? baseBrushStyle?.width ?? 3 }, set: { brushWidth = $0 })
            let opacity = Binding(get: { brushOpacity ?? baseBrushStyle?.opacity ?? 1 }, set: { brushOpacity = $0 })
            brushControl("粗细", value: width, range: NotebookBrushAdjustment.widthRange, step: 0.5,
                         display: "\(width.wrappedValue.formatted(.number.precision(.fractionLength(0...1)))) 点")
            brushControl("不透明度", value: opacity, range: NotebookBrushAdjustment.opacityRange, step: 0.05,
                         display: opacity.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
            brushColors
            Divider()
            Button("导入笔刷（GBR、VBR 或 PNG）…", systemImage: "square.and.arrow.down") {
                showsBrushPanel = false
                openImporter(.brush)
            }
            if let selected = savedBrushes.first(where: { $0.id == selectedBrushID }) {
                Button("移除选中的笔刷…", systemImage: "trash", role: .destructive) {
                    brushPendingRemoval = selected
                    confirmsBrushRemoval = true
                }
                .disabled(busy)
            }
            if inkTool == .pen {
                Button("退出手写", systemImage: "xmark") { inkTool = nil; showsBrushPanel = false }
            } else {
                Button("开始手写", systemImage: "pencil.tip") { inkTool = .pen; showsBrushPanel = false }
            }
        }
        .buttonStyle(.borderless)
        .padding(12)
        .frame(width: 252)
    }

    private var brushColors: some View {
        let palette: [(String, Double, Double, Double)] = [
            ("黑色", 0.12, 0.12, 0.15), ("蓝色", 0.08, 0.35, 0.9),
            ("绿色", 0.03, 0.53, 0.32), ("红色", 0.87, 0.15, 0.22),
            ("黄色", 0.99, 0.75, 0.13), ("白色", 1, 1, 1),
        ]
        return HStack(spacing: 8) {
            ForEach(palette.indices, id: \.self) { index in
                let (name, red, green, blue) = palette[index]
                if let value = try? NotebookCanvasColor(red: red, green: green, blue: blue) {
                    Button { brushColor = value } label: {
                        Circle()
                            .fill(Color(red: red, green: green, blue: blue))
                            .overlay(Circle().strokeBorder(.secondary, lineWidth: 1))
                            .overlay(Circle().strokeBorder(brushColor == value ? Color.accentColor : .clear, lineWidth: 2).padding(-3))
                            .frame(width: 16, height: 16)
                            .frame(width: 22, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(brushColor == value ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
            Button("默认颜色") { brushColor = nil }
                .font(.caption)
                .disabled(brushColor == nil)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("笔刷颜色")
    }

    private func brushChoice(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 18)
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func brushControl(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                              display: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(label); Spacer(); Text(display).monospacedDigit().foregroundStyle(.secondary) }
                .font(.caption)
            Slider(value: value, in: range, step: step) { Text(label) }.labelsHidden()
        }
    }

    private func selectBrush(id: UUID?) {
        selectedBrushID = id
        brushWidth = nil
        brushOpacity = nil
        brushColor = nil
        inkTool = .pen
    }

    private func removeBrush(id: UUID) async throws {
        savedBrushes = try await NotebookBrushLibrary.standard.remove(id: id)
        if selectedBrushID == id {
            selectedBrushID = nil
            brushPreset = .pen
            brushWidth = nil
            brushOpacity = nil
            brushColor = nil
        }
    }

    private func importBrush(at url: URL) async throws {
        let saved = try await NotebookBrushLibrary.standard.importFile(at: url)
        savedBrushes = saved.entries
        selectBrush(id: saved.entry.id)
    }

    private func inkButton(_ tool: NotebookCanvasInkTool, icon: String, title: String) -> WorkspaceToolbarEntry {
        .button(.init(id: "notebook-ink-\(tool)", systemImage: icon, label: title, isActive: inkTool == tool,
                      isEnabled: page != nil && !busy && !dirty) {
            inkTool = inkTool == tool ? nil : tool
        })
    }

    private func writeInk(_ points: [CGPoint]) async throws {
        guard !dirty, let editor, let committed, let page else { return }
        let last = page.canvas.objects.map(\.zIndex).max() ?? -1
        let object = try NotebookCanvasInk.newObject(points: points, zIndex: last < Int.max ? last + 1 : last,
                                                     style: currentBrushStyle)
        let workspace = try committed.snapshot.content.replacingPage(page.insertingCanvasObject(object))
        apply(try await editor.commit(workspace, basedOn: committed.basis))
    }

    private func moveSelection(_ ids: Set<UUID>, by delta: CGSize) async throws {
        guard !dirty, let editor, let committed, let page,
              let changed = try NotebookCanvasInk.moving(ids: ids, by: delta, on: page) else { return }
        let workspace = try committed.snapshot.content.replacingPage(changed)
        apply(try await editor.commit(workspace, basedOn: committed.basis))
    }

    private func eraseInk(_ points: [CGPoint]) async throws {
        guard !dirty, let editor, let committed, let page,
              let changed = try NotebookCanvasInk.erasing(path: points, from: page) else { return }
        let workspace = try committed.snapshot.content.replacingPage(changed)
        apply(try await editor.commit(workspace, basedOn: committed.basis))
    }

    private func binding(for id: UUID, segment: Int) -> Binding<String> {
        Binding {
            if let draft = drafts[id]?[segment] { return draft }
            guard let object = page?.canvas.object(id: id) else { return "" }
            return NotebookPreviewPlacement.textSegment(segment, in: object) ?? ""
        } set: { value in
            guard let object = page?.canvas.object(id: id), !object.isTextEditingLocked,
                  let prior = NotebookPreviewPlacement.textSegment(segment, in: object) else { return }
            var segments = drafts[id] ?? [:]
            segments[segment] = value == prior ? nil : value
            drafts[id] = segments.isEmpty ? nil : segments
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy, !isEditingSpace else { return }
        busy = true
        error = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await work() }
            catch { self.error = error.localizedDescription }
        }
    }

    private func open() async throws {
        guard case .ready(let composition) = backend else {
            if case .unavailable(let reason) = backend { error = reason }
            return
        }
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        let directory = support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "eMathica", isDirectory: true)
            .appendingPathComponent("Notebook", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Notebook.emathica")
        let session: NotebookWorkspaceEditingSession
        do {
            session = try await composition.openNotebookEditingSession(at: url)
        } catch NotebookWorkspaceFileStoreError.sourceNotFound {
            let first = try NotebookPage(title: "第 1 页")
            let empty = try NotebookWorkspace(title: "Notebook", pages: [first])
            session = try await composition.createNotebookEditingSession(empty, at: url)
        }
        mediaStore = NotebookMediaFileStore(rootURL: directory.appendingPathComponent("Media", isDirectory: true))
        spaceResources = NotebookSpaceResourceStore(root: directory.appendingPathComponent("Space", isDirectory: true))
        editor = session
        apply(await session.state())
        do { savedBrushes = try await NotebookBrushLibrary.standard.list() }
        catch { self.error = error.localizedDescription }
    }

    private func openSpace(_ moduleID: NotebookModuleInstanceID) async throws -> NotebookSpaceEditingDraft {
        guard !busy, let committed, let spaceResources else { throw NotebookSpaceResourceError.wrongModule }
        busy = true
        defer { busy = false }
        return try await NotebookSpaceEditingDraft.open(moduleID: moduleID, state: committed, using: spaceResources)
    }

    private func saveSpace(_ draft: NotebookSpaceEditingDraft) async throws {
        guard !busy, let editor, let spaceResources else { throw NotebookSpaceResourceError.wrongModule }
        busy = true
        defer { busy = false }
        if let next = try await draft.save(to: editor, using: spaceResources) { apply(next) }
    }

    private func select(_ id: NotebookPageID?) {
        let destination = pages.contains { $0.id == id } ? id : pages.first?.id
        if selected != destination { canvasOrigin = .zero; activeTextBox = nil; textCaret = nil; inkTool = nil; showsBrushPanel = false; drafts.removeAll() }
        selected = destination
    }

    private func apply(_ next: NotebookWorkspaceEditingState, selecting id: NotebookPageID? = nil) {
        committed = next
        select(id ?? selected)
    }

    private func saveText() async throws {
        guard let editor, let committed, let page else { return }
        let edits = drafts
        let content = try NotebookPreviewPlacement.editingTextSegments(edits, on: page.id, in: committed.snapshot.content)
        apply(try await editor.commit(content, basedOn: committed.basis))
        for (key, saved) in edits where drafts[key] == saved { drafts.removeValue(forKey: key) }
    }

    private func addPage() async throws {
        guard let editor, let committed else { return }
        let page = try NotebookPage(title: "新页面 \(pages.count + 1)")
        apply(try await editor.commit(committed.snapshot.content.addingPage(page), basedOn: committed.basis),
              selecting: page.id)
    }

    private func insertImportedVisualFile(at url: URL) async throws {
        guard !dirty, let editor, let committed, let page, let mediaStore else { return }
        let index = page.canvas.objects.count
        let frame = NotebookPreviewPlacement.initialFrame(index: index, near: canvasOrigin)
        let position = try NotebookCanvasTransform(x: frame.minX, y: frame.minY, width: 360, height: 240)
        let receipt = try await NotebookVisualFileImport.insert(at: url, media: mediaStore, session: editor,
            pageID: page.id, transform: position, zIndex: index, basedOn: committed.basis)
        apply(receipt.state, selecting: page.id)
    }

    private func insertImportedText(at url: URL) async throws {
        guard !dirty, let editor, let committed, let page else { return }
        if NotebookODPFileImport.accepts(url) {
            let imported = try await NotebookODPFileImport.insert(at: url, into: editor, basedOn: committed.basis)
            apply(imported.state, selecting: imported.firstPageID)
            return
        }
        var frame = NotebookPreviewPlacement.initialFrame(index: page.canvas.objects.count, near: canvasOrigin)
        frame.size = CGSize(width: 440, height: 220)
        if NotebookLaTeXFileImport.accepts(url) {
            let imported = try await NotebookLaTeXFileImport.insert(at: url, into: editor, pageID: page.id,
                transform: NotebookPreviewPlacement.transform(for: frame), zIndex: page.canvas.objects.count,
                basedOn: committed.basis)
            apply(imported, selecting: page.id)
            return
        }
        if NotebookODTFileImport.accepts(url) {
            let imported = try await NotebookODTFileImport.insert(at: url, into: editor, pageID: page.id,
                transform: NotebookPreviewPlacement.transform(for: frame), zIndex: page.canvas.objects.count,
                basedOn: committed.basis)
            apply(imported, selecting: page.id)
            return
        }
        if NotebookMathMLFileImport.accepts(url) {
            let imported = try await NotebookMathMLFileImport.insert(at: url, into: editor, pageID: page.id,
                transform: NotebookPreviewPlacement.transform(for: frame), zIndex: page.canvas.objects.count,
                basedOn: committed.basis)
            apply(imported.state, selecting: page.id)
            return
        }
        let object: NotebookCanvasObject
        if NotebookTableFileImport.accepts(url) {
            let table = try NotebookTableFileImport.read(at: url)
            object = NotebookCanvasObject(transform: try NotebookPreviewPlacement.transform(for: frame),
                                          zIndex: page.canvas.objects.count, content: .table(table))
        } else {
            let content = try NotebookTextFileImport.read(at: url)
            if NotebookTextFileImport.isMarkdown(url) {
                object = NotebookCanvasObject(transform: try NotebookPreviewPlacement.transform(for: frame),
                    zIndex: page.canvas.objects.count, content: .text(try NotebookTextContent(markdownSource: content)))
            } else {
                object = try NotebookPreviewPlacement.textBox(content, frame: frame, zIndex: page.canvas.objects.count)
            }
        }
        let candidate = try committed.snapshot.content.replacingPage(page.insertingCanvasObject(object))
        apply(try await editor.commit(candidate, basedOn: committed.basis))
    }

    private func editTableCell(id: UUID, row: Int, column: Int, expected: NotebookTableCell,
                               value: String) async throws {
        guard !dirty, let editor, let committed, let page,
              case .table(let table)? = page.canvas.object(id: id)?.content,
              table.rows.indices.contains(row), table.rows[row].indices.contains(column),
              table.rows[row][column] == expected, expected.formula == nil else { return }
        let edited = try table.replacingCell(atRow: row, column: column, with: .init(text: value))
        let next = try page.replacingCanvasTable(objectID: id, with: edited)
        apply(try await editor.commit(committed.snapshot.content.replacingPage(next), basedOn: committed.basis))
    }

    private func insert(_ kind: NotebookPreviewCalculator?) async throws {
        guard let editor, let committed, let page else { return }
        var frame = NotebookPreviewPlacement.initialFrame(index: page.canvas.objects.count, near: canvasOrigin)
        let next: NotebookWorkspace
        if let kind {
            next = try Self.placing(kind, on: page.id, in: committed.snapshot.content, frame: frame)
        } else {
            frame.size = CGSize(width: 340, height: 150)
            let box = try NotebookPreviewPlacement.textBox("", frame: frame, zIndex: page.canvas.objects.count)
            next = try committed.snapshot.content.replacingPage(page.insertingCanvasObject(box))
        }
        apply(try await editor.commit(next, basedOn: committed.basis))
    }

    private var canInsertTextFormula: Bool {
        guard !busy, !isEditingSpace, formulaRequest == nil, inkTool == nil, let id = activeTextBox,
              let object = page?.canvas.object(id: id), !object.isTextEditingLocked,
              case .text(let content) = object.content else { return false }
        return content.markdownSource == nil
    }

    private func insertFormulaIntoSelectedText() {
        guard canInsertTextFormula, let id = activeTextBox else { return }
        beginFormula(id: id, line: nil, original: nil)
    }

    private func beginFormula(id: UUID, line: Int?, original: Formula?) {
        guard !busy, formulaRequest == nil, let page, let committed,
              let object = page.canvas.object(id: id), !object.isTextEditingLocked else { return }
        do {
            let notation = try original ?? Formula(content: [])
            let model = try SpaceFormulaEditorModel(formula: notation)
            let standalone: Bool
            if case .formula = object.content { standalone = true } else { standalone = false }
            let caret: NotebookPreviewPlacement.TextCaret?
            if line == nil, !standalone, let (target, position) = textCaret, target == id,
               binding(for: id, segment: position.segment).wrappedValue == position.text {
                caret = position
            } else { caret = nil }
            error = nil
            formulaRequest = .init(page: page.id, objectID: id, line: line, caret: caret, standalone: standalone,
                                   original: notation, model: model, basis: committed.basis)
        } catch { self.error = error.localizedDescription }
    }

    private func changeTextLock(id: UUID, locked: Bool) async throws {
        guard let editor, let page, let committed, formulaRequest == nil, !isEditingSpace else { return }
        if drafts[id] != nil {
            error = "请先保存这段文字，再锁定编辑。"
            return
        }
        let state = try await editor.setTextEditingLocked(locked, objectID: id, on: page.id, basedOn: committed.basis)
        if locked && activeTextBox == id { activeTextBox = nil }
        apply(state)
    }

    private func cancelFormula() {
        guard !busy else { return }
        formulaRequest = nil
        error = nil
    }

    private func saveFormula(_ request: FormulaRequest) async throws {
        request.model.send(.boundary(.explicitCommit))
        let formula = request.model.formula
        guard !formula.content.isEmpty else { error = "请先输入公式。"; return }
        guard let editor, let committed, let page, page.id == request.page,
              let object = page.canvas.object(id: request.objectID) else { return }
        if request.standalone {
            let original = request.original
            if original.content != formula.content {
                let start = try original.position(at: FormulaAddress(location: .sequenceGap(0)))
                let end = try original.position(at: FormulaAddress(location: .sequenceGap(original.content.count)))
                let edit = try original.apply(.replace(FormulaSelection(anchor: start, focus: end), with: formula.content))
                apply(try await editor.commitFormulaEdit(edit, objectID: object.id, on: request.page,
                                                        basedOn: request.basis).state)
            }
        } else {
            let edited = try NotebookPreviewPlacement.textApplying(drafts[object.id] ?? [:], to: object)
            var paragraphs = edited.paragraphs
            if let line = request.line {
                let formulaIndices = paragraphs.indices.filter { paragraphs[$0].formula != nil }
                guard formulaIndices.indices.contains(line),
                      paragraphs[formulaIndices[line]].formula?.basis == request.original.basis else {
                    throw NotebookCanvasError.staleFormulaBasis
                }
                paragraphs[formulaIndices[line]] = NotebookTextParagraph(formula: formula)
            } else {
                paragraphs = try NotebookPreviewPlacement.insertingFormula(Formula(content: formula.content),
                    at: request.caret, in: edited).paragraphs
            }
            let changed = try object.replacingText(NotebookTextContent(paragraphs: paragraphs))
            let content = try committed.snapshot.content.replacingPage(page.replacingCanvasObject(changed))
            apply(try await editor.commit(content, basedOn: request.basis))
            drafts.removeValue(forKey: object.id)
            textCaret = nil
        }
        formulaRequest = nil
    }

    private func deleteObject(id objectID: UUID) async throws {
        guard let editor, let committed, let page,
              let object = page.canvas.object(id: objectID) else { return }
        if formulaRequest?.objectID == objectID {
            formulaRequest = nil
        }
        if activeTextBox == objectID {
            activeTextBox = nil
        }
        drafts.removeValue(forKey: objectID)

        let next: NotebookWorkspace
        if case .embeddedCalculator(let instanceID) = object.content {
            next = try committed.snapshot.content
                .removingModuleInstance(id: instanceID, dependencyPolicy: .removeIncidentDependencies)
                .workspace
        } else {
            let updatedPage = try page.removingCanvasObject(id: objectID)
            next = try committed.snapshot.content.replacingPage(updatedPage)
        }
        apply(try await editor.commit(next, basedOn: committed.basis))
    }

    private func place(id: UUID, frame: CGRect, finished: @escaping () -> Void) {
        guard !busy, let editor, let committed, let page else { finished(); return }
        run {
            defer { finished() }
            let next = try NotebookPreviewPlacement.reposition(id: id, to: frame, on: page.id,
                                                                in: committed.snapshot.content)
            apply(try await editor.commit(next, basedOn: committed.basis))
        }
    }

    private static func placing(_ kind: NotebookPreviewCalculator, on pageID: NotebookPageID,
                                in workspace: NotebookWorkspace, frame: CGRect) throws -> NotebookWorkspace {
        let instance = try NotebookModuleInstance(moduleType: kind.moduleType, moduleVersion: "1")
        let rect = try NotebookPreviewPlacement.transform(for: frame)
        let order = workspace.page(id: pageID)?.canvas.objects.count ?? 0
        let window = NotebookCanvasObject(transform: rect, zIndex: order, content: .embeddedCalculator(instance.id))
        return try workspace.addingEmbeddedCalculator(instance, object: window, to: pageID)
    }

    private func history(undo: Bool) async throws {
        guard let editor, let committed else { return }
        let next = if undo { try await editor.undo(basedOn: committed.basis) }
                   else { try await editor.redo(basedOn: committed.basis) }
        apply(next)
    }

    private func reload() async throws {
        guard let editor, let committed else { return }
        apply(try await editor.reloadFromDisk(basedOn: committed.basis))
    }
}
