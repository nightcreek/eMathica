#if canImport(SwiftUI) && canImport(AppKit)
import SwiftUI

/// Unified Plane-style workspace entry for Space. Platform dialogs and file access are supplied by the App host.
public struct SpaceFeatureHomeView: View {
    @State private var pointStore = SpaceSpatialPointStore()
    @State private var mode: SpaceWorkspaceMode = .explicitSurface
    @State private var showsObjects = true
    @State private var showsInspector = false
    @State private var isEditingFormula = false
    @State private var showsKeyboard = true
    @State private var isWorking = false
    @State private var isShowingAddPointSheet = false
    @State private var message: String?
    @State private var pendingOpen: SpaceOpenedDocument?
    private let host: any SpaceDocumentHost

    public init(host: any SpaceDocumentHost) {
        self.host = host
    }

    public var body: some View {
        let bindings = SpaceWorkspaceHostBindings(
            mode: $mode,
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
            onRedo: redo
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
