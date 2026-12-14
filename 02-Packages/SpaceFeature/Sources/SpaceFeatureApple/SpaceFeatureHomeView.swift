#if canImport(SwiftUI) && canImport(AppKit)
import DocumentModel
import Foundation
import Formula
import SpaceFeature
import SwiftUI

public enum SpaceEmbeddedCaptureError: Error, Equatable, Sendable {
    case plotInProgress
}

/// Calculator-owned content transported by a containing document.
public struct SpaceEmbeddedWorkspaceSnapshot: Sendable {
    public let document: DocumentSnapshot<[DocumentPartitionPayload]>
    public let mode: SpaceWorkspaceMode

    public init(document: DocumentSnapshot<[DocumentPartitionPayload]>, mode: SpaceWorkspaceMode) {
        self.document = document
        self.mode = mode
    }
}

/// The current Space document and selected mode, owned independently of any mounted view.
@MainActor
@Observable
public final class SpaceWorkspaceSession {
    let pointStore = SpaceSpatialPointStore()
    public var mode: SpaceWorkspaceMode = .explicitSurface
    private var keyboardTuple: (mode: SpaceWorkspaceMode, formula: Formula)?

    public init() {}

    public init(embeddedSnapshot: SpaceEmbeddedWorkspaceSnapshot) throws {
        try pointStore.installEmbeddedArchive(embeddedSnapshot.document)
        mode = embeddedSnapshot.mode
    }

    /// Detect a tuple's semantic parameter scope before changing mode. Constants preserve
    /// the current parametric view; when no mode is selected they default to a curve.
    nonisolated static func keyboardTupleMode(_ formula: Formula, current: SpaceWorkspaceMode) -> SpaceWorkspaceMode? {
        guard let tuple = try? SpaceKeyboardParametricFormula(formula) else { return nil }
        let isCurve = (try? SpaceParametricCurvePlotDefinition.parse(
            xFormula: tuple.x, yFormula: tuple.y, zFormula: tuple.z
        )) != nil
        let isSurface = (try? SpaceParametricSurfacePlotDefinition.parse(
            xFormula: tuple.x, yFormula: tuple.y, zFormula: tuple.z
        )) != nil
        if isSurface && (!isCurve || current == .parametricSurface) { return .parametricSurface }
        return isCurve ? .parametricCurve : nil
    }

    func stageKeyboardTuple(_ formula: Formula, for target: SpaceWorkspaceMode) -> Bool {
        guard Self.keyboardTupleMode(formula, current: mode) == target, target != mode else { return false }
        keyboardTuple = (target, formula)
        mode = target
        return true
    }

    func takeKeyboardTuple(for target: SpaceWorkspaceMode) -> Formula? {
        guard mode == target, let keyboardTuple, keyboardTuple.mode == target else { return nil }
        self.keyboardTuple = nil
        return keyboardTuple.formula
    }

    /// Excludes transient UI and sampled meshes; does not save or rebind any file.
    public func captureEmbeddedSnapshot() throws -> SpaceEmbeddedWorkspaceSnapshot {
        guard keyboardTuple == nil else { throw SpaceEmbeddedCaptureError.plotInProgress }
        return .init(document: try pointStore.captureEmbeddedArchive(), mode: mode)
    }
}

/// Unified Plane-style workspace entry for Space. Platform dialogs and file access are supplied by the App host.
public struct SpaceFeatureHomeView: View {
    @State private var session: SpaceWorkspaceSession
    private var pointStore: SpaceSpatialPointStore { session.pointStore }
    @State private var showsObjects = true
    @State private var showsInspector = false
    @State private var isEditingFormula = false
    @State private var showsKeyboard = false
    @State private var isWorking = false
    @State private var isShowingAddPointSheet = false
    @State private var message: String?
    @State private var pendingOpen: SpaceOpenedDocument?
    private let host: any SpaceDocumentHost

    public init(host: any SpaceDocumentHost) {
        self.host = host
        _session = State(initialValue: SpaceWorkspaceSession())
    }

