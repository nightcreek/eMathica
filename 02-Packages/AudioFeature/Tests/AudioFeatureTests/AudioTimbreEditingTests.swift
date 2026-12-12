import AudioCreation
import DocumentModel
import DocumentRuntime
import Testing
@testable import AudioFeature

@Suite("Committed timbre editing")
struct AudioTimbreEditingTests {
    @Test func proposalCommitsOnlyOnExplicitActionAndCanBeUndone() throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [])
        var history = DocumentHistory(content: library)
        let baseRevision = history.current.revision
        let candidate = try AudioTimbreEditCandidate(history: history, timbreID: timbre.id)
        let renamed = try candidate.proposed.renaming(to: "New name")
        let edited = try candidate.replacingProposal(with: renamed)

        #expect(history.current.content == library)
        let committed = try edited.commit(into: &history)
        #expect(committed.content.timbre(id: timbre.id)?.name == "New name")
        #expect(committed.revision > baseRevision)
        let undone = try history.undo(basedOn: committed.revision)
        #expect(undone.content == library)
    }

    @Test func proposalCannotChangeTimbreIdentityAndNoChangeDoesNotCommit() throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [])
        var history = DocumentHistory(content: library)
        let candidate = try AudioTimbreEditCandidate(history: history, timbreID: timbre.id)
        let otherIdentity = try timbre.copy(as: AudioTimbreID(), named: "Different identity")

        #expect(throws: AudioTimbreEditCandidateError.replacementIdentityMismatch(
            expected: timbre.id,
            actual: otherIdentity.id
        )) {
            try candidate.replacingProposal(with: otherIdentity)
        }
        let unchanged = try candidate.commit(into: &history)
        #expect(unchanged.revision == .initial)
        #expect(!history.canUndo)
        #expect(history.current.content == library)
    }

    @Test func proposalFromReplacedRuntimeIsRejectedEvenAtSameRevision() throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [])
        var history = DocumentHistory(content: library)
        let oldCandidate = try AudioTimbreEditCandidate(history: history, timbreID: timbre.id)
        history = DocumentHistory(restoring: history.current)

        #expect(throws: DocumentHistoryError.staleRuntimeInstance) {
            try oldCandidate.commit(into: &history)
        }
    }
}
