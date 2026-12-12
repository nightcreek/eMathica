import DataAnalysis
@testable import DataFeature
import Testing

@Test func categoryFrequencyPresentationKeepsAllSmallResultsInFrequencyOrder() {
    let frequencies = [
        CategoryFrequency(category: "z", count: 1),
        CategoryFrequency(category: "b", count: 3),
        CategoryFrequency(category: "a", count: 3),
    ]

    #expect(CategoryFrequencyPresentation.topFrequencies(from: frequencies) == [
        CategoryFrequency(category: "a", count: 3),
        CategoryFrequency(category: "b", count: 3),
        CategoryFrequency(category: "z", count: 1),
    ])
}

@Test func categoryFrequencyPresentationBoundsLargeResultsAndBreaksTiesByCategory() {
    let frequencies = (0 ..< 25).map { index in
        CategoryFrequency(category: "c\(index)", count: 25 - index)
    } + [
        CategoryFrequency(category: "tie-b", count: 100),
        CategoryFrequency(category: "tie-a", count: 100),
    ]

    let displayed = CategoryFrequencyPresentation.topFrequencies(from: frequencies)

    #expect(displayed.count == CategoryFrequencyPresentation.maximumChartCategories)
    #expect(displayed.prefix(2).map(\.category) == ["tie-a", "tie-b"])
    #expect(displayed.suffix(2).map(\.category) == ["c16", "c17"])
}
