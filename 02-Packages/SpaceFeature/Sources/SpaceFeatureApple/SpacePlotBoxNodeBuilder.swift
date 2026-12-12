#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import ProductUIApple
import SceneKit
import SpaceFeature
import SwiftUI

/// Builds the transparent 3D Plot Box wireframe container (`[-halfExtent, +halfExtent]^3`)
/// in the center of the SceneKit viewport.
/// The Plot Box is a pure spatial visualization container — never a mathematical cube object.
enum SpacePlotBoxNodeBuilder {
    static let nodeName = "space-plot-box-container"

    static func makePlotBoxNode(
        configuration: SpacePlotBoxConfiguration = .default,
        mathBounds: SpacePlotBoxMathBounds = .default,
        showsReferenceGeometry: Bool = true
    ) -> SCNNode {
        let root = SCNNode()
        root.name = nodeName

        let half = configuration.sceneHalfExtents
        let hx = Float(half.x)
        let hy = Float(half.z) // SceneKit Y is mathematical Z
        let hz = Float(half.y) // SceneKit Z is mathematical Y

        // 1. 12 thin wireframe edges of the regular cube (no opaque face fill).
        let corners: [SCNVector3] = [
            SCNVector3(-hx, -hy, -hz), // 0: (-x, -z, -y)
            SCNVector3( hx, -hy, -hz), // 1: (+x, -z, -y)
            SCNVector3( hx, -hy,  hz), // 2: (+x, -z, +y)
            SCNVector3(-hx, -hy,  hz), // 3: (-x, -z, +y)
            SCNVector3(-hx,  hy, -hz), // 4: (-x, +z, -y)
            SCNVector3( hx,  hy, -hz), // 5: (+x, +z, -y)
            SCNVector3( hx,  hy,  hz), // 6: (+x, +z, +y)
            SCNVector3(-hx,  hy,  hz), // 7: (-x, +z, +y)
        ]
        let edgeIndices: [UInt32] = [
            0, 1, 1, 2, 2, 3, 3, 0, // bottom
            4, 5, 5, 6, 6, 7, 7, 4, // top
            0, 4, 1, 5, 2, 6, 3, 7, // verticals
        ]
        let wireframeNode = makeLineNode(
            vertices: corners,
            indices: edgeIndices,
            color: NSColor(calibratedWhite: 0.78, alpha: 0.48)
        )
        root.addChildNode(wireframeNode)

        // 2. Three axis direction indicators along the cube's positive edges + X/Y/Z labels.
        let xColor = NSColor(calibratedRed: 0.96, green: 0.36, blue: 0.36, alpha: 0.90)
        let yColor = NSColor(calibratedRed: 0.34, green: 0.85, blue: 0.48, alpha: 0.90)
        let zColor = NSColor(calibratedRed: 0.38, green: 0.66, blue: 0.98, alpha: 0.90)

        // Edge indicators from (-hx, -hy, -hz) along +X, +Y (scene Z), +Z (scene Y)
        root.addChildNode(makeLineNode(
            vertices: [SCNVector3(-hx, -hy, -hz), SCNVector3(hx, -hy, -hz)],
            indices: [0, 1],
            color: xColor
        ))
        root.addChildNode(makeLineNode(
            vertices: [SCNVector3(-hx, -hy, -hz), SCNVector3(-hx, -hy, hz)],
            indices: [0, 1],
            color: yColor
        ))
        root.addChildNode(makeLineNode(
            vertices: [SCNVector3(-hx, -hy, -hz), SCNVector3(-hx, hy, -hz)],
            indices: [0, 1],
            color: zColor
        ))

        let labelOffset: Float = 0.22
        root.addChildNode(makeAxisLabel("X", color: xColor, position: SCNVector3(hx + labelOffset, -hy, -hz)))
        root.addChildNode(makeAxisLabel("Y", color: yColor, position: SCNVector3(-hx, -hy, hz + labelOffset)))
        root.addChildNode(makeAxisLabel("Z", color: zColor, position: SCNVector3(-hx, hy + labelOffset, -hz)))

        // 3. Optional internal origin axes and subtle reference grid clipped to the cube.
        if showsReferenceGeometry {
            let transform = SpacePlotBoxCoordinateTransform(mathBounds: mathBounds, boxConfiguration: configuration)
            let originScene = transform.scenePosition(for: SpacePoint3D(x: 0, y: 0, z: 0))

            // Draw X/Y/Z mathematical axes inside the box where they intersect the box volume.
            if mathBounds.yRange.contains(0) && mathBounds.zRange.contains(0) {
                let y0 = Float(originScene.y)
                let z0 = Float(originScene.z)
                root.addChildNode(makeLineNode(
                    vertices: [SCNVector3(-hx, y0, z0), SCNVector3(hx, y0, z0)],
                    indices: [0, 1],
                    color: xColor.withAlphaComponent(0.55)
                ))
            }
            if mathBounds.xRange.contains(0) && mathBounds.zRange.contains(0) {
                let x0 = Float(originScene.x)
                let y0 = Float(originScene.y)
                root.addChildNode(makeLineNode(
                    vertices: [SCNVector3(x0, y0, -hz), SCNVector3(x0, y0, hz)],
                    indices: [0, 1],
                    color: yColor.withAlphaComponent(0.55)
                ))
            }
            if mathBounds.xRange.contains(0) && mathBounds.yRange.contains(0) {
                let x0 = Float(originScene.x)
                let z0 = Float(originScene.z)
                root.addChildNode(makeLineNode(
                    vertices: [SCNVector3(x0, -hy, z0), SCNVector3(x0, hy, z0)],
                    indices: [0, 1],
                    color: zColor.withAlphaComponent(0.55)
                ))
            }

            // Subtle floor grid on the bottom face of the plot box (4x4 subdivisions).
            var gridVertices: [SCNVector3] = []
            var gridIndices: [UInt32] = []
            let steps = 4
            for i in 1..<steps {
                let t = Float(i) / Float(steps)
                let x = -hx + 2 * hx * t
                let z = -hz + 2 * hz * t
                let base = UInt32(gridVertices.count)
                gridVertices.append(SCNVector3(x, -hy, -hz))
                gridVertices.append(SCNVector3(x, -hy,  hz))
                gridVertices.append(SCNVector3(-hx, -hy, z))
                gridVertices.append(SCNVector3( hx, -hy, z))
                gridIndices.append(contentsOf: [base, base + 1, base + 2, base + 3])
            }
            if !gridVertices.isEmpty {
                root.addChildNode(makeLineNode(
                    vertices: gridVertices,
                    indices: gridIndices,
                    color: NSColor(calibratedWhite: 0.65, alpha: 0.16)
                ))
            }
        }

        return root
    }

