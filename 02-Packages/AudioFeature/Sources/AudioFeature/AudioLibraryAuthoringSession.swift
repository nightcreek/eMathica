import AudioCreation
import DocumentRuntime

/// Audio-typed name for the actor-owned complete-library authoring runtime.
/// AudioCreation values remain the candidate model; DocumentRuntime owns serialization, preview
/// validity, revisions, committed-only save capture, undo/redo, and session closure.
public typealias AudioLibraryAuthoringSession = DocumentAuthoringRuntime<AudioLibrarySnapshot>

public typealias AudioLibraryEditSession = DocumentEditSession
public typealias AudioLibraryAcceptedCandidateBasis = DocumentAcceptedCandidateBasis
public typealias AudioLibraryPreviewCapture = DocumentPreviewCapture<AudioLibrarySnapshot>
public typealias AudioLibraryPreviewPublication = DocumentPreviewPublication

public extension DocumentAuthoringRuntime where Content == AudioLibrarySnapshot {
    /// Accepts a validated AudioLibrarySnapshot candidate when no additional async validation is needed.
    func preview(
        _ candidate: AudioLibrarySnapshot,
        session: AudioLibraryEditSession
    ) async throws -> AudioLibraryPreviewPublication {
        try await preview(candidate, session: session, validate: { _, _ in })
    }
}
