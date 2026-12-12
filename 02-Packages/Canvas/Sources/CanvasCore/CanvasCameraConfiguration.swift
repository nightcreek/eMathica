import Foundation

/// A point in a host-selected three-dimensional presentation coordinate frame.
public struct CanvasPoint3D: Hashable, Sendable, Codable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// A direction in a host-selected three-dimensional presentation coordinate frame.
public struct CanvasVector3D: Hashable, Sendable, Codable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// A perspective camera pose that can be restored independently of any platform renderer.
/// Coordinates are presentation values; they do not transform mathematical objects.
public struct CanvasCameraConfiguration3D: Hashable, Sendable, Codable {
    public let position: CanvasPoint3D
    public let target: CanvasPoint3D
    /// Normalized preferred up direction. It must not be parallel to the view direction.
    public let upDirection: CanvasVector3D
    public let verticalFieldOfViewDegrees: Double

    public init(
        position: CanvasPoint3D,
        target: CanvasPoint3D,
        upDirection: CanvasVector3D,
        verticalFieldOfViewDegrees: Double
    ) throws {
        let view = CanvasVector3D(
            x: target.x - position.x,
            y: target.y - position.y,
            z: target.z - position.z
        )
        guard [position.x, position.y, position.z, target.x, target.y, target.z,
               view.x, view.y, view.z, upDirection.x, upDirection.y, upDirection.z]
                .allSatisfy(\.isFinite),
              let normalizedView = Self.normalized(view),
              let normalizedUp = Self.normalized(upDirection),
              verticalFieldOfViewDegrees.isFinite,
              (0..<180).contains(verticalFieldOfViewDegrees),
              Self.absDot(normalizedView, normalizedUp) < 0.999_999 else {
            throw CanvasPresentationError.invalidCameraConfiguration
        }
        self.position = position
        self.target = target
        self.upDirection = CanvasVector3D(
            x: normalizedUp.x,
            y: normalizedUp.y,
            z: normalizedUp.z
        )
        self.verticalFieldOfViewDegrees = verticalFieldOfViewDegrees
    }

    private enum CodingKeys: String, CodingKey {
        case position, target, upDirection, verticalFieldOfViewDegrees
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                position: values.decode(CanvasPoint3D.self, forKey: .position),
                target: values.decode(CanvasPoint3D.self, forKey: .target),
                upDirection: values.decode(CanvasVector3D.self, forKey: .upDirection),
                verticalFieldOfViewDegrees: values.decode(Double.self, forKey: .verticalFieldOfViewDegrees)
            )
        } catch {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Invalid 3D camera configuration"
            ))
        }
    }

    private static func normalized(_ vector: CanvasVector3D) -> CanvasVector3D? {
        let scale = max(abs(vector.x), abs(vector.y), abs(vector.z))
        guard scale.isFinite, scale > 0 else { return nil }
        let x = vector.x / scale
        let y = vector.y / scale
        let z = vector.z / scale
        let length = sqrt(x * x + y * y + z * z)
        guard length.isFinite, length > 0 else { return nil }
        return CanvasVector3D(x: x / length, y: y / length, z: z / length)
    }

    private static func absDot(_ lhs: CanvasVector3D, _ rhs: CanvasVector3D) -> Double {
        abs(lhs.x * rhs.x + lhs.y * rhs.y + lhs.z * rhs.z)
    }
}
