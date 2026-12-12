import AppKit
import Geometry
import SceneKit
import SpaceFeature
import SwiftUI

enum SpaceSpatialPointCoordinates {
    static func exactText(_ numerator: Int64, _ denominator: Int64) -> String {
        denominator == 1 ? String(numerator) : "\(numerator)/\(denominator)"
    }
}

@MainActor
final class SpaceSpatialPointSceneOverlay {
    let rootNode = SCNNode()
    private var nodes: [UUID: SCNNode] = [:]

    func update(points: [GeometrySpatialPoint<UUID>], displayScale: Double, markerRadius: Double) {
        let pointExtent = points.reduce(0.0) { extent, point in
            let coordinates = Self.sceneCoordinates(of: point, displayScale: displayScale)
            return max(extent, abs(coordinates.x), abs(coordinates.y), abs(coordinates.z))
        }
        let radius = CGFloat(max(markerRadius, pointExtent * 0.025, 0.035))
        let identities = Set(points.map(\.id))
        for id in nodes.keys.filter({ !identities.contains($0) }) {
            nodes[id]?.removeFromParentNode()
            nodes[id] = nil
        }
        for point in points {
            guard let position = Self.scenePosition(of: point, displayScale: displayScale) else { continue }
            let node: SCNNode
            if let existingNode = nodes[point.id] {
                node = existingNode
            } else {
                let sphere = SCNSphere(radius: radius)
                let material = SCNMaterial()
                material.diffuse.contents = NSColor.systemTeal
                material.emission.contents = NSColor.systemTeal.withAlphaComponent(0.3)
                material.lightingModel = .constant
                sphere.materials = [material]
                node = SCNNode(geometry: sphere)
                node.name = "spatial point \(point.label)"
                rootNode.addChildNode(node)
                nodes[point.id] = node
            }
            node.position = position
            (node.geometry as? SCNSphere)?.radius = radius
        }
    }

    func update(
        points: [GeometrySpatialPoint<UUID>],
        transform: SpacePlotBoxCoordinateTransform,
        clipping: SpacePlotBoxClippingBoundary,
        markerRadius: Double
    ) {
        let radius = CGFloat(max(markerRadius, 0.045))
        let identities = Set(points.map(\.id))
        for id in nodes.keys.filter({ !identities.contains($0) }) {
            nodes[id]?.removeFromParentNode()
            nodes[id] = nil
        }
        for point in points {
            let x = Double(point.definition.x.numerator) / Double(point.definition.x.denominator)
            let y = Double(point.definition.y.numerator) / Double(point.definition.y.denominator)
            let z = Double(point.definition.z.numerator) / Double(point.definition.z.denominator)
            let mathPoint = SpacePoint3D(x: x, y: y, z: z)
            let node: SCNNode
            if let existingNode = nodes[point.id] {
                node = existingNode
            } else {
                let sphere = SCNSphere(radius: radius)
                let material = SCNMaterial()
                material.diffuse.contents = NSColor.systemTeal
                material.emission.contents = NSColor.systemTeal.withAlphaComponent(0.3)
                material.lightingModel = .constant
                sphere.materials = [material]
                node = SCNNode(geometry: sphere)
                node.name = "spatial point \(point.label)"
                rootNode.addChildNode(node)
                nodes[point.id] = node
            }
            if clipping.contains(mathPoint) {
                let mapped = transform.scenePosition(for: mathPoint)
                let pos = SCNVector3(Float(mapped.x), Float(mapped.y), Float(mapped.z))
                if pos.x.isFinite && pos.y.isFinite && pos.z.isFinite {
                    node.isHidden = false
                    node.position = pos
                    (node.geometry as? SCNSphere)?.radius = radius
                } else {
                    node.isHidden = true
                }
            } else {
                node.isHidden = true
            }
        }
    }

    func pointID(for hitNode: SCNNode) -> UUID? {
        var node: SCNNode? = hitNode
        while let current = node {
            if let match = nodes.first(where: { $0.value === current }) { return match.key }
            node = current.parent
        }
        return nil
    }

    func node(for id: UUID) -> SCNNode? { nodes[id] }

    static func scenePosition(of point: GeometrySpatialPoint<UUID>, displayScale: Double) -> SCNVector3? {
        let x = Double(point.definition.x.numerator) / Double(point.definition.x.denominator)
        let y = Double(point.definition.y.numerator) / Double(point.definition.y.denominator)
        let z = Double(point.definition.z.numerator) / Double(point.definition.z.denominator)
        let coordinates = [Float(x * displayScale), Float(z * displayScale), Float(y * displayScale)]
        guard coordinates.allSatisfy(\.isFinite) else { return nil }
        return SCNVector3(coordinates[0], coordinates[1], coordinates[2])
    }

    static func sceneCoordinates(of point: GeometrySpatialPoint<UUID>, displayScale: Double) -> (x: Double, y: Double, z: Double) {
        (
            Double(point.definition.x.numerator) / Double(point.definition.x.denominator) * displayScale,
            Double(point.definition.z.numerator) / Double(point.definition.z.denominator) * displayScale,
            Double(point.definition.y.numerator) / Double(point.definition.y.denominator) * displayScale
        )
    }
}

public struct SpaceSpatialPointMenu: View {
    let store: SpaceSpatialPointStore
    let title: String
    let onPointChange: (() -> Void)?
    @State private var activeSheet: SpaceSpatialPointMenuSheet?
    @State private var actionError: String?

    public init(
        store: SpaceSpatialPointStore,
        title: String = "3D Points",
        onPointChange: (() -> Void)? = nil
    ) {
        self.store = store
        self.title = title
        self.onPointChange = onPointChange
    }

