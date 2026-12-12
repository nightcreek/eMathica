import SwiftUI

private struct AudioNotebookBackendEnvironmentKey: EnvironmentKey {
    static let defaultValue = AudioNotebookBackendStartupState.unavailable(
        "Audio Notebook backend has not been composed by the App host."
    )
}

extension EnvironmentValues {
    /// App-scoped Audio library/Notebook catalog service for future feature owners.
    var audioNotebookBackend: AudioNotebookBackendStartupState {
        get { self[AudioNotebookBackendEnvironmentKey.self] }
        set { self[AudioNotebookBackendEnvironmentKey.self] = newValue }
    }
}
