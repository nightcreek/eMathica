import Foundation

public struct WaveFileArtifact: Sendable {
    public let data: Data
    public let sampleRate: Int
    public let frameCount: Int
    public let encoding: Encoding

    public enum Encoding: String, Sendable, Equatable {
        case ieeeFloat32Mono
    }
}
public enum WaveFileError: Error, Equatable, Sendable {
    case sizeExceedsRIFFLimit
    case sampleRateOutOfRange
}

/// Encodes an in-memory mono PCM value as RIFF/WAVE IEEE Float32. This does
/// not choose a destination URL or perform file I/O.
public enum WaveFileEncoder {
    public static func encode(_ pcm: PCMBuffer) throws -> WaveFileArtifact {
        guard pcm.sampleRate <= Int(UInt32.max),
              pcm.sampleRate <= Int(UInt32.max) / MemoryLayout<Float>.size else {
            throw WaveFileError.sampleRateOutOfRange
        }
        let sampleBytes = pcm.samples.count.multipliedReportingOverflow(by: MemoryLayout<Float>.size)
        guard !sampleBytes.overflow, sampleBytes.partialValue <= Int(UInt32.max) else {
            throw WaveFileError.sizeExceedsRIFFLimit
        }
        let riffPayloadBytes = 48.addingReportingOverflow(sampleBytes.partialValue)
        guard !riffPayloadBytes.overflow, riffPayloadBytes.partialValue <= Int(UInt32.max),
              pcm.samples.count <= Int(UInt32.max) else {
            throw WaveFileError.sizeExceedsRIFFLimit
        }

        var data = Data(capacity: 56 + sampleBytes.partialValue)
        data.append(contentsOf: "RIFF".utf8)
        appendLE(UInt32(riffPayloadBytes.partialValue), to: &data)
        data.append(contentsOf: "WAVEfmt ".utf8)
        appendLE(UInt32(16), to: &data) // WAVEFORMATEX fields only
        appendLE(UInt16(3), to: &data) // WAVE_FORMAT_IEEE_FLOAT
        appendLE(UInt16(1), to: &data) // mono
        appendLE(UInt32(pcm.sampleRate), to: &data)
        appendLE(UInt32(pcm.sampleRate * MemoryLayout<Float>.size), to: &data)
        appendLE(UInt16(MemoryLayout<Float>.size), to: &data)
        appendLE(UInt16(32), to: &data)
        data.append(contentsOf: "fact".utf8)
        appendLE(UInt32(4), to: &data)
        appendLE(UInt32(pcm.samples.count), to: &data)
        data.append(contentsOf: "data".utf8)
        appendLE(UInt32(sampleBytes.partialValue), to: &data)
        for sample in pcm.samples {
            appendLE(sample.bitPattern, to: &data)
        }
        return WaveFileArtifact(
            data: data, sampleRate: pcm.sampleRate, frameCount: pcm.frameCount,
            encoding: .ieeeFloat32Mono
        )
    }

    private static func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
}
