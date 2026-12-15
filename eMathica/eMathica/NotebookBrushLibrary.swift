import Foundation
import Notebook

/// Local reusable presets. Strokes still embed their tips, so documents do not depend on this library.
actor NotebookBrushLibrary {
    nonisolated struct Entry: Identifiable, Codable, Sendable, Equatable {
        let id: UUID
        let name: String
        let style: NotebookCanvasStrokeStyle
    }

    nonisolated struct Imported: Sendable {
        let entry: Entry
        let entries: [Entry]
    }

    nonisolated enum Failure: LocalizedError, Equatable {
        case unavailable, invalidLibrary, full

        var errorDescription: String? {
            switch self {
            case .unavailable: "本机笔刷库不可用。"
            case .invalidLibrary: "无法读取本机笔刷库；现有文件未覆盖。"
            case .full: "本机笔刷库已满（最多 16 支）。"
            }
        }
    }

    nonisolated private struct Archive: Codable, Sendable {
        let schema: Int
        let entries: [Entry]
    }

    static let standard = NotebookBrushLibrary(root: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first?.appendingPathComponent(Bundle.main.bundleIdentifier ?? "eMathica", isDirectory: true)
        .appendingPathComponent("BrushPresets", isDirectory: true))
    static let capacity = 16
    static let maximumBytes = 512 * 1024

    private let root: URL?

    init(root: URL?) { self.root = root }

    func list() throws -> [Entry] {
        guard let root else { throw Failure.unavailable }
        let url = root.appendingPathComponent("presets.json", isDirectory: false)
        let file: FileHandle
        do { file = try FileHandle(forReadingFrom: url) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain
            && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) {
            return []
        }
        defer { try? file.close() }
        var bytes = Data()
        while let part = try file.read(upToCount: min(64 * 1024, Self.maximumBytes + 1 - bytes.count)), !part.isEmpty {
            bytes.append(part)
            guard bytes.count <= Self.maximumBytes else { throw Failure.invalidLibrary }
        }
        guard let archive = try? JSONDecoder().decode(Archive.self, from: bytes),
              archive.schema == 1, archive.entries.count <= Self.capacity,
              Set(archive.entries.map(\.id)).count == archive.entries.count,
              archive.entries.allSatisfy({ !$0.name.isEmpty && $0.name.count <= 48 && $0.style.tip != nil })
        else { throw Failure.invalidLibrary }
        return archive.entries
    }

    func add(name: String, style: NotebookCanvasStrokeStyle) throws -> Imported {
        guard style.tip != nil else { throw Failure.invalidLibrary }
        var entries = try list()
        if let existing = entries.first(where: { $0.style == style }) {
            return Imported(entry: existing, entries: entries)
        }
        guard entries.count < Self.capacity else { throw Failure.full }
        let cleanName = name.filter { !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = Entry(id: UUID(), name: cleanName.isEmpty ? "导入的笔刷" : String(cleanName.prefix(48)), style: style)
        entries.insert(entry, at: 0)
        try write(entries)
        return Imported(entry: entry, entries: entries)
    }

    func importFile(at url: URL) throws -> Imported {
        let brush = try NotebookBrushTipSource.read(at: url)
        return try add(name: brush.name, style: NotebookBrushStamp.style(for: brush))
    }

    func remove(id: UUID) throws -> [Entry] {
        let existing = try list()
        let remaining = existing.filter { $0.id != id }
        if remaining.count != existing.count { try write(remaining) }
        return remaining
    }

    private func write(_ entries: [Entry]) throws {
        guard let root else { throw Failure.unavailable }
        let bytes = try JSONEncoder().encode(Archive(schema: 1, entries: entries))
        guard bytes.count <= Self.maximumBytes else { throw Failure.full }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try bytes.write(to: root.appendingPathComponent("presets.json"), options: .atomic)
    }
}