    private static func makeLineNode(vertices: [SCNVector3], indices: [UInt32], color: NSColor) -> SCNNode {
        let source = SCNGeometrySource(vertices: vertices)
        let element = SCNGeometryElement(
            indices: indices,
            primitiveType: .line
        )
        let geometry = SCNGeometry(sources: [source], elements: [element])
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = color
        material.isDoubleSided = true
        material.readsFromDepthBuffer = true
        material.writesToDepthBuffer = false
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    private static func makeAxisLabel(_ text: String, color: NSColor, position: SCNVector3) -> SCNNode {
        let geometry = SCNText(string: text, extrusionDepth: 0)
        geometry.font = NSFont.systemFont(ofSize: 0.24, weight: .semibold)
        geometry.flatness = 0.1
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = color
        geometry.materials = [material]

        let (minBound, maxBound) = geometry.boundingBox
        let node = SCNNode(geometry: geometry)
        node.pivot = SCNMatrix4MakeTranslation(
            (minBound.x + maxBound.x) * 0.5,
            (minBound.y + maxBound.y) * 0.5,
            0
        )
        node.position = position
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        node.constraints = [billboard]
        return node
    }
}

/// Shared Inspector section for panning, zooming, and editing the mathematical coordinate range
/// inside the 3D Plot Box without altering the cube's regular 1:1:1 geometry.
struct SpacePlotBoxInspectorSection: View {
    @Binding var mathBounds: SpacePlotBoxMathBounds
    let onResetBounds: () -> Void

