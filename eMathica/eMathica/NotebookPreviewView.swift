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
    @State private var importingText = false
    @State private var importingVisualFile = false
    @State private var mediaStore: NotebookMediaFileStore?
    @State private var spaceResources: NotebookSpaceResourceStore?
    @State private var isEditingSpace = false
    private static let markdownType = UTType(filenameExtension: "md") ?? .plainText

    private struct FormulaRequest: Identifiable {
        let id = UUID()
        let page: NotebookPageID
        let objectID: UUID
        let line: Int?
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
                        formulaBox: formulaRequest?.objectID,
                        formulaLine: formulaRequest?.line,
                        formulaModel: formulaRequest?.model,
                        textBinding: binding(for:segment:),
                        onPlace: place,
                        onEditFormula: { id, line, formula in beginFormula(id: id, line: line, original: formula) },
                        onNewFormula: { id in beginFormula(id: id, line: nil, original: nil) },
                        onPlaceNew: { kind in run { try await insert(kind) } },
                        onImportText: { if !dirty { importingVisualFile = false; importingText = true } },
                        onImportVisualFile: { if !dirty { importingVisualFile = true; importingText = true } },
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
            WorkspaceTopToolbar(configuration: notebookToolbarConfiguration)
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
        .onExitCommand { if formulaRequest != nil { cancelFormula() } }
        .background {
            Group {
                Button("保存文字") {
                    run { try await saveText() }
                }
                .keyboardShortcut("s")
                .disabled(drafts.isEmpty || busy || formulaRequest != nil)

                Button("数学键盘") {
                    if let id = activeTextBox { beginFormula(id: id, line: nil, original: nil) }
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(activeTextBox == nil || formulaRequest != nil || busy)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        .fileImporter(isPresented: $importingText,
                      allowedContentTypes: importingVisualFile ? NotebookVisualFileImport.pickerTypes : [.plainText, Self.markdownType, .commaSeparatedText, .tabSeparatedText] + NotebookMathMLFileImport.pickerTypes + NotebookODTFileImport.pickerTypes + NotebookLaTeXFileImport.pickerTypes + NotebookODPFileImport.pickerTypes) { result in
            let isVisualFile = importingVisualFile
            run {
                let url = try result.get()
                if isVisualFile { try await insertImportedVisualFile(at: url) }
                else { try await insertImportedText(at: url) }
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
                            action: { importingVisualFile = false; importingText = true }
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
                    id: "notebook-insert-tools",
                    systemImage: "plus.square.on.square",
                    label: "插入内容",
                    isActive: true,
                    style: .capsule(showsDropdownIndicator: true),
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
                            label: "插入数学公式",
                            isEnabled: activeTextBox != nil && formulaRequest == nil && !busy,
                            action: {
                                if let id = activeTextBox {
                                    beginFormula(id: id, line: nil, original: nil)
                                }
                            }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "notebook-insert-markdown",
                            systemImage: "doc.text",
                            label: "导入文本、表格或公式…",
                            isEnabled: page != nil && !busy && !dirty,
                            action: { importingVisualFile = false; importingText = true }
                        ),
                    ]
                )),
                .menu(WorkspaceToolbarMenu(
                    id: "notebook-calculator-tools",
                    systemImage: "square.grid.2x2",
                    label: "嵌入计算器",
                    style: .capsule(showsDropdownIndicator: true),
                    items: calculatorItems
                )),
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
            centerAccessibilityLabel: "插入文本、公式与嵌入式计算器",
            trailingAccessibilityLabel: "撤销与重做"
        )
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
        if selected != destination { canvasOrigin = .zero; activeTextBox = nil; drafts.removeAll() }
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

    private func beginFormula(id: UUID, line: Int?, original: Formula?) {
        guard !busy, formulaRequest == nil, let page, let committed,
              let object = page.canvas.object(id: id), !object.isTextEditingLocked else { return }
        do {
            let notation = try original ?? Formula(content: [])
            let model = try SpaceFormulaEditorModel(formula: notation)
            let standalone: Bool
            if case .formula = object.content { standalone = true } else { standalone = false }
            error = nil
            formulaRequest = .init(page: page.id, objectID: id, line: line, standalone: standalone,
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
            var paragraphs = try NotebookPreviewPlacement.textApplying(drafts[object.id] ?? [:], to: object).paragraphs
            if let line = request.line {
                let formulaIndices = paragraphs.indices.filter { paragraphs[$0].formula != nil }
                guard formulaIndices.indices.contains(line),
                      paragraphs[formulaIndices[line]].formula?.basis == request.original.basis else {
                    throw NotebookCanvasError.staleFormulaBasis
                }
                paragraphs[formulaIndices[line]] = NotebookTextParagraph(formula: formula)
            } else {
                paragraphs.append(NotebookTextParagraph(formula: try Formula(content: formula.content)))
            }
            let changed = try object.replacingText(NotebookTextContent(paragraphs: paragraphs))
            let content = try committed.snapshot.content.replacingPage(page.replacingCanvasObject(changed))
            apply(try await editor.commit(content, basedOn: request.basis))
            drafts.removeValue(forKey: object.id)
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
