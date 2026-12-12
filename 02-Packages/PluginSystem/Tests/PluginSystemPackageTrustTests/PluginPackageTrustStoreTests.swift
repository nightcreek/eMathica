import Foundation
@testable import PluginSystemGitHub
import PluginSystemPackageTrust
import Testing

@Suite("Workflow package trust")
struct PluginPackageTrustStoreTests {
    @Test func samePublisherIdentityCarriesTrustAcrossVersionAndContentUpdates() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PluginPackageTrustStore(fileURL: directory.appendingPathComponent("trusted-packages.json"))
        let first = candidate(version: "1.0", digest: "digest-a", identity: publisher())
        let trusted = try await store.approve(first, at: Date(timeIntervalSince1970: 100))

        let updated = candidate(version: "2.0", digest: "digest-b", identity: publisher())
        #expect(PluginPackageTrustResolution(candidate: updated, records: [trusted]) == .trusted(trusted))
        let refreshed = try await store.approve(updated, at: Date(timeIntervalSince1970: 200))
        #expect(refreshed.trustedAt == trusted.trustedAt)
        #expect(refreshed.lastObservedVersion == "2.0")
    }

    @Test func unsignedTrustAppliesOnlyToTheExactValidatedStaticContent() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PluginPackageTrustStore(fileURL: directory.appendingPathComponent("trusted-packages.json"))
        let unsigned = candidate(version: "1.0", digest: "digest-a", identity: nil)
        let trusted = try await store.approve(unsigned)

        #expect(PluginPackageTrustResolution(candidate: unsigned, records: [trusted]) == .trusted(trusted))
        #expect(PluginPackageTrustResolution(
            candidate: candidate(version: "1.0", digest: "digest-b", identity: nil),
            records: [trusted]
        ) == .identityChanged(previousRecord: trusted))
    }

    @Test func changedPublisherIdentityRequiresExplicitReapproval() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PluginPackageTrustStore(fileURL: directory.appendingPathComponent("trusted-packages.json"))
        let first = try await store.approve(candidate(version: "1", digest: "a", identity: publisher(team: "TEAM-A")))
        let changed = candidate(version: "2", digest: "b", identity: publisher(team: "TEAM-B"))

        #expect(PluginPackageTrustResolution(candidate: changed, records: [first]) == .identityChanged(previousRecord: first))
        do {
            _ = try await store.approve(changed)
            Issue.record("Expected publisher identity change to require confirmation")
        } catch PluginPackageTrustStoreError.identityChangeRequiresConfirmation(let identifier) {
            #expect(identifier == changed.packageIdentifier)
        }

        let reapproved = try await store.reapprove(changed)
        #expect(reapproved.publisherIdentity?.teamIdentifier == "TEAM-B")
    }

    @Test func githubPublisherTrustCarriesAcrossReleaseAndAssetUpdates() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PluginPackageTrustStore(fileURL: directory.appendingPathComponent("trusted-packages.json"))
        let firstDigest = String(repeating: "a", count: 64)
        let updatedDigest = String(repeating: "b", count: 64)
        let first = candidate(
            version: "1.0",
            digest: firstDigest,
            identity: nil,
            githubProvenance: githubProvenance(
                releaseID: 303,
                releaseTagName: "v1.0",
                assetID: 505,
                sha256: firstDigest,
                verifiedAt: Date(timeIntervalSince1970: 100)
            )
        )
        let trusted = try await store.approve(first, at: Date(timeIntervalSince1970: 110))

        let updated = candidate(
            version: "2.0",
            digest: updatedDigest,
            identity: nil,
            githubProvenance: githubProvenance(
                repositoryOwnerLogin: "nightcreek-renamed",
                repositoryFullName: "nightcreek-renamed/PlaneSampling",
                releaseID: 304,
                releaseTagName: "v2.0",
                assetID: 506,
                assetUploaderLogin: "publisher-renamed",
                sha256: updatedDigest,
                verifiedAt: Date(timeIntervalSince1970: 200)
            )
        )

        #expect(PluginPackageTrustResolution(candidate: updated, records: [trusted]) == .trusted(trusted))
        guard let refreshed = try await store.recordVerifiedUpdate(
            updated,
            at: Date(timeIntervalSince1970: 210)
        ) else {
            Issue.record("Expected the same GitHub publisher to refresh trusted Release evidence")
            return
        }
        #expect(refreshed.trustedAt == trusted.trustedAt)
        #expect(refreshed.lastVerifiedAt == Date(timeIntervalSince1970: 210))
        #expect(refreshed.lastObservedVersion == "2.0")
        #expect(refreshed.workflowContentDigest == updatedDigest)
        #expect(refreshed.githubProvenance == updated.githubProvenance)
    }

    @Test func changedGitHubRepositoryOrAccountRequiresExplicitReapproval() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PluginPackageTrustStore(fileURL: directory.appendingPathComponent("trusted-packages.json"))
        let originalDigest = String(repeating: "a", count: 64)
        let changedDigest = String(repeating: "b", count: 64)
        let trustedProvenance = githubProvenance(
            releaseID: 303,
            releaseTagName: "v1.0",
            assetID: 505,
            sha256: originalDigest,
            verifiedAt: Date(timeIntervalSince1970: 100)
        )
        let trusted = try await store.approve(
            candidate(version: "1.0", digest: originalDigest, identity: nil, githubProvenance: trustedProvenance),
            at: Date(timeIntervalSince1970: 110)
        )
        let changedProvenances = [
            githubProvenance(
                repositoryID: 102,
                releaseID: 304,
                releaseTagName: "v2.0",
                assetID: 506,
                sha256: changedDigest,
                verifiedAt: Date(timeIntervalSince1970: 200)
            ),
            githubProvenance(
                repositoryOwnerAccountID: 203,
                releaseID: 304,
                releaseTagName: "v2.0",
                assetID: 506,
                sha256: changedDigest,
                verifiedAt: Date(timeIntervalSince1970: 200)
            ),
            githubProvenance(
                releaseID: 304,
                releaseTagName: "v2.0",
                assetID: 506,
                assetUploaderAccountID: 607,
                sha256: changedDigest,
                verifiedAt: Date(timeIntervalSince1970: 200)
            )
        ]

        var changedUploader: PluginPackageTrustCandidate?
        for provenance in changedProvenances {
            let changed = candidate(
                version: "2.0",
                digest: changedDigest,
                identity: nil,
                githubProvenance: provenance
            )
            #expect(PluginPackageTrustResolution(candidate: changed, records: [trusted]) == .identityChanged(previousRecord: trusted))
            #expect(try await store.recordVerifiedUpdate(changed) == nil)
            if provenance.assetUploaderAccountID != trustedProvenance.assetUploaderAccountID {
                changedUploader = changed
            }
        }

        let changed = try #require(changedUploader)
        do {
            _ = try await store.approve(changed)
            Issue.record("Expected a changed GitHub publisher identity to require user confirmation")
        } catch PluginPackageTrustStoreError.identityChangeRequiresConfirmation(let identifier) {
            #expect(identifier == changed.packageIdentifier)
        }
        #expect(try await store.records() == [trusted])

        let reapproved = try await store.reapprove(changed, at: Date(timeIntervalSince1970: 300))
        #expect(reapproved.trustedAt == Date(timeIntervalSince1970: 300))
        #expect(reapproved.githubProvenance?.publisherIdentity == changed.githubProvenance?.publisherIdentity)
    }

    @Test func revokeRemovesOnlyTheSelectedPackage() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PluginPackageTrustStore(fileURL: directory.appendingPathComponent("trusted-packages.json"))
        _ = try await store.approve(candidate(identifier: "example.plugin.first", version: "1", digest: "a", identity: publisher()))
        _ = try await store.approve(candidate(identifier: "example.plugin.second", version: "1", digest: "b", identity: publisher()))

        #expect(try await store.revoke(packageIdentifier: "example.plugin.first"))
        #expect(try await store.records().map(\.packageIdentifier) == ["example.plugin.second"])
    }

    @Test func failedPersistenceDoesNotPublishNewTrustInMemory() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let blockerURL = directory.appendingPathComponent("not-a-directory")
        try Data("blocker".utf8).write(to: blockerURL)
        let store = PluginPackageTrustStore(
            fileURL: blockerURL.appendingPathComponent("trusted-packages.json")
        )

        do {
            _ = try await store.approve(candidate(version: "1", digest: "a", identity: publisher()))
            Issue.record("Expected the trust archive write to fail")
        } catch {
            #expect(try await store.records().isEmpty)
        }
    }

    @Test func failedPersistenceDoesNotRemoveExistingTrustInMemory() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("trusted-packages.json")
        let store = PluginPackageTrustStore(fileURL: fileURL)
        let trusted = try await store.approve(candidate(version: "1", digest: "a", identity: publisher()))

        try FileManager.default.removeItem(at: fileURL)
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
        do {
            _ = try await store.revoke(packageIdentifier: trusted.packageIdentifier)
            Issue.record("Expected revocation persistence to fail")
        } catch {
            #expect(try await store.records() == [trusted])
        }
    }

    @Test func readsExistingSchemaOneRecordsWithMacOSCodeIdentityShape() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("trusted-packages.json")
        let existingArchive = #"{"schemaVersion":1,"records":[{"packageIdentifier":"example.plugin.sampling","bundleIdentifier":"example.plugin.sampling","displayName":"Sampling","publisherIdentity":{"bundleIdentifier":"example.plugin.sampling","teamIdentifier":"TEAM-A","signingIdentifier":"example.plugin.sampling"},"githubProvenance":null,"workflowContentDigest":"digest-a","trustedAt":"1970-01-01T00:00:01Z","lastVerifiedAt":"1970-01-01T00:00:02Z","lastObservedVersion":"1.0"}]}"#
        try Data(existingArchive.utf8).write(to: fileURL)
        let store = PluginPackageTrustStore(fileURL: fileURL)

        let records = try await store.records()

        #expect(records.count == 1)
        #expect(records.first?.publisherIdentity == publisher())
        #expect(records.first?.lastObservedVersion == "1.0")
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginPackageTrust-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func publisher(team: String = "TEAM-A") -> PluginPackageCodeIdentity {
        PluginPackageCodeIdentity(
            bundleIdentifier: "example.plugin.sampling",
            teamIdentifier: team,
            signingIdentifier: "example.plugin.sampling"
        )
    }

    private func candidate(
        identifier: String = "example.plugin.sampling",
        version: String,
        digest: String,
        identity: PluginPackageCodeIdentity?,
        githubProvenance: PluginGitHubReleaseProvenance? = nil
    ) -> PluginPackageTrustCandidate {
        PluginPackageTrustCandidate(
            packageIdentifier: identifier,
            bundleIdentifier: identifier,
            displayName: identifier,
            version: version,
            publisherIdentity: identity,
            hasValidCodeSignature: identity != nil,
            workflowContentDigest: digest,
            githubProvenance: githubProvenance
        )
    }

    private func githubProvenance(
        repositoryID: Int64 = 101,
        repositoryOwnerLogin: String = "nightcreek",
        repositoryFullName: String? = nil,
        repositoryOwnerAccountID: Int64 = 202,
        releaseID: Int64,
        releaseTagName: String,
        releaseAuthorLogin: String = "release-author",
        releaseAuthorAccountID: Int64 = 404,
        assetID: Int64,
        assetName: String = "PlaneSampling.emugin",
        assetUploaderLogin: String = "asset-uploader",
        assetUploaderAccountID: Int64 = 606,
        sha256: String,
        verifiedAt: Date
    ) -> PluginGitHubReleaseProvenance {
        PluginGitHubReleaseProvenance(
            repositoryFullName: repositoryFullName ?? "\(repositoryOwnerLogin)/PlaneSampling",
            repositoryID: repositoryID,
            repositoryOwnerLogin: repositoryOwnerLogin,
            repositoryOwnerAccountID: repositoryOwnerAccountID,
            releaseID: releaseID,
            releaseTagName: releaseTagName,
            releaseAuthorLogin: releaseAuthorLogin,
            releaseAuthorAccountID: releaseAuthorAccountID,
            assetID: assetID,
            assetName: assetName,
            assetUploaderLogin: assetUploaderLogin,
            assetUploaderAccountID: assetUploaderAccountID,
            sha256: "sha256:\(sha256)",
            verifiedAt: verifiedAt
        )
    }
}
