import DataAnalysis
import Foundation
import Testing

@Suite("Data Attention result invalidation")
@MainActor
struct DataAttentionResultInvalidationTests {
    @Test func invalidatingCompletedAttentionEvaluationClearsItsResult() async throws {
        let store = DataDocumentStore()
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1], [2]],
            queryWeights: [[1]],
            keyWeights: [[1]],
            valueWeights: [[1]],
            tokenLabels: ["A", "B"],
            selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false,
            usesCausalVisibility: false
        )
        #expect(store.setProjectedAttentionStudy(study) == nil)

        store.evaluateAttentionLesson(
            .projectedStudy(study),
            forDocumentSession: store.documentSessionID
        )
        for _ in 0 ..< 20_000 where store.isEvaluatingAttentionLesson {
            await Task.yield()
        }

        #expect(store.isEvaluatingAttentionLesson == false)
        #expect(store.attentionLessonResult != nil)

        store.cancelAttentionLessonEvaluation()

        #expect(store.attentionLessonResult == nil)
        #expect(store.isEvaluatingAttentionLesson == false)
        #expect(store.attentionLessonError == nil)
    }
}