    public var body: some View {
        Menu("\(title) (\(store.points.count))") {
            Button("Undo last Space change", action: undo)
                .disabled(!store.canUndo)
            Button("Redo last Space change", action: redo)
                .disabled(!store.canRedo)
            Button("Add exact 3D point…") {
                activeSheet = .add
            }
            Menu("Move shared point") {
                Picker("Fixed plane", selection: Binding(
                    get: { store.pointMoveConstraint },
                    set: { store.pointMoveConstraint = $0 }
                )) {
                    Text("Choose a plane…").tag(SpatialPointMoveConstraint?.none)
                    ForEach(SpatialPointMoveConstraint.allCases, id: \.self) { constraint in
                        Text(constraint.title).tag(Optional(constraint))
                    }
                }
                Divider()
                Button(store.pointMoveModeEnabled ? "Stop moving points" : "Drag a point in the scene") {
                    store.pointMoveModeEnabled.toggle()
                }
                .disabled(!store.pointMoveModeEnabled && (store.points.isEmpty || store.pointMoveConstraint == nil))
                if !store.pointMoveStatus.isEmpty {
                    Text(store.pointMoveStatus)
                }
            }
            if !store.points.isEmpty { Divider() }
            if store.points.isEmpty {
                Text("No spatial points")
            } else {
                ForEach(store.points, id: \.id) { point in
                    Group {
                        Text("\(point.label) = (\(SpaceSpatialPointCoordinates.exactText(point.definition.x.numerator, point.definition.x.denominator)), \(SpaceSpatialPointCoordinates.exactText(point.definition.y.numerator, point.definition.y.denominator)), \(SpaceSpatialPointCoordinates.exactText(point.definition.z.numerator, point.definition.z.denominator)))")
                        Button("Edit \(point.label)…") {
                            activeSheet = .edit(point)
                        }
                        Button("Delete \(point.label)") {
                            remove(point.id)
                        }
                    }
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .add:
                SpaceSpatialPointAddSheet { x, y, z in
                    _ = try store.addPoint(x: x, y: y, z: z)
                    onPointChange?()
                }
            case .edit(let editingPoint):
                SpaceSpatialPointEditSheet(point: editingPoint) { x, y, z in
                    try store.updatePoint(editingPoint.id, x: x, y: y, z: z)
                    onPointChange?()
                }
            }
        }
        .alert("Space change failed", isPresented: Binding(
            get: { actionError != nil },
            set: { isPresented in if !isPresented { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "The requested Space change could not be completed.")
        }
    }

    private func undo() {
        actionError = nil
        do {
            try store.undo()
            onPointChange?()
        } catch {
            actionError = "Could not undo the last Space change: \(error.localizedDescription)"
        }
    }

    private func redo() {
        actionError = nil
        do {
            try store.redo()
            onPointChange?()
        } catch {
            actionError = "Could not redo the last Space change: \(error.localizedDescription)"
        }
    }

    private func remove(_ id: UUID) {
        actionError = nil
        do {
            try store.removePoint(id)
            onPointChange?()
        } catch {
            actionError = "Could not delete the point: \(error.localizedDescription)"
        }
    }
}

private enum SpaceSpatialPointMenuSheet: Identifiable {
    case add
    case edit(GeometrySpatialPoint<UUID>)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let point): "edit-\(point.id.uuidString)"
        }
    }
}

struct SpaceSpatialPointAddSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onAdd: (String, String, String) throws -> Void
    @State private var x = "0"
    @State private var y = "0"
    @State private var z = "0"
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add exact 3D point")
                .font(.headline)
            Text("Enter exact decimal or rational coordinates.")
                .font(.caption)
                .foregroundStyle(.secondary)
            coordinateField("x", value: $x)
            coordinateField("y", value: $y)
            coordinateField("z", value: $z)
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add Point", action: add)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func coordinateField(_ label: String, value: Binding<String>) -> some View {
        HStack {
            Text(label)
                .frame(width: 24, alignment: .leading)
            TextField(label, text: value)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("New point \(label) coordinate")
                .onSubmit(add)
        }
    }

    private func add() {
        errorMessage = nil
        do {
            try onAdd(x, y, z)
            dismiss()
        } catch {
            errorMessage = String(describing: error)
        }
    }
}

struct SpaceSpatialPointEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    let point: GeometrySpatialPoint<UUID>
    let onSave: (String, String, String) throws -> Void

    @State private var x: String
    @State private var y: String
    @State private var z: String
    @State private var errorMessage: String?

    init(point: GeometrySpatialPoint<UUID>, onSave: @escaping (String, String, String) throws -> Void) {
        self.point = point
        self.onSave = onSave
        _x = State(initialValue: SpaceSpatialPointCoordinates.exactText(
            point.definition.x.numerator, point.definition.x.denominator
        ))
        _y = State(initialValue: SpaceSpatialPointCoordinates.exactText(
            point.definition.y.numerator, point.definition.y.denominator
        ))
        _z = State(initialValue: SpaceSpatialPointCoordinates.exactText(
            point.definition.z.numerator, point.definition.z.denominator
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit \(point.label)")
                .font(.headline)
            Text("Enter exact decimal or rational coordinates.")
                .font(.caption)
                .foregroundStyle(.secondary)
            coordinateField("x", value: $x)
            coordinateField("y", value: $y)
            coordinateField("z", value: $z)
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func coordinateField(_ label: String, value: Binding<String>) -> some View {
        HStack {
            Text(label)
                .frame(width: 24, alignment: .leading)
            TextField(label, text: value)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Point \(label) coordinate")
        }
    }

    private func save() {
        do {
            try onSave(x, y, z)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
