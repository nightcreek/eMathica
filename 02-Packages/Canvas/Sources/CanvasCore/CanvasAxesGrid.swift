import Foundation

/// View/session identity and revision for viewport-derived presentation such as axes and grid.
public struct CanvasViewConfigurationBasis: Hashable, Sendable {
    public let viewIdentity: UUID
    public let revision: UInt64

    public init(viewIdentity: UUID, revision: UInt64) {
        self.viewIdentity = viewIdentity
        self.revision = revision
    }
}

/// Caller-selected density and work bounds for Cartesian major ticks.
public struct CanvasAxesGridPolicy: Hashable, Sendable {
    public let targetMajorSpacingPixels: Double
    public let maximumMajorTicksPerAxis: Int
    public let axisLineWidth: Double
    public let gridLineWidth: Double
    public let tickLength: Double
    public let labelOffset: Double

    public init(
        targetMajorSpacingPixels: Double = 90,
        maximumMajorTicksPerAxis: Int = 256,
        axisLineWidth: Double = 1.25,
        gridLineWidth: Double = 0.5,
        tickLength: Double = 4,
        labelOffset: Double = 5
    ) throws {
        guard targetMajorSpacingPixels.isFinite, targetMajorSpacingPixels >= 70, targetMajorSpacingPixels <= 120,
              maximumMajorTicksPerAxis > 1, maximumMajorTicksPerAxis <= 4_096,
              [axisLineWidth, gridLineWidth, tickLength, labelOffset].allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw CanvasPresentationError.invalidAxesGridPolicy
        }
        self.targetMajorSpacingPixels = targetMajorSpacingPixels
        self.maximumMajorTicksPerAxis = maximumMajorTicksPerAxis
        self.axisLineWidth = axisLineWidth
        self.gridLineWidth = gridLineWidth
        self.tickLength = tickLength
        self.labelOffset = labelOffset
    }
}

/// Number formatting boundary for axis labels. It is intentionally small, not a typography policy.
public struct CanvasAxisNumberFormatter: Hashable, Sendable {
    public let maximumFractionDigits: Int
    public let scientificNotationMagnitude: Double

    public init(maximumFractionDigits: Int = 6, scientificNotationMagnitude: Double = 1_000_000) throws {
        guard (0...12).contains(maximumFractionDigits), scientificNotationMagnitude.isFinite,
              scientificNotationMagnitude > 1 else { throw CanvasPresentationError.invalidAxesGridPolicy }
        self.maximumFractionDigits = maximumFractionDigits
        self.scientificNotationMagnitude = scientificNotationMagnitude
    }

    public func string(from value: Double) -> String {
        guard value.isFinite else { return "" }
        if value == 0 { return "0" }
        let magnitude = abs(value)
        if magnitude >= scientificNotationMagnitude || magnitude < 1e-4 {
            let scientific = String(format: "%.*e", locale: Locale(identifier: "en_US_POSIX"), maximumFractionDigits, value)
            let normalizedScientific = scientific.lowercased()
            guard let exponentMarker = normalizedScientific.firstIndex(of: "e") else { return normalizedScientific }
            var mantissa = String(normalizedScientific[..<exponentMarker])
            while mantissa.contains("."), mantissa.last == "0" { mantissa.removeLast() }
            if mantissa.last == "." { mantissa.removeLast() }
            let exponentText = String(normalizedScientific[normalizedScientific.index(after: exponentMarker)...]).replacingOccurrences(of: "+", with: "")
            let exponent = Int(exponentText).map(String.init) ?? exponentText
            return "\(mantissa)e\(exponent)"
        }
        var result = String(format: "%.*f", locale: Locale(identifier: "en_US_POSIX"), maximumFractionDigits, value)
        while result.contains("."), result.last == "0" { result.removeLast() }
        if result.last == "." { result.removeLast() }
        return result == "-0" ? "0" : result
    }
}

public enum CanvasAxis: Hashable, Sendable { case x, y }

/// A major tick with its world value, grid coordinate, and already-derived label anchor.
public struct CanvasAxisTick: Hashable, Sendable {
    public let value: Double
    public let label: String?
    public let screenCoordinate: Double
    public let labelAnchor: CanvasPoint

