import Foundation

nonisolated struct NotebookPreviewInteraction: Equatable {
    struct Target: Equatable {
        let object: UUID
        let input: UUID
    }

    private(set) var selection: UUID?
    private(set) var editing: UUID?
    private(set) var target: Target?

    mutating func select(_ id: UUID?) {
        selection = id
        editing = nil
        target = nil
    }

    mutating func edit(_ id: UUID) {
        select(id)
        editing = id
    }

    func canNavigateGraph(_ id: UUID) -> Bool { selection == id && editing == nil }

    mutating func finish() { select(selection) }

    @discardableResult
    mutating func activate(object: UUID, input: UUID) -> Bool {
        guard editing == object else { return false }
        target = Target(object: object, input: input)
        return true
    }

    @discardableResult
    mutating func release(object: UUID, input: UUID) -> Bool {
        guard target == Target(object: object, input: input) else { return false }
        target = nil
        return true
    }
}
