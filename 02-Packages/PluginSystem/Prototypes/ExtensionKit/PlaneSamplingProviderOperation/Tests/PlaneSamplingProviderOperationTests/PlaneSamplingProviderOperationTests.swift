import Foundation
import PlaneFeature
@testable import PlaneSamplingProviderOperation
import Testing

@Test func operationDescriptorMatchesThePlaneHostContract() {
    #expect(PlaneSamplingProviderOperation.descriptor.identifier == "emathica.plane.sampling.inspect")
    #expect(PlaneSamplingProviderOperation.descriptor.contractVersion == "1")
    #expect(
        PlaneSamplingProviderOperation.descriptor.requestFormatIdentifier
            == "application/vnd.emathica.plane-sampling-request.v1+json"
    )
    #expect(
        PlaneSamplingProviderOperation.descriptor.responseFormatIdentifier
            == "application/vnd.emathica.plane-sampling-response.v1+json"
    )
}

@Test func operationMarksFailedPointsAndTerminalIntervalsOnly() {
    let findings = PlaneSamplingProviderOperation.findings(in: [
        .init(kind: .point, parameter: -1, outcome: "undefined", detail: "outside domain"),
        .init(kind: .point, parameter: 0, outcome: "value", sampleX: 0, sampleY: 1),
        .init(kind: .interval, lower: -1, midpoint: -0.5, upper: 0, decision: "subdivided"),
        .init(kind: .interval, lower: 0, midpoint: 0.5, upper: 1, decision: "maximumDepthReached"),
    ])

    #expect(findings.count == 2)
    #expect(findings[0].locationKind == .point)
    #expect(findings[0].parameter == -1)
    #expect(findings[0].label.contains("undefined"))
    #expect(findings[1].locationKind == .interval)
    #expect(findings[1].lower == 0)
    #expect(findings[1].upper == 1)
    #expect(findings[1].label.contains("maximumDepthReached"))
}

@Test func operationBoundsFindingsAndLabelLength() {
    let observations = (0..<300).map { index in
        PlaneSamplingInspectionWireObservation(
            kind: .point,
            parameter: Double(index % 3),
            outcome: String(repeating: "x", count: 200),
            detail: String(repeating: "d", count: 600)
        )
    }

    let findings = PlaneSamplingProviderOperation.findings(in: observations)

    #expect(findings.count == PlaneSamplingInspectionWireResponse.maximumFindingCount)
    #expect(findings.allSatisfy { $0.label.count <= 256 })
}

@Test func operationResponsePreservesGenerationAndJSONContract() throws {
    let payload = Data(
        """
        {
          "schemaVersion": 1,
          "generationIdentity": "00000000-0000-0000-0000-000000000001",
          "functionIdentity": "00000000-0000-0000-0000-000000000002",
          "functionRevision": 3,
          "viewIdentity": "00000000-0000-0000-0000-000000000003",
          "viewRevision": 4,
          "parameterLowerBound": -2,
          "parameterUpperBound": 2,
          "samplingStatus": "partial",
          "algorithmIdentifier": "test.sampler",
          "algorithmVersion": 1,
          "evaluatorMethod": "test.evaluator",
          "quality": "preview",
          "evaluationCount": 1,
          "refinementCount": 0,
          "omittedObservationCount": 0,
          "observations": [
            { "kind": "point", "parameter": -1, "outcome": "undefined", "detail": "domain" }
          ]
        }
        """.utf8
    )
    let request = try JSONDecoder().decode(PlaneSamplingInspectionWireRequest.self, from: payload)

    let responseData = try PlaneSamplingProviderOperation.handle(payload)
    let response = try JSONDecoder().decode(PlaneSamplingInspectionWireResponse.self, from: responseData)

    #expect(response.generationIdentity == request.generationIdentity)
    #expect(response.findings.count == 1)
    #expect(response.findings[0].parameter == -1)
}
