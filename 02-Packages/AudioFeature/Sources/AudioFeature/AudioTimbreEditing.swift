import AudioCreation
import DocumentModel
import DocumentRuntime
import Foundation

public enum AudioTimbreEditCandidateError: Error, Equatable, Sendable {
    case timbreNotFound(AudioTimbreID)
    case replacementIdentityMismatch(expected: AudioTimbreID, actual: AudioTimbreID)
}

/// An immutable timbre edit proposal based on one committed audio-library revision.
/// Creating or replacing this value never mutates DocumentHistory; dropping it discards the edit.
public struct AudioTimbreEditCandidate: Sendable {
    public let callbackBasis: DocumentCallbackBasis
    public let original: AudioTimbre
    public let proposed: AudioTimbre

    public init(history: DocumentHistory<AudioLibrarySnapshot>, timbreID: AudioTimbreID) throws {
        guard let timbre = history.current.content.timbre(id: timbreID) else {
            throw AudioTimbreEditCandidateError.timbreNotFound(timbreID)
        }
        callbackBasis = history.callbackBasis
        original = timbre
        proposed = timbre
    }

    private init(
        callbackBasis: DocumentCallbackBasis,
        original: AudioTimbre,
        proposed: AudioTimbre
    ) {
        self.callbackBasis = callbackBasis
        self.original = original
        self.proposed = proposed
    }

    public func replacingProposal(with timbre: AudioTimbre) throws -> Self {
        guard timbre.id == original.id else {
            throw AudioTimbreEditCandidateError.replacementIdentityMismatch(
                expected: original.id,
                actual: timbre.id
            )
        }
        return Self(callbackBasis: callbackBasis, original: original, proposed: timbre)
    }

    /// Commits this complete proposal only if its original Document runtime and revision are current.
    @discardableResult
    public func commit(
        into history: inout DocumentHistory<AudioLibrarySnapshot>
    ) throws -> DocumentSnapshot<AudioLibrarySnapshot> {
        try history.validateCallback(callbackBasis)
        let candidateLibrary = try history.current.content.replacingTimbre(id: original.id, with: proposed)
        return try history.commit(candidateLibrary, basedOn: callbackBasis.revision)
    }
}
