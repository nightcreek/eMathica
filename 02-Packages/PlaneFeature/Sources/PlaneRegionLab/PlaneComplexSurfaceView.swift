#if os(macOS)
import AppKit
import CanvasApple
import QuartzCore
import SceneKit
import SwiftUI
import simd

@available(macOS 14.0, *)
package struct PlaneComplexSurfaceView: View {
    private let region: ComplexMagnitudeRegion
    private let hue: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var resetRequest = UUID()
    @State private var rangeScale = 1.0

    package init?(region workspaceRegion: PlaneWorkspaceRegion, color: Color) {
        guard case .complexMagnitude(let region) = workspaceRegion.drawing, region.isSupported else { return nil }
        self.region = region
        hue = color
    }

    package var body: some View {
        let range = ComplexMagnitudePlotRange(region, scale: rangeScale)
        VStack(spacing: 0) {
            ComplexMagnitudeSceneHost(region: region, tint: NSColor(hue), reducesMotion: reduceMotion,
                                      resetRequest: resetRequest, range: range,
                                      onZoom: { rangeScale = ComplexMagnitudePlotRange.scaled(rangeScale, by: $0) })
                .accessibilityLabel("复模三维曲面，实轴、虚轴、高度为模")
                .accessibilityIdentifier("plane-complex-3d-canvas")
            HStack(spacing: 12) {
                Text(region.isEmpty ? "空集 ∅" : "阈值 \(region.relation == .less ? "<" : "≤") \(region.q.formatted())")
                Text("Re、Im：±\(range.extent.formatted(.number.precision(.fractionLength(0...2))))")
                Text("拖动旋转 · 滚动或双指缩放盒内")
                Spacer(minLength: 4)
                Button("重置视图") {
                    rangeScale = 1
                    resetRequest = UUID()
                }
            }
            .font(.caption)
            .foregroundStyle(.white)
            .padding(8)
            .background(Color(nsColor: ComplexMagnitudeScene.background))
        }
        .padding(.top, 62)
        .background(Color(nsColor: ComplexMagnitudeScene.background))
        .clipped()
    }
}

/// SceneKit's automatic navigation can dolly or frame the entire scene. Route
/// gestures explicitly: left drag rotates; only the math viewport receives zoom.
@MainActor
final class ComplexMagnitudeViewport: SCNView {
    var interactionsEnabled = false
    var onZoom: ((Double) -> Void)?
    var onOrbit: ((Float, Float) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        scroll(by: event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.deltaY * 10)
    }

    override func magnify(with event: NSEvent) {
        magnify(by: event.magnification)
    }

    override func mouseDragged(with event: NSEvent) {
        guard interactionsEnabled else { return }
        onOrbit?(Float(event.deltaX), Float(event.deltaY))
    }

    func scroll(by delta: CGFloat) {
        guard interactionsEnabled, delta.isFinite, delta != 0 else { return }
        onZoom?(exp(min(2, max(-2, -Double(delta) * 0.01))))
    }

    func magnify(by amount: CGFloat) {
        guard interactionsEnabled, amount.isFinite, amount != 0 else { return }
        onZoom?(1 / max(0.25, 1 + Double(amount)))
    }
}

@available(macOS 14.0, *)
private struct ComplexMagnitudeSceneHost: NSViewRepresentable {
    let region: ComplexMagnitudeRegion
    let tint: NSColor
    let reducesMotion: Bool
    let resetRequest: UUID
    let range: ComplexMagnitudePlotRange
    let onZoom: (Double) -> Void

    func makeCoordinator() -> ComplexMagnitudeScene { ComplexMagnitudeScene() }

    func makeNSView(context: Context) -> ComplexMagnitudeViewport {
        let view = ComplexMagnitudeViewport()
        view.onZoom = onZoom
        let scene = context.coordinator
        view.scene = scene.scene
        view.backgroundColor = ComplexMagnitudeScene.background
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = true
        view.pointOfView = scene.camera
        scene.update(region: region, tint: tint, reset: resetRequest, in: view, range: range)
        scene.enterSpatialView(in: view, animated: !reducesMotion)
        return view
    }

    func updateNSView(_ view: ComplexMagnitudeViewport, context: Context) {
        view.onZoom = onZoom
        context.coordinator.update(region: region, tint: tint, reset: resetRequest, in: view, range: range)
        if reducesMotion { context.coordinator.finishTransitionIfNeeded(in: view) }
    }

    static func dismantleNSView(_ view: ComplexMagnitudeViewport, coordinator: ComplexMagnitudeScene) {
        coordinator.stop()
        view.onZoom = nil
        view.onOrbit = nil
        view.scene = nil
    }
}

