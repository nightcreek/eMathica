import Foundation
import DocumentModel
import DocumentRuntime
import Formula
import FormulaUI
import Notebook
import SpaceFeatureApple
import SwiftUI
import UniformTypeIdentifiers

/// Notebook document host. The page is the one shared space for text and calculators.
struct NotebookPreviewView: View {
    @Environment(\.audioNotebookBackend) private var backend
    @State private var editor: NotebookWorkspaceEditingSession?
    @State private var committed: NotebookWorkspaceEditingState?
    @State private var selected: NotebookPageID?
    @State private var drafts: [UUID: String] = [:]
    @State private var canvasOrigin: CGPoint = .zero
    @State private var busy = false
    @State private var error: String?
    @State private var formulaRequest: FormulaRequest?
    @State private var activeTextBox: UUID?
    @State private var importingText = false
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
    private var dirty: Bool { !drafts.isEmpty || formulaRequest != nil }

    private var objects: [NotebookPreviewCanvasBlock] {
        guard let workspace = committed?.snapshot.content, let page else { return [] }
        return page.canvas.objects.compactMap { object in
            switch object.content {
            case .text, .formula: return NotebookPreviewCanvasBlock(object: object, kind: nil)
            case .embeddedCalculator(let id):
                guard let instance = workspace.moduleInstance(id: id),
                      let kind = NotebookPreviewCalculator(id: instance.moduleType) else { return nil }
                return NotebookPreviewCanvasBlock(object: object, kind: kind)
            default: return nil
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { selected }, set: { if !busy && !dirty { select($0) } })) {
                Section("页面") {
                    ForEach(pages, id: \.id) { page in
                        Label(page.title, systemImage: "doc.text").tag(page.id)
                    }
                }
            }
            .listStyle(.sidebar)
            .disabled(busy || dirty)
            .navigationSplitViewColumnWidth(min: 160, ideal: 195, max: 280)
        } detail: {
            Group {
                if let page {
                    NotebookPreviewCanvas(blocks: objects, canArrange: !busy && formulaRequest == nil, visibleOrigin: $canvasOrigin,
                                          activeTextBox: $activeTextBox, formulaBox: formulaRequest?.objectID,
                                          formulaLine: formulaRequest?.line, formulaModel: formulaRequest?.model,
                                          textBinding: binding(for:), onPlace: place,
                                          onEditFormula: { id, line, formula in beginFormula(id: id, line: line, original: formula) },
                                          onNewFormula: { id in beginFormula(id: id, line: nil, original: nil) },
                                          onPlaceNew: { kind in run { try await insert(kind) } },
                                          onImportText: { if !dirty { importingText = true } },
                                          onCopyFormula: { formula in run { try await insertFormula(formula) } },
                                          onFormulaUnavailable: { error = "请先确认一条可复制的平面公式。" })
                        .id(page.id)
                } else if busy {
                    ProgressView("正在打开 Notebook…")
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .navigationTitle(page?.title ?? "Notebook")
            .overlay(alignment: .bottom) {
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
            .animation(.easeOut(duration: 0.18), value: formulaRequest?.id)
            .onExitCommand { if formulaRequest != nil { cancelFormula() } }
            .overlay(alignment: .bottomLeading) {
                if let error {
                    VStack(alignment: .leading) {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Button("关闭提示") { self.error = nil }
                        if editor == nil { Button("重试") { run { try await open() } } }
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(14)
                    .padding(.bottom, formulaRequest == nil ? 0 : 330)
                }
            }
        }
        .toolbar {
            Button("新建页", systemImage: "plus") { run { try await addPage() } }
                .disabled(editor == nil || busy || dirty)
            Button("撤销", systemImage: "arrow.uturn.backward") { run { try await history(undo: true) } }
                .disabled(busy || dirty || committed?.canUndo != true)
            Button("重做", systemImage: "arrow.uturn.forward") { run { try await history(undo: false) } }
                .disabled(busy || dirty || committed?.canRedo != true)
            Button("丢弃文字草稿", systemImage: "arrow.counterclockwise") { drafts.removeAll() }
                .disabled(drafts.isEmpty || busy || formulaRequest != nil)
            Button("保存文字", systemImage: "checkmark") { run { try await saveText() } }
                .keyboardShortcut("s")
                .disabled(drafts.isEmpty || busy || formulaRequest != nil)
            Button("重读", systemImage: "arrow.clockwise") { run { try await reload() } }
                .disabled(editor == nil || busy || dirty)
        }
        .background {
            Button("数学键盘") {
                if let id = activeTextBox { beginFormula(id: id, line: nil, original: nil) }
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(activeTextBox == nil || formulaRequest != nil || busy)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .fileImporter(isPresented: $importingText, allowedContentTypes: [.plainText, Self.markdownType]) { result in
            run { try await insertImportedText(at: result.get()) }
        }
        .task {
            if editor == nil && !busy { run { try await open() } }
        }
    }

    private func binding(for id: UUID) -> Binding<String> {
        Binding {
            if let draft = drafts[id] { return draft }
            guard let object = page?.canvas.object(id: id) else { return "" }
            return NotebookPreviewPlacement.text(in: object) ?? ""
        } set: { value in
            guard let object = page?.canvas.object(id: id),
                  let prior = NotebookPreviewPlacement.text(in: object) else { return }
            if value == prior { drafts.removeValue(forKey: id) }
            else { drafts[id] = value }
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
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
            let text = try NotebookPreviewPlacement.textBox(
                "", frame: CGRect(x: 24, y: 24, width: 440, height: 170)
            )
            let empty = try NotebookWorkspace(title: "Notebook", pages: [first.insertingCanvasObject(text)])
            session = try await composition.createNotebookEditingSession(empty, at: url)
        }
        editor = session
        apply(await session.state())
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
        let content = try NotebookPreviewPlacement.editingText(edits, on: page.id, in: committed.snapshot.content)
        apply(try await editor.commit(content, basedOn: committed.basis))
        for (key, saved) in edits where drafts[key] == saved { drafts.removeValue(forKey: key) }
    }

    private func addPage() async throws {
        guard let editor, let committed else { return }
        let page = try NotebookPage(title: "新页面 \(pages.count + 1)")
        apply(try await editor.commit(committed.snapshot.content.addingPage(page), basedOn: committed.basis),
              selecting: page.id)
    }

    private func insertImportedText(at url: URL) async throws {
        guard !dirty, let editor, let committed, let page else { return }
        let content = try NotebookTextFileImport.read(at: url)
        var frame = NotebookPreviewPlacement.initialFrame(index: page.canvas.objects.count, near: canvasOrigin)
        frame.size = CGSize(width: 440, height: 220)
        let object = try NotebookPreviewPlacement.textBox(content, frame: frame, zIndex: page.canvas.objects.count)
        let candidate = try committed.snapshot.content.replacingPage(page.insertingCanvasObject(object))
        apply(try await editor.commit(candidate, basedOn: committed.basis))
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
              let object = page.canvas.object(id: id) else { return }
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
            guard case .text(let old) = object.content else { throw NotebookCanvasError.invalidTextContent }
            var formulas = old.paragraphs.compactMap(\.formula)
            if let line = request.line {
                guard formulas.indices.contains(line), formulas[line].basis == request.original.basis else {
                    throw NotebookCanvasError.staleFormulaBasis
                }
                formulas[line] = formula
            } else {
                formulas.append(try Formula(content: formula.content))
            }
            let value = drafts[object.id] ?? NotebookPreviewPlacement.text(in: object) ?? ""
            let changed = try object.replacingText(NotebookPreviewPlacement.textContent(value, formulas: formulas))
            let content = try committed.snapshot.content.replacingPage(page.replacingCanvasObject(changed))
            apply(try await editor.commit(content, basedOn: request.basis))
            drafts.removeValue(forKey: object.id)
        }
        formulaRequest = nil
    }

    private func insertFormula(_ formula: Formula) async throws {
        guard let page, let committed, let editor else { return }
        var frame = NotebookPreviewPlacement.initialFrame(index: page.canvas.objects.count, near: canvasOrigin)
        frame.size = CGSize(width: 340, height: 150)
        let copy = try Formula(content: formula.content)
        let object = NotebookCanvasObject(transform: try NotebookPreviewPlacement.transform(for: frame),
                zIndex: page.canvas.objects.count, content: .text(NotebookPreviewPlacement.textContent("", formulas: [copy])))
        let content = try committed.snapshot.content.replacingPage(page.insertingCanvasObject(object))
        apply(try await editor.commit(content, basedOn: committed.basis))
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
