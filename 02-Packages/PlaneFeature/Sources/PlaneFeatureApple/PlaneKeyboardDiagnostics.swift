#if canImport(AppKit)
import Foundation

@MainActor
final class PlaneKeyboardDiagnostics {
    struct Snapshot: Codable {
        let notation: String
        let topLevel: String
        let caret: String
        let state: String
        let authoring: String
    }
    struct Entry: Codable {
        let sequence: Int
        let elapsedMs: Int
        let row: Int
        let phase: String
        let action: String
        let glyph: String?
        let keyCode: UInt16?
        let modifiers: [String]?
        let fallback: Bool?
        let handled: Bool?
        let before: Snapshot
        let after: Snapshot
    }
    private struct Export: Codable {
        let schemaVersion: Int
        let dropped: Int
        let events: [Entry]
    }

    var enabled: Bool
    private let limit: Int
    private var firstUptime = ProcessInfo.processInfo.systemUptime
    private var nextSequence = 1
    private var rows: [UUID:Int] = [:]
    private(set) var dropped = 0
    private(set) var entries: [Entry] = []

    init(enabled:Bool=false,limit:Int=320) {
        self.enabled=enabled
        self.limit=max(1,limit)
    }
    func clear() {
        entries.removeAll(keepingCapacity:true)
        rows.removeAll(keepingCapacity:true)
        firstUptime=ProcessInfo.processInfo.systemUptime
        nextSequence=1
        dropped=0
    }
    func append(row:UUID,phase:String,action:String,glyph:String?=nil,keyCode:UInt16?=nil,
                modifiers:[String]?=nil,fallback:Bool?=nil,handled:Bool?=nil,before:Snapshot,after:Snapshot) {
        guard enabled else { return }
        let index=rows[row] ?? rows.count+1
        rows[row]=index
        let ms=Int((ProcessInfo.processInfo.systemUptime-firstUptime)*1_000)
        if entries.count>=limit {
            entries.removeFirst()
            dropped+=1
        }
        entries.append(.init(sequence:nextSequence,elapsedMs:ms,row:index,phase:phase,
                             action:action,glyph:glyph,keyCode:keyCode,modifiers:modifiers,
                             fallback:fallback,handled:handled,before:before,after:after))
        nextSequence+=1
    }
    func dataForExport() throws -> Data {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        return try encoder.encode(Export(schemaVersion:1,dropped:dropped,events:entries))
    }
}
#endif
