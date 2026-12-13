#if os(macOS)
import SceneKit
import SpaceFeature
@testable import SpaceFeatureApple
import Testing

@MainActor
struct SpaceSharedPlotBoxTests {
    @Test func sharedSceneBuilderPreservesSpaceDimensionsLabelsAndReferenceVisibility() {
        let config = SpacePlotBoxConfiguration(halfExtent: 2, aspectRatio: SIMD3(1, 2, 3))
        let box = SpacePlotBoxNodeBuilder.makePlotBoxNode(configuration: config, showsReferenceGeometry: false)
        #expect(box.name == SpacePlotBoxNodeBuilder.nodeName)
        func descendants(_ node: SCNNode) -> [SCNNode] {
            node.childNodes + node.childNodes.flatMap(descendants)
        }
        let children = descendants(box)
        let labels = children.compactMap { ($0.geometry as? SCNText)?.string as? String }
        #expect(Set(labels) == ["X", "Y", "Z"])
        let geometry = children.compactMap(\.geometry)
        func lineCount(_ geometries: [SCNGeometry]) -> Int {
            var count = 0
            for geometry in geometries {
                for element in geometry.elements where element.primitiveType == .line {
                    count += element.primitiveCount
                }
            }
            return count
        }
        let baseLineCount = lineCount(geometry)
        #expect(baseLineCount == 15)
        let hasExpectedBounds = geometry.contains {
            let (lo, hi) = $0.boundingBox
            return lo.x == -2 && hi.x == 2 && lo.y == -6 && hi.y == 6 && lo.z == -4 && hi.z == 4
        }
        #expect(hasExpectedBounds)
        let withGrid = SpacePlotBoxNodeBuilder.makePlotBoxNode(configuration: config, showsReferenceGeometry: true)
        let count = lineCount(descendants(withGrid).compactMap(\.geometry))
        #expect(count == 24)
    }
}
#endif
