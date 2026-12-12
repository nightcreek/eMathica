import CanvasCore
import Foundation
import Testing

@Suite("Canvas 3D camera configuration")
struct CanvasCameraConfigurationTests {
    private func configuration(
        position: CanvasPoint3D = .init(x: 4, y: 3, z: 2),
        target: CanvasPoint3D = .init(x: 0, y: 0, z: 0),
        up: CanvasVector3D = .init(x: 0, y: 1, z: 0),
        fieldOfView: Double = 50
    ) throws -> CanvasCameraConfiguration3D {
        try CanvasCameraConfiguration3D(
            position: position,
            target: target,
            upDirection: up,
            verticalFieldOfViewDegrees: fieldOfView
        )
    }

    @Test func normalizesUpDirectionAndRoundTripsCodableValue() throws {
        let value = try configuration(up: .init(x: 0, y: 5, z: 0))
        #expect(value.upDirection == .init(x: 0, y: 1, z: 0))

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(value)
        let decoded = try JSONDecoder().decode(CanvasCameraConfiguration3D.self, from: bytes)
        #expect(decoded == value)
    }

    @Test func rejectsDegeneratePoseAndFieldOfView() {
        #expect(throws: CanvasPresentationError.invalidCameraConfiguration) {
            try configuration(position: .init(x: 1, y: 2, z: 3), target: .init(x: 1, y: 2, z: 3))
        }
        #expect(throws: CanvasPresentationError.invalidCameraConfiguration) {
            try configuration(up: .init(x: 4, y: 3, z: 2))
        }
        #expect(throws: CanvasPresentationError.invalidCameraConfiguration) {
            try configuration(fieldOfView: 180)
        }
        #expect(throws: CanvasPresentationError.invalidCameraConfiguration) {
            try configuration(fieldOfView: .nan)
        }
        #expect(throws: CanvasPresentationError.invalidCameraConfiguration) {
            try configuration(position: .init(x: .infinity, y: 0, z: 1))
        }
    }

    @Test func decodingRejectsInvalidConfiguration() throws {
        let malformed = Data(#"{"position":{"x":0,"y":0,"z":1},"target":{"x":0,"y":0,"z":0},"upDirection":{"x":0,"y":0,"z":4},"verticalFieldOfViewDegrees":50}"#.utf8)
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(CanvasCameraConfiguration3D.self, from: malformed)
        }
    }
}
