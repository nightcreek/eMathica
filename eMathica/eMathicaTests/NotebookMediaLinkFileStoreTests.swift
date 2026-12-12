import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookMediaLinkFileStoreTests {
    @Test func webpageLinkUsesOpaqueReferenceAndRetentionGuardedRemoval() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NotebookMediaLinkFileStore(rootURL: root.appendingPathComponent("linked", isDirectory: true))
        let sourceURL = URL(string: "https://example.test/notes?access=fixture-value")!
        let source = try NotebookMediaLinkSource(kind: .webpage, url: sourceURL)

        let reference = try await store.createLink(for: source)
        #expect(reference.provider == NotebookMediaLinkFileStore.providerID)
        #expect(reference.key != sourceURL.absoluteString)

        let media = NotebookMediaResource(
            kind: .webpage,
            reference: reference,
            access: .linked,
            metadata: try NotebookMediaMetadata(title: "Notes")
        )
        let page = try NotebookPage(title: "Page", canvas: NotebookCanvas(objects: [
            NotebookCanvasObject(
                transform: try NotebookCanvasTransform(x: 0, y: 0, width: 300, height: 200),
                content: .media(media)
            ),
        ]))
        let workspace = try NotebookWorkspace(title: "Linked media", pages: [page])
        let archive = try NotebookWorkspaceArchive.encode(workspace)
        #expect(String(decoding: archive, as: UTF8.self).contains(sourceURL.absoluteString) == false)

        let resolution = await store.acquire(reference, kind: .webpage)
        guard case .granted(let lease) = resolution else {
            Issue.record("Expected the stored webpage link to resolve")
            return
        }
        #expect(lease.url.resolvingSymlinksInPath().path == sourceURL.resolvingSymlinksInPath().path)
        await #expect(throws: NotebookMediaLinkProviderError.resourceStillReferenced) {
            try await store.remove(reference, retainedReferences: [reference])
        }
        await store.release(lease)
        try await store.remove(reference, retainedReferences: [])
        guard case .missing(reference) = await store.acquire(reference, kind: .webpage) else {
            Issue.record("Expected a removed webpage reference to report missing")
            return
        }
    }

    @Test func fileBookmarkProvidesLeaseAndCannotBeDeletedWhileLeaseIsActive() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceURL = root.appendingPathComponent("source.pdf")
        try Data("fixture PDF bytes".utf8).write(to: sourceURL)
        let store = NotebookMediaLinkFileStore(rootURL: root.appendingPathComponent("linked", isDirectory: true))

        let reference = try await store.createLink(
            for: NotebookMediaLinkSource(kind: .pdf, url: sourceURL)
        )
        let resolution = await store.acquire(reference, kind: .pdf)
        guard case .granted(let lease) = resolution else {
            Issue.record("Expected the local file bookmark to provide a temporary access lease")
            return
        }
        #expect(lease.reference == reference)
        #expect(lease.url.isFileURL)
        await #expect(throws: NotebookMediaLinkProviderError.resourceInUse) {
            try await store.remove(reference, retainedReferences: [])
        }
        await store.release(lease)
        try await store.remove(reference, retainedReferences: [])
    }

    @Test(arguments: [NotebookMediaKind.image, .pdf, .audio, .video])
    func fileBookmarkLeaseSupportsEveryFileBackedMediaKind(kind: NotebookMediaKind) async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileExtension: String
        switch kind {
        case .image: fileExtension = "png"
        case .pdf: fileExtension = "pdf"
        case .audio: fileExtension = "mp3"
        case .video: fileExtension = "mp4"
        case .webpage: Issue.record("Webpages are not file-backed media"); return
        }
        let sourceURL = root.appendingPathComponent("source.\(fileExtension)")
        try Data("fixture \(kind.rawValue) bytes".utf8).write(to: sourceURL)
        let store = NotebookMediaLinkFileStore(rootURL: root.appendingPathComponent("linked", isDirectory: true))
        let reference = try await store.createLink(for: NotebookMediaLinkSource(kind: kind, url: sourceURL))

        let resolution = await store.acquire(reference, kind: kind)
        guard case .granted(let lease) = resolution else {
            Issue.record("Expected a file bookmark lease for \(kind)")
            return
        }
        #expect(reference.key != sourceURL.path)
        #expect(lease.reference == reference)
        #expect(lease.kind == kind)
        #expect(lease.url.resolvingSymlinksInPath().path == sourceURL.resolvingSymlinksInPath().path)

        let wrongKind: NotebookMediaKind = kind == .video ? .image : .video
        guard case .unknown(reference) = await store.acquire(reference, kind: wrongKind) else {
            Issue.record("Expected a wrong-kind lookup to remain unknown")
            await store.release(lease)
            return
        }
        await #expect(throws: NotebookMediaLinkProviderError.resourceInUse) {
            try await store.remove(reference, retainedReferences: [])
        }
        await store.release(lease)
        try await store.remove(reference, retainedReferences: [])
        guard case .missing(reference) = await store.acquire(reference, kind: kind) else {
            Issue.record("Expected a removed \(kind) reference to report missing")
            return
        }
    }

    @Test func creatingFileLinkRejectsMissingSourcesWithoutPersistingAReference() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NotebookMediaLinkFileStore(rootURL: root.appendingPathComponent("linked", isDirectory: true))
        let missingURL = root.appendingPathComponent("missing.mp3")

        await #expect(throws: NotebookMediaLinkProviderError.sourceUnavailable) {
            try await store.createLink(for: NotebookMediaLinkSource(kind: .audio, url: missingURL))
        }
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("linked").path) == false)
    }

    private static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
