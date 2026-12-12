import Foundation
import FunctionDefinitions
import PlaneFeature
import PlaneFeatureApple
import PluginSystem
import Testing
@testable import eMathica

@MainActor
struct PlaneSamplingExternalPluginAdapterTests {
    @Test func adapterPassesBoundedPlaneEvidenceAndAcceptsCurrentGeneration() async throws {
        let workspace = try PlaneWorkspaceModel()
        let snapshot = await workspace.inspectSelectedSampling(maximumEvents: 24)
        guard case .sampled(let ticket) = snapshot.start else {
            Issue.record("The default Plane curve should produce a sampling ticket")
            return
        }
        let functionIdentity = ticket.functionDefinitionBasis.identity.rawValue
        let sessionID = UUID()
        let adapter = PlaneSamplingExternalPluginAdapter(sessionID: sessionID) { request, context in
            #expect(context.sessionID == sessionID)
            #expect(request.observations.count <= 8)
            #expect(request.functionIdentity == functionIdentity)
            return PlaneSamplingInspectionWireResponse(
                generationIdentity: request.generationIdentity,
                findings: [.init(label: "remote point", parameter: 0.125)]
            )
        }

        let markerSet = try await adapter.inspect(snapshot: snapshot, maximumObservations: 8)

        #expect(markerSet.samplingGenerationIdentity == snapshotGeneration(snapshot))
        #expect(markerSet.markers == [PlaneSamplingInspectionMarker(label: "remote point", location: .point(parameter: 0.125))])
        #expect(workspace.acceptSamplingInspectionMarkers(markerSet))
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func adapterRejectsRemoteReportForAnotherGeneration() async throws {
        let workspace = try PlaneWorkspaceModel()
        let snapshot = await workspace.inspectSelectedSampling(maximumEvents: 24)
        let adapter = PlaneSamplingExternalPluginAdapter(sessionID: UUID()) { _, _ in
            PlaneSamplingInspectionWireResponse(generationIdentity: UUID(), findings: [])
        }

        do {
            _ = try await adapter.inspect(snapshot: snapshot)
            Issue.record("The remote response must match the submitted sampling generation")
        } catch let error as PlaneSamplingInspectionWireContractError {
            #expect(error == .responseDoesNotMatchSnapshot)
        }
        await workspace.cancelSamplingForHostDeparture()
    }

    private func snapshotGeneration(_ snapshot: PlaneSamplingInspectionSnapshot) -> UUID? {
        guard case .sampled(let ticket) = snapshot.start else { return nil }
        return ticket.generationIdentity
    }

}