    public init(value: Double, label: String?, screenCoordinate: Double, labelAnchor: CanvasPoint) {
        self.value = value
        self.label = label
        self.screenCoordinate = screenCoordinate
        self.labelAnchor = labelAnchor
    }
}

/// A major grid line; the zero line may coincide with an axis and is marked to avoid a double stroke.
public struct CanvasMajorGridLine: Hashable, Sendable {
    public let axis: CanvasAxis
    public let value: Double
    public let screenCoordinate: Double
    public let coincidesWithVisibleAxis: Bool

    public init(axis: CanvasAxis, value: Double, screenCoordinate: Double, coincidesWithVisibleAxis: Bool) {
        self.axis = axis
        self.value = value
        self.screenCoordinate = screenCoordinate
        self.coincidesWithVisibleAxis = coincidesWithVisibleAxis
    }
}

/// Immutable viewport-derived Cartesian axes and major grid, ready for Canvas projection/rendering.
public struct CanvasAxesGridPresentation: Hashable, Sendable {
    public let sourceBasis: CanvasViewConfigurationBasis
    public let viewport: CanvasCartesianViewport
    public let xAxisScreenY: Double?
    public let yAxisScreenX: Double?
    public let xTicks: [CanvasAxisTick]
    public let yTicks: [CanvasAxisTick]
    public let verticalGridLines: [CanvasMajorGridLine]
    public let horizontalGridLines: [CanvasMajorGridLine]
    public let policy: CanvasAxesGridPolicy

    public init(
        sourceBasis: CanvasViewConfigurationBasis,
        viewport: CanvasCartesianViewport,
        xAxisScreenY: Double?, yAxisScreenX: Double?,
        xTicks: [CanvasAxisTick], yTicks: [CanvasAxisTick],
        verticalGridLines: [CanvasMajorGridLine], horizontalGridLines: [CanvasMajorGridLine],
        policy: CanvasAxesGridPolicy
    ) {
        self.sourceBasis = sourceBasis
        self.viewport = viewport
        self.xAxisScreenY = xAxisScreenY
        self.yAxisScreenX = yAxisScreenX
        self.xTicks = xTicks
        self.yTicks = yTicks
        self.verticalGridLines = verticalGridLines
        self.horizontalGridLines = horizontalGridLines
        self.policy = policy
    }
}

