import AudioCreation
import AudioPlayback
import Foundation
import Testing
@testable import eMathica

struct AudioWaveFilePublisherTests {
    @MainActor @Test func defaultPlaybackEnginePreparesFloatWaveWithoutStartingPlayback() throws {
        let pcm = try PCMBuffer(sampleRate: 8_000, samples: [0, 0.25, -0.25, 0])
        let artifact = try WaveFileEncoder.encode(pcm)
        let asset = try PlaybackAsset(data: artifact.data)
        let controller = AudioPlaybackController()

        let prepared = try controller.prepare(asset)

        #expect(prepared.assetID == asset.id)
        #expect(prepared.status == .prepared)
        #expect(abs(prepared.duration - 4.0 / 8_000.0) < 1e-6)
        #expect(prepared.currentTime == 0)
        #expect(controller.snapshot().status == .prepared)
        _ = controller.stop()
    }

    @Test func publishesEncodedWaveToHostSelectedDestination() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let pcm = try PCMBuffer(sampleRate: 48_000, samples: [0, 0.5, -0.5, 0])
        let artifact = try WaveFileEncoder.encode(pcm)
        let destination = directory.appendingPathComponent("render.wav")

        let publication = try await AudioWaveFilePublisher.publish(artifact, to: destination)

        #expect(publication.url == destination.standardizedFileURL)
        #expect(publication.byteCount == artifact.data.count)
        #expect(publication.sampleRate == 48_000)
        #expect(publication.frameCount == 4)
        #expect(publication.encoding == .ieeeFloat32Mono)
        #expect(try Data(contentsOf: destination) == artifact.data)
    }

    @Test func rejectsDestinationWithoutWaveExtension() async throws {
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let artifact = try WaveFileEncoder.encode(
            PCMBuffer(sampleRate: 44_100, samples: [0])
        )

        do {
            _ = try await AudioWaveFilePublisher.publish(artifact, to: destination)
            Issue.record("Expected an unsupported-extension error.")
        } catch let error as AudioWaveFilePublisherError {
            #expect(error == .unsupportedExtension)
        }
    }

    @Test func atomicallyReplacesSelectedWaveDestination() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let destination = directory.appendingPathComponent("render.WAVE")
        try Data("old file".utf8).write(to: destination)
        let artifact = try WaveFileEncoder.encode(
            PCMBuffer(sampleRate: 44_100, samples: [0.25, -0.25])
        )

        _ = try await AudioWaveFilePublisher.publish(artifact, to: destination)

        #expect(try Data(contentsOf: destination) == artifact.data)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["render.WAVE"])
    }
}