    public init(host: any SpaceDocumentHost, session: SpaceWorkspaceSession) {
        self.host = host
        _session = State(initialValue: session)
    }

    public var body: some View {
        @Bindable var session = session
        let mode = session.mode
        let bindings = SpaceWorkspaceHostBindings(
            mode: $session.mode,
            showsObjects: $showsObjects,
            showsInspector: $showsInspector,
            isEditingFormula: $isEditingFormula,
            showsKeyboard: $showsKeyboard,
            isWorking: isWorking,
            onOpen: open,
            onSave: { save(asNew: false) },
            onSaveAs: { save(asNew: true) },
            onAddSpatialPoint: { isShowingAddPointSheet = true },
            onUndo: undo,
            onRedo: redo,
            stageKeyboardTuple: session.stageKeyboardTuple,
            takeKeyboardTuple: session.takeKeyboardTuple
        )

        Group {
            switch mode {
            case .explicitSurface:
                SpaceCalculatorView(pointStore: pointStore, hostBindings: bindings)
            case .parametricCurve:
                SpaceParametricCurveView(pointStore: pointStore, hostBindings: bindings)
            case .parametricSurface:
                SpaceParametricSurfaceView(pointStore: pointStore, hostBindings: bindings)
            case .implicitSurface:
                SpaceImplicitSurfaceView(pointStore: pointStore, hostBindings: bindings)
            }
        }
        .navigationTitle("Space · \(mode.title)")
        .sheet(isPresented: $isShowingAddPointSheet) {
            SpaceSpatialPointAddSheet { x, y, z in
                _ = try pointStore.addPoint(x: x, y: y, z: z)
            }
        }
        .alert("Space document", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: {
            Text(message ?? "")
        }
        .confirmationDialog("Open another document?", isPresented: Binding(
            get: { pendingOpen != nil }, set: { if !$0 { pendingOpen = nil } }
        ), titleVisibility: .visible) {
            Button("Discard Changes and Open", role: .destructive) { installPendingOpen() }
            Button("Cancel", role: .cancel) { pendingOpen = nil }
        } message: {
            Text("The current Space document has unsaved changes.")
        }
    }

    private func undo() {
        do {
            try pointStore.undo()
        } catch {
            message = "Could not undo the last Space change: \(error.localizedDescription)"
        }
    }

    private func redo() {
        do {
            try pointStore.redo()
        } catch {
            message = "Could not redo the last Space change: \(error.localizedDescription)"
        }
    }

    private func open() {
        Task { @MainActor in
            isWorking = true
            defer { isWorking = false }
            do {
                guard let candidate = try await host.chooseDocumentToOpen() else { return }
                if pointStore.hasUnsavedChanges {
                    pendingOpen = candidate
                } else {
                    try pointStore.installOpenedDocument(candidate)
                    message = "Opened \(candidate.destination.url.lastPathComponent)."
                }
            } catch {
                message = "Could not open the Space document: \(error.localizedDescription)"
            }
        }
    }

    private func installPendingOpen() {
        guard let candidate = pendingOpen else { return }
        pendingOpen = nil
        do {
            try pointStore.installOpenedDocument(candidate)
            message = "Opened \(candidate.destination.url.lastPathComponent)."
        } catch {
            message = "Could not open the Space document: \(error.localizedDescription)"
        }
    }

    private func save(asNew: Bool) {
        Task { @MainActor in
            isWorking = true
            defer { isWorking = false }
            do {
                let target: SpaceDocumentDestination?
                if !asNew, let current = pointStore.activeDestination {
                    target = current
                } else {
                    target = try await host.chooseDestinationForSave(current: pointStore.activeDestination)
                }
                guard let target else { return }
                let request = try pointStore.makeSaveRequest(to: target)
                let publication = try await host.publish(request, to: target)
                try pointStore.acknowledgeSave(request, publication: publication)
                message = "Saved \(publication.destination.url.lastPathComponent)."
            } catch {
                message = "Could not save the Space document: \(error.localizedDescription)"
            }
        }
    }
}
#endif
