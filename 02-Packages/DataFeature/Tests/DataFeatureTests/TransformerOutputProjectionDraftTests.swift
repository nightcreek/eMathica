import DataAnalysis
import Testing
@testable import DataFeature

@Suite("Transformer decoder candidate output draft")
struct TransformerOutputProjectionDraftTests {
    @Test func validDraftRoundTripsLabelsWeightsAndBias() throws {
        let draft = TransformerOutputProjectionDraft(
            TransformerOutputProjectionConfiguration(
                candidateLabels: ["候选 A", "候选 B"],
                weights: [[1, -1], [0.25, 0.5]],
                bias: [0.1, -0.2]
            )
        )

        #expect(draft.configuration(inputWidth: 2) == TransformerOutputProjectionConfiguration(
            candidateLabels: ["候选 A", "候选 B"],
            weights: [[1, -1], [0.25, 0.5]],
            bias: [0.1, -0.2]
        ))
    }

    @Test(arguments: ["", "候选 A，", "重复, 重复", "重复, 重复 "])
    func invalidLabelsDoNotProduceAConfiguration(_ labels: String) {
        let draft = TransformerOutputProjectionDraft(
            candidateLabelsText: labels,
            weightsText: "1, -1\n0, 0",
            biasText: "0, 0"
        )

        #expect(draft.configuration(inputWidth: 2) == nil)
    }

    @Test(arguments: [
        TransformerOutputProjectionDraft(candidateLabelsText: "A, B", weightsText: "1, -1", biasText: "0, 0"),
        TransformerOutputProjectionDraft(candidateLabelsText: "A, B", weightsText: "1, -1\n0, 0", biasText: "0"),
        TransformerOutputProjectionDraft(candidateLabelsText: "A, B", weightsText: "1, NaN\n0, 0", biasText: "0, 0")
    ])
    func malformedDimensionsOrNumbersAreRejected(_ draft: TransformerOutputProjectionDraft) {
        #expect(draft.configuration(inputWidth: 2) == nil)
    }

    @Test func twoCandidateExampleMatchesAnyPositiveModelWidth() throws {
        let draft = try #require(TransformerOutputProjectionDraft.example(inputWidth: 3))
        #expect(draft.configuration(inputWidth: 3) == TransformerOutputProjectionConfiguration(
            candidateLabels: ["候选 A", "候选 B"],
            weights: [[1, -1], [0, 0], [0, 0]],
            bias: [0, 0]
        ))
        #expect(TransformerOutputProjectionDraft.example(inputWidth: 0) == nil)
    }
}
