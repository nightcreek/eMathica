import Foundation
import PlaneFeature
import PluginSystemWire

/// The Plane-specific operation implemented by the isolated ExtensionKit sample plugin.
/// This remains outside the general PluginSystem package and uses PlaneFeature's
/// domain-owned wire contract.
public enum PlaneSamplingProviderOperation {
    public static let descriptor = PluginWireOperationDescriptor(
        identifier: "emathica.plane.sampling.inspect",
        contractVersion: "1",
        requestFormatIdentifier: "application/vnd.emathica.plane-sampling-request.v1+json",
        responseFormatIdentifier: "application/vnd.emathica.plane-sampling-response.v1+json"
    )

    public static func response(
        to request: PlaneSamplingInspectionWireRequest
    ) -> PlaneSamplingInspectionWireResponse {
        PlaneSamplingInspectionWireResponse(
            generationIdentity: request.generationIdentity,
            findings: findings(in: request.observations)
        )
    }

    public static func handle(_ payload: Data) throws -> Data {
        let request = try JSONDecoder().decode(PlaneSamplingInspectionWireRequest.self, from: payload)
        return try JSONEncoder().encode(response(to: request))
    }

    static func findings(
        in observations: [PlaneSamplingInspectionWireObservation]
    ) -> [PlaneSamplingInspectionWireResponse.Finding] {
        var result: [PlaneSamplingInspectionWireResponse.Finding] = []
        result.reserveCapacity(min(observations.count, PlaneSamplingInspectionWireResponse.maximumFindingCount))

        for observation in observations {
            guard result.count < PlaneSamplingInspectionWireResponse.maximumFindingCount else { break }
            switch observation.kind {
            case .point:
                guard let parameter = observation.parameter,
                      let outcome = observation.outcome,
                      outcome != "value" else { continue }
                let boundedOutcome = String(outcome.prefix(32))
                let detail = observation.detail.map { ": \(String($0.prefix(192)))" } ?? ""
                result.append(.init(label: "采样点 \(boundedOutcome)\(detail)", parameter: parameter))

            case .interval:
                guard let decision = observation.decision,
                      decision != "accepted",
                      decision != "subdivided",
                      let lower = observation.lower,
                      let upper = observation.upper else { continue }
                result.append(
                    .init(label: "采样区间 \(String(decision.prefix(48)))", lower: lower, upper: upper)
                )
            }
        }

        return result
    }
}