@available(macOS 14.0, *)
@MainActor
final class ComplexMagnitudeScene {
    private static let initialScale = 4.25
    static let background = NSColor(calibratedRed: 0.055, green: 0.075, blue: 0.11, alpha: 1)
    let scene = SCNScene()
    let camera = SCNNode()
    let surface = SCNNode()
    private let plotBox: SceneKitPlotBox
    var box: SCNNode { plotBox.elevation }
    let plainSurface = SCNNode()
    private let tintedSurface = SCNNode()
    private var transition: Task<Void, Never>?
    private var lastRegion: ComplexMagnitudeRegion?
    private var lastRange: ComplexMagnitudePlotRange?
    private var lastTint: NSColor?
    private var lastReset: UUID?

    init() {
        let half = Float(ComplexMagnitudePlotCube.halfExtent)
        plotBox = SceneKitPlotBox.make(
            name: "plane-complex-fixed-plot-box",
            halfExtents: SCNVector3(half, half, half),
            labels: ("Re(z)", "Im(z)", "|F(z)|"), reversesDepth: true,
            origin: SCNVector3(0, -half, 0), originAxes: [.x, .depth, .up]
        )
        plotBox.wireframe.name = "plane-complex-fixed-cube"
        scene.background.contents = Self.background
        let optics = SCNCamera()
        optics.usesOrthographicProjection = true
        optics.orthographicScale = Self.initialScale
        optics.zNear = 0.05
        optics.zFar = 80
        camera.camera = optics
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(plotBox.root)
        surface.position = SCNVector3(0, Float(ComplexMagnitudePlotCube.floor), 0)
        scene.rootNode.addChildNode(surface)
        surface.addChildNode(plainSurface)
        surface.addChildNode(tintedSurface)
        apply(.plane)
    }

    func update(region: ComplexMagnitudeRegion, tint: NSColor, reset: UUID, in view: ComplexMagnitudeViewport,
                range requestedRange: ComplexMagnitudePlotRange? = nil) {
        let range = requestedRange ?? ComplexMagnitudePlotRange(region)
        let unchanged = lastRegion.map {
            $0.function == region.function && $0.q == region.q && $0.relation == region.relation
        } == true && lastTint == tint && lastRange == range
        if !unchanged {
            addSurface(ComplexMagnitudeSurface(region, range: range), region: region, tint: tint, range: range)
            lastRegion = region
            lastTint = tint
            lastRange = range
        }
        if let previous = lastReset, previous != reset {
            stop()
            camera.camera?.orthographicScale = Self.initialScale
            camera.removeAllAnimations()
            surface.removeAllAnimations()
            box.removeAllAnimations()
            plainSurface.removeAllAnimations()
            apply(.space)
            enableOrbit(in: view)
        }
        lastReset = reset
    }

    func enterSpatialView(in view: ComplexMagnitudeViewport, animated: Bool) {
        guard animated else { apply(.space); enableOrbit(in: view); return }
        view.interactionsEnabled = false
        view.isPlaying = true
        // Commit the exact overhead frame before animating three linked transforms.
        transition = Task { @MainActor [weak self, weak view] in
            do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
            guard let self, let view else { return }
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.9
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            apply(.space)
            SCNTransaction.commit()
            do { try await Task.sleep(for: .milliseconds(940)) } catch { return }
            transition = nil
            enableOrbit(in: view)
        }
    }

    func finishTransitionIfNeeded(in view: ComplexMagnitudeViewport) {
        guard transition != nil else { return }
        stop()
        camera.removeAllAnimations()
        surface.removeAllAnimations()
        box.removeAllAnimations()
        plainSurface.removeAllAnimations()
        apply(.space)
        enableOrbit(in: view)
    }

    func stop() {
        transition?.cancel()
        transition = nil
    }

    private func apply(_ pose: ComplexMagnitudeScenePose) {
        camera.simdPosition = SIMD3<Float>(pose.position(distance: 8))
        camera.simdLook(at: SIMD3<Float>(pose.target), up: SIMD3<Float>(pose.up),
                        localFront: SIMD3(0, 0, -1))
        surface.simdScale = SIMD3(1, Float(pose.surfaceHeightFactor), 1)
        box.opacity = CGFloat(pose.boxOpacity)
        plainSurface.opacity = CGFloat(pose.boxOpacity)
    }

