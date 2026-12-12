import Foundation

/// Stable identity and release metadata for a host-provided plugin endpoint.
///
/// The descriptor is metadata only. It does not load code, grant permissions, or
/// make a plugin available to a running host session.
public struct PluginDescriptor: Hashable, Sendable {
    public let identifier: String
    public let version: String
    public let displayName: String

    public init(identifier: String, version: String, displayName: String) {
        self.identifier = identifier
        self.version = version
        self.displayName = displayName
    }
}

/// Stable identity and contract version for one operation a plugin may call.
public struct PluginCapabilityDescriptor: Hashable, Sendable {
    public enum Requirement: Hashable, Sendable {
        case required
        case optional
    }

    public let identifier: String
    public let contractVersion: String
    public let requirement: Requirement

    public init(
        identifier: String,
        contractVersion: String,
        requirement: Requirement
    ) {
        self.identifier = identifier
        self.contractVersion = contractVersion
        self.requirement = requirement
    }
}

public enum PluginCapabilityBindingIssue: Equatable, Sendable {
    case missingRequired(String)
    case missingOptional(String)
    case incompatibleVersion(identifier: String, expected: String, available: String, required: Bool)
}

public struct PluginCapabilityBindingReport: Equatable, Sendable {
    public let availableIdentifiers: Set<String>
    public let issues: [PluginCapabilityBindingIssue]

    public var canStart: Bool {
        !issues.contains { issue in
            if case .missingRequired = issue { return true }
            return false
        } && !issues.contains { issue in
            if case .incompatibleVersion(_, _, _, required: true) = issue { return true }
            return false
        }
    }
}

/// Checks a plugin's declared capability requirements against host offerings.
public enum PluginCapabilityBinding {
    public static func validate(
        required: [PluginCapabilityDescriptor],
        available: [PluginCapabilityDescriptor]
    ) -> PluginCapabilityBindingReport {
        let availableByIdentifier = Dictionary(
            available.map { ($0.identifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var issues: [PluginCapabilityBindingIssue] = []
        var boundIdentifiers: Set<String> = []

        for requirement in required {
            guard let hostCapability = availableByIdentifier[requirement.identifier] else {
                switch requirement.requirement {
                case .required: issues.append(.missingRequired(requirement.identifier))
                case .optional: issues.append(.missingOptional(requirement.identifier))
                }
                continue
            }
            guard hostCapability.contractVersion == requirement.contractVersion else {
                issues.append(.incompatibleVersion(
                    identifier: requirement.identifier,
                    expected: requirement.contractVersion,
                    available: hostCapability.contractVersion,
                    required: requirement.requirement == .required
                ))
                continue
            }
            boundIdentifiers.insert(requirement.identifier)
        }

        return PluginCapabilityBindingReport(availableIdentifiers: boundIdentifiers, issues: issues)
    }
}

/// Identifies one invocation and the plugin session that issued it.
public struct PluginCallContext: Hashable, Sendable {
    public let sessionID: UUID
    public let callID: UUID

    public init(sessionID: UUID, callID: UUID = UUID()) {
        self.sessionID = sessionID
        self.callID = callID
    }
}

/// A typed capability port which the host injects into a plugin implementation.
///
/// The host owns the operation closure and maps it to a package's public API.
/// Request and response types remain owned by that capability's domain.
public struct PluginCapability<Request: Sendable, Response: Sendable>: Sendable {
    public let descriptor: PluginCapabilityDescriptor
    private let operation: @Sendable (Request, PluginCallContext) async throws -> Response

    public init(
        descriptor: PluginCapabilityDescriptor,
        operation: @escaping @Sendable (Request, PluginCallContext) async throws -> Response
    ) {
        self.descriptor = descriptor
        self.operation = operation
    }

    public func call(
        _ request: Request,
        context: PluginCallContext
    ) async throws -> Response {
        try await operation(request, context)
    }
}

/// A typed request/response endpoint supplied directly by the host.
///
/// Each extension point chooses its own `Request` and `Response` types. This
/// protocol intentionally does not define a universal payload, registry, or
/// mathematical behavior.
public protocol PluginEndpoint<Request, Response>: Sendable {
    associatedtype Request: Sendable
    associatedtype Response: Sendable

    var descriptor: PluginDescriptor { get }

    func handle(_ request: Request, context: PluginCallContext) async throws -> Response
}

/// A fixed, host-owned collection of endpoints for one typed extension point.
///
/// The host decides which endpoints are present for the lifetime of this value.
/// There is no global registry, dynamic code loading, or implicit replacement.
public struct PluginEndpointSet<Endpoint: PluginEndpoint>: Sendable {
    public let endpoints: [Endpoint]

    public init(endpoints: [Endpoint]) {
        self.endpoints = endpoints
    }

    public func invoke(
        _ request: Endpoint.Request,
        context: PluginCallContext
    ) async throws -> [Endpoint.Response] {
        var responses: [Endpoint.Response] = []
        for endpoint in endpoints {
            responses.append(try await endpoint.handle(request, context: context))
        }
        return responses
    }
}
