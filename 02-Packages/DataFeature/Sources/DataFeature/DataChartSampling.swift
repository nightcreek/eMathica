enum DataChartSampling {
    static let maximumPlottedRows = 500

    static func rowIndices(count: Int, limit: Int) -> [Int] {
        guard count > 0, limit > 0 else { return [] }
        guard count > limit else { return Array(0 ..< count) }
        guard limit > 1 else { return [count / 2] }

        let lastIndex = count - 1
        return (0 ..< limit).map { sampleIndex in
            Int((Double(sampleIndex) * Double(lastIndex) / Double(limit - 1)).rounded())
        }
    }
}
