import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import Testing

/// Compiles and exercises an end-to-end frontend workflow without `@testable` access.
struct NotebookPublicAPIAcceptanceTests {
    private struct PublicTestAdapter: NotebookModuleAdapter {
        let descriptor: NotebookModuleDescriptor

        init() throws {
            descriptor = try NotebookModuleDescriptor(
                typeID: NotebookModuleTypeID(rawValue: "test.public-api"),
                displayName: "Public API test module",
                currentVersion: "1",
                supportedModuleVersions: ["1"],
                currentConfigurationSchemaVersion: 1,
                supportedConfigurationSchemaVersions: [1],
                capabilities: [.create, .restore, .stateEvents]
            )
        }

        func makeInstance(
            id: NotebookModuleInstanceID,
            configuration: NotebookModuleConfiguration,
            displayConfiguration: NotebookModuleConfiguration
        ) throws -> NotebookModuleInstance {
            try NotebookModuleInstance(
                id: id,
                moduleType: descriptor.typeID,
                moduleVersion: descriptor.currentVersion,
                configuration: configuration,
                displayConfiguration: displayConfiguration
            )
        }

        func validate(_ instance: NotebookModuleInstance) -> [NotebookModuleDiagnostic] { [] }

        func load(
            _ instance: NotebookModuleInstance,
            resolvedReferences: [NotebookResolvedObjectReference],
            resolvedResources: [NotebookResolvedResourceReference]
        ) async -> NotebookModuleLoadResult { .loaded }

        func release(instanceID: NotebookModuleInstanceID) async {}

        func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent> {
            let (stream, continuation) = AsyncStream.makeStream(of: NotebookModuleStateEvent.self)
            continuation.yield(NotebookModuleStateEvent(instanceID: instanceID, state: .loaded))
            continuation.finish()
            return stream
        }

        func prepareIndependentCopy(
            _ instance: NotebookModuleInstance,
            as newID: NotebookModuleInstanceID
        ) throws -> NotebookIndependentCopyCandidate {
            throw PublicTestAdapterError.unsupported
        }
    }

    private enum PublicTestAdapterError: Error { case unsupported }

    @Test func publicAPIAuthorsObservesSavesAndReopensWorkspace() async throws {
        let adapter = try PublicTestAdapter()
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let module = try catalog.makeInstance(of: adapter.descriptor.typeID)
        let pageID = NotebookPageID()
        let objectID = UUID()
        let initialText = NotebookTextContent(paragraphs: [
            NotebookTextParagraph(runs: [NotebookTextRun(text: "Draft")])
        ])
        let textObject = NotebookCanvasObject(
            id: objectID,
            transform: try NotebookCanvasTransform(x: 10, y: 20, width: 300, height: 90),
            content: .text(initialText)
        )
        let strokeStyle = try NotebookCanvasStrokeStyle(
            color: NotebookCanvasColor(red: 0.05, green: 0.1, blue: 0.2), width: 2.5
        )
        let stroke = try NotebookStyledStroke(
            points: [
                NotebookStrokePoint(x: 0, y: 0, timestamp: 0, pressure: 0.4),
                NotebookStrokePoint(x: 10, y: 10, timestamp: 0.1, pressure: 0.6),
                NotebookStrokePoint(x: 20, y: 0, timestamp: 0.2, pressure: 0.8),
            ],
            style: strokeStyle,
            order: 0
        )
        let strokeID = stroke.id
        let handwritingObject = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 25, y: 30, width: 80, height: 40),
            content: .handwriting(try NotebookHandwritingContent(strokes: [stroke]))
        )
        let page = try NotebookPage(id: pageID, title: "Public API", canvas: NotebookCanvas(objects: [
            textObject, handwritingObject,
        ]))
        let window = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 80, y: 120, width: 480, height: 320, rotationRadians: 0.1),
            content: .embeddedCalculator(module.id)
        )
        let workspace = try NotebookWorkspace(title: "Public API Notebook", pages: [page])
            .addingEmbeddedCalculator(module, object: window, to: pageID)

        #expect(await catalog.load(module, resolvedReferences: []) == .loaded)
        var observedStates: [NotebookModuleRuntimeState] = []
        for await event in catalog.observe(instanceID: module.id, moduleType: module.moduleType) {
            observedStates.append(event.state)
        }
        #expect(observedStates == [.loaded])

        let run = try NotebookTextRun(text: "Published", style: NotebookTextStyle(
            pointSize: 18,
            color: NotebookCanvasColor(red: 0.1, green: 0.2, blue: 0.3),
            bold: true
        ))
        let updatedText = try initialText.paragraphs[0].replacingRun(at: 0, with: run)
        let updatedObject = try textObject.replacingText(NotebookTextContent(paragraphs: [updatedText]))
        let placedPage = try #require(workspace.page(id: pageID))
        let updatedPage = try placedPage.replacingCanvasObject(updatedObject)
        let erasedPage = try updatedPage.erasingStroke(
            objectID: handwritingObject.id, strokeID: strokeID, from: 1..<2
        )
        guard case .handwriting(let erasedInk) = try #require(erasedPage.canvas.object(id: handwritingObject.id)).content else {
            Issue.record("Expected partial erasure to retain handwriting")
            return
        }
        #expect(erasedInk.strokes.map(\.points.count) == [1, 1])
        #expect(erasedInk.strokes.first?.id == strokeID)
        #expect(erasedInk.strokes.last?.id != strokeID)
        let candidate = try workspace.replacingPage(erasedPage)
        var history = DocumentHistory(content: workspace)
        let initialSnapshot = history.current

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotebookPublicAPI-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("workspace.json")
        let store = NotebookWorkspaceFileStore()
        _ = try await store.save(initialSnapshot, at: url, condition: .createOnly)

        let committed = try history.commit(candidate, basedOn: initialSnapshot.revision)
        _ = try await store.save(committed, at: url, condition: .replaceExact(expectedSnapshot: initialSnapshot))
        let reopened = try await store.load(at: url)

        #expect(reopened.documentID == initialSnapshot.documentID)
        #expect(reopened.revision == committed.revision)
        #expect(reopened.content.pages[0].canvas.object(id: objectID)?.content == .text(
            NotebookTextContent(paragraphs: [updatedText])
        ))
        #expect(reopened.content.pages[0].canvas.object(id: window.id)?.transform == window.transform)
        let reopenedInkObject = try #require(reopened.content.pages[0].canvas.object(id: handwritingObject.id))
        guard case .handwriting(let reopenedInk) = reopenedInkObject.content else {
            Issue.record("Expected the saved canvas object to retain handwriting content")
            return
        }
        #expect(reopenedInk.strokes.count == 2)
        let leadingFragment = try #require(reopenedInk.strokes.first)
        let trailingFragment = try #require(reopenedInk.strokes.last)
        #expect(leadingFragment.id == strokeID)
        #expect(trailingFragment.id != strokeID)
        #expect(leadingFragment.points.map(\.timestamp) == [0])
        #expect(trailingFragment.points.map(\.timestamp) == [0.2])
        #expect(leadingFragment.points.first?.pressure == 0.4)
        #expect(trailingFragment.points.first?.pressure == 0.8)
        #expect(leadingFragment.style == strokeStyle)
        #expect(trailingFragment.style == strokeStyle)
        #expect(reopened.content.moduleInstance(id: module.id) == module)

        let restoredModule = try #require(reopened.content.moduleInstance(id: module.id))
        #expect(await catalog.load(restoredModule, resolvedReferences: []) == .loaded)
    }
}
