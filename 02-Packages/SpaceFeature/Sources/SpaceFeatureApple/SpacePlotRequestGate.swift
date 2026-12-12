import SpaceFeature

struct SpacePlotRequestGate: Sendable {
    private var currentGeneration: UInt64 = 0
    private var currentCancellation: SpaceSamplingCancellation?

    mutating func begin() -> UInt64 {
        currentCancellation?.cancel()
        currentCancellation = SpaceSamplingCancellation()
        currentGeneration &+= 1
        return currentGeneration
    }

    mutating func cancel() {
        currentCancellation?.cancel()
        currentCancellation = nil
        currentGeneration &+= 1
    }

    func cancellation(for generation: UInt64) -> SpaceSamplingCancellation? {
        guard generation == currentGeneration else { return nil }
        return currentCancellation
    }

    func accepts(_ generation: UInt64) -> Bool {
        generation == currentGeneration
    }
}
