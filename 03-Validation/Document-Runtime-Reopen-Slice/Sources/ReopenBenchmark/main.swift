import DocumentModel
import DocumentRuntime
import Foundation
import Formula
import MathSemantics
import MemorySampler
import Notebook
import Persistence
import ReopenSupport

func pool<T>(_ body: () throws -> T) rethrows -> T {
    #if canImport(ObjectiveC)
    return try autoreleasepool(invoking: body)
    #else
    return try body()
    #endif
}

func emit<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    print(String(decoding: try encoder.encode(value), as: UTF8.self))
}

func fingerprint(_ bytes: [UInt8]) -> String {
    var value: UInt64 = 14695981039346656037
    for byte in bytes { value = (value ^ UInt64(byte)) &* 1099511628211 }
    return String(value, radix: 16)
}

struct Proof: Codable, Equatable {
    let document: String
    let revision: UInt64
    let blockIDs: [String]
    let notebook: String
    let expression: String
}

func proof(_ snapshot: DocumentSnapshot<TypedPartitions>) throws -> Proof {
    let payloads = try ReopenComparison.encode(snapshot.content)
    return Proof(document: snapshot.documentID.rawValue.uuidString, revision: snapshot.revision.rawValue,
                 blockIDs: snapshot.content.notebook.blocks.map { $0.id.rawValue.uuidString },
                 notebook: fingerprint(payloads[0].bytes), expression: fingerprint(payloads[1].bytes))
}

@inline(never) func consume(_ value: NotebookContent) -> Int { value.blocks.count + (value.blocks.first?.formula?.content.count ?? 0) }
@inline(never) func consume(_ value: Expr) -> Int {
    switch value {
    case .number(let n): return Int(truncatingIfNeeded: n.numerator)
    case .pi: return 1
    case .symbol(let symbol): return symbol.name.utf8.count
    case .unary, .sine, .cosine: return 2
    case .binary: return 3
    }
}

struct Timing: Encodable {
    let operation: String
    let medianNS: Double
    let p95NS: Double
    let samples: Int
    let batch: Int
    let checksum: Int
}

func time(_ name: String, batch: Int = 1, _ action: () throws -> Int) throws -> Timing {
    var checksum = 0
    for _ in 0..<3 { checksum &+= try pool(action) }
    var values: [Double] = []
    for _ in 0..<21 {
        let start = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<batch { checksum &+= try pool(action) }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        values.append(Double(elapsed) / Double(batch))
    }
    values.sort()
    return Timing(operation: name, medianNS: values[10], p95NS: values[19], samples: 21, batch: batch, checksum: checksum)
}

struct TimingReport: Encodable {
    let mode: String
    let blocks: Int
    let archiveBytes: Int
    let notebookPayloadBytes: Int
    let expressionPayloadBytes: Int
    let timings: [Timing]
}

