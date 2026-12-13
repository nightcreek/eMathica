#if os(macOS)
import AppKit
import SceneKit

/// Scene-only wireframe used by the Space and Plane viewports.
/// Domain-to-scene transforms stay with the consumer.
public struct SceneKitPlotBox {
    public enum Axis: Hashable { case x, depth, up }

    public let root: SCNNode
    public let elevation: SCNNode
    public let wireframe: SCNNode

    public static func make(
        name: String,
        halfExtents: SCNVector3,
        labels: (x: String, depth: String, up: String) = ("X", "Y", "Z"),
        reversesDepth: Bool = false,
        origin: SCNVector3 = SCNVector3Zero,
        originAxes: Set<Axis> = [],
        showsFloorGrid: Bool = true
    ) -> Self {
        let root = SCNNode()
        root.name = name
        let elevation = SCNNode()
        root.addChildNode(elevation)
        let hx = Float(halfExtents.x), hy = Float(halfExtents.y), hz = Float(halfExtents.z)
        let direction: Float = reversesDepth ? -1 : 1
        let near = -hz * direction, far = hz * direction

        let corners = [
            SCNVector3(-hx, -hy, -hz), SCNVector3(hx, -hy, -hz),
            SCNVector3(hx, -hy, hz), SCNVector3(-hx, -hy, hz),
            SCNVector3(-hx, hy, -hz), SCNVector3(hx, hy, -hz),
            SCNVector3(hx, hy, hz), SCNVector3(-hx, hy, hz),
        ]
        let wireColor = NSColor(calibratedWhite: 0.78, alpha: 0.48)
        root.addChildNode(makeLineNode(vertices: corners, indices: [0, 1, 1, 2, 2, 3, 3, 0], color: wireColor))
        let wireframe = makeLineNode(
            vertices: corners, indices: [4, 5, 5, 6, 6, 7, 7, 4, 0, 4, 1, 5, 2, 6, 3, 7], color: wireColor
        )
        elevation.addChildNode(wireframe)

        let xColor = NSColor(calibratedRed: 0.96, green: 0.36, blue: 0.36, alpha: 0.90)
        let depthColor = NSColor(calibratedRed: 0.34, green: 0.85, blue: 0.48, alpha: 0.90)
        let upColor = NSColor(calibratedRed: 0.38, green: 0.66, blue: 0.98, alpha: 0.90)
        let corner = SCNVector3(-hx, -hy, near)
        func edge(_ a: SCNVector3, _ b: SCNVector3, _ color: NSColor, in parent: SCNNode) {
            parent.addChildNode(makeLineNode(vertices: [a, b], indices: [0, 1], color: color))
        }
        edge(corner, SCNVector3(hx, -hy, near), xColor, in: root)
        edge(corner, SCNVector3(-hx, -hy, far), depthColor, in: root)
        edge(corner, SCNVector3(-hx, hy, near), upColor, in: elevation)

        let offset: Float = 0.22
        root.addChildNode(makeAxisLabel(labels.x, color: xColor, position: SCNVector3(hx+offset, -hy, near)))
        root.addChildNode(makeAxisLabel(labels.depth, color: depthColor,
            position: SCNVector3(-hx, -hy, far+direction*offset)))
        elevation.addChildNode(makeAxisLabel(labels.up, color: upColor, position: SCNVector3(-hx, hy+offset, near)))

        let ox = Float(origin.x), oy = Float(origin.y), oz = Float(origin.z)
        if originAxes.contains(.x) {
            edge(SCNVector3(-hx, oy, oz), SCNVector3(hx, oy, oz),
                 xColor.withAlphaComponent(0.55), in: root)
        }
        if originAxes.contains(.depth) {
            edge(SCNVector3(ox, oy, -hz), SCNVector3(ox, oy, hz),
                 depthColor.withAlphaComponent(0.55), in: root)
        }
        if originAxes.contains(.up) {
            edge(SCNVector3(ox, -hy, oz), SCNVector3(ox, hy, oz),
                 upColor.withAlphaComponent(0.55), in: elevation)
        }
        if showsFloorGrid {
            var grid: [SCNVector3] = []
            for i in 1..<4 {
                let t = Float(i) / 4
                let x = -hx + 2 * hx * t
                let z = -hz + 2 * hz * t
                grid += [SCNVector3(x, -hy, -hz), SCNVector3(x, -hy, hz),
                         SCNVector3(-hx, -hy, z), SCNVector3(hx, -hy, z)]
            }
            root.addChildNode(makeLineNode(vertices: grid, indices: grid.indices.map(UInt32.init),
                color: NSColor(calibratedWhite: 0.65, alpha: 0.16)))
        }
        return Self(root: root, elevation: elevation, wireframe: wireframe)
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

#endif