    private func enableOrbit(in view: ComplexMagnitudeViewport) {
        view.allowsCameraControl = false
        let orbit = view.defaultCameraController
        orbit.pointOfView = camera
        orbit.automaticTarget = false
        orbit.target = SCNVector3Zero
        orbit.interactionMode = .orbitTurntable
        orbit.minimumVerticalAngle = -85
        orbit.maximumVerticalAngle = 85
        view.onOrbit = { [weak orbit] dx, dy in
            orbit?.rotateBy(x: -0.35 * dx, y: 0.35 * dy)
        }
        view.interactionsEnabled = true
        view.isPlaying = false
    }

    private static func material(_ color: NSColor, lit: Bool = false) -> SCNMaterial {
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.lightingModel = lit ? .phong : .constant
        material.isDoubleSided = true
        if lit { material.emission.contents = NSColor(calibratedWhite: 0.045, alpha: 1) }
        return material
    }

    private static func lines(_ vertices: [SCNVector3], _ color: NSColor) -> SCNNode {
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)],
                                   elements: [SCNGeometryElement(indices: vertices.indices.map(UInt32.init), primitiveType: .line)])
        let style = material(color)
        style.writesToDepthBuffer = false
        geometry.materials = [style]
        return SCNNode(geometry: geometry)
    }

    private func addSurface(_ mesh: ComplexMagnitudeSurface, region: ComplexMagnitudeRegion, tint: NSColor,
                            range: ComplexMagnitudePlotRange) {
        plainSurface.geometry = nil
        tintedSurface.geometry = nil
        for child in tintedSurface.childNodes { child.removeFromParentNode() }
        func position(_ vertex: ComplexMagnitudeSurface.Vertex) -> SIMD3<Float> {
            SIMD3<Float>(ComplexMagnitudePlotCube.surfaceLocalPosition(
                vertex, extent: mesh.extent, maximumHeight: mesh.top
            ))
        }
        func vector(_ vertex: ComplexMagnitudeSurface.Vertex) -> SCNVector3 {
            SCNVector3(position(vertex))
        }
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var plain: [UInt32] = []
        var selected: [UInt32] = []
        func append(_ polygon: [ComplexMagnitudeSurface.Vertex], into indices: inout [UInt32]) {
            guard polygon.count >= 3 else { return }
            let a = position(polygon[0])
            for i in 1..<(polygon.count - 1) {
                let b = position(polygon[i]), c = position(polygon[i+1])
                let cross = simd_cross(b-a, c-a)
                guard simd_length_squared(cross) > 1e-14 else { continue }
                let n = SCNVector3(simd_normalize(cross))
                let first = UInt32(vertices.count)
                vertices += [SCNVector3(a), SCNVector3(b), SCNVector3(c)]
                normals += [n, n, n]
                indices += [first, first+1, first+2]
            }
        }
        for triangle in mesh.faces {
            append(triangle.remainder, into: &plain)
            append(triangle.tint, into: &selected)
        }
        // The polygons partition each face; there are no coplanar duplicate fills.
        let styles = Self.material(NSColor(calibratedRed: 0.15, green: 0.62, blue: 0.91, alpha: 1), lit: true)
        let accent = Self.material(tint.withAlphaComponent(1), lit: true)
        if !vertices.isEmpty {
            let sources = [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)]
            for (indices, material, node) in [(plain, styles, plainSurface), (selected, accent, tintedSurface)]
                where !indices.isEmpty {
                let geometry = SCNGeometry(sources: sources,
                    elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
                geometry.materials = [material]
                node.geometry = geometry
            }
        }
        plainSurface.name = "plane-complex-modulus-mesh"
        tintedSurface.name = "plane-complex-modulus-tint"

        switch region.geometry(displayScale: 200) {
        case .components(let loops):
            guard region.q <= range.top else { return }
            let edge = loops.flatMap { loop in
                loop.indices.flatMap { index -> [SCNVector3] in
                    if region.relation == .less && index % 6 >= 3 { return [] }
                    return range.clippedEdge(loop[index], loop[(index+1)%loop.count]).map {
                        vector(.init(re: $0.re, im: $0.im, height: min(range.top, region.q + mesh.top * 0.003)))
                    }
                }
            }
            if !edge.isEmpty {
                tintedSurface.addChildNode(Self.lines(edge, NSColor(calibratedWhite: 0.97, alpha: 0.92)))
            }
        case .points(let points):
            for point in points where range.contains(point) {
                let marker = SCNSphere(radius: 0.025)
                marker.materials = [Self.material(tint)]
                let node = SCNNode(geometry: marker)
                node.position = vector(.init(re: point.re, im: point.im, height: mesh.top * 0.02))
                tintedSurface.addChildNode(node)
            }
        case .empty, .unsupported:
            break
        }
    }
}
#endif
