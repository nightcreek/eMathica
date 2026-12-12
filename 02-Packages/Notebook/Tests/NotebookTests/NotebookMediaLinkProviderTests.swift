import Foundation
import Notebook
import Testing

@Suite("Notebook linked media access")
struct NotebookMediaLinkProviderTests {
    @Test func sourceValidationAndPermissionRenewalUseOnlyOpaquePersistedIdentity() async throws {
        #expect(throws: NotebookMediaLinkProviderError.invalidSource) {
            try NotebookMediaLinkSource(kind: .webpage, url: URL(fileURLWithPath: "/tmp/page.html"))
        }
        #expect(throws: NotebookMediaLinkProviderError.invalidSource) {
            try NotebookMediaLinkSource(kind: .pdf, url: URL(string: "https://example.test/document.pdf")!)
        }
        let fileSource = try NotebookMediaLinkSource(kind: .pdf, url: URL(fileURLWithPath: "/tmp/document.pdf"))
        #expect(fileSource.kind == .pdf)

        let source = try NotebookMediaLinkSource(
            kind: .webpage, url: URL(string: "https://example.test/notes")!
        )
        let provider = FixtureNotebookMediaLinkProvider()
        let reference = try await provider.createLink(for: source)
        #expect(reference.provider == "fixture.linked-media")
        #expect(reference.key != source.url.absoluteString)

        #expect(await provider.acquire(reference, kind: .webpage) == .permissionRequired(reference))
        let renewed = await provider.renewAccess(for: reference, kind: .webpage)
        guard case .granted(let lease) = renewed else {
            Issue.record("Expected renewed linked-media access")
            return
        }
        #expect(lease.reference == reference)
        #expect(lease.kind == .webpage)
        #expect(lease.url == source.url)
        await provider.release(lease)
        #expect(await provider.releasedLeaseIDs == [lease.id])
    }
}

private actor FixtureNotebookMediaLinkProvider: NotebookMediaLinkProvider {
    private var sources: [NotebookResourceReference: NotebookMediaLinkSource] = [:]
    private(set) var releasedLeaseIDs: Set<UUID> = []

    func createLink(for source: NotebookMediaLinkSource) async throws -> NotebookResourceReference {
        let reference = try NotebookResourceReference(provider: "fixture.linked-media", key: UUID().uuidString.lowercased())
        sources[reference] = source
        return reference
    }

    func acquire(
        _ reference: NotebookResourceReference,
        kind: NotebookMediaKind
    ) async -> NotebookMediaLinkAccessResolution {
        guard let source = sources[reference], source.kind == kind else { return .unknown(reference) }
        return .permissionRequired(reference)
    }

    func renewAccess(
        for reference: NotebookResourceReference,
        kind: NotebookMediaKind
    ) async -> NotebookMediaLinkAccessResolution {
        guard let source = sources[reference], source.kind == kind else { return .unknown(reference) }
        return .granted(NotebookMediaAccessLease(reference: reference, kind: kind, url: source.url))
    }

    func release(_ lease: NotebookMediaAccessLease) async {
        releasedLeaseIDs.insert(lease.id)
    }

    func remove(
        _ reference: NotebookResourceReference,
        retainedReferences: Set<NotebookResourceReference>
    ) async throws {
        guard sources[reference] != nil else { throw NotebookMediaLinkProviderError.resourceNotFound }
        guard !retainedReferences.contains(reference) else {
            throw NotebookMediaLinkProviderError.resourceStillReferenced
        }
        sources.removeValue(forKey: reference)
    }
}
