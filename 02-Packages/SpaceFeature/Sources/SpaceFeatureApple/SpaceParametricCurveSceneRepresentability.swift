import Foundation
import SpaceFeature

/// Checks whether sampled curve segments remain visible after SceneKit's Float vertex conversion.
/// This is a presentation check only; it does not alter the mathematical samples.
enum SpaceParametricCurveSceneRepresentability {
    static func diagnostic(for mesh: SpaceParametricCurveMesh) -> String? {
        let scale = mesh.displayCoordinateScale
        guard scale.isFinite, scale > 0 else { return message }

        let displayed = mesh.vertices.map { point in
            SIMD3(point.x * scale, point.z * scale, point.y * scale)
        }
        guard displayed.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else {
            return message
        }

        for offset in stride(from: 0, to: mesh.segmentIndices.count, by: 2) {
            let firstIndex = Int(mesh.segmentIndices[offset])
            let secondIndex = Int(mesh.segmentIndices[offset + 1])
            guard displayed.indices.contains(firstIndex), displayed.indices.contains(secondIndex) else {
                return message
            }
            let first = displayed[firstIndex]
            let second = displayed[secondIndex]
            let firstFloat = SIMD3(Float(first.x), Float(first.y), Float(first.z))
            let secondFloat = SIMD3(Float(second.x), Float(second.y), Float(second.z))
            guard [firstFloat.x, firstFloat.y, firstFloat.z,
                   secondFloat.x, secondFloat.y, secondFloat.z].allSatisfy(\.isFinite) else {
                return message
            }
            if first != second, firstFloat == secondFloat {
                return message
            }
        }
        return nil
    }

    private static let message = "This curve exceeds the finite range or precision supported by the 3D display."
}
