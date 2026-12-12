import Foundation
import PlaneFeature
import PlaneFeatureApple
import PluginSystem
import PluginSystemMacOS
import PluginSystemTransport
import PluginSystemWire

struct PlaneSamplingExternalPluginChoice: Identifiable, Equatable, Sendable {
    let bundleIdentifier: String
    let displayName: String

    var id: String { bundleIdentifier }
}

enum PlaneSamplingExternalPluginContract {
    static let operation = PluginWireOperationDescriptor(
        identifier: "emathica.plane.sampling.inspect",
        contractVersion: "1",
        requestFormatIdentifier: "application/vnd.emathica.plane-sampling-request.v1+json",
        responseFormatIdentifier: "application/vnd.emathica.plane-sampling-response.v1+json"
    )
}

enum PlaneSamplingExternalPluginAdapterError: Error, Equatable, Sendable {
    case operationNotDeclared
    case incompatibleOperation
}

/// App-owned bridge from the Plane contract to one manifest-declared remote operation.
/// The adapter passes evidence and basis identifiers to the plugin, then validates its
/// proposed markers against the same Plane snapshot before the workspace can accept them.
struct PlaneSamplingExternalPluginAdapter: Sendable {
    typealias Invoke = @Sendable (
        PlaneSamplingInspectionWireRequest,
        PluginCallContext
    ) async throws -> PlaneSamplingInspectionWireResponse

    let sessionID: UUID
    private let invokeOperation: Invoke

    init(sessionID: UUID, invoke: @escaping Invoke) {
        self.sessionID = sessionID
        invokeOperation = invoke
    }

    @available(macOS 26.0, *)
    init(session: PluginExtensionXPCSession) async throws {
        let manifest = await session.pluginManifest
        guard let operation = manifest.operations.first(where: {
            $0.identifier == PlaneSamplingExternalPluginContract.operation.identifier
        }) else {
            throw PlaneSamplingExternalPluginAdapterError.operationNotDeclared
        }
        guard operation == PlaneSamplingExternalPluginContract.operation else {
            throw PlaneSamplingExternalPluginAdapterError.incompatibleOperation
        }
        let endpoint = try await session.remoteEndpoint(
            operationIdentifier: operation.identifier,
            as: PlaneSamplingInspectionWireRequest.self,
            returning: PlaneSamplingInspectionWireResponse.self
        )
        self.init(sessionID: endpoint.sessionID) { request, context in
            try await endpoint.handle(request, context: context)
        }
    }

    func inspect(
        snapshot: PlaneSamplingInspectionSnapshot,
        maximumObservations: Int = PlaneSamplingInspectionWireRequest.maximumObservationCount
    ) async throws -> PlaneSamplingInspectionMarkerSet {
        let request = try PlaneSamplingInspectionWireRequest(
            snapshot: snapshot,
            maximumObservations: maximumObservations
        )
        let response = try await invokeOperation(
            request,
            PluginCallContext(sessionID: sessionID)
        )
        return try response.markerSet(matching: request, snapshot: snapshot)
    }
}
