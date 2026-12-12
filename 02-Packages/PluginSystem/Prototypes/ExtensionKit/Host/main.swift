import ExtensionFoundation
import Darwin
import Foundation
import PluginSystem
import PluginSystemMacOS
import PluginSystemTransport
import PluginSystemWire
import Security
import XPC

@objc protocol PluginProbeService {
    func manifest(withReply reply: @escaping (Data?, NSError?) -> Void)
    func acceptHandshake(_ frame: Data, withReply reply: @escaping (Bool, NSError?) -> Void)
    func exchange(_ frame: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    func send(_ frame: Data, withReply reply: @escaping (NSError?) -> Void)
}

@objc protocol PluginProbeHostService {
    func exchange(_ frame: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
}

private struct ProbeRequest: Codable, Sendable {
    let text: String
    let delayMilliseconds: Int
}

private struct ProbeResponse: Codable, Sendable {
    let text: String
}

private struct SessionManifestRequest: Codable, Sendable {
    let kind: String
}

private struct RuntimeProbeRequest: Codable, Sendable {
    let text: String
}

private struct RuntimeProbeResponse: Codable, Sendable {
    let text: String
}

private struct RuntimeProbeTrustArchive: Codable {
    let schemaVersion: Int
    let records: [PluginProviderTrustRecord]
}

private final class XPCSessionDataPeer: Sendable {
    private let session: XPCSession

    init(session: XPCSession) {
        self.session = session
    }

    func request(_ frame: Data) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            do {
                try session.send(frame) { (result: Result<Data, any Error>) in
                    continuation.resume(with: result)
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func send(_ frame: Data) throws {
        try session.send(frame)
    }
}

private enum ProbeCodeIdentityVerifier {
    static func verify(processIdentifier: pid_t, expectedBundleIdentifier: String) throws {
        guard processIdentifier > 0 else {
            throw NSError(domain: "PluginProbe.CodeIdentity", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The XPC connection did not expose a peer process identifier."
            ])
        }

        let attributes = [kSecGuestAttributePid: NSNumber(value: processIdentifier)] as CFDictionary
        var peerCode: SecCode?
        let lookupStatus = SecCodeCopyGuestWithAttributes(nil, attributes, SecCSFlags(), &peerCode)
        guard lookupStatus == errSecSuccess, let peerCode else {
            throw NSError(domain: "PluginProbe.CodeIdentity", code: Int(lookupStatus), userInfo: [
                NSLocalizedDescriptionKey: "Could not resolve the connected XPC peer's signed code."
            ])
        }

        var requirement: SecRequirement?
        let requirementText = "identifier \"\(expectedBundleIdentifier)\"" as CFString
        let requirementStatus = SecRequirementCreateWithString(requirementText, SecCSFlags(), &requirement)
        guard requirementStatus == errSecSuccess, let requirement else {
            throw NSError(domain: "PluginProbe.CodeIdentity", code: Int(requirementStatus), userInfo: [
                NSLocalizedDescriptionKey: "Could not create the expected peer code requirement."
            ])
        }

        let validityStatus = SecCodeCheckValidity(peerCode, SecCSFlags(), requirement)
        guard validityStatus == errSecSuccess else {
            throw NSError(domain: "PluginProbe.CodeIdentity", code: Int(validityStatus), userInfo: [
                NSLocalizedDescriptionKey: "The connected XPC peer did not match \(expectedBundleIdentifier)."
            ])
        }
    }
}

private actor ProbeHostCallObserver {
    private var observed: Set<String> = []
    private var waiters: [String: [UUID: CheckedContinuation<Void, Never>]] = [:]

    func record(_ text: String) {
        observed.insert(text)
        let pending = waiters.removeValue(forKey: text)?.values ?? [:].values
        for waiter in pending { waiter.resume() }
    }

    func waitFor(_ text: String) async {
        if observed.contains(text) { return }
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if observed.contains(text) || Task.isCancelled {
                    continuation.resume()
                } else {
                    waiters[text, default: [:]][waiterID] = continuation
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(text, id: waiterID) }
        }
    }

    private func cancelWaiter(_ text: String, id: UUID) {
        guard let continuation = waiters[text]?.removeValue(forKey: id) else { return }
        if waiters[text]?.isEmpty == true { waiters[text] = nil }
        continuation.resume()
    }
}

private actor ProbeHostSessionLifecycle {
    private let capabilityHost: PluginWireCapabilityHost
    private var activeSessionID: UUID?
    private var wasInvalidated = false
    private var completedPeerInvalidation = false
    private var invalidationWaiters: [CheckedContinuation<Void, Never>] = []

    init(capabilityHost: PluginWireCapabilityHost) {
        self.capabilityHost = capabilityHost
    }

    func activate(sessionID: UUID) {
        activeSessionID = sessionID
    }

    func end(sessionID: UUID) async {
        guard activeSessionID == sessionID else { return }
        activeSessionID = nil
        await capabilityHost.endSession(sessionID: sessionID)
    }

    func peerInvalidated() async {
        guard !wasInvalidated else { return }
        wasInvalidated = true
        if let sessionID = activeSessionID {
            activeSessionID = nil
            await capabilityHost.endSession(sessionID: sessionID)
            print("wire-xpc-session-revoked=peer-invalidated")
        }
        completedPeerInvalidation = true
        let waiters = invalidationWaiters
        invalidationWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    func waitForPeerInvalidation() async {
        if completedPeerInvalidation { return }
        await withCheckedContinuation { invalidationWaiters.append($0) }
    }

    func hasActiveSession() -> Bool {
        activeSessionID != nil
    }
}

private final class HostXPCDataReply: @unchecked Sendable {
    private let body: (Data?, NSError?) -> Void

    init(_ body: @escaping (Data?, NSError?) -> Void) {
        self.body = body
    }

    func call(_ data: Data?, _ error: NSError?) {
        body(data, error)
    }
}

private final class PluginProbeHostServiceImplementation: NSObject, PluginProbeHostService, @unchecked Sendable {
    private let capabilityHost: PluginWireCapabilityHost
    private let codec = PluginWireCodec()

    init(capabilityHost: PluginWireCapabilityHost) {
        self.capabilityHost = capabilityHost
    }

    func exchange(_ frame: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        let completion = HostXPCDataReply(reply)
        Task {
            do {
                let message = try codec.decode(frame)
                guard message.kind == .capabilityRequest,
                      let response = try await capabilityHost.handle(message) else {
                    throw NSError(domain: "PluginProbe", code: 30, userInfo: [
                        NSLocalizedDescriptionKey: "The host did not return a capability response."
                    ])
                }
                completion.call(try codec.encode(response), nil)
            } catch {
                completion.call(nil, NSError(domain: "PluginProbe", code: 31, userInfo: [
                    NSLocalizedDescriptionKey: String(describing: error)
                ]))
            }
        }
    }
}

private final class PluginProbeXPCClient: @unchecked Sendable {
    private let connection: NSXPCConnection
    private let codec = PluginWireCodec()

    init(connection: NSXPCConnection) {
        self.connection = connection
    }

    func manifest() async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { continuation.resume(throwing: $0) }
            guard let service = proxy as? PluginProbeService else {
                continuation.resume(throwing: Self.proxyError)
                return
            }
            service.manifest { frame, error in
                if let error { continuation.resume(throwing: error) }
                else if let frame { continuation.resume(returning: frame) }
                else { continuation.resume(throwing: Self.emptyReplyError) }
            }
        }
    }

