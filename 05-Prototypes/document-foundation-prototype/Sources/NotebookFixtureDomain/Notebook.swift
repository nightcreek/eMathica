/// A Notebook block can own text or refer to a shared mathematical entity.
public enum NotebookBlock<Reference>: Codable, Sendable, Equatable
where Reference: Codable & Hashable & Sendable {
    case text(String)
    case entityEmbed(Reference)
}

/// Notebook owns block structure while the embedded mathematical object remains shared.
public struct NotebookContent<Reference>: Codable, Sendable, Equatable
where Reference: Codable & Hashable & Sendable {
    public var blocks: [Reference: NotebookBlock<Reference>]

    public init(blocks: [Reference: NotebookBlock<Reference>] = [:]) {
        self.blocks = blocks
    }
}
