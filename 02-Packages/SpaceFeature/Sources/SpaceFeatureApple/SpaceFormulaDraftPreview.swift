#if canImport(AppKit) && canImport(SwiftUI)
import AppKit
import Combine
import Formula
import SceneKit
import SpaceFeature
import SwiftUI

/// Display-only data; writable authoring sessions and resource providers are not dependencies.
struct SpaceFormulaDraftPreview: Sendable {
    let id = UUID()
    let mode: SpaceWorkspaceMode
    let vertices: [SpacePoint3D]
    let indices: [UInt32]

    var isLine: Bool { mode == .parametricCurve }

    /// Each worker has a small fixed sampling budget and can be cancelled on the next edit.
    static func sample(
        _ formula: Formula, mode: SpaceWorkspaceMode, ranges: [String],
        cancellation: SpaceSamplingCancellation
    ) throws -> Self? {
        func range(_ index: Int, fallback: ClosedRange<Double>, onlyFor target: SpaceWorkspaceMode)
            throws -> ClosedRange<Double> {
            guard mode == target, ranges.indices.contains(index + 1) else { return fallback }
            let lower = try SpaceFormulaRealParser.parseFiniteConstant(ranges[index])
            let upper = try SpaceFormulaRealParser.parseFiniteConstant(ranges[index + 1])
            guard lower < upper else { throw SpaceParametricSurfaceSamplingError.invalidParameterRange }
            return lower...upper
        }
        let result: Self
        if SpaceKeyboardParametricFormula.hasTopLevelTuple(in: formula) {
            guard let target = SpaceWorkspaceSession.keyboardTupleMode(formula, current: mode) else { return nil }
            let tuple = try SpaceKeyboardParametricFormula(formula)
            if target == .parametricCurve {
                let parsed = try SpaceParametricCurvePlotDefinition.parse(
                    xFormula: tuple.x, yFormula: tuple.y, zFormula: tuple.z)
                let t = try range(0, fallback: (-2 * .pi)...(2 * .pi), onlyFor: target)
                let sampled = try parsed.sample(parameterRange: t, subdivisions: 120,
                                               identity: UUID(), cancellation: cancellation)
                result = .init(mode: target, vertices: sampled.vertices, indices: sampled.segmentIndices)
            } else {
                let parsed = try SpaceParametricSurfacePlotDefinition.parse(
                    xFormula: tuple.x, yFormula: tuple.y, zFormula: tuple.z)
                let u = try range(0, fallback: 0...(2 * .pi), onlyFor: target)
                let v = try range(2, fallback: (-.pi / 2)...(.pi / 2), onlyFor: target)
                let sampled = try SpaceParametricSurfaceSampler().sample(
                    parsed, uRange: u, vRange: v, subdivisions: 22, cancellation: cancellation
                )
                result = .init(mode: target, vertices: sampled.vertices, indices: sampled.triangleIndices)
            }
        } else if mode == .explicitSurface {
            let parsed = try SpaceSurfaceExpressionParser.parse(formula)
            let x = try range(0, fallback: -3...3, onlyFor: mode)
            let y = try range(2, fallback: -3...3, onlyFor: mode)
            let sampled = try SpaceSurfaceSampler().sample(parsed, xDomain: x, yDomain: y,
                                                           subdivisions: 22, cancellation: cancellation)
            result = .init(mode: mode, vertices: sampled.vertices, indices: sampled.triangleIndices)
        } else if mode == .implicitSurface {
            let parsed = try SpaceImplicitSurfaceExpressionParser.parse(formula)
            let x = try range(0, fallback: -1.5...1.5, onlyFor: mode)
            let y = try range(2, fallback: -1.5...1.5, onlyFor: mode)
            let z = try range(4, fallback: -1.5...1.5, onlyFor: mode)
            let domain = try SpaceImplicitSurfaceDomain(x: x, y: y, z: z)
            let sampled = try SpaceImplicitSurfaceSampler().sample(
                parsed, domain: domain, subdivisions: 12, cancellation: cancellation)
            result = .init(mode: mode, vertices: sampled.vertices, indices: sampled.triangleIndices)
        } else {
            // The host can assemble the active component with its siblings before calling.
            return nil
        }
        return result.indices.isEmpty ? nil : result
    }
}

@MainActor
final class SpaceFormulaDraftPreviewController: ObservableObject {
    @Published private(set) var preview: SpaceFormulaDraftPreview?
    @Published private(set) var retainedPlotID: UUID?
    private struct Request: Equatable {
        let content: [FormulaNode]
        let mode: SpaceWorkspaceMode
        let ranges: [String]
    }

    private var request: Request?
    private var generation = UUID()
    private var task: Task<Void, Never>?
    private var cancellation: SpaceSamplingCancellation?

