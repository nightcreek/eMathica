import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookMediaFileStoreTests {
    @Test(arguments: [NotebookMediaKind.image, .pdf, .audio, .video])
    func embeddedMediaRoundTripsAndRejectsWrongKind(kind: NotebookMediaKind) async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NotebookMediaFileStore(rootURL: root)
        let payload = Data([0, 4, 32, 128, 255])

        let asset = try await store.create(data: payload, kind: kind)
        #expect(asset.kind == kind)
        #expect(asset.reference.provider == NotebookMediaFileStore.providerID)
        #expect(asset.reference.version != nil)
        #expect(await store.resolve(asset.reference, kind: kind) == .found(asset))

        let otherKind: NotebookMediaKind = kind == .video ? .image : .video
        guard case .failed(let reference, let diagnostic) = await store.resolve(asset.reference, kind: otherKind) else {
            Issue.record("Resolving embedded bytes with a different media kind must fail explicitly.")
            return
        }
        #expect(reference == asset.reference)
        #expect(diagnostic.code == "notebook_media_integrity_failure")

        try await store.remove(asset.reference, retainedReferences: [])
        #expect(await store.resolve(asset.reference, kind: kind) == .missing(asset.reference))
    }

    private static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