    func acceptHandshake(_ frame: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { continuation.resume(throwing: $0) }
            guard let service = proxy as? PluginProbeService else {
                continuation.resume(throwing: Self.proxyError)
                return
            }
            service.acceptHandshake(frame) { accepted, error in
                if let error { continuation.resume(throwing: error) }
                else if accepted { continuation.resume() }
                else { continuation.resume(throwing: Self.handshakeRejectedError) }
            }
        }
    }

    func request(_ message: PluginWireMessage) async throws -> PluginWireMessage {
        let frame = try codec.encode(message)
        let responseFrame = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { continuation.resume(throwing: $0) }
            guard let service = proxy as? PluginProbeService else {
                continuation.resume(throwing: Self.proxyError)
                return
            }
            service.exchange(frame) { response, error in
                if let error { continuation.resume(throwing: error) }
                else if let response { continuation.resume(returning: response) }
                else { continuation.resume(throwing: Self.emptyReplyError) }
            }
        }
        return try codec.decode(responseFrame)
    }

    func send(_ message: PluginWireMessage) async throws {
        let frame = try codec.encode(message)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { continuation.resume(throwing: $0) }
            guard let service = proxy as? PluginProbeService else {
                continuation.resume(throwing: Self.proxyError)
                return
            }
            service.send(frame) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
    }

    private static let proxyError = NSError(
        domain: "PluginProbe",
        code: 10,
        userInfo: [NSLocalizedDescriptionKey: "The extension proxy did not expose PluginProbeService."]
    )
    private static let emptyReplyError = NSError(
        domain: "PluginProbe",
        code: 11,
        userInfo: [NSLocalizedDescriptionKey: "The extension returned an empty XPC reply."]
    )
    private static let handshakeRejectedError = NSError(
        domain: "PluginProbe",
        code: 12,
        userInfo: [NSLocalizedDescriptionKey: "The extension rejected the wire handshake."]
    )
}

@available(macOS 26.0, *)
extension AppExtensionPoint {
    @Definition
    static var pluginProbe: AppExtensionPoint {
        Name("PluginProbe")
        Scope(restriction: .none)
    }
}

@main
struct PluginPointHost {
    private static let hostBundleIdentifier = "cc.nightcreek.pluginprobe.host"
    private static let extensionBundleIdentifier = "cc.nightcreek.pluginprobe.host.PluginProbe"
    private static let sessionExtensionBundleIdentifier = "cc.nightcreek.pluginprobe.host.PluginSessionProbe"

    static func main() async throws {
        guard #available(macOS 26.0, *) else { return }
        let usesXPCSession = ProcessInfo.processInfo.arguments.contains("--use-xpc-session")
        let usesPluginSystemRuntime = ProcessInfo.processInfo.arguments.contains("--use-plugin-system-runtime")
        let selectedExtensionBundleIdentifier = usesXPCSession || usesPluginSystemRuntime
            ? sessionExtensionBundleIdentifier
            : extensionBundleIdentifier
        let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .pluginProbe)
        print("point=\(AppExtensionPoint.pluginProbe.id)")
        print("available=\(monitor.identities.count) disabled=\(monitor.state.disabledCount) unapproved=\(monitor.state.unapprovedCount)")

