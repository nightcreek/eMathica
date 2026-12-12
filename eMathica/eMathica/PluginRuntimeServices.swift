import Foundation
import PluginSystemMacOS
import PluginSystemPackage
import PluginSystemPackageTrust
import PluginSystemPackageStore
import PluginSystemPackageRuntime

/// App-lifetime owner for trusted third-party plugin sessions.
@MainActor
final class PluginRuntimeServices {
    static let shared = PluginRuntimeServices()

    let trustStore: PluginProviderTrustStore
    let packageTrustStore: PluginPackageTrustStore
    let packageLibrary: PluginPackageLibrary
    let packageImporter: PluginPackageImportCoordinator
    let packageWorkflowSessions: PluginPackageWorkflowSessionRegistry
    let installedWorkflowRuntime: PluginInstalledWorkflowRuntime

    @available(macOS 26.0, *)
    var extensionHost: PluginExtensionRuntimeHost {
        PluginExternalExtensionServices.shared.extensionHost
    }

    private init() {
        let supportDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let appName = Bundle.main.bundleIdentifier ?? "eMathica"
        let trustFile = supportDirectory
            .appendingPathComponent(appName, isDirectory: true)
            .appendingPathComponent("Plugins", isDirectory: true)
            .appendingPathComponent("trusted-extensions.json")
        trustStore = PluginProviderTrustStore(fileURL: trustFile)
        let packageTrustFile = supportDirectory
            .appendingPathComponent(appName, isDirectory: true)
            .appendingPathComponent("Plugins", isDirectory: true)
            .appendingPathComponent("trusted-packages.json")
        packageTrustStore = PluginPackageTrustStore(fileURL: packageTrustFile)
        let packageLibraryDirectory = supportDirectory
            .appendingPathComponent(appName, isDirectory: true)
            .appendingPathComponent("Plugins", isDirectory: true)
            .appendingPathComponent("Installed", isDirectory: true)
        let packageLibrary = PluginPackageLibrary(
            directoryURL: packageLibraryDirectory,
            signatureInspector: PluginPackageSignatureInspector()
        )
        self.packageLibrary = packageLibrary
        let packageWorkflowSessions = PluginPackageWorkflowSessionRegistry()
        self.packageWorkflowSessions = packageWorkflowSessions
        let packageImporter = PluginPackageImportCoordinator(
            trustStore: packageTrustStore,
            packageLibrary: packageLibrary,
            signatureInspector: PluginPackageSignatureInspector()
        )
        self.packageImporter = packageImporter
        installedWorkflowRuntime = PluginInstalledWorkflowRuntime(
            importCoordinator: packageImporter,
            sessions: packageWorkflowSessions
        )
    }
}

@available(macOS 26.0, *)
@MainActor
private final class PluginExternalExtensionServices {
    static let shared = PluginExternalExtensionServices()

    let extensionHost: PluginExtensionRuntimeHost

    private init() {
        extensionHost = PluginExtensionRuntimeHost(
            trustStore: PluginRuntimeServices.shared.trustStore
        )
    }
}