func benchmark(_ url: URL, mode: String) throws {
    let bytes = Array(try Data(contentsOf: url))
    let encoded = try SnapshotArchive.decode(bytes)
    let typed = try ReopenComparison.typedSnapshot(encoded)
    var timings: [Timing] = []
    if mode == "A" {
        timings.append(try time("activeReadNotebook") { consume(try FixtureCodecs.notebook.decode(encoded.content[0])) })
        timings.append(try time("activeReadExpr") { consume(try FixtureCodecs.expression.decode(encoded.content[1])) })
        for notebook in [true, false] {
            timings.append(try time(notebook ? "runtimeFormulaEdit" : "runtimeExprEdit") {
                var history = DocumentHistory(restoring: encoded)
                let candidate = try ReopenComparison.editBytes(encoded, notebook: notebook)
                return Int(try history.commit(candidate, basedOn: encoded.revision).revision.rawValue)
            })
        }
        let candidate = try ReopenComparison.editBytes(encoded, notebook: true)
        timings.append(try time("snapshotPublication", batch: 50) {
            var history = DocumentHistory(restoring: encoded)
            return Int(try history.commit(candidate, basedOn: encoded.revision).revision.rawValue)
        })
        timings.append(try time("archiveSave") { try SnapshotArchive.encode(encoded).count })
        timings.append(try time("reopenDecode") { try SnapshotArchive.decode(bytes).content.count })
    } else if mode == "C" {
        let hybrid = DocumentSnapshot(documentID: encoded.documentID, revision: encoded.revision, content: try HybridPartitions(decoding: encoded.content))
        timings.append(try time("activeReadNotebook", batch: 100) { consume(hybrid.content.known.notebook) })
        timings.append(try time("activeReadExpr", batch: 100) { consume(hybrid.content.known.expression) })
        timings.append(try time("runtimeFormulaEdit") {
            var history = DocumentHistory(restoring: hybrid)
            return Int(try history.commit(hybrid.content.editingFirstFormula(), basedOn: hybrid.revision).revision.rawValue)
        })
        timings.append(try time("runtimeExprEdit", batch: 50) {
            var history = DocumentHistory(restoring: hybrid)
            return Int(try history.commit(hybrid.content.editingExpression(), basedOn: hybrid.revision).revision.rawValue)
        })
        let candidate = try hybrid.content.editingFirstFormula()
        timings.append(try time("snapshotPublication", batch: 50) {
            var history = DocumentHistory(restoring: hybrid)
            return Int(try history.commit(candidate, basedOn: hybrid.revision).revision.rawValue)
        })
        timings.append(try time("archiveSave") {
            try SnapshotArchive.encode(DocumentSnapshot(documentID: hybrid.documentID, revision: hybrid.revision, content: hybrid.content.encoded())).count
        })
        timings.append(try time("reopenDecode") {
            consume(try HybridPartitions(decoding: SnapshotArchive.decode(bytes).content).known.notebook)
        })
    } else {
        timings.append(try time("activeReadNotebook", batch: 100) { consume(typed.content.notebook) })
        timings.append(try time("activeReadExpr", batch: 100) { consume(typed.content.expression) })
        timings.append(try time("runtimeFormulaEdit") {
            var history = DocumentHistory(restoring: typed)
            return Int(try history.commit(typed.content.editingFirstFormula(), basedOn: typed.revision).revision.rawValue)
        })
        timings.append(try time("runtimeExprEdit", batch: 50) {
            var history = DocumentHistory(restoring: typed)
            return Int(try history.commit(typed.content.editingExpression(), basedOn: typed.revision).revision.rawValue)
        })
        let candidate = try typed.content.editingFirstFormula()
        timings.append(try time("snapshotPublication", batch: 50) {
            var history = DocumentHistory(restoring: typed)
            return Int(try history.commit(candidate, basedOn: typed.revision).revision.rawValue)
        })
        timings.append(try time("archiveSave") { try SnapshotArchive.encode(ReopenComparison.encodedSnapshot(typed)).count })
        timings.append(try time("reopenDecode") { consume(try ReopenComparison.typedSnapshot(SnapshotArchive.decode(bytes)).content.notebook) })
    }
    // Same semantic-ready scope for all candidates: both real typed payloads decoded.
    timings.append(try time("reopenTypedReady") {
        consume(try ReopenComparison.typedSnapshot(SnapshotArchive.decode(bytes)).content.notebook)
    })
    timings.append(try time("formulaTransformOnly") { consume(try typed.content.editingFirstFormula().notebook) })
    timings.append(try time("encodeNotebook") { try FixtureCodecs.notebook.encode(typed.content.notebook).bytes.count })
    timings.append(try time("encodeExpr") { try FixtureCodecs.encodeExpression(typed.content.expression).bytes.count })
    timings.append(try time("encodeEnvelopeOnly") { try SnapshotArchive.encode(encoded).count })
    timings.append(try time("decodeEnvelopeOnly") { try SnapshotArchive.decode(bytes).content.count })
    try emit(TimingReport(mode: mode, blocks: typed.content.notebook.blocks.count, archiveBytes: bytes.count,
                         notebookPayloadBytes: encoded.content[0].bytes.count, expressionPayloadBytes: encoded.content[1].bytes.count, timings: timings))
}

struct MemoryPoint: Encodable {
    let stage: String
    let liveHeapBytes: UInt64
    let residentBytes: UInt64
    let processPeakResidentBytes: UInt64
}
func memoryPoint(_ stage: String) -> MemoryPoint {
    let sample = reopen_memory_sample()
    return MemoryPoint(stage: stage, liveHeapBytes: sample.live_heap, residentBytes: sample.resident, processPeakResidentBytes: sample.peak_resident)
}
struct MemoryReport: Encodable { let mode: String; let archiveBytes: Int; let points: [MemoryPoint] }