/// Derives bounded, deterministic 1/2/5 × 10ⁿ ticks from viewport span and pixel density only.
public enum CanvasAxesGridDeriver {
    public static func derive(
        viewport: CanvasCartesianViewport,
        sourceBasis: CanvasViewConfigurationBasis,
        policy: CanvasAxesGridPolicy = try! CanvasAxesGridPolicy(),
        formatter: CanvasAxisNumberFormatter = try! CanvasAxisNumberFormatter()
    ) throws -> CanvasAxesGridPresentation {
        let xAxisY = viewport.yRange.lowerBound <= 0 && viewport.yRange.upperBound >= 0
            ? try viewport.project(CanvasPoint(x: viewport.xRange.lowerBound, y: 0)).y : nil
        let yAxisX = viewport.xRange.lowerBound <= 0 && viewport.xRange.upperBound >= 0
            ? try viewport.project(CanvasPoint(x: 0, y: viewport.yRange.lowerBound)).x : nil
        let xValues = try ticks(in: viewport.xRange, pixels: viewport.size.width, policy: policy)
        let yValues = try ticks(in: viewport.yRange, pixels: viewport.size.height, policy: policy)
        let xTicks = try xValues.map { value -> CanvasAxisTick in
            let x = try viewport.project(CanvasPoint(x: value, y: viewport.yRange.lowerBound)).x
            let labelY = xAxisY.map { min(viewport.size.height - 2, $0 + policy.labelOffset + 10) } ?? (viewport.size.height - 3)
            return CanvasAxisTick(value: value, label: formatter.string(from: value), screenCoordinate: x,
                                 labelAnchor: CanvasPoint(x: x, y: labelY))
        }
        var yTicks = try yValues.map { value -> CanvasAxisTick in
            let y = try viewport.project(CanvasPoint(x: viewport.xRange.lowerBound, y: value)).y
            let labelX = yAxisX.map { min(viewport.size.width - 3, $0 + policy.labelOffset) } ?? 3
            return CanvasAxisTick(value: value, label: formatter.string(from: value), screenCoordinate: y,
                                 labelAnchor: CanvasPoint(x: labelX, y: y))
        }
        // At the origin, retain one label (x-axis policy) while both ticks/grid values remain represented.
        if xAxisY != nil, yAxisX != nil, let zeroIndex = yTicks.firstIndex(where: { $0.value == 0 }) {
            let tick = yTicks[zeroIndex]
            yTicks[zeroIndex] = CanvasAxisTick(value: 0, label: nil, screenCoordinate: tick.screenCoordinate, labelAnchor: tick.labelAnchor)
        }
        let vertical = try xValues.map { value -> CanvasMajorGridLine in
            let coordinate = try viewport.project(CanvasPoint(x: value, y: viewport.yRange.lowerBound)).x
            return CanvasMajorGridLine(axis: .x, value: value, screenCoordinate: coordinate,
                                       coincidesWithVisibleAxis: value == 0 && yAxisX != nil)
        }
        let horizontal = try yValues.map { value -> CanvasMajorGridLine in
            let coordinate = try viewport.project(CanvasPoint(x: viewport.xRange.lowerBound, y: value)).y
            return CanvasMajorGridLine(axis: .y, value: value, screenCoordinate: coordinate,
                                       coincidesWithVisibleAxis: value == 0 && xAxisY != nil)
        }
        return CanvasAxesGridPresentation(sourceBasis: sourceBasis, viewport: viewport, xAxisScreenY: xAxisY,
                                          yAxisScreenX: yAxisX, xTicks: xTicks, yTicks: yTicks,
                                          verticalGridLines: vertical, horizontalGridLines: horizontal, policy: policy)
    }

    private static func ticks(in range: CanvasRange, pixels: Double, policy: CanvasAxesGridPolicy) throws -> [Double] {
        let span = range.upperBound - range.lowerBound
        guard span.isFinite, span > 0, pixels.isFinite, pixels > 0 else { throw CanvasPresentationError.invalidViewport }
        let ideal = (span / pixels) * policy.targetMajorSpacingPixels
        guard ideal.isFinite, ideal > 0 else { throw CanvasPresentationError.invalidViewport }
        let baseExponent = Int(floor(log10(ideal)))
        var candidates: [(step: Double, score: Double)] = []
        for exponent in max(-323, baseExponent - 2)...min(308, baseExponent + 3) {
            let power = pow(10, Double(exponent))
            for multiplier in [1.0, 2.0, 5.0] {
                let step = multiplier * power
                guard step.isFinite, step > 0 else { continue }
                let pixelSpacing = step / span * pixels
                let estimatedCount = span / step
                guard estimatedCount <= Double(policy.maximumMajorTicksPerAxis - 1) else { continue }
                candidates.append((step, abs(log(pixelSpacing / policy.targetMajorSpacingPixels))))
            }
        }
        guard let step = candidates.min(by: { $0.score < $1.score })?.step else {
            throw CanvasPresentationError.invalidViewport
        }
        let firstIndex = ceil(range.lowerBound / step)
        let lastIndex = floor(range.upperBound / step)
        guard firstIndex.isFinite, lastIndex.isFinite, lastIndex >= firstIndex,
              lastIndex - firstIndex <= Double(policy.maximumMajorTicksPerAxis - 1) else { return [] }
        var values: [Double] = []
        values.reserveCapacity(Int(lastIndex - firstIndex) + 1)
        for offset in 0...Int(lastIndex - firstIndex) {
            let value = (firstIndex + Double(offset)) * step
            guard value.isFinite else { continue }
            let normalized = value == 0 ? 0 : value
            if normalized >= range.lowerBound && normalized <= range.upperBound { values.append(normalized) }
        }
        return values
    }
}
