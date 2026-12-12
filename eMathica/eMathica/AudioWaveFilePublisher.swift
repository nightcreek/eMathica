import AudioCreation
import Foundation

nonisolated struct AudioWaveFilePublication: Sendable, Equatable {
    let url: URL
    let byteCount: Int
    let sampleRate: Int
    let frameCount: Int
    let encoding: WaveFileArtifact.Encoding
}

nonisolated enum AudioWaveFilePublisherError: Error, Equatable, Sendable {
    case invalidFileURL
    case unsupportedExtension
    case cancelledBeforeWrite
    case writeFailed(String)
}

/// Host-side publication for already encoded WAVE artifacts.
/// The caller selects the destination and manages any security-scoped access.
nonisolated enum AudioWaveFilePublisher {
    static func publish(
        _ artifact: WaveFileArtifact,
        to destination: URL
    ) async throws -> AudioWaveFilePublication {
        guard destination.isFileURL else {
            throw AudioWaveFilePublisherError.invalidFileURL
        }
        guard ["wav", "wave"].contains(destination.pathExtension.lowercased()) else {
            throw AudioWaveFilePublisherError.unsupportedExtension
        }

        let standardizedURL = destination.standardizedFileURL
        let task = Task.detached(priority: .utility) {
            guard !Task.isCancelled else {
                throw AudioWaveFilePublisherError.cancelledBeforeWrite
            }
            do {
                try artifact.data.write(to: standardizedURL, options: .atomic)
            } catch {
                throw AudioWaveFilePublisherError.writeFailed(String(describing: error))
            }
            return AudioWaveFilePublication(
                url: standardizedURL,
                byteCount: artifact.data.count,
                sampleRate: artifact.sampleRate,
                frameCount: artifact.frameCount,
                encoding: artifact.encoding
            )
        }

        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
