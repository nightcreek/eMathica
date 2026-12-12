import AudioCreation
import DocumentRuntime
import Testing

@Suite("Audio library host history integration")
struct AudioLibraryHistoryTests {
    @Test func libraryEditsCommitUndoRedoAndRetainValueArchiveBehavior() throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let initialLibrary = try AudioLibrarySnapshot(timbres: [timbre], songs: [])
        var history = DocumentHistory(content: initialLibrary)
        let initial = history.current

        let renamed = try timbre.renaming(to: "Edited sine")
        let candidate = try initialLibrary.replacingTimbre(id: timbre.id, with: renamed)
        let committed = try history.commit(candidate, basedOn: initial.revision)
        #expect(committed.content.timbre(id: timbre.id)?.name == "Edited sine")
        #expect(history.canUndo)
        #expect(try AudioLibrarySnapshot.decode(committed.content.encodedData()) == candidate)

        let undone = try history.undo(basedOn: committed.revision)
        #expect(undone.content == initialLibrary)
        let redone = try history.redo(basedOn: undone.revision)
        #expect(redone.content == candidate)

        #expect(throws: DocumentHistoryError.staleRevision(
            expected: initial.revision,
            actual: redone.revision
        )) {
            try history.commit(initialLibrary, basedOn: initial.revision)
        }
    }
}
