import Foundation

public enum PluginHostError: Error, Sendable {
    case capabilitiesUnavailable(PluginCapabilityBindingReport)
    case endpointDescriptorMismatch(expected: String, actual: String)
}

/// Typed handle retained by the host for one active plugin instance.
public struct PluginActivation<Endpoint: PluginEndpoint>: Sendable {
    public let descriptor: PluginDescriptor
    public let sessionID: UUID
    private let session: PluginSession<Endpoint>

    fileprivate init(descriptor: PluginDescriptor, session: PluginSession<Endpoint>) {
        self.descriptor = descriptor
        self.sessionID = session.id
        self.session = session
    }

    public func invoke(_ request: Endpoint.Request) async -> PluginSessionReceipt<Endpoint.Response> {
        await session.invoke(request)
    }
}

private protocol PluginSessionRegistration: Sendable {
    var descriptor: PluginDescriptor { get }
    func end() async
}

private struct PluginSessionRegistrationBox<Endpoint: PluginEndpoint>: PluginSessionRegistration {
    let descriptor: PluginDescriptor
    let session: PluginSession<Endpoint>

    func end() async { await session.end() }
}

/// Host-owned activation registry with explicit, fixed session lifetimes.
public actor PluginHost {
    private var active: [UUID: any PluginSessionRegistration] = [:]

    public init() {}

    public func activate<Endpoint: PluginEndpoint>(
        descriptor: PluginDescriptor,
        requiredCapabilities: [PluginCapabilityDescriptor],
        availableCapabilities: [PluginCapabilityDescriptor],
        makeEndpoint: @Sendable (PluginSessionAuthority) async throws -> Endpoint
    ) async throws -> PluginActivation<Endpoint> {
        let binding = PluginCapabilityBinding.validate(
            required: requiredCapabilities,
            available: availableCapabilities
        )
        guard binding.canStart else {
            throw PluginHostError.capabilitiesUnavailable(binding)
        }

        let authority = PluginSessionAuthority()
        do {
            let endpoint = try await makeEndpoint(authority)
            guard endpoint.descriptor.identifier == descriptor.identifier,
                  endpoint.descriptor.version == descriptor.version else {
                await authority.end()
                throw PluginHostError.endpointDescriptorMismatch(
                    expected: "\(descriptor.identifier)@\(descriptor.version)",
                    actual: "\(endpoint.descriptor.identifier)@\(endpoint.descriptor.version)"
                )
            }

            let session = PluginSession(endpoint: endpoint, authority: authority)
            let activation = PluginActivation(descriptor: descriptor, session: session)
            active[activation.sessionID] = PluginSessionRegistrationBox(
                descriptor: descriptor,
                session: session
            )
            return activation
        } catch {
            await authority.end()
            throw error
        }
    }

    @discardableResult
    public func deactivate(sessionID: UUID) async -> Bool {
        guard let registration = active.removeValue(forKey: sessionID) else { return false }
        await registration.end()
        return true
    }

    public var activePlugins: [PluginDescriptor] {
        active.values.map(\.descriptor).sorted { $0.identifier < $1.identifier }
    }
}
