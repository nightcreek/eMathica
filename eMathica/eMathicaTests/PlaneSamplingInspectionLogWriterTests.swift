import Foundation
import Testing
@testable import eMathica

struct PlaneSamplingInspectionLogWriterTests {
    @Test func appendsReadableJSONLinesAndReportsAppendSize() async throws {
        let (directory, url) = try makeLogURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = SamplingInspectionLogWriter(url: url)

        let receipt = try await writer.append([record(callID: "first", outcome: "success.value")])

        #expect(receipt.url == url)
        #expect(receipt.appendedByteCount > 0)
        #expect(receipt.truncatedExistingByteCount == 0)
        let lines = try jsonLines(at: url)
        #expect(lines.count == 1)
        #expect(lines.first?["callID"] as? String == "first")
        #expect(lines.first?["outcome"] as? String == "success.value")
    }

    @Test func readsCurrentLogBytesForUserSelectedExport() async throws {
        let (directory, url) = try makeLogURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = SamplingInspectionLogWriter(url: url)
        _ = try await writer.append([record(callID: "export", outcome: "success.value")])

        let exportedContents = try await writer.contentsForExport()

        #expect(exportedContents == (try Data(contentsOf: url)))
        #expect(String(decoding: exportedContents, as: UTF8.self).contains("\"callID\":\"export\""))
    }

    @Test func rotatesOnlyCompleteOldLinesAndReportsDroppedBytes() async throws {
        let (directory, url) = try makeLogURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let maximumFileSize = 256 * 1_024
        let writer = SamplingInspectionLogWriter(url: url, maximumFileSize: maximumFileSize)
        let oldRecords = (0..<500).map { record(callID: "old-\($0)", outcome: String(repeating: "a", count: 300)) }
        let newRecords = (0..<200).map { record(callID: "new-\($0)", outcome: String(repeating: "b", count: 300)) }
        _ = try await writer.append(oldRecords)

        let receipt = try await writer.append(newRecords)

        let data = try Data(contentsOf: url)
        #expect(data.count <= maximumFileSize)
        #expect(receipt.truncatedExistingByteCount > 0)
        #expect(receipt.appendedByteCount > 0)
        let lines = try jsonLines(at: url)
        #expect(lines.count > 0)
        #expect(lines.allSatisfy { $0["kind"] as? String == "samplePoint" })
        #expect(lines.contains { $0["callID"] as? String == "new-199" })
    }

    @Test func rejectsAppendLargerThanLogLimitWithoutChangingExistingHistory() async throws {
        let (directory, url) = try makeLogURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = SamplingInspectionLogWriter(url: url, maximumFileSize: 256 * 1_024)
        _ = try await writer.append([record(callID: "preserved", outcome: "success.value")])
        let previous = try Data(contentsOf: url)
        var failed = false

        do {
            _ = try await writer.append([
                record(callID: "too-large", outcome: String(repeating: "x", count: 300_000))
            ])
        } catch {
            failed = true
        }

        #expect(failed)
        #expect(try Data(contentsOf: url) == previous)
    }

    @Test func reportsReadFailureInsteadOfReplacingAnUnreadableLogPath() async throws {
        let (directory, url) = try makeLogURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let writer = SamplingInspectionLogWriter(url: url)
        var failed = false

        do {
            _ = try await writer.append([record(callID: "preserve-directory", outcome: "success.value")])
        } catch {
            failed = true
        }

        var isDirectory = ObjCBool(false)
        #expect(failed)
        #expect(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
    }

    private func makeLogURL() throws -> (directory: URL, file: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaneSamplingInspectionLogTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (directory, directory.appendingPathComponent("inspection.log"))
    }

    private func jsonLines(at url: URL) throws -> [[String: Any]] {
        let content = try String(contentsOf: url, encoding: .utf8)
        return try content.split(separator: "\n").map { line in
            let value = try JSONSerialization.jsonObject(with: Data(line.utf8))
            guard let object = value as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return object
        }
    }

    private func record(callID: String, outcome: String) -> SamplingInspectionLogRecord {
        SamplingInspectionLogRecord(
            timestamp: "2026-11-18T00:00:00Z",
            sessionID: "session",
            callID: callID,
            kind: "samplePoint",
            generationID: nil,
            parameter: 1,
            sampleX: 1,
            sampleY: 1,
            outcome: outcome,
            lower: nil,
            midpoint: nil,
            upper: nil,
            deviation: nil,
            tolerance: nil,
            decision: nil,
            status: nil,
            evaluationCount: nil,
            refinementCount: nil,
            observationCount: nil,
            omittedObservationCount: nil,
            samplingPlan: nil
        )
    }
}
