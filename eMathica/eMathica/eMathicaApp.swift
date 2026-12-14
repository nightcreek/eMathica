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
        NSWindow.allowsAutomaticWindowTabbing = false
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
        Window("eMathica", id: "main") {
            ContentView()
        }
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            WorkspaceNavigationCommands()
        }
        .environment(\.audioNotebookBackend, audioNotebookBackend)
        .commands { NotebookWorkspaceCommands() }
    }
}

private struct NotebookWorkspaceCommands: Commands {
    @FocusedValue(\.workspaceNavigationAction) private var navigate

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("打开 Notebook") { navigate?(.notebook) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(navigate == nil)
        }
    }
}

private struct WorkspaceNavigationCommands: Commands {
    @FocusedValue(\.workspaceNavigationAction) private var navigate

    var body: some Commands {
        CommandMenu("工作区") {
            Button("概览") {
                navigate?(nil)
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(navigate == nil)

            Divider()

            Button("Plane") {
                navigate?(.plane)
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(navigate == nil)

            Button("Space") {
                navigate?(.space)
            }
            .keyboardShortcut("2", modifiers: .command)
            .disabled(navigate == nil)

            Button("Data") {
                navigate?(.data)
            }
            .keyboardShortcut("3", modifiers: .command)
            .disabled(navigate == nil)

            Button("Notebook") {
                navigate?(.notebook)
            }
            .keyboardShortcut("4", modifiers: .command)
            .disabled(navigate == nil)

            Divider()

            Button("Plugins") {
                navigate?(.plugins)
            }
            .keyboardShortcut("5", modifiers: .command)
            .disabled(navigate == nil)
        }
    }
}

@MainActor
private final class PluginRuntimeAppDelegate: NSObject, NSApplicationDelegate {
    private var isCompletingTermination = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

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