    /// Keep only an already visible preview of the exact accepted notation and range.
    /// It is display-only and remains until that specific authored request finishes.
    func confirm(_ formula: Formula?, mode: SpaceWorkspaceMode, ranges: [String], plotID: UUID?) {
        guard let plotID, let formula,
              request == Request(content: formula.content, mode: mode, ranges: ranges),
              preview?.mode == mode else {
            clear()
            return
        }
        retainedPlotID = plotID
    }

    func finish(_ plotID: UUID) {
        guard retainedPlotID == plotID else { return }
        clear()
    }

    func clear() {
        retainedPlotID = nil
        submit(nil, mode: .explicitSurface, ranges: [])
    }

    func submit(_ formula: Formula?, mode: SpaceWorkspaceMode, ranges: [String]) {
        // Editor normalization after Return can emit an empty draft. It is not cancellation.
        if formula == nil && retainedPlotID != nil { return }
        let next = formula.flatMap { formula in
            formula.content.isEmpty ? nil : Request(content: formula.content, mode: mode, ranges: ranges)
        }
        guard next != request else { return }
        retainedPlotID = nil
        request = next
        generation = UUID()
        cancellation?.cancel()
        task?.cancel()
        task = nil
        cancellation = nil
        // A previous mesh no longer represents the draft shown in the editor.
        // The committed plot is independent and remains visible.
        if preview != nil { preview = nil }
        guard let formula, next != nil else { return }

        let token = generation
        let cancellation = SpaceSamplingCancellation()
        self.cancellation = cancellation
        task = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            guard !Task.isCancelled else { return }
            let candidate = await Task.detached(priority: .userInitiated) {
                try? SpaceFormulaDraftPreview.sample(formula, mode: mode, ranges: ranges, cancellation: cancellation)
            }.value
            guard let self, self.generation == token, !Task.isCancelled else { return }
            self.preview = candidate
            self.task = nil
            self.cancellation = nil
        }
    }
}

private struct SpaceFormulaDraftPreviewKey: EnvironmentKey {
    static let defaultValue: SpaceFormulaDraftPreview? = nil
}
extension EnvironmentValues {
    var spaceFormulaDraftPreview: SpaceFormulaDraftPreview? {
        get { self[SpaceFormulaDraftPreviewKey.self] }
        set { self[SpaceFormulaDraftPreviewKey.self] = newValue }
    }
}

extension SpaceControlledSceneView {
    /// Projects draft geometry into the very same box and camera as the accepted object.
    /// Node identity and current math bounds make SwiftUI refreshes idempotent.
    func installFormulaDraftPreview(_ preview: SpaceFormulaDraftPreview?, bounds: SpacePlotBoxMathBounds) {
        let root = scene?.rootNode
        let name = "space-formula-draft-preview"
        let existing = root?.childNode(withName: name, recursively: false)
        guard let preview else { existing?.removeFromParentNode(); return }
        let marker = "\(preview.id)-\(bounds.xRange)-\(bounds.yRange)-\(bounds.zRange)"
        if existing?.childNodes.first?.name == marker { return }
        existing?.removeFromParentNode()

        let boundary = SpacePlotBoxClippingBoundary(mathBounds: bounds)
        let transform = SpacePlotBoxCoordinateTransform(mathBounds: bounds, boxConfiguration: .default)
        func position(_ vertex: SpacePoint3D) -> SCNVector3 {
            let result = transform.scenePosition(for: vertex)
            return SCNVector3(Float(result.x), Float(result.y), Float(result.z))
        }

        let vertices: [SCNVector3]
        let indices: [UInt32]
        let primitive: SCNGeometryPrimitiveType
        let strideCount: Int
        if preview.isLine {
            var clipped: [SCNVector3] = []
            for i in stride(from: 0, to: preview.indices.count, by: 2) where i + 1 < preview.indices.count {
                let a = Int(preview.indices[i]), b = Int(preview.indices[i + 1])
                guard preview.vertices.indices.contains(a), preview.vertices.indices.contains(b),
                      let pair = boundary.clipSegment(preview.vertices[a], preview.vertices[b]) else { continue }
                clipped += [position(pair.0), position(pair.1)]
            }
            vertices = clipped
            indices = vertices.indices.map { UInt32($0) }
            primitive = .line
            strideCount = 2
        } else {
            let clipped = boundary.clipTriangles(vertices: preview.vertices, triangleIndices: preview.indices)
            vertices = clipped.vertices.map(position)
            indices = clipped.triangleIndices
            primitive = .triangles
            strideCount = 3
        }
        guard !indices.isEmpty else { return }
        let data = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)], elements: [
            SCNGeometryElement(data: data, primitiveType: primitive, primitiveCount: indices.count / strideCount,
                               bytesPerIndex: MemoryLayout<UInt32>.size)
        ])
        let material = SCNMaterial()
        material.diffuse.contents = NSColor.systemTeal
        material.transparency = preview.isLine ? 0.95 : 0.55
        material.lightingModel = .constant
        material.isDoubleSided = true
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.name = marker
        let group = SCNNode()
        group.name = name
        group.addChildNode(node)
        root?.addChildNode(group)
    }
}
#endif
