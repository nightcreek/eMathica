//
//  eMathicaApp.swift
//  eMathica
//
//  Created by 楼俊翔 on 2026/10/12.
//

import AppKit
import PluginSystemMacOS
import PluginSystemPackageRuntime
import SwiftUI

@main
struct eMathicaApp: App {
    @NSApplicationDelegateAdaptor(PluginRuntimeAppDelegate.self)
    private var pluginRuntimeAppDelegate

    /// Retains the backend catalog and resource store for the App process lifetime. Views are not
    /// coupled to this backend composition here; a future host integration can pass it to its owner.
    private let audioNotebookBackend: AudioNotebookBackendStartupState

    init() {
        do {
            let applicationSupport = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let appDirectoryName = Bundle.main.bundleIdentifier ?? "eMathica"
            let libraryRoot = applicationSupport
                .appendingPathComponent(appDirectoryName, isDirectory: true)
                .appendingPathComponent("AudioLibraries", isDirectory: true)
            audioNotebookBackend = .ready(
                try AudioNotebookBackendComposition(libraryRootURL: libraryRoot)
            )
        } catch {
            audioNotebookBackend = .unavailable(error.localizedDescription)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .environment(\.audioNotebookBackend, audioNotebookBackend)
        .commands { NotebookWorkspaceCommands() }

        Window("Notebook", id: "emathica-notebook") {
            NotebookPreviewView()
                .frame(minWidth: 760, minHeight: 540)
        }
        .defaultSize(width: 1100, height: 760)
        .environment(\.audioNotebookBackend, audioNotebookBackend)
    }
}

private struct NotebookWorkspaceCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("打开 Notebook") { openWindow(id: "emathica-notebook") }
                .keyboardShortcut("n", modifiers: [.command, .option])
        }
    }
}

@MainActor
private final class PluginRuntimeAppDelegate: NSObject, NSApplicationDelegate {
    private var isCompletingTermination = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isCompletingTermination else { return .terminateNow }
        isCompletingTermination = true
        Task { @MainActor in
            await PluginRuntimeServices.shared.packageWorkflowSessions.shutdown()
            if #available(macOS 26.0, *) {
                await PluginRuntimeServices.shared.extensionHost.shutdown()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

enum AudioNotebookBackendStartupState {
    case ready(AudioNotebookBackendComposition)
    case unavailable(String)
}