        guard let identity = monitor.identities.first(where: {
            $0.extensionPointIdentifier == AppExtensionPoint.pluginProbe.id
                && $0.bundleIdentifier == selectedExtensionBundleIdentifier
        }) else {
            throw NSError(domain: "PluginProbe", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The embedded PluginProbe extension was not discovered."
            ])
        }

        print("identity=\(identity.id) bundle=\(identity.bundleIdentifier)")
        if usesPluginSystemRuntime {
            try await runPluginSystemRuntimeProbe(identity: identity)
            return
        }
        let process = try await AppExtensionProcess(configuration: .init(appExtensionIdentity: identity))
        defer { process.invalidate() }

        if usesXPCSession {
            try await runXPCSessionProbe(
                process: process,
                rejectsPeer: ProcessInfo.processInfo.arguments.contains("--reject-xpc-session-peer")
            )
            return
        }

        let hostCapabilityOperation = PluginWireOperationDescriptor(
            identifier: "host.decorate",
            contractVersion: "1",
            requestFormatIdentifier: "application/json",
            responseFormatIdentifier: "application/json"
        )
        let hostCallObserver = ProbeHostCallObserver()
        let hostCapability = PluginCapability<ProbeRequest, ProbeResponse>(
            descriptor: PluginCapabilityDescriptor(
                identifier: "host.decorate",
                contractVersion: "1",
                requirement: .required
            )
        ) { request, _ in
            await hostCallObserver.record(request.text)
            return ProbeResponse(text: "host:\(request.text)")
        }
        let capabilityBinding = try PluginWireCapabilityBinding(
            operation: hostCapabilityOperation,
            capability: hostCapability
        )
        let capabilityHost = try PluginWireCapabilityHost(capabilities: [capabilityBinding])
        let sessionLifecycle = ProbeHostSessionLifecycle(capabilityHost: capabilityHost)

        let connection = try process.makeXPCConnection()
        defer { connection.invalidate() }
        let expectedPeerIdentifier = ProcessInfo.processInfo.arguments.contains("--reject-peer-requirement")
            ? "cc.nightcreek.pluginprobe.unexpected-peer"
            : extensionBundleIdentifier
        connection.invalidationHandler = {
            Task { await sessionLifecycle.peerInvalidated() }
        }
        connection.remoteObjectInterface = NSXPCInterface(with: PluginProbeService.self)
        connection.exportedInterface = NSXPCInterface(with: PluginProbeHostService.self)
        connection.exportedObject = PluginProbeHostServiceImplementation(capabilityHost: capabilityHost)
        connection.resume()
        print("xpc-expected-peer-identifier=\(expectedPeerIdentifier)")

        let peer = PluginProbeXPCClient(connection: connection)
        let codec = PluginWireCodec()
        // The manifest response is untrusted input until the XPC peer's signed code is verified.
        let handshakeFrame = try await peer.manifest()
        do {
            try ProbeCodeIdentityVerifier.verify(
                processIdentifier: connection.processIdentifier,
                expectedBundleIdentifier: expectedPeerIdentifier
            )
        } catch {
            if ProcessInfo.processInfo.arguments.contains("--reject-peer-requirement") {
                print("wire-xpc-peer-rejection=verified")
                return
            }
            throw error
        }
        print("xpc-peer-verified=\(expectedPeerIdentifier);pid=\(connection.processIdentifier)")
        let handshake = try codec.decode(handshakeFrame)
        let activation = try await capabilityHost.activate(handshake)
        await sessionLifecycle.activate(sessionID: activation.sessionID)
        let acceptance = PluginWireMessage.handshakeAccepted(
            replyingTo: handshake.messageID,
            sessionID: activation.sessionID,
            protocolVersion: activation.manifest.protocolVersion
        )
        try await peer.acceptHandshake(codec.encode(acceptance))

        let channel = PluginWireMessageChannel(
            request: { try await peer.request($0) },
            send: { try await peer.send($0) }
        )
        guard let operation = activation.manifest.operations.first(where: { $0.identifier == "probe.echo" }) else {
            throw NSError(domain: "PluginProbe", code: 13, userInfo: [
                NSLocalizedDescriptionKey: "The extension manifest did not declare probe.echo."
            ])
        }
        let endpoint = try PluginWireRemoteEndpoint<ProbeRequest, ProbeResponse>(
            manifest: activation.manifest,
            sessionID: activation.sessionID,
            operation: operation,
            channel: channel
        )
        if ProcessInfo.processInfo.arguments.contains("--disconnect-during-invocation") {
            let interruptedInvocation = Task {
                try await endpoint.handle(
                    ProbeRequest(text: "disconnect-me", delayMilliseconds: 10_000),
                    context: PluginCallContext(sessionID: activation.sessionID)
                )
            }
            await hostCallObserver.waitFor("disconnect-me")
            connection.invalidate()
            await sessionLifecycle.waitForPeerInvalidation()
            var invocationFailed = false
            do {
                _ = try await interruptedInvocation.value
            } catch {
                invocationFailed = true
            }
            guard invocationFailed, !(await sessionLifecycle.hasActiveSession()) else {
                throw NSError(domain: "PluginProbe", code: 17, userInfo: [
                    NSLocalizedDescriptionKey: "XPC invalidation did not fail the active call and revoke its session."
                ])
            }
            print("wire-xpc-disconnect=active-call-failed-session-revoked")
            return
        }
        let response = try await endpoint.handle(
            ProbeRequest(text: "plugin-wire-probe", delayMilliseconds: 0),
            context: PluginCallContext(sessionID: activation.sessionID)
        )
        print("wire-xpc-response=\(response.text)")

        let concurrentTexts = ["parallel-a", "parallel-b", "parallel-c"]
        let concurrentResponses = try await withThrowingTaskGroup(of: String.self) { group in
            for text in concurrentTexts {
                group.addTask {
                    let response = try await endpoint.handle(
                        ProbeRequest(text: text, delayMilliseconds: 100),
                        context: PluginCallContext(sessionID: activation.sessionID)
                    )
                    return response.text
                }
            }
            var values: [String] = []
            for try await value in group { values.append(value) }
            return values.sorted()
        }
        let expectedConcurrentResponses = concurrentTexts.map { "extension:host:\($0)" }.sorted()
        guard concurrentResponses == expectedConcurrentResponses else {
            throw NSError(domain: "PluginProbe", code: 14, userInfo: [
                NSLocalizedDescriptionKey: "Concurrent XPC replies were not correlated to their calls."
            ])
        }
        print("concurrent-xpc-results=\(concurrentResponses.joined(separator: ","))")

        let cancellationContext = PluginCallContext(sessionID: activation.sessionID)
        let cancelledCall = Task {
            try await endpoint.handle(
                ProbeRequest(text: "cancel-me", delayMilliseconds: 10_000),
                context: cancellationContext
            )
        }
        await hostCallObserver.waitFor("cancel-me")
        let cancellationStartedAt = ContinuousClock.now
        cancelledCall.cancel()
        do {
            _ = try await cancelledCall.value
            throw NSError(domain: "PluginProbe", code: 15, userInfo: [
                NSLocalizedDescriptionKey: "The cancelled XPC invocation returned successfully."
            ])
        } catch is CancellationError {
            let elapsed = cancellationStartedAt.duration(to: .now)
            guard elapsed < .seconds(2) else {
                throw NSError(domain: "PluginProbe", code: 16, userInfo: [
                    NSLocalizedDescriptionKey: "The extension did not stop the active invocation promptly."
                ])
            }
            print("wire-xpc-cancellation=acknowledged")
        }

        try await channel.send(PluginWireMessage.endSession(
            sessionID: activation.sessionID,
            protocolVersion: activation.manifest.protocolVersion
        ))
        await sessionLifecycle.end(sessionID: activation.sessionID)
    }

    private static func runXPCSessionProbe(process: AppExtensionProcess, rejectsPeer: Bool) async throws {
        let session = try process.makeXPCSession()
        defer { session.cancel(reason: "PluginSystem XPCSession probe completed") }

        let expectedPeerIdentifier = rejectsPeer
            ? "cc.nightcreek.pluginprobe.unexpected-peer"
            : sessionExtensionBundleIdentifier
        session.setPeerRequirement(
            .isFromSameTeam(andMatchesSigningIdentifier: expectedPeerIdentifier)
        )
        try session.activate()
        print("xpc-session-expected-peer=\(expectedPeerIdentifier)")

        let peer = XPCSessionDataPeer(session: session)
        let encoder = JSONEncoder()
        let requestFrame = try encoder.encode(SessionManifestRequest(kind: "manifestRequest"))
        let handshakeFrame: Data
        do {
            handshakeFrame = try await peer.request(requestFrame)
        } catch {
            if rejectsPeer {
                print("wire-xpc-session-peer-rejection=verified;error=\(error)")
                return
            }
            throw error
        }
        guard !rejectsPeer else {
            throw NSError(domain: "PluginProbe.XPCSession", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "XPCSession accepted an intentionally incorrect peer signing identifier."
            ])
        }

        let codec = PluginWireCodec()
        let handshake = try codec.decode(handshakeFrame)
        guard handshake.kind == .handshake,
              let manifest = handshake.manifest,
              let operation = manifest.operations.first(where: { $0.identifier == "probe.echo" }) else {
            throw NSError(domain: "PluginProbe.XPCSession", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "The XPCSession extension returned an invalid manifest."
            ])
        }

        let sessionID = UUID()
        let acceptance = PluginWireMessage.handshakeAccepted(
            replyingTo: handshake.messageID,
            sessionID: sessionID,
            protocolVersion: manifest.protocolVersion
        )
        try peer.send(codec.encode(acceptance))

        let channel = PluginWireMessageChannel(
            request: { message in
                try codec.decode(await peer.request(codec.encode(message)))
            },
            send: { message in
                try peer.send(codec.encode(message))
            }
        )
        let endpoint = try PluginWireRemoteEndpoint<ProbeRequest, ProbeResponse>(
            manifest: manifest,
            sessionID: sessionID,
            operation: operation,
            channel: channel
        )
        let response = try await endpoint.handle(
            ProbeRequest(text: "plugin-wire-session", delayMilliseconds: 0),
            context: PluginCallContext(sessionID: sessionID)
        )
        print("xpc-session-peer-requirement=accepted")
        print("wire-xpc-session-response=\(response.text)")

        try peer.send(codec.encode(.endSession(
            sessionID: sessionID,
            protocolVersion: manifest.protocolVersion
        )))
    }

    private static func runPluginSystemRuntimeProbe(identity: AppExtensionIdentity) async throws {
        let candidates = try PluginProviderAppInspector().inspect(
            providerAppURL: Bundle.main.bundleURL,
            extensionPointIdentifier: AppExtensionPoint.pluginProbe.id
        )
        guard let candidate = candidates.first(where: {
            $0.plugin.bundleIdentifier == identity.bundleIdentifier
        }) else {
            throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The signed host app did not yield a trust candidate for the selected extension."
            ])
        }

        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginSystemRuntimeProbe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: temporaryDirectory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        let trustFileURL = temporaryDirectory.appendingPathComponent("trusted-extensions.json")
        let trustStore = PluginProviderTrustStore(fileURL: trustFileURL)
        let trustRecord = try await trustStore.approve(candidate)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let validArchiveData = try encoder.encode(
            RuntimeProbeTrustArchive(schemaVersion: 1, records: [trustRecord])
        )

        var invalidArchive = try JSONSerialization.jsonObject(with: validArchiveData) as! [String: Any]
        var invalidRecords = invalidArchive["records"] as! [[String: Any]]
        var invalidRecord = invalidRecords[0]
        var invalidPluginIdentity = invalidRecord["plugin"] as! [String: Any]
        invalidPluginIdentity["signingIdentifier"] = "cc.nightcreek.pluginprobe.wrong-peer"
        invalidRecord["plugin"] = invalidPluginIdentity
        invalidRecords[0] = invalidRecord
        invalidArchive["records"] = invalidRecords
        try JSONSerialization.data(withJSONObject: invalidArchive, options: [.sortedKeys])
            .write(to: trustFileURL, options: .atomic)

        let rejectingHost = PluginExtensionRuntimeHost(
            trustStore: PluginProviderTrustStore(fileURL: trustFileURL)
        )
        var didRejectWrongPeer = false
        do {
            _ = try await rejectingHost.connect(to: identity, hostCapabilities: [])
            _ = await rejectingHost.disconnect(identity.bundleIdentifier)
        } catch {
            if let sessionError = error as? PluginExtensionXPCSessionError,
               case .handshakeTimedOut = sessionError {
                didRejectWrongPeer = true
                print("pluginsystem-runtime-peer-rejection=verified-by-bounded-handshake-timeout")
            }
            let description = String(describing: error)
            guard didRejectWrongPeer
                    || description.localizedCaseInsensitiveContains("peer forbidden")
                    || description.localizedCaseInsensitiveContains("code signing") else {
                await rejectingHost.shutdown()
                throw error
            }
            if !didRejectWrongPeer {
                didRejectWrongPeer = true
                print("pluginsystem-runtime-peer-rejection=verified;error=\(description)")
            }
        }
        await rejectingHost.shutdown()
        guard didRejectWrongPeer else {
            throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "The production runtime accepted a deliberately mismatched peer signing identifier."
            ])
        }

        // Keep the extension signing identifier correct while presenting a different trusted Team ID.
        var wrongTeamArchive = try JSONSerialization.jsonObject(with: validArchiveData) as! [String: Any]
        var wrongTeamRecords = wrongTeamArchive["records"] as! [[String: Any]]
        var wrongTeamRecord = wrongTeamRecords[0]
        var wrongTeamPluginIdentity = wrongTeamRecord["plugin"] as! [String: Any]
        wrongTeamPluginIdentity["teamIdentifier"] = "A1B2C3D4E5"
        wrongTeamRecord["plugin"] = wrongTeamPluginIdentity
        wrongTeamRecords[0] = wrongTeamRecord
        wrongTeamArchive["records"] = wrongTeamRecords
        try JSONSerialization.data(withJSONObject: wrongTeamArchive, options: [.sortedKeys])
            .write(to: trustFileURL, options: .atomic)

        let rejectingTeamHost = PluginExtensionRuntimeHost(
            trustStore: PluginProviderTrustStore(fileURL: trustFileURL)
        )
        var didRejectWrongTeam = false
        do {
            _ = try await rejectingTeamHost.connect(to: identity, hostCapabilities: [])
            _ = await rejectingTeamHost.disconnect(identity.bundleIdentifier)
        } catch {
            if let sessionError = error as? PluginExtensionXPCSessionError,
               case .handshakeTimedOut = sessionError {
                didRejectWrongTeam = true
                print("pluginsystem-runtime-team-rejection=verified-by-bounded-handshake-timeout")
            }
            let description = String(describing: error)
            guard didRejectWrongTeam
                    || description.localizedCaseInsensitiveContains("peer forbidden")
                    || description.localizedCaseInsensitiveContains("code signing") else {
                await rejectingTeamHost.shutdown()
                throw error
            }
            if !didRejectWrongTeam {
                didRejectWrongTeam = true
                print("pluginsystem-runtime-team-rejection=verified;error=\(description)")
            }
        }
        await rejectingTeamHost.shutdown()
        guard didRejectWrongTeam else {
            throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "The production runtime accepted a peer with a deliberately mismatched Team ID."
            ])
        }

        try validArchiveData.write(to: trustFileURL, options: .atomic)
        let runtimeHost = PluginExtensionRuntimeHost(
            trustStore: PluginProviderTrustStore(fileURL: trustFileURL)
        )
        let callbackCancellationObserver = ProbeHostCallObserver()
        let sessionCloseObserver = ProbeHostCallObserver()
        do {
            let hostDecorationOperation = PluginWireOperationDescriptor(
                identifier: "host.decorate",
                contractVersion: "1",
                requestFormatIdentifier: "application/json",
                responseFormatIdentifier: "application/json"
            )
            let hostDecoration = PluginCapability<RuntimeProbeRequest, RuntimeProbeResponse>(
                descriptor: PluginCapabilityDescriptor(
                    identifier: hostDecorationOperation.identifier,
                    contractVersion: hostDecorationOperation.contractVersion,
                    requirement: .required
                )
            ) { request, _ in
                if request.text == "callback-cancel-probe" {
                    await callbackCancellationObserver.record("callback-cancel-started")
                    return try await withTaskCancellationHandler {
                        try await Task.sleep(for: .seconds(30))
                        return RuntimeProbeResponse(text: "unexpected-host-capability-completion")
                    } onCancel: {
                        Task { await callbackCancellationObserver.record("callback-cancel-observed") }
                    }
                }
                if request.text == "session-close-probe" {
                    await sessionCloseObserver.record("session-close-capability-started")
                    return try await withTaskCancellationHandler {
                        try await Task.sleep(for: .seconds(30))
                        return RuntimeProbeResponse(text: "unexpected-session-close-completion")
                    } onCancel: {
                        Task { await sessionCloseObserver.record("session-close-capability-cancelled") }
                    }
                }
                if request.text == "peer-session-cancel-probe" {
                    await sessionCloseObserver.record("peer-session-cancel-capability-started")
                    return try await withTaskCancellationHandler {
                        try await Task.sleep(for: .seconds(30))
                        return RuntimeProbeResponse(text: "unexpected-peer-cancel-completion")
                    } onCancel: {
                        Task { await sessionCloseObserver.record("peer-session-cancel-capability-cancelled") }
                    }
                }
                if request.text == "process-crash-probe" {
                    await sessionCloseObserver.record("process-crash-capability-started")
                    return try await withTaskCancellationHandler {
                        try await Task.sleep(for: .seconds(30))
                        return RuntimeProbeResponse(text: "unexpected-process-crash-completion")
                    } onCancel: {
                        Task { await sessionCloseObserver.record("process-crash-capability-cancelled") }
                    }
                }
                return RuntimeProbeResponse(text: "host:\(request.text)")
            }
            let hostDecorationBinding = try PluginWireCapabilityBinding(
                operation: hostDecorationOperation,
                capability: hostDecoration
            )
            let manifest = try await runtimeHost.connect(
                to: identity,
                hostCapabilities: [hostDecorationBinding]
            )
            guard manifest.pluginIdentifier == "cc.nightcreek.pluginprobe.xpc-session",
                  let session = await runtimeHost.session(forExtensionBundleIdentifier: identity.bundleIdentifier) else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "The production runtime did not retain the accepted extension session."
                ])
            }
            let endpoint = try await session.remoteEndpoint(
                operationIdentifier: "probe.echo",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let response = try await endpoint.handle(
                RuntimeProbeRequest(text: "production-runtime-probe"),
                context: PluginCallContext(sessionID: endpoint.sessionID)
            )
            guard response.text == "xpc-session:production-runtime-probe" else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 4, userInfo: [
                    NSLocalizedDescriptionKey: "The production remote endpoint returned an unexpected response."
                ])
            }
            print("pluginsystem-runtime-response=\(response.text)")

            let callbackEndpoint = try await session.remoteEndpoint(
                operationIdentifier: "probe.echo-with-host-capability",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let callbackResponse = try await withTimeout(.seconds(8)) {
                try await callbackEndpoint.handle(
                    RuntimeProbeRequest(text: "reverse-capability-probe"),
                    context: PluginCallContext(sessionID: callbackEndpoint.sessionID)
                )
            }
            guard callbackResponse.text == "xpc-session:reverse-capability-probe|host:reverse-capability-probe" else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 7, userInfo: [
                    NSLocalizedDescriptionKey: "The provider did not return the host capability result through XPCSession."
                ])
            }
            print("pluginsystem-runtime-host-capability=\(callbackResponse.text)")

            let concurrentTexts = ["parallel-a", "parallel-b", "parallel-c"]
            let concurrentResponses = try await withThrowingTaskGroup(of: String.self) { group in
                for text in concurrentTexts {
                    group.addTask {
                        let response = try await callbackEndpoint.handle(
                            RuntimeProbeRequest(text: text),
                            context: PluginCallContext(sessionID: callbackEndpoint.sessionID)
                        )
                        return response.text
                    }
                }
                var values: [String] = []
                for try await value in group { values.append(value) }
                return values.sorted()
            }
            let expectedConcurrentResponses = concurrentTexts.map { "xpc-session:\($0)|host:\($0)" }.sorted()
            guard concurrentResponses == expectedConcurrentResponses else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 6, userInfo: [
                    NSLocalizedDescriptionKey: "Concurrent production runtime replies were mis-correlated."
                ])
            }
            print("pluginsystem-runtime-concurrent=\(concurrentResponses.joined(separator: ","))")

            let cancelledCall = Task {
                try await callbackEndpoint.handle(
                    RuntimeProbeRequest(text: "callback-cancel-probe"),
                    context: PluginCallContext(sessionID: callbackEndpoint.sessionID)
                )
            }
            try await withTimeout(.seconds(8), label: "host callback start") {
                await callbackCancellationObserver.waitFor("callback-cancel-started")
            }
            cancelledCall.cancel()
            do {
                _ = try await withTimeout(.seconds(8), label: "cancelled endpoint return") {
                    try await cancelledCall.value
                }
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 8, userInfo: [
                    NSLocalizedDescriptionKey: "The cancelled XPCSession endpoint returned successfully."
                ])
            } catch is CancellationError {
                // The production remote endpoint surfaced cancellation to its caller.
            }
            try await withTimeout(.seconds(8), label: "host callback cancellation acknowledgement") {
                await callbackCancellationObserver.waitFor("callback-cancel-observed")
            }
            print("pluginsystem-runtime-cancellation=acknowledged;host-capability-cancelled")

            let interruptedCall = Task {
                try await callbackEndpoint.handle(
                    RuntimeProbeRequest(text: "session-close-probe"),
                    context: PluginCallContext(sessionID: callbackEndpoint.sessionID)
                )
            }
            try await withTimeout(.seconds(8), label: "session-close callback start") {
                await sessionCloseObserver.waitFor("session-close-capability-started")
            }
            let didDisconnectActiveSession = await runtimeHost.disconnect(identity.bundleIdentifier)
            guard didDisconnectActiveSession else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 5, userInfo: [
                    NSLocalizedDescriptionKey: "The production runtime did not close the active callback session."
                ])
            }
            do {
                _ = try await withTimeout(.seconds(8), label: "disconnected endpoint failure") {
                    try await interruptedCall.value
                }
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 9, userInfo: [
                    NSLocalizedDescriptionKey: "The disconnected XPCSession endpoint returned successfully."
                ])
            } catch PluginExtensionXPCSessionError.transportCancelled {
                // Closing the XPC session failed the pending request as expected.
            }
            try await withTimeout(.seconds(8), label: "session-close capability cancellation") {
                await sessionCloseObserver.waitFor("session-close-capability-cancelled")
            }
            print("pluginsystem-runtime-interruption=active-call-failed;capability-cancelled")

            let reconnectedManifest = try await runtimeHost.connect(
                to: identity,
                hostCapabilities: [hostDecorationBinding]
            )
            guard reconnectedManifest.pluginIdentifier == "cc.nightcreek.pluginprobe.xpc-session",
                  let reconnectedSession = await runtimeHost.session(
                    forExtensionBundleIdentifier: identity.bundleIdentifier
                  ) else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 10, userInfo: [
                    NSLocalizedDescriptionKey: "The production runtime did not establish a new session after disconnect."
                ])
            }
            let reconnectedEndpoint = try await reconnectedSession.remoteEndpoint(
                operationIdentifier: "probe.echo",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let reconnectedResponse = try await reconnectedEndpoint.handle(
                RuntimeProbeRequest(text: "after-disconnect"),
                context: PluginCallContext(sessionID: reconnectedEndpoint.sessionID)
            )
            guard reconnectedResponse.text == "xpc-session:after-disconnect" else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 11, userInfo: [
                    NSLocalizedDescriptionKey: "The XPCSession did not recover after establishing a new session."
                ])
            }
            print("pluginsystem-runtime-reconnect=verified")

            let didDisconnect = await runtimeHost.disconnect(identity.bundleIdentifier)
            guard didDisconnect else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 12, userInfo: [
                    NSLocalizedDescriptionKey: "The production runtime did not close the reconnected session."
                ])
            }

            let peerInterruptedManifest = try await runtimeHost.connect(
                to: identity,
                hostCapabilities: [hostDecorationBinding]
            )
            guard peerInterruptedManifest.pluginIdentifier == "cc.nightcreek.pluginprobe.xpc-session",
                  let peerInterruptedSession = await runtimeHost.session(
                    forExtensionBundleIdentifier: identity.bundleIdentifier
                  ) else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 13, userInfo: [
                    NSLocalizedDescriptionKey: "The production runtime did not reconnect before the peer-cancel probe."
                ])
            }
            let peerInterruptedCallbackEndpoint = try await peerInterruptedSession.remoteEndpoint(
                operationIdentifier: "probe.echo-with-host-capability",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let peerInterruptedCall = Task {
                try await peerInterruptedCallbackEndpoint.handle(
                    RuntimeProbeRequest(text: "peer-session-cancel-probe"),
                    context: PluginCallContext(sessionID: peerInterruptedCallbackEndpoint.sessionID)
                )
            }
            try await withTimeout(.seconds(8), label: "peer-cancel host capability start") {
                await sessionCloseObserver.waitFor("peer-session-cancel-capability-started")
            }
            let peerCancellationEndpoint = try await peerInterruptedSession.remoteEndpoint(
                operationIdentifier: "probe.cancel-session",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            var peerInvocationFailed = false
            do {
                _ = try await withTimeout(.seconds(8), label: "peer-cancelled endpoint") {
                    try await peerCancellationEndpoint.handle(
                        RuntimeProbeRequest(text: "cancel-session"),
                        context: PluginCallContext(sessionID: peerCancellationEndpoint.sessionID)
                    )
                }
            } catch {
                peerInvocationFailed = true
            }
            guard peerInvocationFailed else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 14, userInfo: [
                    NSLocalizedDescriptionKey: "The endpoint unexpectedly succeeded after the peer cancelled its XPCSession."
                ])
            }
            try await withTimeout(.seconds(8), label: "peer-cancel host capability cancellation") {
                await sessionCloseObserver.waitFor("peer-session-cancel-capability-cancelled")
            }
            var activeCallFailed = false
            do {
                _ = try await withTimeout(.seconds(8), label: "peer-cancelled callback endpoint") {
                    try await peerInterruptedCall.value
                }
            } catch {
                activeCallFailed = true
            }
            guard activeCallFailed else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 19, userInfo: [
                    NSLocalizedDescriptionKey: "The active callback endpoint unexpectedly succeeded after its peer cancelled the session."
                ])
            }
            try await withTimeout(.seconds(8), label: "peer-cancelled session termination") {
                while true {
                    if await peerInterruptedSession.isClosed { return }
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            guard await runtimeHost.activeExtensionBundleIdentifiers().isEmpty,
                  await runtimeHost.session(forExtensionBundleIdentifier: identity.bundleIdentifier) == nil else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 15, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime kept a peer-cancelled session active."
                ])
            }
            print("pluginsystem-runtime-peer-interruption=active-call-failed;capability-cancelled;session-closed")

            let recoveredManifest = try await runtimeHost.connect(
                to: identity,
                hostCapabilities: [hostDecorationBinding]
            )
            guard recoveredManifest.pluginIdentifier == "cc.nightcreek.pluginprobe.xpc-session",
                  let recoveredSession = await runtimeHost.session(
                    forExtensionBundleIdentifier: identity.bundleIdentifier
                  ) else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 16, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime did not reconnect after peer-side XPCSession cancellation."
                ])
            }
            let recoveredEndpoint = try await recoveredSession.remoteEndpoint(
                operationIdentifier: "probe.echo",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let recoveredResponse = try await recoveredEndpoint.handle(
                RuntimeProbeRequest(text: "after-peer-cancel"),
                context: PluginCallContext(sessionID: recoveredEndpoint.sessionID)
            )
            guard recoveredResponse.text == "xpc-session:after-peer-cancel" else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 17, userInfo: [
                    NSLocalizedDescriptionKey: "The new session failed after peer-side XPCSession cancellation."
                ])
            }
            print("pluginsystem-runtime-peer-reconnect=verified")

            let processIdentifierEndpoint = try await recoveredSession.remoteEndpoint(
                operationIdentifier: "probe.process-identifier",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let processIdentifierBeforeCrashResponse = try await processIdentifierEndpoint.handle(
                RuntimeProbeRequest(text: "before-crash"),
                context: PluginCallContext(sessionID: processIdentifierEndpoint.sessionID)
            )
            guard let processIdentifierBeforeCrash = Int(
                processIdentifierBeforeCrashResponse.text
                    .split(separator: ":")
                    .dropFirst()
                    .first ?? ""
            ) else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 20, userInfo: [
                    NSLocalizedDescriptionKey: "The extension did not return a valid process identifier before the crash probe."
                ])
            }

            let processCrashCallbackEndpoint = try await recoveredSession.remoteEndpoint(
                operationIdentifier: "probe.echo-with-host-capability",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let processCrashCallback = Task {
                try await processCrashCallbackEndpoint.handle(
                    RuntimeProbeRequest(text: "process-crash-probe"),
                    context: PluginCallContext(sessionID: processCrashCallbackEndpoint.sessionID)
                )
            }
            try await withTimeout(.seconds(8), label: "process-crash host capability start") {
                await sessionCloseObserver.waitFor("process-crash-capability-started")
            }

            let processTerminationEndpoint = try await recoveredSession.remoteEndpoint(
                operationIdentifier: "probe.terminate-process",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            var processTerminationCallFailed = false
            do {
                _ = try await withTimeout(.seconds(8), label: "extension process termination") {
                    try await processTerminationEndpoint.handle(
                        RuntimeProbeRequest(text: "terminate"),
                        context: PluginCallContext(sessionID: processTerminationEndpoint.sessionID)
                    )
                }
            } catch {
                processTerminationCallFailed = true
            }
            guard processTerminationCallFailed else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 21, userInfo: [
                    NSLocalizedDescriptionKey: "The process-termination endpoint unexpectedly returned successfully."
                ])
            }
            try await withTimeout(.seconds(8), label: "process-crash host capability cancellation") {
                await sessionCloseObserver.waitFor("process-crash-capability-cancelled")
            }
            var processCrashCallbackFailed = false
            do {
                _ = try await withTimeout(.seconds(8), label: "process-crash callback endpoint failure") {
                    try await processCrashCallback.value
                }
            } catch {
                processCrashCallbackFailed = true
            }
            guard processCrashCallbackFailed else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 22, userInfo: [
                    NSLocalizedDescriptionKey: "The active callback unexpectedly succeeded after the extension process exited."
                ])
            }
            try await withTimeout(.seconds(8), label: "crashed extension session termination") {
                while true {
                    if await recoveredSession.isClosed { return }
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            guard await runtimeHost.activeExtensionBundleIdentifiers().isEmpty,
                  await runtimeHost.session(forExtensionBundleIdentifier: identity.bundleIdentifier) == nil else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 23, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime kept the crashed extension session active."
                ])
            }

            let postCrashManifest = try await runtimeHost.connect(
                to: identity,
                hostCapabilities: [hostDecorationBinding]
            )
            guard postCrashManifest.pluginIdentifier == "cc.nightcreek.pluginprobe.xpc-session",
                  let postCrashSession = await runtimeHost.session(
                    forExtensionBundleIdentifier: identity.bundleIdentifier
                  ) else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 24, userInfo: [
                    NSLocalizedDescriptionKey: "The production runtime did not reconnect after the extension process exited."
                ])
            }
            let postCrashProcessIdentifierEndpoint = try await postCrashSession.remoteEndpoint(
                operationIdentifier: "probe.process-identifier",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let postCrashProcessIdentifierResponse = try await postCrashProcessIdentifierEndpoint.handle(
                RuntimeProbeRequest(text: "after-crash"),
                context: PluginCallContext(sessionID: postCrashProcessIdentifierEndpoint.sessionID)
            )
            guard let postCrashProcessIdentifier = Int(
                postCrashProcessIdentifierResponse.text
                    .split(separator: ":")
                    .dropFirst()
                    .first ?? ""
            ), postCrashProcessIdentifier != processIdentifierBeforeCrash else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 25, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime did not establish a session with a new extension process after the crash."
                ])
            }
            let postCrashEchoEndpoint = try await postCrashSession.remoteEndpoint(
                operationIdentifier: "probe.echo",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let postCrashEchoResponse = try await postCrashEchoEndpoint.handle(
                RuntimeProbeRequest(text: "after-process-crash"),
                context: PluginCallContext(sessionID: postCrashEchoEndpoint.sessionID)
            )
            guard postCrashEchoResponse.text == "xpc-session:after-process-crash" else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 26, userInfo: [
                    NSLocalizedDescriptionKey: "The endpoint failed after reconnecting to the relaunched extension process."
                ])
            }
            print("pluginsystem-runtime-process-crash=active-call-failed;capability-cancelled;session-closed")
            print("pluginsystem-runtime-process-restart=verified;old-pid=\(processIdentifierBeforeCrash);new-pid=\(postCrashProcessIdentifier)")

            guard let idleProcessPID = pid_t(exactly: postCrashProcessIdentifier),
                  idleProcessPID > 0,
                  Darwin.kill(idleProcessPID, 0) == 0 else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 31, userInfo: [
                    NSLocalizedDescriptionKey: "The idle extension process exited before the spontaneous-termination probe."
                ])
            }
            guard Darwin.kill(idleProcessPID, SIGKILL) == 0 else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 32, userInfo: [
                    NSLocalizedDescriptionKey: "The host could not terminate the idle extension process."
                ])
            }
            try await withTimeout(.seconds(8), label: "idle extension process termination") {
                while true {
                    if await postCrashSession.isClosed { return }
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            guard await runtimeHost.activeExtensionBundleIdentifiers().isEmpty,
                  await runtimeHost.session(forExtensionBundleIdentifier: identity.bundleIdentifier) == nil else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 33, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime kept the idle terminated extension session registered."
                ])
            }
            print("pluginsystem-runtime-idle-process-termination=session-closed;registry-cleared;pid=\(postCrashProcessIdentifier)")

            let idleProcessRecoveryManifest = try await runtimeHost.connect(
                to: identity,
                hostCapabilities: [hostDecorationBinding]
            )
            guard idleProcessRecoveryManifest.pluginIdentifier == "cc.nightcreek.pluginprobe.xpc-session",
                  let idleProcessRecoverySession = await runtimeHost.session(
                    forExtensionBundleIdentifier: identity.bundleIdentifier
                  ) else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 34, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime did not reconnect after an idle extension process exit."
                ])
            }
            let idleProcessRecoveryIdentifierEndpoint = try await idleProcessRecoverySession.remoteEndpoint(
                operationIdentifier: "probe.process-identifier",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let idleProcessRecoveryIdentifierResponse = try await idleProcessRecoveryIdentifierEndpoint.handle(
                RuntimeProbeRequest(text: "after-idle-process-exit"),
                context: PluginCallContext(sessionID: idleProcessRecoveryIdentifierEndpoint.sessionID)
            )
            guard let idleProcessRecoveryIdentifier = Int(
                idleProcessRecoveryIdentifierResponse.text
                    .split(separator: ":")
                    .dropFirst()
                    .first ?? ""
            ), idleProcessRecoveryIdentifier != postCrashProcessIdentifier else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 35, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime did not create a new process after the idle extension exit."
                ])
            }
            let idleProcessRecoveryEndpoint = try await idleProcessRecoverySession.remoteEndpoint(
                operationIdentifier: "probe.echo",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let idleProcessRecoveryResponse = try await idleProcessRecoveryEndpoint.handle(
                RuntimeProbeRequest(text: "after-idle-process-exit"),
                context: PluginCallContext(sessionID: idleProcessRecoveryEndpoint.sessionID)
            )
            guard idleProcessRecoveryResponse.text == "xpc-session:after-idle-process-exit" else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 36, userInfo: [
                    NSLocalizedDescriptionKey: "The endpoint failed after recovery from an idle process exit."
                ])
            }
            print("pluginsystem-runtime-idle-process-recovery=verified;old-pid=\(postCrashProcessIdentifier);new-pid=\(idleProcessRecoveryIdentifier)")

            let malformedFrameEndpoint = try await idleProcessRecoverySession.remoteEndpoint(
                operationIdentifier: "probe.send-malformed-frame",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            var malformedFrameFailedClosed = false
            do {
                _ = try await withTimeout(.seconds(8), label: "malformed frame rejection") {
                    try await malformedFrameEndpoint.handle(
                        RuntimeProbeRequest(text: "send-malformed-frame"),
                        context: PluginCallContext(sessionID: malformedFrameEndpoint.sessionID)
                    )
                }
            } catch PluginExtensionXPCSessionError.invalidWireFrame(.malformedFrame) {
                malformedFrameFailedClosed = true
            }
            guard malformedFrameFailedClosed else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 27, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime did not fail the pending call with the malformed-frame error."
                ])
            }
            try await withTimeout(.seconds(8), label: "malformed-frame session closure") {
                while true {
                    if await idleProcessRecoverySession.isClosed { return }
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            guard await runtimeHost.activeExtensionBundleIdentifiers().isEmpty,
                  await runtimeHost.session(forExtensionBundleIdentifier: identity.bundleIdentifier) == nil else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 28, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime kept the malformed-frame session active."
                ])
            }
            print("pluginsystem-runtime-malformed-frame=call-failed;session-closed;registry-cleared")

            let malformedFrameRecoveryManifest = try await runtimeHost.connect(
                to: identity,
                hostCapabilities: [hostDecorationBinding]
            )
            guard malformedFrameRecoveryManifest.pluginIdentifier == "cc.nightcreek.pluginprobe.xpc-session",
                  let malformedFrameRecoverySession = await runtimeHost.session(
                    forExtensionBundleIdentifier: identity.bundleIdentifier
                  ) else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 29, userInfo: [
                    NSLocalizedDescriptionKey: "The runtime did not reconnect after rejecting the malformed frame."
                ])
            }
            let malformedFrameRecoveryEndpoint = try await malformedFrameRecoverySession.remoteEndpoint(
                operationIdentifier: "probe.echo",
                as: RuntimeProbeRequest.self,
                returning: RuntimeProbeResponse.self
            )
            let malformedFrameRecoveryResponse = try await malformedFrameRecoveryEndpoint.handle(
                RuntimeProbeRequest(text: "after-malformed-frame"),
                context: PluginCallContext(sessionID: malformedFrameRecoveryEndpoint.sessionID)
            )
            guard malformedFrameRecoveryResponse.text == "xpc-session:after-malformed-frame" else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 30, userInfo: [
                    NSLocalizedDescriptionKey: "The endpoint failed after reconnecting from a malformed frame."
                ])
            }
            print("pluginsystem-runtime-malformed-frame-reconnect=verified")

            let didDisconnectAfterProcessRecovery = await runtimeHost.disconnect(identity.bundleIdentifier)
            guard didDisconnectAfterProcessRecovery else {
                throw NSError(domain: "PluginProbe.PluginSystemRuntime", code: 18, userInfo: [
                    NSLocalizedDescriptionKey: "The recovered process XPCSession could not be cleanly disconnected."
                ])
            }
            await runtimeHost.shutdown()
            print("pluginsystem-runtime-disconnect=verified")
            print("pluginsystem-runtime-shutdown=complete")
        } catch {
            await runtimeHost.shutdown()
            throw error
        }
    }

    private static func withTimeout<Value: Sendable>(
        _ duration: Duration,
        label: String = "XPCSession callback",
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: duration)
                throw NSError(domain: "PluginProbe.Timeout", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "The \(label) probe timed out."
                ])
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else {
                throw NSError(domain: "PluginProbe.Timeout", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "The XPCSession callback probe ended without a result."
                ])
            }
            return result
        }
    }
}
