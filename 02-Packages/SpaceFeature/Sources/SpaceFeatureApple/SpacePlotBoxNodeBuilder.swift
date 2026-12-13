#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import CanvasApple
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
        let half = configuration.sceneHalfExtents
        let transform = SpacePlotBoxCoordinateTransform(mathBounds: mathBounds, boxConfiguration: configuration)
        let origin = transform.scenePosition(for: SpacePoint3D(x: 0, y: 0, z: 0))
        var axes: Set<SceneKitPlotBox.Axis> = []
        if showsReferenceGeometry {
            if mathBounds.yRange.contains(0) && mathBounds.zRange.contains(0) { axes.insert(.x) }
            if mathBounds.xRange.contains(0) && mathBounds.zRange.contains(0) { axes.insert(.depth) }
            if mathBounds.xRange.contains(0) && mathBounds.yRange.contains(0) { axes.insert(.up) }
        }
        return SceneKitPlotBox.make(
            name: nodeName,
            halfExtents: SCNVector3(Float(half.x), Float(half.z), Float(half.y)),
            origin: SCNVector3(Float(origin.x), Float(origin.y), Float(origin.z)),
            originAxes: axes,
            showsFloorGrid: showsReferenceGeometry
        ).root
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
