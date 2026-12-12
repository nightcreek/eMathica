import AppKit
import DocumentModel
import DocumentRuntime
import Foundation
import Persistence
import PersistenceFileSystem
import SpaceFeatureApple
import UniformTypeIdentifiers

@MainActor
final class MacSpaceDocumentHost: SpaceDocumentHost {
    func chooseDocumentToOpen() async throws -> SpaceOpenedDocument? {
        guard let type = UTType(filenameExtension: "emathica", conformingTo: .data) else { return nil }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [type]; panel.allowsOtherFileTypes = false
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard let url = await panelURL(panel), let lease = ScopedDocumentLease(url: url) else { return nil }
        let snapshot = try await Task.detached { try DurableFilePublisher().reopen(url) }.value
        let neutral = DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision,
            content: snapshot.content.map { DocumentPartitionPayload(identifier: $0.identifier,
                contentType: $0.contentType, version: $0.version, bytes: $0.bytes) })
        let destination = SpaceDocumentDestination(url: url,
            identity: DurableFilePublisher.destinationIdentity(for: url), lease: lease)
        return SpaceOpenedDocument(snapshot: neutral, destination: destination)
    }

    func chooseDestinationForSave(current: SpaceDocumentDestination?) async throws -> SpaceDocumentDestination? {
        guard let type = UTType(filenameExtension: "emathica", conformingTo: .data) else { return nil }
        let directory = NSOpenPanel(); directory.canChooseFiles = false; directory.canChooseDirectories = true
        directory.allowsMultipleSelection = false; directory.prompt = "Choose Folder"
        directory.message = "Choose the folder where the Space document will be saved."
        directory.directoryURL = current?.url.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        guard let folder = await panelURL(directory), let lease = ScopedDocumentLease(url: folder) else { return nil }
        let save = NSSavePanel(); save.allowedContentTypes = [type]; save.allowsOtherFileTypes = false
        save.canCreateDirectories = true; save.directoryURL = folder
        save.nameFieldStringValue = current?.url.lastPathComponent ?? "Untitled.emathica"
        guard let url = await panelURL(save), Self.isWithinAuthorizedDirectory(
            url.deletingLastPathComponent(), authorized: folder
        ) else { return nil }
        return SpaceDocumentDestination(url: url, identity: DurableFilePublisher.destinationIdentity(for: url), lease: lease)
    }

    func publish(_ request: SpaceDocumentSaveRequest, to destination: SpaceDocumentDestination) async throws -> SpaceDocumentPublication {
        let lease = destination.lease
        let receipt = try await Task.detached {
            defer { withExtendedLifetime(lease) {} }
            return try DurableFilePublisher().publish(request.metadata, archiveSnapshot: request.snapshot,
                expecting: request.expectedStoredSnapshot, to: destination.url)
        }.value
        return SpaceDocumentPublication(destination: destination, receipt: receipt)
    }

    private func panelURL(_ panel: NSOpenPanel) async -> URL? {
        await withCheckedContinuation { continuation in
            panel.begin { response in continuation.resume(returning: response == .OK ? panel.url : nil) }
        }
    }
    private func panelURL(_ panel: NSSavePanel) async -> URL? {
        await withCheckedContinuation { continuation in
            panel.begin { response in continuation.resume(returning: response == .OK ? panel.url : nil) }
        }
    }
    private static func resolved(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }
    private static func isWithinAuthorizedDirectory(_ candidate: URL, authorized: URL) -> Bool {
        let root = resolved(authorized)
        let path = resolved(candidate)
        return path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }
}

private final class ScopedDocumentLease: SpaceDocumentAccessLease {
    private let url: URL
    init?(url: URL) {
        guard url.startAccessingSecurityScopedResource() else { return nil }
        self.url = url
    }
    deinit { url.stopAccessingSecurityScopedResource() }
}
