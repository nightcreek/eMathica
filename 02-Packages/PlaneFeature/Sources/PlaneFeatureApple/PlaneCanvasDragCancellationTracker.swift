/// Keeps an explicit cancellation associated with one active Canvas drag until
/// that gesture's `onEnded` callback consumes it.
struct PlaneCanvasDragCancellationTracker {
    private(set) var cancelledViewIndices: Set<Int> = []

    mutating func gestureBegan(in viewIndex: Int) {
        cancelledViewIndices.remove(viewIndex)
    }

    mutating func cancel(in viewIndex: Int) {
        cancelledViewIndices.insert(viewIndex)
    }

    mutating func finish(in viewIndex: Int) -> Bool {
        cancelledViewIndices.remove(viewIndex) != nil
    }
}
