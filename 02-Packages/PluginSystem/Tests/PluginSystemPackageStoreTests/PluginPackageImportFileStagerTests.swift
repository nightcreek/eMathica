import Foundation
import PluginSystemPackageStore
import Testing

@Suite("Plugin package import file stager")
struct PluginPackageImportFileStagerTests {
    @Test func stagesSelectedFileUnderActiveSecurityScope() throws {
        let fixture = try PluginPackageImportFileStagerFixture()
        defer { fixture.remove() }
        let resourceAccess = RecordingPluginPackageResourceAccess(isGranted: true)
        let sourceURL = try fixture.writeSource(named: "selected.emugin", bytes: Data("package-bytes".utf8))

        let stagedURL = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
            sourceURL,
            in: fixture.stagingDirectory
        )

        #expect(stagedURL != sourceURL)
        #expect(stagedURL.pathExtension == "emugin")
        #expect(try Data(contentsOf: stagedURL) == Data("package-bytes".utf8))
        #expect(resourceAccess.events == [.started(sourceURL), .stopped(sourceURL)])
    }

    @Test func rejectsExternalFileWhenProviderAccessCannotStart() throws {
        let fixture = try PluginPackageImportFileStagerFixture()
        defer { fixture.remove() }
        let resourceAccess = RecordingPluginPackageResourceAccess(isGranted: false)
        let sourceURL = try fixture.writeSource(named: "external.emugin", bytes: Data("data".utf8))

        do {
            _ = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
                sourceURL,
                in: fixture.stagingDirectory
            )
            Issue.record("An external file without security-scoped access must not be read")
        } catch let error as PluginPackageImportFileStagerError {
            #expect(error == .securityScopeUnavailable)
        }

        #expect(resourceAccess.events == [.started(sourceURL)])
        #expect(!FileManager.default.fileExists(atPath: fixture.stagingDirectory.path))
    }

    @Test func permitsUnscopedFilesOnlyInsideTheExplicitAppOwnedDirectory() throws {
        let fixture = try PluginPackageImportFileStagerFixture()
        defer { fixture.remove() }
        let resourceAccess = RecordingPluginPackageResourceAccess(isGranted: false)
        let sourceURL = try fixture.writeSource(named: "owned.emugin", bytes: Data("owned".utf8))

        let stagedURL = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
            sourceURL,
            in: fixture.stagingDirectory,
            allowingUnscopedAccessWithin: fixture.sourceDirectory
        )

        #expect(try Data(contentsOf: stagedURL) == Data("owned".utf8))
        #expect(resourceAccess.events == [.started(sourceURL)])
    }

    @Test func stopsSecurityScopeWhenFileValidationFails() throws {
        let fixture = try PluginPackageImportFileStagerFixture()
        defer { fixture.remove() }
        let resourceAccess = RecordingPluginPackageResourceAccess(isGranted: true)
        let sourceURL = try fixture.writeSource(named: "too-large.emugin", bytes: Data("12345".utf8))

        do {
            _ = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
                sourceURL,
                in: fixture.stagingDirectory,
                maximumFileSize: 4
            )
            Issue.record("An oversized package must be rejected")
        } catch let error as PluginPackageImportFileStagerError {
            #expect(error == .fileTooLarge(limit: 4))
        }

        #expect(resourceAccess.events == [.started(sourceURL), .stopped(sourceURL)])
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.stagingDirectory.path).isEmpty)
    }

    @Test func rejectsInvalidMaximumSizeBeforeAccessingTheSource() throws {
        let fixture = try PluginPackageImportFileStagerFixture()
        defer { fixture.remove() }
        let resourceAccess = RecordingPluginPackageResourceAccess(isGranted: true)
        let sourceURL = try fixture.writeSource(named: "package.emugin", bytes: Data("data".utf8))

        do {
            _ = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
                sourceURL,
                in: fixture.stagingDirectory,
                maximumFileSize: -1
            )
            Issue.record("A negative size limit is invalid")
        } catch let error as PluginPackageImportFileStagerError {
            #expect(error == .invalidMaximumFileSize)
        }

        #expect(resourceAccess.events.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.stagingDirectory.path))
    }

    @Test func rejectsDirectoriesAndUnsupportedExtensionsBeforeRequestingAccess() throws {
        let fixture = try PluginPackageImportFileStagerFixture()
        defer { fixture.remove() }
        let resourceAccess = RecordingPluginPackageResourceAccess(isGranted: true)
        let packageDirectory = fixture.sourceDirectory.appendingPathComponent("directory.emugin", isDirectory: true)
        try FileManager.default.createDirectory(at: packageDirectory, withIntermediateDirectories: true)

        do {
            _ = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
                packageDirectory,
                in: fixture.stagingDirectory
            )
            Issue.record("A package directory cannot be imported as a single-file package")
        } catch let error as PluginPackageImportFileStagerError {
            #expect(error == .notRegularFile)
        }

        let unsupportedURL = try fixture.writeSource(named: "plugin.json", bytes: Data("{}".utf8))
        do {
            _ = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
                unsupportedURL,
                in: fixture.stagingDirectory
            )
            Issue.record("Only the current .emugin package extension is accepted")
        } catch let error as PluginPackageImportFileStagerError {
            #expect(error == .unsupportedFileType)
        }

        #expect(resourceAccess.events == [.started(packageDirectory), .stopped(packageDirectory)])
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.stagingDirectory.path).isEmpty)
    }

    @Test func rejectsSymbolicLinksAndNeverTreatsFilesystemRootAsAppOwned() throws {
        let fixture = try PluginPackageImportFileStagerFixture()
        defer { fixture.remove() }
        let resourceAccess = RecordingPluginPackageResourceAccess(isGranted: false)
        let targetURL = try fixture.writeSource(named: "target.emugin", bytes: Data("bytes".utf8))
        let linkURL = fixture.sourceDirectory.appendingPathComponent("linked.emugin")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: targetURL)

        do {
            _ = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
                linkURL,
                in: fixture.stagingDirectory,
                allowingUnscopedAccessWithin: fixture.root
            )
            Issue.record("A symbolic link cannot be imported as a plugin package")
        } catch let error as PluginPackageImportFileStagerError {
            #expect(error == .notRegularFile)
        }

        #expect(resourceAccess.events == [.started(linkURL)])
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.stagingDirectory.path).isEmpty)

        do {
            _ = try PluginPackageImportFileStager(resourceAccess: resourceAccess).stage(
                targetURL,
                in: fixture.stagingDirectory,
                allowingUnscopedAccessWithin: URL(fileURLWithPath: "/", isDirectory: true)
            )
            Issue.record("Filesystem root cannot grant implicit app-owned access")
        } catch let error as PluginPackageImportFileStagerError {
            #expect(error == .securityScopeUnavailable)
        }
        #expect(resourceAccess.events == [.started(linkURL), .started(targetURL)])
    }
}

private struct PluginPackageImportFileStagerFixture {
    let root: URL
    let sourceDirectory: URL
    let stagingDirectory: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("plugin-import-file-stager-\(UUID().uuidString)", isDirectory: true)
        sourceDirectory = root.appendingPathComponent("Documents", isDirectory: true)
        stagingDirectory = root.appendingPathComponent("PluginImports", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
    }

    func writeSource(named name: String, bytes: Data) throws -> URL {
        let url = sourceDirectory.appendingPathComponent(name)
        try bytes.write(to: url)
        return url
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private final class RecordingPluginPackageResourceAccess: PluginPackageResourceAccessing, @unchecked Sendable {
    enum Event: Equatable {
        case started(URL)
        case stopped(URL)
    }

    private let isGranted: Bool
    private let lock = NSLock()
    private var recordedEvents: [Event] = []

    init(isGranted: Bool) {
        self.isGranted = isGranted
    }

    var events: [Event] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }

    func startAccessing(_ url: URL) -> Bool {
        lock.lock()
        recordedEvents.append(.started(url))
        lock.unlock()
        return isGranted
    }

    func stopAccessing(_ url: URL) {
        lock.lock()
        recordedEvents.append(.stopped(url))
        lock.unlock()
    }
}