func memory(_ url: URL, mode: String) throws {
    // Warm shared libraries/codec paths using the same tiny fixture in every fresh process.
    try pool {
        let small = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: try ReopenComparison.fixture(blocks: 1, terms: 1))
        _ = try ReopenComparison.typedSnapshot(SnapshotArchive.decode(SnapshotArchive.encode(ReopenComparison.encodedSnapshot(small))))
    }
    var points = [memoryPoint("baseline")]
    var raw: [UInt8]? = try pool { Array(try Data(contentsOf: url)) }
    let archiveBytes = raw!.count
    points.append(memoryPoint("archiveBuffer"))
    var encoded: DocumentSnapshot<[PartitionPayload]>? = try SnapshotArchive.decode(raw!)
    points.append(memoryPoint("envelopeAndInputCoexist"))
    if mode == "A" {
        raw = nil
        var history = DocumentHistory(restoring: encoded!)
        encoded = nil
        var snapshots = [history.current]
        points.append(memoryPoint("initialOpen"))
        let readChecksum = try pool {
            consume(try FixtureCodecs.notebook.decode(history.current.content[0])) + consume(try FixtureCodecs.expression.decode(history.current.content[1]))
        }
        precondition(readChecksum > 0)
        points.append(memoryPoint("activeReadPeak"))
        let s1 = try pool { try history.commit(ReopenComparison.editBytes(history.current, notebook: true), basedOn: history.current.revision) }
        snapshots.append(s1)
        points.append(memoryPoint("oneEditedSnapshot"))
        let s2 = try pool { try history.commit(ReopenComparison.editBytes(history.current, notebook: false), basedOn: history.current.revision) }
        snapshots.append(s2)
        points.append(memoryPoint("threeRetainedSnapshots"))
        let archive = try SnapshotArchive.encode(history.current)
        points.append(memoryPoint("archiveWithSnapshots"))
        withExtendedLifetime((snapshots, history, archive)) { }
    } else if mode == "C" {
        var decoded: DocumentSnapshot<HybridPartitions>? = try pool {
            DocumentSnapshot(documentID: encoded!.documentID, revision: encoded!.revision, content: try HybridPartitions(decoding: encoded!.content))
        }
        points.append(memoryPoint("typedAndEncodedCoexist"))
        raw = nil
        encoded = nil
        var history = DocumentHistory(restoring: decoded!)
        decoded = nil
        var snapshots = [history.current]
        points.append(memoryPoint("initialOpen"))
        if history.current.content.opaque.isEmpty {
            snapshots.append(try pool { try history.commit(history.current.content.editingFirstFormula(), basedOn: history.current.revision) })
            points.append(memoryPoint("oneEditedSnapshot"))
            snapshots.append(try history.commit(history.current.content.editingExpression(), basedOn: history.current.revision))
            points.append(memoryPoint("threeRetainedSnapshots"))
        }
        let archive = try pool {
            try SnapshotArchive.encode(DocumentSnapshot(documentID: history.current.documentID, revision: history.current.revision, content: history.current.content.encoded()))
        }
        points.append(memoryPoint("archiveWithSnapshots"))
        withExtendedLifetime((snapshots, history, archive)) { }
    } else {
        var decoded: DocumentSnapshot<TypedPartitions>? = try pool { try ReopenComparison.typedSnapshot(encoded!) }
        points.append(memoryPoint("typedAndEncodedCoexist"))
        raw = nil
        encoded = nil
        var history = DocumentHistory(restoring: decoded!)
        decoded = nil
        var snapshots = [history.current]
        points.append(memoryPoint("initialOpen"))
        snapshots.append(try pool { try history.commit(history.current.content.editingFirstFormula(), basedOn: history.current.revision) })
        points.append(memoryPoint("oneEditedSnapshot"))
        snapshots.append(try history.commit(history.current.content.editingExpression(), basedOn: history.current.revision))
        points.append(memoryPoint("threeRetainedSnapshots"))
        let archive = try pool { try SnapshotArchive.encode(ReopenComparison.encodedSnapshot(history.current)) }
        points.append(memoryPoint("archiveWithSnapshots"))
        withExtendedLifetime((snapshots, history, archive)) { }
    }
    try emit(MemoryReport(mode: mode, archiveBytes: archiveBytes, points: points))
}

let args = CommandLine.arguments
let command = args.count > 1 ? args[1] : "help"
do {
    switch command {
    case "seed":
        let url = URL(fileURLWithPath: args[2])
        let size = Int(args[3])!
        var history = DocumentHistory(content: try ReopenComparison.fixture(blocks: size, terms: size))
        try history.commit(history.current.content.editingFirstFormula(), basedOn: history.current.revision)
        try history.commit(history.current.content.editingExpression(), basedOn: history.current.revision)
        try ReopenComparison.write(history.current, to: url)
        try emit(proof(history.current))
    case "add-unknown":
        let url = URL(fileURLWithPath: args[2])
        let original = try SnapshotArchive.decode(Array(Data(contentsOf: url)))
        let unknown = PartitionPayload(identifier: "future", contentType: "future.type", version: 99, bytes: Array(repeating: 0xa5, count: 1_048_576))
        try Data(SnapshotArchive.encode(DocumentSnapshot(documentID: original.documentID, revision: original.revision, content: original.content + [unknown]))).write(to: URL(fileURLWithPath: args[3]))
    case "verify":
        let history = try ReopenComparison.reopen(URL(fileURLWithPath: args[2]))
        precondition(!history.canUndo && !history.canRedo)
        if args.count > 3 {
            try ReopenComparison.write(history.current, to: URL(fileURLWithPath: args[3]))
        }
        try emit(proof(history.current))
    case "timing": try benchmark(URL(fileURLWithPath: args[2]), mode: args[3])
    case "memory": try memory(URL(fileURLWithPath: args[2]), mode: args[3])
    default: print("seed PATH SIZE | verify PATH [REENCODED_PATH] | timing PATH A/B/C | memory PATH A/B/C | add-unknown SOURCE DESTINATION")
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
