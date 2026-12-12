import DataAnalysis

/// Builds a small, deterministic chart projection while keeping the full summary in DataAnalysis.
enum CategoryFrequencyPresentation {
    static let maximumChartCategories = 20

    static func topFrequencies(from frequencies: [CategoryFrequency]) -> [CategoryFrequency] {
        Array(frequencies.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.category < rhs.category
        }.prefix(maximumChartCategories))
    }
}
