enum SpaceSamplingCancellationPolling {
    static let interval = 16

    static func shouldPoll(at index: Int) -> Bool {
        index > 0 && index.isMultiple(of: interval)
    }
}
