import DocumentModel
import DocumentRuntime
import Foundation
import Formula
import Notebook
import UniformTypeIdentifiers
import zlib

/// Imports bounded Writer text and native formula structures. Nothing is unpacked to disk.
nonisolated enum NotebookODTFileImport {
    static let pickerTypes = [UTType(filenameExtension: "odt")].compactMap { $0 }
    static let maximumArchiveBytes = 8 * 1024 * 1024

    enum Failure: LocalizedError, Equatable {
        case invalidPackage, tooLarge, unsupportedBody
        var errorDescription: String? {
            switch self {
            case .invalidPackage: "只能导入未加密、结构完整的 ODT 文字文档。"
            case .tooLarge: "ODT 文档或正文超出了导入大小限制。"
            case .unsupportedBody: "此 ODT 包含尚不支持的文字、公式或对象结构，未导入。"
            }
        }
    }

    static func accepts(_ source: URL) -> Bool { source.isFileURL && source.pathExtension.lowercased() == "odt" }

    static func insert(at source: URL, into session: NotebookWorkspaceEditingSession,
                       pageID: NotebookPageID, transform: NotebookCanvasTransform, zIndex: Int,
                       basedOn basis: DocumentCallbackBasis) async throws -> NotebookWorkspaceEditingState {
        let sourceRows: [[WriterSegment]]
        do {
            sourceRows = try readWriterSegments(at: source)
        } catch NotebookODFTextImport.Failure.tooLarge {
            throw Failure.tooLarge
        } catch is NotebookODFTextImport.Failure {
            throw Failure.unsupportedBody
        }
        // Notebook authors text and formulas as ordered paragraph rows. Inline
        // source formulas become native, separately laid-out rows, never images.
        let paragraphs: [NotebookTextParagraph] = sourceRows.flatMap { row in
            row.map { segment in
                switch segment {
                case .text(let value): .init(runs: [.init(text: value)])
                case .formula(let formula): .init(formula: formula)
                }
            }
        }
        try Task.checkCancellation()
        let state = await session.state()
        guard let page = state.snapshot.content.page(id: pageID) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        let object = NotebookCanvasObject(transform: transform, zIndex: zIndex,
                                          content: .text(.init(paragraphs: paragraphs)))
        return try await session.commit(state.snapshot.content.replacingPage(page.insertingCanvasObject(object)),
                                        basedOn: basis)
    }

    enum WriterSegment: Sendable, Equatable { case text(String), formula(Formula) }

    /// Reads the source order completely before the caller can publish any edits.
    static func readWriterSegments(at source: URL) throws -> [[WriterSegment]] {
        let (zip, entries) = try openPackage(at: source)
        guard let content = entries["content.xml"] else { throw Failure.invalidPackage }
        let xml = try zip.read(content, named: "content.xml", limit: NotebookODFTextImport.maximumXMLBytes)
        let parsed = try NotebookODFTextImport.parseSegments(xml, allowsFormulas: true)
        var budget = xml.count
        return try parsed.map { paragraph in
            try paragraph.map { segment in
                try Task.checkCancellation()
                switch segment {
                case .text(let text): return .text(text)
                case .formulaMember(let path):
                    guard let entry = entries[path] else { throw Failure.invalidPackage }
                    guard entry.size <= 512 * 1024 - budget else { throw Failure.tooLarge }
                    budget += entry.size
                    let math = try zip.read(entry, named: path, limit: 64 * 1024)
                    guard let notation = String(data: math, encoding: .utf8) else { throw Failure.unsupportedBody }
                    do { return .formula(try Formula(presentationMathML: notation)) }
                    catch { throw Failure.unsupportedBody }
                }
            }
        }
    }

    static func readContent(at source: URL) throws -> Data {
        let (zip, entries) = try openPackage(at: source)
        guard let xml = entries["content.xml"] else { throw Failure.invalidPackage }
        return try zip.read(xml, named: "content.xml", limit: NotebookODFTextImport.maximumXMLBytes)
    }

    static func readPresentationContent(at source: URL, limit: Int) throws -> Data {
        let (zip, entries) = try openPackage(at: source, format: .presentation)
        guard let xml = entries["content.xml"] else { throw Failure.invalidPackage }
        return try zip.read(xml, named: "content.xml", limit: limit)
    }

    private enum PackageFormat {
        case text, presentation

        var fileExtension: String { self == .text ? "odt" : "odp" }
        var mimeType: String {
            self == .text ? "application/vnd.oasis.opendocument.text" : "application/vnd.oasis.opendocument.presentation"
        }
    }

    private static func openPackage(at source: URL, format: PackageFormat = .text) throws -> (ZIP, [String: ZIP.Entry]) {
        guard source.isFileURL, source.pathExtension.lowercased() == format.fileExtension else {
            throw Failure.invalidPackage
        }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure.invalidPackage
        }
        let file = try FileHandle(forReadingFrom: source)
        defer { try? file.close() }
        var bytes = Data()
        while let block = try file.read(upToCount: min(65_536, maximumArchiveBytes + 1 - bytes.count)), !block.isEmpty {
            bytes.append(block)
            guard bytes.count <= maximumArchiveBytes else { throw Failure.tooLarge }
            try Task.checkCancellation()
        }
        let zip = ZIP(bytes: [UInt8](bytes))
        let entries = try zip.entries()
        guard let type = entries["mimetype"],
              type.offset == 0, type.method == 0,
              try zip.read(type, named: "mimetype", limit: 128) == Data(format.mimeType.utf8)
        else { throw Failure.invalidPackage }
        return (zip, entries)
    }

    private struct ZIP {
        struct Entry {
            let offset, method, flags, packed, size, crc, directory: Int
        }
        let bytes: [UInt8]

        func entries() throws -> [String: Entry] {
            // Initial bounded subset: single disk, no archive comment and no ZIP64.
            let end = bytes.count - 22
            guard end >= 0, u32(end) == 0x06054b50, u16(end+4) == 0,
                  u16(end+6) == 0, u16(end+20) == 0,
                  u16(end+8) == u16(end+10) else { throw Failure.invalidPackage }
            let count = u16(end+10), size = u32(end+12), start = u32(end+16)
            guard (1...128).contains(count), start + size == end else { throw Failure.invalidPackage }
            var next = start
            var result: [String: Entry] = [:]
            var offsets: Set<Int> = []
            for _ in 0..<count {
                try Task.checkCancellation()
                guard next + 46 <= end, u32(next) == 0x02014b50 else { throw Failure.invalidPackage }
                let nameStart = next + 46
                let nameEnd = nameStart + u16(next+28)
                let after = nameEnd + u16(next+30) + u16(next+32)
                let offset = u32(next+42), flags = u16(next+8)
                guard after <= end, nameStart < nameEnd, nameEnd-nameStart <= 256,
                      u16(next+34) == 0, flags & ~0x080e == 0,
                      offset + 30 <= start, offsets.insert(offset).inserted,
                      let name = String(bytes: bytes[nameStart..<nameEnd], encoding: .utf8),
                      name.utf8.allSatisfy({ (32...126).contains($0) }), !name.hasPrefix("/"),
                      !name.contains("\\"), !name.contains(":"), !name.contains("//"),
                      !name.split(separator: "/").contains(".."), !name.split(separator: "/").contains("."),
                      result[name] == nil else { throw Failure.invalidPackage }
                let mode = (u32(next+38) >> 16) & 0xf000
                guard mode == 0 || mode == 0x8000 || (mode == 0x4000 && name.hasSuffix("/")) else {
                    throw Failure.invalidPackage
                }
                result[name] = Entry(offset: offset, method: u16(next+10), flags: flags,
                    packed: u32(next+20), size: u32(next+24), crc: u32(next+16), directory: start)
                next = after
            }
            guard next == end else { throw Failure.invalidPackage }
            return result
        }

        func read(_ entry: Entry, named name: String, limit: Int) throws -> Data {
            guard entry.size <= limit else { throw Failure.tooLarge }
            let p = entry.offset
            let nameEnd = p + 30 + u16(p+26)
            let start = nameEnd + u16(p+28)
            let end = start + entry.packed
            guard u32(p) == 0x04034b50, u16(p+6) == entry.flags, u16(p+8) == entry.method,
                  end <= entry.directory, bytes[(p+30)..<nameEnd].elementsEqual(name.utf8) else {
                throw Failure.invalidPackage
            }
            if entry.flags & 8 == 0 {
                guard u32(p+14) == entry.crc, u32(p+18) == entry.packed, u32(p+22) == entry.size else {
                    throw Failure.invalidPackage
                }
            } else {
                // A ZIP data descriptor may optionally include its magic number.
                let descriptor = end + 4 <= entry.directory && u32(end) == 0x08074b50 ? end + 4 : end
                guard descriptor + 12 <= entry.directory, u32(descriptor) == entry.crc,
                      u32(descriptor+4) == entry.packed, u32(descriptor+8) == entry.size else {
                    throw Failure.invalidPackage
                }
            }
            let input = Array(bytes[start..<end])
            let output: [UInt8]
            switch entry.method {
            case 0: output = input
            case 8: output = try inflateRaw(input, size: entry.size)
            default: throw Failure.invalidPackage
            }
            guard output.count == entry.size,
                  output.withUnsafeBufferPointer({ crc32(0, $0.baseAddress, UInt32($0.count)) }) == UInt(entry.crc)
            else { throw Failure.invalidPackage }
            return Data(output)
        }

        private func inflateRaw(_ input: [UInt8], size: Int) throws -> [UInt8] {
            var stream = z_stream()
            guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                throw Failure.invalidPackage
            }
            defer { inflateEnd(&stream) }
            var compressed = input
            var output = [UInt8](repeating: 0, count: size + 1)
            let status = compressed.withUnsafeMutableBufferPointer { source in
                output.withUnsafeMutableBufferPointer { target in
                    stream.next_in = source.baseAddress
                    stream.avail_in = UInt32(source.count)
                    stream.next_out = target.baseAddress
                    stream.avail_out = UInt32(target.count)
                    return inflate(&stream, Z_FINISH)
                }
            }
            guard status == Z_STREAM_END, stream.total_out == UInt(size), stream.avail_in == 0 else {
                throw Failure.invalidPackage
            }
            return Array(output.prefix(size))
        }

        private func u16(_ p: Int) -> Int { Int(bytes[p]) | Int(bytes[p+1]) << 8 }
        private func u32(_ p: Int) -> Int { u16(p) | u16(p+2) << 16 }
    }
}