    @State private var xMinText = ""
    @State private var xMaxText = ""
    @State private var yMinText = ""
    @State private var yMaxText = ""
    @State private var zMinText = ""
    @State private var zMaxText = ""

    var body: some View {
        InspectorSection("绘制盒坐标范围") {
            DomainRangeInputRow(
                axis: "X",
                lowerText: $xMinText,
                upperText: $xMaxText,
                lowerAccessibilityLabel: "Plot box X minimum",
                upperAccessibilityLabel: "Plot box X maximum",
                onSubmit: applyTypedBounds
            )
            DomainRangeInputRow(
                axis: "Y",
                lowerText: $yMinText,
                upperText: $yMaxText,
                lowerAccessibilityLabel: "Plot box Y minimum",
                upperAccessibilityLabel: "Plot box Y maximum",
                onSubmit: applyTypedBounds
            )
            DomainRangeInputRow(
                axis: "Z",
                lowerText: $zMinText,
                upperText: $zMaxText,
                lowerAccessibilityLabel: "Plot box Z minimum",
                upperAccessibilityLabel: "Plot box Z maximum",
                onSubmit: applyTypedBounds
            )

            HStack(spacing: 6) {
                Button {
                    mathBounds.zoom(factor: 0.8)
                } label: {
                    Label("放大范围", systemImage: "plus.magnifyingglass")
                }
                .help("缩小数学坐标跨度（物体在盒内放大）")

                Button {
                    mathBounds.zoom(factor: 1.25)
                } label: {
                    Label("缩小范围", systemImage: "minus.magnifyingglass")
                }
                .help("扩大数学坐标跨度（物体在盒内缩小）")

                Button("重置", action: onResetBounds)
            }
            .controlSize(.small)

            HStack(spacing: 4) {
                Text("平移:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("-X") { mathBounds.pan(deltaNormalized: SIMD3(-0.2, 0, 0)) }
                Button("+X") { mathBounds.pan(deltaNormalized: SIMD3( 0.2, 0, 0)) }
                Button("-Y") { mathBounds.pan(deltaNormalized: SIMD3(0, -0.2, 0)) }
                Button("+Y") { mathBounds.pan(deltaNormalized: SIMD3(0,  0.2, 0)) }
                Button("-Z") { mathBounds.pan(deltaNormalized: SIMD3(0, 0, -0.2)) }
                Button("+Z") { mathBounds.pan(deltaNormalized: SIMD3(0, 0,  0.2)) }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .onAppear(perform: syncTextsFromBounds)
        .onChange(of: mathBounds) { _, _ in
            syncTextsFromBounds()
        }
    }

    private func syncTextsFromBounds() {
        xMinText = format(mathBounds.xRange.lowerBound)
        xMaxText = format(mathBounds.xRange.upperBound)
        yMinText = format(mathBounds.yRange.lowerBound)
        yMaxText = format(mathBounds.yRange.upperBound)
        zMinText = format(mathBounds.zRange.lowerBound)
        zMaxText = format(mathBounds.zRange.upperBound)
    }

    private func applyTypedBounds() {
        guard let xMin = Double(xMinText), let xMax = Double(xMaxText), xMin < xMax,
              let yMin = Double(yMinText), let yMax = Double(yMaxText), yMin < yMax,
              let zMin = Double(zMinText), let zMax = Double(zMaxText), zMin < zMax else {
            syncTextsFromBounds()
            return
        }
        mathBounds = SpacePlotBoxMathBounds(
            xRange: xMin...xMax,
            yRange: yMin...yMax,
            zRange: zMin...zMax
        )
    }

    private func format(_ value: Double) -> String {
        if abs(value.rounded() - value) < 1e-6 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.3g", value)
    }
}
#endif
