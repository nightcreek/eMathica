import Formula
#if FORMULA_PERFORMANCE_PROBE
import Dispatch
#endif

public enum LayoutWritingDirection: String, Hashable, Sendable {
    case leftToRight
    case rightToLeft
}

public enum LayoutGlyphRole: Hashable, Sendable {
    case symbol
    case operation
    case number
    case delimiter
    case radical
    case incomplete
}

public struct LayoutRequest: Hashable, Sendable {
    public let availableWidth: Double
    public let writingDirection: LayoutWritingDirection
    public let lineWrapping: Bool
    public let policyRevision: UInt64

    public init(
        availableWidth: Double,
        writingDirection: LayoutWritingDirection = .leftToRight,
        lineWrapping: Bool = false,
        policyRevision: UInt64 = 1
    ) {
        self.availableWidth = availableWidth
        self.writingDirection = writingDirection
        self.lineWrapping = lineWrapping
        self.policyRevision = policyRevision
    }
}

/// Exact geometry identity for one Formula snapshot and one metrics/configuration set.
public struct LayoutBasis: Hashable, Sendable {
    public let formulaBasis: FormulaBasis
    public let metricsRevision: UInt64
    public let fontIdentity: String
    public let sizeIdentity: String
    public let availableWidth: Double
    public let writingDirection: LayoutWritingDirection
    public let lineWrapping: Bool
    public let policyRevision: UInt64

    fileprivate init(formula: Formula, metrics: any FormulaLayoutMetrics, request: LayoutRequest) {
        formulaBasis = formula.basis
        metricsRevision = metrics.revision
        fontIdentity = metrics.fontIdentity
        sizeIdentity = metrics.sizeIdentity
        availableWidth = request.availableWidth
        writingDirection = request.writingDirection
        lineWrapping = request.lineWrapping
        policyRevision = request.policyRevision
    }
}

public struct LayoutPoint: Hashable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct LayoutSize: Hashable, Sendable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct LayoutRect: Hashable, Sendable {
    public let origin: LayoutPoint
    public let size: LayoutSize

    public init(x: Double, y: Double, width: Double, height: Double) {
        origin = LayoutPoint(x: x, y: y)
        size = LayoutSize(width: width, height: height)
    }

    public var minX: Double { origin.x }
    public var minY: Double { origin.y }
    public var maxX: Double { origin.x + size.width }
    public var maxY: Double { origin.y + size.height }
    public var midX: Double { origin.x + size.width / 2 }
    public var midY: Double { origin.y + size.height / 2 }
    public var area: Double { max(0, size.width) * max(0, size.height) }

    public func contains(_ point: LayoutPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    fileprivate var isFiniteAndNonnegative: Bool {
        [origin.x, origin.y, size.width, size.height].allSatisfy(\.isFinite)
            && size.width >= 0
            && size.height >= 0
    }

    fileprivate func distanceSquared(to point: LayoutPoint) -> Double {
        let dx = point.x < minX ? minX - point.x : (point.x > maxX ? point.x - maxX : 0)
        let dy = point.y < minY ? minY - point.y : (point.y > maxY ? point.y - maxY : 0)
        return dx * dx + dy * dy
    }
}

public enum LayoutFragmentKind: Hashable, Sendable {
    case symbol
    case operation
    case numberRun
    case groupDelimiter
    case functionName
    case comparisonOperator
    case conditionSeparator
    case conditionName
    case emptyBranchPlaceholder
    case radical
    case fractionRule
    case incomplete
}

/// A planned glyph/rule rectangle and the Formula range that owns it.
public struct LayoutFragment: Hashable, Sendable {
    public let kind: LayoutFragmentKind
    public let bounds: LayoutRect
    public let sourcePath: [FormulaPathComponent]
    public let sourceStart: FormulaPosition
    public let sourceEnd: FormulaPosition
    /// The exact shaping fact used to place this text. Structural strokes have no shaped run.
    public let shapedRun: ResolvedShapedRun?
    /// Baseline origin and scale for the referenced shaped run in plan-local coordinates.
    public let glyphOrigin: LayoutPoint
    public let scale: Double
    /// Formula-owned boundaries corresponding to scalar boundaries in `shapedRun`.
    public let sourceBoundaries: [FormulaPosition]
    /// Present for root glyphs; rendering must consume this resolution instead of reshaping.
    public let radicalAssembly: ResolvedRadicalAssembly?
}

public struct LayoutCaretStop: Hashable, Sendable {
    public let position: FormulaPosition
    public let caretBounds: LayoutRect
    public let visualLine: Int

    public var x: Double { caretBounds.midX }
    public var y: Double { caretBounds.midY }
}

public enum LayoutStructureKind: Hashable, Sendable {
    case node
    case branch
}

public struct LayoutStructureRegion: Hashable, Sendable {
    public let path: [FormulaPathComponent]
    public let kind: LayoutStructureKind
    public let bounds: LayoutRect
    public let depth: Int
}

public enum LayoutDiagnostic: Hashable, Sendable {
    case availableWidthExceeded(actual: Double, available: Double)
    case writingDirectionUsesLogicalFlow(LayoutWritingDirection)
    case incompleteNode(path: [FormulaPathComponent])
    case emptyRequiredBranch(path: [FormulaPathComponent])
    case emptyAllOfPlaceholder(path: [FormulaPathComponent])
    case missingCaretGeometry(path: [FormulaPathComponent])
    case radicalUsesLimitedSingleGlyph(path: [FormulaPathComponent], requestedHeight: Double, maximumGlyphHeight: Double)
    case stretchyDelimiterUsesFallback(path: [FormulaPathComponent], glyph: String, requestedHeight: Double)
}

public enum LayoutPlanError: Error, Equatable, Sendable {
    case stalePlan
    case invalidGeometry
    case positionHasNoCaretGeometry
    case unsupportedRadical(path: [FormulaPathComponent], requestedHeight: Double, maximumGlyphHeight: Double)
}

/// Immutable geometry snapshot. It intentionally retains no Formula value or mutable Formula candidate.
public struct LayoutPlan: Sendable {
    public let formulaBasis: FormulaBasis
    public let layoutBasis: LayoutBasis
    public let bounds: LayoutRect
    public let baseline: Double
    public let fragments: [LayoutFragment]
    public let caretStops: [LayoutCaretStop]
    public let structureRegions: [LayoutStructureRegion]
    public let diagnostics: [LayoutDiagnostic]

    private let stopIndices: [FormulaPosition: Int]
    private let visualLineStops: VisualLineStopIndex

    fileprivate init(
        formulaBasis: FormulaBasis,
        layoutBasis: LayoutBasis,
        bounds: LayoutRect,
        baseline: Double,
        fragments: [LayoutFragment],
        caretStops: [LayoutCaretStop],
        structureRegions: [LayoutStructureRegion],
        diagnostics: [LayoutDiagnostic]
    ) {
        self.formulaBasis = formulaBasis
        self.layoutBasis = layoutBasis
        self.bounds = bounds
        self.baseline = baseline
        self.fragments = fragments
        self.caretStops = caretStops
        self.structureRegions = structureRegions
        self.diagnostics = diagnostics
        stopIndices = Dictionary(uniqueKeysWithValues: caretStops.enumerated().map { ($1.position, $0) })
        visualLineStops = VisualLineStopIndex(caretStops)
    }

    public func caretGeometry(
        for position: FormulaPosition,
        formula: Formula,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> LayoutRect {
        try validateCurrent(formula: formula, metrics: metrics, request: request)
        guard position.basis == formulaBasis,
              let index = stopIndices[position] else {
            throw LayoutPlanError.positionHasNoCaretGeometry
        }
        return caretStops[index].caretBounds
    }

    /// `point` is plan-local. Structure region first, then its nearest valid descendant stop;
    /// otherwise use nearest visual line, horizontal nearest stop, and edge clamping.
    public func hitTest(
        _ point: LayoutPoint,
        formula: Formula,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> FormulaPosition {
        try validateCurrent(formula: formula, metrics: metrics, request: request)
        guard point.x.isFinite, point.y.isFinite else { throw LayoutPlanError.invalidGeometry }

        let containing = structureRegions.filter { $0.bounds.contains(point) }
        let region = containing.sorted {
            if $0.depth != $1.depth { return $0.depth > $1.depth }
            if $0.bounds.area != $1.bounds.area { return $0.bounds.area < $1.bounds.area }
            return $0.path.count > $1.path.count
        }.first
        let candidates = region.map { selected in
            caretStops.filter { $0.position.address.path.hasPrefix(selected.path) }
        } ?? []

        let nearest: LayoutCaretStop?
        if region != nil, !candidates.isEmpty {
            nearest = candidates.min(by: {
                let left = $0.caretBounds.distanceSquared(to: point)
                let right = $1.caretBounds.distanceSquared(to: point)
                if left != right { return left < right }
                return (stopIndices[$0.position] ?? .max) < (stopIndices[$1.position] ?? .max)
            })
        } else {
            nearest = visualLineStops.nearestIndex(to: point).map { caretStops[$0] }
        }
        guard let nearest else {
            throw LayoutPlanError.positionHasNoCaretGeometry
        }
        return nearest.position
    }

    public func selectionGeometry(
        for selection: FormulaSelection,
        formula: Formula,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> [LayoutRect] {
        try validateCurrent(formula: formula, metrics: metrics, request: request)
        let normalized = try formula.normalize(selection)
        guard let lowerIndex = stopIndices[normalized.lower],
              let upperIndex = stopIndices[normalized.upper] else {
            throw LayoutPlanError.positionHasNoCaretGeometry
        }
        guard lowerIndex < upperIndex else { return [] }

        let selected = fragments.compactMap { fragment -> LayoutRect? in
            guard let start = stopIndices[fragment.sourceStart],
                  let end = stopIndices[fragment.sourceEnd] else { return nil }
            if fragment.kind == .conditionSeparator || fragment.kind == .emptyBranchPlaceholder {
                return lowerIndex < start && start < upperIndex ? fragment.bounds : nil
            }
            if start >= lowerIndex && end <= upperIndex && start < end {
                return fragment.bounds
            }
            guard let run = fragment.shapedRun,
                  fragment.sourceBoundaries.count == run.scalarBoundaryOffsets.count,
                  fragment.sourceBoundaries.count > 2 else { return nil }
            let ranks = fragment.sourceBoundaries.compactMap { stopIndices[$0] }
            guard ranks.count == fragment.sourceBoundaries.count else { return nil }
            let selectedScalars = ranks.indices.dropLast().filter {
                ranks[$0] >= lowerIndex && ranks[$0 + 1] <= upperIndex
            }
            guard let firstScalar = selectedScalars.first,
                  let lastScalar = selectedScalars.last else { return nil }
            let glyphs = run.glyphs.filter {
                $0.sourceScalars.upperBound > firstScalar && $0.sourceScalars.lowerBound <= lastScalar
            }
            if !glyphs.isEmpty {
                let minX = glyphs.map { fragment.glyphOrigin.x + $0.position.x * fragment.scale }.min() ?? fragment.glyphOrigin.x
                let maxX = glyphs.map { fragment.glyphOrigin.x + ($0.position.x + $0.advance.width) * fragment.scale }.max() ?? minX
                return LayoutRect(x: minX, y: fragment.bounds.minY, width: maxX - minX, height: fragment.bounds.size.height)
            }
            return nil
        }
        return Self.mergeAdjacent(selected)
    }

    /// Formula chooses structurally related targets; this plan ranks only their already-planned geometry.
    public func verticalCandidate(
        from position: FormulaPosition,
        direction: FormulaVerticalDirection,
        preferredX: Double?,
        formula: Formula,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> FormulaPosition? {
        try validateCurrent(formula: formula, metrics: metrics, request: request)
        guard let target = try formula.verticalTarget(from: position, direction: direction) else { return nil }
        let candidates = target.positions.compactMap { candidate -> LayoutCaretStop? in
            guard let index = stopIndices[candidate] else { return nil }
            return caretStops[index]
        }
        guard !candidates.isEmpty else { return nil }
        let x = preferredX ?? (stopIndices[position].map { caretStops[$0].x } ?? 0)
        return candidates.min {
            let leftDistance = abs($0.x - x)
            let rightDistance = abs($1.x - x)
            if leftDistance != rightDistance { return leftDistance < rightDistance }
            return (stopIndices[$0.position] ?? .max) < (stopIndices[$1.position] ?? .max)
        }?.position
    }

    fileprivate func validateCurrent(
        formula: Formula,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws {
        guard formula.basis == formulaBasis,
              LayoutBasis(formula: formula, metrics: metrics, request: request) == layoutBasis else {
            throw LayoutPlanError.stalePlan
        }
    }

    private static func mergeAdjacent(_ rects: [LayoutRect]) -> [LayoutRect] {
        var result: [LayoutRect] = []
        for rect in rects.sorted(by: { $0.minY == $1.minY ? $0.minX < $1.minX : $0.minY < $1.minY }) {
            if let last = result.last,
               abs(last.minY - rect.minY) < 0.001,
               abs(last.size.height - rect.size.height) < 0.001,
               rect.minX <= last.maxX + 0.001 {
                result[result.count - 1] = LayoutRect(
                    x: last.minX,
                    y: last.minY,
                    width: max(last.maxX, rect.maxX) - last.minX,
                    height: last.size.height
                )
            } else {
                result.append(rect)
            }
        }
        return result
    }
}

/// Build-time index over the Plan's existing caret geometry. Logical rank comes from
/// `caretStops`, so equal visual coordinates resolve deterministically in Formula order.
private struct VisualLineStopIndex: Sendable {
    private struct XGroup: Sendable {
        let x: Double
        var stopIndices: [Int]
    }

    private struct YEntry: Sendable {
        let y: Double
    }

    private struct Line: Sendable {
        let byX: [XGroup]
        let byY: [YEntry]

        func verticalDistance(to y: Double) -> Double {
            guard !byY.isEmpty else { return .infinity }
            let index = lowerBound(in: byY) { $0.y < y }
            var distance = Double.infinity
            if index < byY.count { distance = min(distance, abs(byY[index].y - y)) }
            if index > 0 { distance = min(distance, abs(byY[index - 1].y - y)) }
            return distance
        }

        func nearestStopIndex(toX x: Double) -> Int? {
            guard let first = byX.first, let last = byX.last else { return nil }
            if x <= first.x { return first.stopIndices.first }
            // Preserve the existing right-edge clamp when several stops share the last x.
            if x >= last.x { return last.stopIndices.last }

            let index = lowerBound(in: byX) { $0.x < x }
            guard index < byX.count else { return last.stopIndices.last }
            let right = byX[index]
            if right.x == x { return right.stopIndices.first }
            let left = byX[index - 1]
            let leftDistance = x - left.x
            let rightDistance = right.x - x
            if leftDistance < rightDistance { return left.stopIndices.first }
            if rightDistance < leftDistance { return right.stopIndices.first }
            return min(left.stopIndices[0], right.stopIndices[0])
        }
    }

    private let lineOrder: [Int]
    private let lines: [Int: Line]

    init(_ stops: [LayoutCaretStop]) {
        var order: [Int] = []
        var grouped: [Int: [Int]] = [:]
        for (index, stop) in stops.enumerated() {
            if grouped[stop.visualLine] == nil { order.append(stop.visualLine) }
            grouped[stop.visualLine, default: []].append(index)
        }
        lineOrder = order
        lines = grouped.mapValues { stopIndices in
            let byX = stopIndices.sorted {
                stops[$0].x == stops[$1].x ? $0 < $1 : stops[$0].x < stops[$1].x
            }
            var xGroups: [XGroup] = []
            for index in byX {
                let x = stops[index].x
                if xGroups.last?.x == x {
                    xGroups[xGroups.count - 1].stopIndices.append(index)
                } else {
                    xGroups.append(XGroup(x: x, stopIndices: [index]))
                }
            }
            let byY = stopIndices.sorted {
                stops[$0].y == stops[$1].y ? $0 < $1 : stops[$0].y < stops[$1].y
            }.map { YEntry(y: stops[$0].y) }
            return Line(byX: xGroups, byY: byY)
        }
    }

    func nearestIndex(to point: LayoutPoint) -> Int? {
        var selectedLine: Line?
        var selectedDistance = Double.infinity
        for identifier in lineOrder {
            guard let line = lines[identifier] else { continue }
            let distance = line.verticalDistance(to: point.y)
            // Strict comparison keeps the first logical line on an exact tie.
            if distance < selectedDistance {
                selectedLine = line
                selectedDistance = distance
            }
        }
        return selectedLine?.nearestStopIndex(toX: point.x)
    }
}

private func lowerBound<Element>(in values: [Element], where predicate: (Element) -> Bool) -> Int {
    var low = 0
    var high = values.count
    while low < high {
        let middle = low + (high - low) / 2
        if predicate(values[middle]) { low = middle + 1 } else { high = middle }
    }
    return low
}

public enum FormulaLayoutEngine {
    public static func makePlan(
        for formula: Formula,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> LayoutPlan {
        guard request.availableWidth.isFinite, request.availableWidth >= 0 else {
            throw LayoutPlanError.invalidGeometry
        }
        var builder = LayoutBuilder(formula: formula, metrics: metrics)
        return try builder.build(request: request)
    }

    #if FORMULA_PERFORMANCE_PROBE
    static func makePlanForPerformanceProbe(
        for formula: Formula,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> (plan: LayoutPlan, breakdown: LayoutPerformanceBreakdown) {
        guard request.availableWidth.isFinite, request.availableWidth >= 0 else {
            throw LayoutPlanError.invalidGeometry
        }
        var builder = LayoutBuilder(formula: formula, metrics: metrics)
        builder.performanceProbeEnabled = true
        builder.performanceCounters = LayoutPerformanceCounters()
        let started = DispatchTime.now().uptimeNanoseconds
        let plan = try builder.build(request: request)
        var breakdown = builder.performanceBreakdown
        breakdown.totalSeconds = elapsedSeconds(since: started)
        return (plan, breakdown)
    }
    #endif
}

#if FORMULA_PERFORMANCE_PROBE
struct LayoutPerformanceBreakdown {
    var totalSeconds = 0.0
    var initialMeasureSeconds = 0.0
    var measuredTreeBuildSeconds = 0.0
    var placeSeconds = 0.0
    var stopEnumerationSeconds = 0.0
    var finalizationSeconds = 0.0
    var measureNodeCallsAfterInitialMeasure = 0
    var measureSequenceCallsAfterInitialMeasure = 0
    var totalMeasureNodeCalls = 0
    var totalMeasureSequenceCalls = 0
}

private func elapsedSeconds(since start: UInt64) -> Double {
    Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
}
#endif

/// Transient navigation state; preferred x never enters Formula or host proposals.
public struct LayoutNavigationState: Sendable {
    public private(set) var preferredX: Double?
    private var basis: LayoutBasis?

    public init() {}

    public mutating func moveVertically(
        from position: FormulaPosition,
        direction: FormulaVerticalDirection,
        formula: Formula,
        plan: LayoutPlan,
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> FormulaPosition? {
        try plan.validateCurrent(formula: formula, metrics: metrics, request: request)
        if basis != plan.layoutBasis {
            preferredX = nil
            basis = plan.layoutBasis
        }
        if preferredX == nil {
            preferredX = try plan.caretGeometry(
                for: position,
                formula: formula,
                metrics: metrics,
                request: request
            ).midX
        }
        return try plan.verticalCandidate(
            from: position,
            direction: direction,
            preferredX: preferredX,
            formula: formula,
            metrics: metrics,
            request: request
        )
    }

    public mutating func horizontalMoveCompleted() { clear() }
    public mutating func tapCompleted() { clear() }
    public mutating func selectionChanged() { clear() }
    public mutating func formulaOrLayoutBasisChanged() { clear() }

    private mutating func clear() {
        preferredX = nil
        basis = nil
    }
}

private enum MathLayoutStyle: Equatable {
    case display
    case text
    case script
    case scriptScript
}

private struct MathLayoutContext {
    let style: MathLayoutStyle
    let cramped: Bool

    static let root = MathLayoutContext(style: .display, cramped: false)

    var isScript: Bool { style == .script || style == .scriptScript }

    var scriptContext: MathLayoutContext {
        switch style {
        case .display, .text: MathLayoutContext(style: .script, cramped: cramped)
        case .script, .scriptScript: MathLayoutContext(style: .scriptScript, cramped: cramped)
        }
    }

    var subscriptContext: MathLayoutContext {
        switch style {
        case .display, .text: MathLayoutContext(style: .script, cramped: true)
        case .script, .scriptScript: MathLayoutContext(style: .scriptScript, cramped: true)
        }
    }

    var fractionNumeratorContext: MathLayoutContext {
        switch style {
        case .display: MathLayoutContext(style: .text, cramped: cramped)
        case .text: MathLayoutContext(style: .script, cramped: cramped)
        case .script, .scriptScript: MathLayoutContext(style: .scriptScript, cramped: cramped)
        }
    }

    var fractionDenominatorContext: MathLayoutContext {
        switch style {
        case .display: MathLayoutContext(style: .text, cramped: true)
        case .text: MathLayoutContext(style: .script, cramped: true)
        case .script, .scriptScript: MathLayoutContext(style: .scriptScript, cramped: true)
        }
    }

    var crampedContext: MathLayoutContext {
        MathLayoutContext(style: style, cramped: true)
    }

    func scale(using metrics: any FormulaLayoutMetrics) -> Double {
        switch style {
        case .display, .text: 1.0
        case .script: metrics.scriptScale
        case .scriptScript: metrics.mathConstants.scriptScriptScale
        }
    }
}

private enum MathAtomClass: Int {
    case ordinary = 0
    case largeOperator = 1
    case binaryOperator = 2
    case relation = 3
    case open = 4
    case close = 5
    case punctuation = 6
    case inner = 7
}

private struct LayoutBox {
    let width: Double
    let ascent: Double
    let descent: Double
    var height: Double { ascent + descent }
}

private struct MeasuredSequence {
    let nodes: [MeasuredNode]
    let atomClasses: [MathAtomClass]
    let gaps: [Double]
    let scale: Double
    let box: LayoutBox
}

private struct MeasuredDelimiter {
    let glyph: ResolvedShapedRun
    let stretch: ResolvedVerticalGlyphStretch?
    let scale: Double
    let box: LayoutBox
}

private indirect enum MeasuredNode {
    case symbol(ResolvedShapedRun, LayoutBox)
    case operation(ResolvedShapedRun, LayoutBox)
    case number(ResolvedShapedRun, LayoutBox)
    case pi(ResolvedShapedRun, LayoutBox)
    case incomplete(ResolvedShapedRun, LayoutBox)
    case sine(ResolvedShapedRun, ResolvedShapedRun, MeasuredSequence, ResolvedShapedRun, LayoutBox)
    case cosine(ResolvedShapedRun, ResolvedShapedRun, MeasuredSequence, ResolvedShapedRun, LayoutBox)
    case comparison(MeasuredSequence, ResolvedShapedRun, MeasuredSequence, LayoutBox)
    case allOf([MeasuredNode], [ResolvedShapedRun], ResolvedShapedRun?, LayoutBox)
    case isDefined(ResolvedShapedRun, ResolvedShapedRun, MeasuredSequence, ResolvedShapedRun, LayoutBox)
    case fraction(MeasuredSequence, MeasuredSequence, numShiftUp: Double, denShiftDown: Double, LayoutBox)
    case root(MeasuredSequence, ResolvedShapedRun, ResolvedRadicalAssembly, Bool, Double, LayoutBox)
    case group(MeasuredDelimiter, MeasuredDelimiter, MeasuredSequence, LayoutBox)
    case superscript(MeasuredSequence, MeasuredSequence, shiftUp: Double, italicCorrection: Double, LayoutBox)
    case subscripted(MeasuredSequence, MeasuredSequence, shiftDown: Double, LayoutBox)
    case combinedScripts(MeasuredSequence, MeasuredSequence, MeasuredSequence, Bool, shiftUp: Double, shiftDown: Double, italicCorrection: Double, LayoutBox)
    case unifiedScripts(MeasuredSequence, MeasuredSequence?, MeasuredSequence?, shiftUp: Double, shiftDown: Double, italicCorrection: Double, LayoutBox)
    case slot(MeasuredSequence, LayoutBox)
    case template([MeasuredTemplatePlacement], LayoutBox)
    case matrix([[MeasuredSequence]], MeasuredDelimiter, MeasuredDelimiter, LayoutBox)

    var box: LayoutBox {
        switch self {
        case .symbol(_, let box), .operation(_, let box), .number(_, let box), .pi(_, let box), .incomplete(_, let box),
             .sine(_, _, _, _, let box), .cosine(_, _, _, _, let box),
             .comparison(_, _, _, let box), .allOf(_, _, _, let box), .isDefined(_, _, _, _, let box),
             .fraction(_, _, _, _, let box), .root(_, _, _, _, _, let box), .group(_, _, _, let box),
             .superscript(_, _, _, _, let box), .subscripted(_, _, _, let box), .combinedScripts(_, _, _, _, _, _, _, let box),
             .unifiedScripts(_, _, _, _, _, _, let box), .slot(_, let box),
             .template(_, let box), .matrix(_, _, _, let box): return box
        }
    }
}

private enum MeasuredTemplatePart {
    case literal(ResolvedShapedRun, LayoutGlyphRole, Double)
    case delimiter(MeasuredDelimiter)
    /// Radical sign and vinculum share one MATH construction and one Plan geometry.
    case radical(ResolvedRadicalAssembly, Double)
    case branch(FormulaTemplateBranch, MeasuredSequence, Double)
    case rule(width: Double, thickness: Double)

    var box: LayoutBox {
        switch self {
        case .literal(let run, _, let scale):
            LayoutBox(width: run.advance * scale, ascent: run.typographicAscent * scale, descent: run.typographicDescent * scale)
        case .delimiter(let delimiter): delimiter.box
        case .radical(let assembly, let scale):
            LayoutBox(width: assembly.radicandOriginX * scale,
                      ascent: assembly.ascent * scale, descent: assembly.descent * scale)
        case .branch(_, let sequence, _): sequence.box
        case .rule(let width, let thickness): LayoutBox(width: width, ascent: thickness / 2, descent: thickness / 2)
        }
    }
}

private struct MeasuredTemplatePlacement {
    let part: MeasuredTemplatePart
    let x: Double
    /// Positive values move the part baseline down from the enclosing template baseline.
    let baselineOffset: Double
}

private enum TemplateDisplayPart {
    case literal(String, LayoutGlyphRole)
    case branch(FormulaTemplateBranch)
}

#if FORMULA_PERFORMANCE_PROBE
final class LayoutPerformanceCounters {
    var measureNodeCalls = 0
    var measureSequenceCalls = 0
}
#endif

private struct LayoutBuilder {
    let formula: Formula
    let metrics: any FormulaLayoutMetrics
    var fragments: [LayoutFragment] = []
    var rawStops: [FormulaPosition: LayoutCaretStop] = [:]
    var regions: [LayoutStructureRegion] = []
    var diagnostics: [LayoutDiagnostic] = []
    var currentVisualLine = 0
    #if FORMULA_PERFORMANCE_PROBE
    var performanceProbeEnabled = false
    var performanceBreakdown = LayoutPerformanceBreakdown()
    var performanceCounters: LayoutPerformanceCounters?
    #endif

    mutating func build(request: LayoutRequest) throws -> LayoutPlan {
        let metricValues = [
            metrics.ascent, metrics.descent, metrics.mathAxisHeight, metrics.fractionRuleThickness,
            metrics.fractionNumeratorGap, metrics.fractionDenominatorGap, metrics.scriptScale,
            metrics.superscriptShiftUp, metrics.subscriptShiftDown, metrics.radicalVerticalGap,
            metrics.radicalRuleThickness, metrics.radicalExtraAscender, metrics.nodeSpacing,
            metrics.emptyBranchAdvance, metrics.slotPadding,
        ]
        guard metricValues.allSatisfy({ $0.isFinite && $0 >= 0 }), metrics.ascent > 0, metrics.scriptScale > 0 else {
            throw LayoutPlanError.invalidGeometry
        }
        #if FORMULA_PERFORMANCE_PROBE
        let measuredStarted = performanceProbeEnabled ? DispatchTime.now().uptimeNanoseconds : nil
        #endif
        let measured = try measureSequence(formula.content, context: .root, path: [])
        #if FORMULA_PERFORMANCE_PROBE
        if performanceProbeEnabled, let measuredStarted {
            performanceBreakdown.initialMeasureSeconds = elapsedSeconds(since: measuredStarted)
            performanceBreakdown.measuredTreeBuildSeconds = performanceBreakdown.initialMeasureSeconds
        }
        let placeStarted = performanceProbeEnabled ? DispatchTime.now().uptimeNanoseconds : nil
        #endif
        let totalBounds: LayoutRect
        let baseline: Double
        if request.lineWrapping, measured.box.width > request.availableWidth, measured.nodes.count > 1 {
            let wrapped = try layoutWrappedTopLevel(measured, availableWidth: request.availableWidth)
            totalBounds = wrapped.bounds
            baseline = wrapped.firstBaseline
            if wrapped.bounds.size.width > request.availableWidth {
                diagnostics.append(.availableWidthExceeded(actual: wrapped.bounds.size.width, available: request.availableWidth))
            }
        } else {
            baseline = measured.box.ascent
            _ = try layoutSequence(measured, path: [], x: 0, baselineY: baseline, emptyWidth: 0)
            totalBounds = LayoutRect(x: 0, y: 0, width: measured.box.width, height: measured.box.height)
            if measured.box.width > request.availableWidth {
                diagnostics.append(.availableWidthExceeded(actual: measured.box.width, available: request.availableWidth))
            }
        }
        #if FORMULA_PERFORMANCE_PROBE
        if performanceProbeEnabled, let placeStarted {
            performanceBreakdown.placeSeconds = elapsedSeconds(since: placeStarted)
            performanceBreakdown.measureNodeCallsAfterInitialMeasure = 0
            performanceBreakdown.measureSequenceCallsAfterInitialMeasure = 0
        }
        let stopStarted = performanceProbeEnabled ? DispatchTime.now().uptimeNanoseconds : nil
        #endif
        if request.writingDirection == .rightToLeft { diagnostics.append(.writingDirectionUsesLogicalFlow(.rightToLeft)) }
        let ordered = formula.logicalPositions()
        #if FORMULA_PERFORMANCE_PROBE
        if performanceProbeEnabled, let stopStarted { performanceBreakdown.stopEnumerationSeconds = elapsedSeconds(since: stopStarted) }
        let finalizationStarted = performanceProbeEnabled ? DispatchTime.now().uptimeNanoseconds : nil
        #endif
        for position in ordered where rawStops[position] == nil {
            diagnostics.append(.missingCaretGeometry(path: position.address.path))
        }
        let orderedStops = ordered.compactMap { rawStops[$0] }
        guard totalBounds.isFiniteAndNonnegative, baseline.isFinite, baseline > 0,
              fragments.allSatisfy({ $0.bounds.isFiniteAndNonnegative }),
              orderedStops.allSatisfy({ $0.caretBounds.isFiniteAndNonnegative }),
              regions.allSatisfy({ $0.bounds.isFiniteAndNonnegative }) else { throw LayoutPlanError.invalidGeometry }
        let result = LayoutPlan(
            formulaBasis: formula.basis,
            layoutBasis: LayoutBasis(formula: formula, metrics: metrics, request: request),
            bounds: totalBounds,
            baseline: baseline,
            fragments: fragments,
            caretStops: orderedStops,
            structureRegions: regions,
            diagnostics: diagnostics
        )
        #if FORMULA_PERFORMANCE_PROBE
        if performanceProbeEnabled, let finalizationStarted {
            performanceBreakdown.finalizationSeconds = elapsedSeconds(since: finalizationStarted)
            performanceBreakdown.totalMeasureNodeCalls = performanceCounters?.measureNodeCalls ?? 0
            performanceBreakdown.totalMeasureSequenceCalls = performanceCounters?.measureSequenceCalls ?? 0
        }
        #endif
        return result
    }

    mutating func measureSequence(_ nodes: [FormulaNode], context: MathLayoutContext, path: [FormulaPathComponent]) throws -> MeasuredSequence {
        #if FORMULA_PERFORMANCE_PROBE
        performanceCounters?.measureSequenceCalls += 1
        #endif
        let scale = context.scale(using: metrics)
        let measured = try nodes.enumerated().map { index, node in
            try measureNode(node, context: context, path: path + [.item(index)])
        }
        let classes = Self.resolvedAtomClasses(for: nodes)
        let gaps: [Double] = (0..<max(0, nodes.count - 1)).map { index in
            texSpacing(left: classes[index], right: classes[index + 1], context: context)
        }
        let boxes = measured.map(\.box)
        let width = boxes.reduce(0) { $0 + $1.width } + gaps.reduce(0, +)
        let box = LayoutBox(width: width, ascent: boxes.map(\.ascent).max() ?? metrics.ascent * scale,
                            descent: boxes.map(\.descent).max() ?? metrics.descent * scale)
        return MeasuredSequence(nodes: measured, atomClasses: classes, gaps: gaps, scale: scale, box: box)
    }

    mutating func measureNode(_ node: FormulaNode, context: MathLayoutContext, path: [FormulaPathComponent]) throws -> MeasuredNode {
        #if FORMULA_PERFORMANCE_PROBE
        performanceCounters?.measureNodeCalls += 1
        #endif
        let scale = context.scale(using: metrics)
        switch node {
        case .symbol(let text):
            let run = try resolvedShape(text, role: .symbol)
            return .symbol(run, glyphBox(run, scale: scale))
        case .operation(let text):
            let run = try resolvedShape(text, role: .operation)
            return .operation(run, glyphBox(run, scale: scale))
        case .typedOperation(let operation):
            let run = try resolvedShape(operation.glyph, role: .operation)
            return .operation(run, glyphBox(run, scale: scale))
        case .number(let text):
            let run = try resolvedShape(text, role: .number)
            return .number(run, glyphBox(run, scale: scale))
        case .pi:
            let run = try resolvedShape("π", role: .symbol)
            return .pi(run, glyphBox(run, scale: scale))
        case .incomplete:
            let run = try resolvedShape("□", role: .incomplete)
            return .incomplete(run, glyphBox(run, scale: scale))
        case .sine(let argument):
            let name = try resolvedShape("sin", role: .operation)
            let left = try resolvedShape("(", role: .delimiter)
            let right = try resolvedShape(")", role: .delimiter)
            let child = try measureSequence(argument, context: context, path: path + [.sineArgument])
            let childWidth = max(child.box.width, metrics.emptyBranchAdvance * scale)
            let box = LayoutBox(
                width: (name.advance + left.advance + right.advance) * scale + childWidth,
                ascent: max(child.box.ascent, max(name.typographicAscent, max(left.typographicAscent, right.typographicAscent)) * scale),
                descent: max(child.box.descent, max(name.typographicDescent, max(left.typographicDescent, right.typographicDescent)) * scale)
            )
            return .sine(name, left, child, right, box)
        case .cosine(let argument):
            let name = try resolvedShape("cos", role: .operation)
            let left = try resolvedShape("(", role: .delimiter)
            let right = try resolvedShape(")", role: .delimiter)
            let child = try measureSequence(argument, context: context, path: path + [.cosineArgument])
            let childWidth = max(child.box.width, metrics.emptyBranchAdvance * scale)
            let box = LayoutBox(
                width: (name.advance + left.advance + right.advance) * scale + childWidth,
                ascent: max(child.box.ascent, max(name.typographicAscent, max(left.typographicAscent, right.typographicAscent)) * scale),
                descent: max(child.box.descent, max(name.typographicDescent, max(left.typographicDescent, right.typographicDescent)) * scale)
            )
            return .cosine(name, left, child, right, box)
        case .condition(let condition):
            switch condition {
            case .comparison(let relation, let lhsNodes, let rhsNodes):
                let lhs = try measureSequence(lhsNodes, context: context, path: path + [.conditionLeft])
                let rhs = try measureSequence(rhsNodes, context: context, path: path + [.conditionRight])
                let relationRun = try resolvedShape(Self.comparisonText(relation), role: .operation)
                let lhsWidth = max(lhs.box.width, metrics.emptyBranchAdvance * scale)
                let rhsWidth = max(rhs.box.width, metrics.emptyBranchAdvance * scale)
                let gap = comparisonRelationGap(context: context)
                let box = LayoutBox(
                    width: lhsWidth + gap + relationRun.advance * scale + gap + rhsWidth,
                    ascent: max(max(lhs.box.ascent, rhs.box.ascent), relationRun.typographicAscent * scale),
                    descent: max(max(lhs.box.descent, rhs.box.descent), relationRun.typographicDescent * scale)
                )
                return .comparison(lhs, relationRun, rhs, box)

            case .allOf(let children):
                let branchPath = path + [.conditionItems]
                let measuredChildren = try children.enumerated().map { index, child in
                    try measureNode(child, context: context, path: branchPath + [.item(index)])
                }
                let separators = try (0..<max(0, children.count - 1)).map { _ in
                    try resolvedShape("∧", role: .operation)
                }
                if children.isEmpty {
                    let placeholder = try resolvedShape("□", role: .incomplete)
                    let box = glyphBox(placeholder, scale: scale)
                    return .allOf([], [], placeholder, LayoutBox(
                        width: max(box.width, metrics.emptyBranchAdvance * scale),
                        ascent: max(box.ascent, metrics.ascent * scale),
                        descent: max(box.descent, metrics.descent * scale)
                    ))
                }
                let childBoxes = measuredChildren.map(\.box)
                let separatorWidth = separators.reduce(0.0) { $0 + $1.advance * scale + 2 * metrics.nodeSpacing * scale }
                let box = LayoutBox(
                    width: childBoxes.reduce(0) { $0 + $1.width } + separatorWidth,
                    ascent: max(childBoxes.map(\.ascent).max() ?? metrics.ascent * scale,
                                separators.map { $0.typographicAscent * scale }.max() ?? 0),
                    descent: max(childBoxes.map(\.descent).max() ?? metrics.descent * scale,
                                 separators.map { $0.typographicDescent * scale }.max() ?? 0)
                )
                return .allOf(measuredChildren, separators, nil, box)

            case .isDefined(let expression):
                let label = try resolvedShape("isDefined", role: .operation)
                let left = try resolvedShape("(", role: .delimiter)
                let right = try resolvedShape(")", role: .delimiter)
                let child = try measureSequence(expression, context: context, path: path + [.conditionExpression])
                let childWidth = max(child.box.width, metrics.emptyBranchAdvance * scale)
                let box = LayoutBox(
                    width: (label.advance + left.advance + right.advance) * scale + childWidth,
                    ascent: max(child.box.ascent, max(label.typographicAscent, max(left.typographicAscent, right.typographicAscent)) * scale),
                    descent: max(child.box.descent, max(label.typographicDescent, max(left.typographicDescent, right.typographicDescent)) * scale)
                )
                return .isDefined(label, left, child, right, box)
            }
        case .fraction(let numerator, let denominator):
            let n = try measureSequence(numerator, context: context.fractionNumeratorContext, path: path + [.numerator])
            let d = try measureSequence(denominator, context: context.fractionDenominatorContext, path: path + [.denominator])
            let width = max(max(n.box.width, d.box.width), metrics.emptyBranchAdvance * scale) + 4 * scale
            let constants = metrics.mathConstants
            let isDisplay = context.style == .display
            let axis = metrics.mathAxisHeight * scale
            let halfRule = metrics.fractionRuleThickness * scale / 2
            let numGap = (isDisplay ? constants.fractionNumeratorDisplayStyleGap : metrics.fractionNumeratorGap) * scale
            let denGap = (isDisplay ? constants.fractionDenominatorDisplayStyleGap : metrics.fractionDenominatorGap) * scale
            let numShiftBase = (isDisplay ? constants.fractionNumeratorDisplayStyleShiftUp : constants.fractionNumeratorShiftUp) * scale
            let denShiftBase = (isDisplay ? constants.fractionDenominatorDisplayStyleShiftDown : constants.fractionDenominatorShiftDown) * scale
            let numShiftUp = max(numShiftBase, axis + halfRule + numGap + n.box.descent)
            let denShiftDown = max(denShiftBase, halfRule - axis + denGap + d.box.ascent)
            let ascent = max(0, numShiftUp + n.box.ascent)
            let descent = max(0, denShiftDown + d.box.descent)
            return .fraction(n, d, numShiftUp: numShiftUp, denShiftDown: denShiftDown,
                             LayoutBox(width: width, ascent: ascent, descent: descent))
        case .squareRoot(let radicand):
            let child = try measureSequence(radicand, context: context.crampedContext, path: path + [.radicand])
            let radical = try resolvedShape("√", role: .radical)
            let childWidth = max(child.box.width, metrics.emptyBranchAdvance * scale)
            let verticalGap = context.style == .display
                ? metrics.mathConstants.radicalDisplayStyleVerticalGap
                : metrics.radicalVerticalGap
            let requestedBaseHeight = child.box.height / scale + verticalGap + metrics.radicalRuleThickness + metrics.radicalExtraAscender
            let resolution = metrics.resolveRadical(
                minimumHeight: requestedBaseHeight,
                radicandAscent: child.box.ascent / scale,
                radicandDescent: child.box.descent / scale,
                radicandWidth: childWidth / scale,
                radical: radical
            )
            let assembly: ResolvedRadicalAssembly
            let limited: Bool
            let maximum: Double
            switch resolution {
            case .unsupported(let maxHeight):
                guard maxHeight.isFinite, maxHeight >= 0 else { throw LayoutPlanError.invalidGeometry }
                throw LayoutPlanError.unsupportedRadical(path: path, requestedHeight: requestedBaseHeight * scale, maximumGlyphHeight: maxHeight * scale)
            case .limited(let value, let maxHeight): assembly = value; limited = true; maximum = maxHeight
            case .assembled(let value): assembly = value; limited = false; maximum = .infinity
            }
            guard (!limited || (maximum.isFinite && maximum >= 0)),
                  isValidRadicalAssembly(assembly) else {
                throw LayoutPlanError.invalidGeometry
            }
            let box = LayoutBox(width: assembly.width * scale,
                                ascent: max(assembly.ascent * scale, child.box.ascent + (metrics.radicalVerticalGap + metrics.radicalRuleThickness + metrics.radicalExtraAscender) * scale),
                                descent: max(assembly.descent * scale, child.box.descent))
            return .root(child, radical, assembly, limited, maximum, box)
        case .group(let delimiter, let content):
            let glyphs: (String, String)
            switch delimiter {
            case .parentheses: glyphs = ("(", ")")
            case .brackets: glyphs = ("[", "]")
            case .braces: glyphs = ("{", "}")
            }
            let child = try measureSequence(content, context: context, path: path + [.groupContent])
            let left = try measuredDelimiter(glyphs.0, content: child.box, scale: scale, path: path)
            let right = try measuredDelimiter(glyphs.1, content: child.box, scale: scale, path: path)
            return .group(left, right, child, LayoutBox(
                width: left.box.width + right.box.width + child.box.width,
                ascent: max(child.box.ascent, max(left.box.ascent, right.box.ascent)),
                descent: max(child.box.descent, max(left.box.descent, right.box.descent))
            ))
        case .superscript(let base, let script):
            let b = try measureSequence(base, context: context, path: path + [.scriptBase])
            let s = try measureSequence(script, context: context.scriptContext, path: path + [.superscriptContent])
            if base.count == 1, case .subscripted(let nestedBase, let nestedSubscript, _, _) = b.nodes.first {
                let (shiftUp, shiftDown, italicCorrection) = resolvedCombinedScripts(
                    base: nestedBase, superscript: s, subscripted: nestedSubscript, context: context
                )
                let afterScript = metrics.mathConstants.spaceAfterScript * scale
                let ascent = max(nestedBase.box.ascent, shiftUp + s.box.ascent)
                let descent = max(nestedBase.box.descent, shiftDown + nestedSubscript.box.descent)
                let width = nestedBase.box.width + max(italicCorrection + s.box.width, nestedSubscript.box.width) + afterScript
                return .combinedScripts(nestedBase, s, nestedSubscript, true,
                                        shiftUp: shiftUp, shiftDown: shiftDown, italicCorrection: italicCorrection,
                                        LayoutBox(width: width, ascent: ascent, descent: descent))
            }
            let shiftUp = resolvedSuperscriptShiftUp(base: b, script: s.box, context: context)
            let italicCorrection = trailingItalicsCorrection(in: b) * scale
            let afterScript = metrics.mathConstants.spaceAfterScript * scale
            return .superscript(b, s, shiftUp: shiftUp, italicCorrection: italicCorrection,
                                LayoutBox(width: b.box.width + italicCorrection + s.box.width + afterScript,
                                          ascent: max(b.box.ascent, shiftUp + s.box.ascent), descent: b.box.descent))
        case .subscripted(let base, let script):
            let b = try measureSequence(base, context: context, path: path + [.scriptBase])
            let s = try measureSequence(script, context: context.subscriptContext, path: path + [.subscriptContent])
            if base.count == 1, case .superscript(let nestedBase, let nestedSuperscript, _, _, _) = b.nodes.first {
                let (shiftUp, shiftDown, italicCorrection) = resolvedCombinedScripts(
                    base: nestedBase, superscript: nestedSuperscript, subscripted: s, context: context
                )
                let afterScript = metrics.mathConstants.spaceAfterScript * scale
                let ascent = max(nestedBase.box.ascent, shiftUp + nestedSuperscript.box.ascent)
                let descent = max(nestedBase.box.descent, shiftDown + s.box.descent)
                let width = nestedBase.box.width + max(italicCorrection + nestedSuperscript.box.width, s.box.width) + afterScript
                return .combinedScripts(nestedBase, nestedSuperscript, s, false,
                                        shiftUp: shiftUp, shiftDown: shiftDown, italicCorrection: italicCorrection,
                                        LayoutBox(width: width, ascent: ascent, descent: descent))
            }
            let shiftDown = resolvedSubscriptShiftDown(base: b, script: s.box, scale: scale)
            let afterScript = metrics.mathConstants.spaceAfterScript * scale
            return .subscripted(b, s, shiftDown: shiftDown,
                                LayoutBox(width: b.box.width + s.box.width + afterScript,
                                          ascent: b.box.ascent, descent: max(b.box.descent, shiftDown + s.box.descent)))
        case .scripts(let base, let subScript, let supScript):
            let b = try measureSequence(base, context: context, path: path + [.scriptBase])
            let sub = try subScript.map {
                try measureSequence($0, context: context.subscriptContext, path: path + [.subscriptContent])
            }
            let sup = try supScript.map {
                try measureSequence($0, context: context.scriptContext, path: path + [.superscriptContent])
            }
            let afterScript = metrics.mathConstants.spaceAfterScript * scale
            if let sub, let sup {
                let (shiftUp, shiftDown, italicCorrection) = resolvedCombinedScripts(
                    base: b, superscript: sup, subscripted: sub, context: context
                )
                let ascent = max(b.box.ascent, shiftUp + sup.box.ascent)
                let descent = max(b.box.descent, shiftDown + sub.box.descent)
                let width = b.box.width + max(italicCorrection + sup.box.width, sub.box.width) + afterScript
                return .unifiedScripts(b, sub, sup, shiftUp: shiftUp, shiftDown: shiftDown,
                                       italicCorrection: italicCorrection,
                                       LayoutBox(width: width, ascent: ascent, descent: descent))
            } else if let sup {
                let shiftUp = resolvedSuperscriptShiftUp(base: b, script: sup.box, context: context)
                let italicCorrection = trailingItalicsCorrection(in: b) * scale
                return .unifiedScripts(b, nil, sup, shiftUp: shiftUp, shiftDown: 0,
                                       italicCorrection: italicCorrection,
                                       LayoutBox(width: b.box.width + italicCorrection + sup.box.width + afterScript,
                                                 ascent: max(b.box.ascent, shiftUp + sup.box.ascent), descent: b.box.descent))
            } else if let sub {
                let shiftDown = resolvedSubscriptShiftDown(base: b, script: sub.box, scale: scale)
                return .unifiedScripts(b, sub, nil, shiftUp: 0, shiftDown: shiftDown,
                                       italicCorrection: 0,
                                       LayoutBox(width: b.box.width + sub.box.width + afterScript,
                                                 ascent: b.box.ascent, descent: max(b.box.descent, shiftDown + sub.box.descent)))
            }
            return .unifiedScripts(b, nil, nil, shiftUp: 0, shiftDown: 0, italicCorrection: 0, b.box)
        case .slot(_, let content):
            let child = try measureSequence(content, context: context, path: path + [.slotContent])
            let box = content.isEmpty
                ? LayoutBox(width: metrics.emptyBranchAdvance * scale, ascent: metrics.ascent * scale, descent: metrics.descent * scale)
                : LayoutBox(width: child.box.width + 2 * metrics.slotPadding * scale, ascent: child.box.ascent, descent: child.box.descent)
            return .slot(child, box)
        case .template(let template):
            if case .matrix(let rows, let columns, let determinant) = template.kind {
                return try measureMatrix(template, rows: rows, columns: columns, determinant: determinant,
                                         context: context, path: path)
            }
            if case .parenthesizedMatrix(let rows, let columns) = template.kind {
                return try measureMatrix(template, rows: rows, columns: columns, determinant: false,
                                         context: context, path: path, delimiters: ("(", ")"))
            }
            let (placements, box) = try measureTemplate(template, context: context, path: path)
            return .template(placements, box)
        }
    }

    private mutating func measureMatrix(
        _ template: FormulaTemplate,
        rows: Int,
        columns: Int,
        determinant: Bool,
        context: MathLayoutContext,
        path: [FormulaPathComponent],
        delimiters: (String, String)? = nil
    ) throws -> MeasuredNode {
        let scale = context.scale(using: metrics)
        guard rows > 0, columns > 0, rows <= 16, columns <= 16 else { throw LayoutPlanError.invalidGeometry }
        let displayDelimiters = delimiters ?? (determinant ? ("|", "|") : ("[", "]"))
        var measuredRows: [[MeasuredSequence]] = []
        for row in 0..<rows {
            var measuredRow: [MeasuredSequence] = []
            for column in 0..<columns {
                let branch = FormulaTemplateBranch.matrixCell(row: row, column: column)
                guard let content = template.content(for: branch) else { throw LayoutPlanError.invalidGeometry }
                measuredRow.append(try measureSequence(content, context: MathLayoutContext(style: .text, cramped: context.cramped),
                                                       path: path + [.templateBranch(branch)]))
            }
            measuredRows.append(measuredRow)
        }
        let columnWidths = (0..<columns).map { column in
            max(metrics.emptyBranchAdvance * scale,
                measuredRows.map { $0[column].box.width }.max() ?? 0)
        }
        let rowHeights = measuredRows.map { row in
            max(metrics.ascent * scale + metrics.descent * scale,
                (row.map { $0.box.ascent }.max() ?? 0) + (row.map { $0.box.descent }.max() ?? 0))
        }
        let columnGap = metrics.nodeSpacing * 2 * scale
        let rowGap = metrics.nodeSpacing * scale
        let contentWidth = columnWidths.reduce(0, +) + Double(max(0, columns - 1)) * columnGap
        let contentHeight = rowHeights.reduce(0, +) + Double(max(0, rows - 1)) * rowGap
        let ascent = contentHeight / 2 + metrics.mathAxisHeight * scale
        let descent = max(0, contentHeight - contentHeight / 2 - metrics.mathAxisHeight * scale)
        let contentBox = LayoutBox(width: contentWidth, ascent: max(ascent, metrics.ascent * scale), descent: descent)
        let left = try measuredDelimiter(displayDelimiters.0, content: contentBox, scale: scale, path: path)
        let right = try measuredDelimiter(displayDelimiters.1, content: contentBox, scale: scale, path: path)
        let width = contentWidth + left.box.width + right.box.width + 2 * metrics.nodeSpacing * scale
        return .matrix(measuredRows, left, right,
                       LayoutBox(width: width, ascent: max(contentBox.ascent, max(left.box.ascent, right.box.ascent)),
                                 descent: max(contentBox.descent, max(left.box.descent, right.box.descent))))
    }

    /// Template-specific arrangements are composed from shaped literals and Formula-owned
    /// branches. The arrangement stores only geometry; Formula branch identity remains untouched.
    private mutating func measureTemplate(
        _ template: FormulaTemplate,
        context: MathLayoutContext,
        path: [FormulaPathComponent]
    ) throws -> ([MeasuredTemplatePlacement], LayoutBox) {
        let scale = context.scale(using: metrics)
        let scriptContext = context.scriptContext
        let subscriptContext = context.subscriptContext
        let scriptScale = scriptContext.scale(using: metrics)
        func add(_ part: MeasuredTemplatePart, at x: Double, baselineOffset: Double = 0) -> MeasuredTemplatePlacement {
            MeasuredTemplatePlacement(part: part, x: x, baselineOffset: baselineOffset)
        }
        func box(_ placements: [MeasuredTemplatePlacement]) -> LayoutBox {
            let maxX = placements.map { $0.x + $0.part.box.width }.max() ?? metrics.emptyBranchAdvance * scale
            let minY = placements.map { $0.baselineOffset - $0.part.box.ascent }.min() ?? -metrics.ascent * scale
            let maxY = placements.map { $0.baselineOffset + $0.part.box.descent }.max() ?? metrics.descent * scale
            return LayoutBox(width: max(0, maxX), ascent: max(metrics.ascent * scale, -minY), descent: max(0, maxY))
        }
        func row(_ parts: [MeasuredTemplatePart], gap: Double, x: Double = 0, baselineOffset: Double = 0) -> [MeasuredTemplatePlacement] {
            var cursor = x
            var result: [MeasuredTemplatePlacement] = []
            for (index, part) in parts.enumerated() {
                result.append(add(part, at: cursor, baselineOffset: baselineOffset))
                cursor += part.box.width
                if index + 1 < parts.count { cursor += gap }
            }
            return result
        }
        func hWidth(_ parts: [MeasuredTemplatePart], gap: Double) -> Double {
            parts.reduce(0) { $0 + $1.box.width } + Double(max(0, parts.count - 1)) * gap
        }
        func scriptOffset(up: Bool, scale: Double) -> Double {
            up ? -(context.cramped ? metrics.mathConstants.superscriptShiftUpCramped : metrics.superscriptShiftUp) * scale
               : metrics.subscriptShiftDown * scale
        }
        func shaped(_ text: String, _ role: LayoutGlyphRole = .operation, factor: Double = 1) throws -> MeasuredTemplatePart {
            .literal(try resolvedShape(text, role: role), role, scale * factor)
        }
        func branch(_ role: FormulaTemplateBranch, context branchContext: MathLayoutContext? = nil) throws -> MeasuredTemplatePart {
            let targetContext = branchContext ?? context
            guard let content = template.content(for: role) else { throw LayoutPlanError.invalidGeometry }
            let measured = try measureSequence(content, context: targetContext, path: path + [.templateBranch(role)])
            return .branch(role, measured, measured.scale)
        }
        func centeredStack(_ upper: MeasuredTemplatePart, _ lower: MeasuredTemplatePart, gap: Double) -> [MeasuredTemplatePlacement] {
            let width = max(upper.box.width, lower.box.width)
            let upperOffset = -(gap / 2 + upper.box.descent)
            let lowerOffset = gap / 2 + lower.box.ascent
            return [add(upper, at: (width - upper.box.width) / 2, baselineOffset: upperOffset),
                    add(lower, at: (width - lower.box.width) / 2, baselineOffset: lowerOffset)]
        }

        switch template.kind {
        case .application(.absoluteValue):
            let argument = try branch(.argument)
            let bar = MeasuredTemplatePart.delimiter(
                try measuredDelimiter("|", content: argument.box, scale: scale, path: path)
            )
            let placements = row([bar, argument, bar], gap: metrics.nodeSpacing * scale * 0.5)
            return (placements, box(placements))

        case .overline:
            let value = try branch(.value, context: context.crampedContext)
            let width = max(value.box.width, metrics.emptyBranchAdvance * scale)
            let thickness = metrics.fractionRuleThickness * scale
            let gap = metrics.radicalVerticalGap * scale
            let rule = MeasuredTemplatePart.rule(width: width, thickness: thickness)
            let baselineOffset = -(value.box.ascent + gap + thickness / 2)
            let placements = [add(value, at: 0), add(rule, at: 0, baselineOffset: baselineOffset)]
            return (placements, box(placements))

        case .vector:
            let value = try branch(.value)
            let baseArrow = try resolvedShape("→", role: .operation)
            let gap = metrics.radicalVerticalGap * scale * 0.55
            if let stretch = metrics.resolveHorizontalGlyphStretch(baseArrow, minimumWidth: value.box.width / scale),
               stretch.minimumHeightSatisfied,
               !stretch.pieces.isEmpty {
                let arrowWidth = stretch.advance * scale
                let width = max(value.box.width, arrowWidth)
                let arrowDescent = (stretch.pieces.map { $0.shapedRun.typographicDescent }.max() ?? baseArrow.typographicDescent) * scale
                let arrowBaselineOffset = -(value.box.ascent + gap + arrowDescent)
                let arrowStartX = (width - arrowWidth) / 2
                var placements = [add(value, at: (width - value.box.width) / 2)]
                for piece in stretch.pieces {
                    placements.append(add(.literal(piece.shapedRun, .operation, scale),
                                          at: arrowStartX + piece.origin.x * scale,
                                          baselineOffset: arrowBaselineOffset + piece.origin.y * scale))
                }
                return (placements, box(placements))
            }
            let arrow = try shaped("→", .operation, factor: 0.72)
            let accentX: Double? = if case .branch(_, let seq, _) = value,
                                      let attachment = singleGlyphTopAccentX(in: seq) {
                attachment * scale
            } else { nil }
            let rawArrowX = accentX.map { $0 - arrow.box.width / 2 } ?? (value.box.width - arrow.box.width) / 2
            let shiftX = rawArrowX < 0 ? -rawArrowX : 0
            let arrowX = rawArrowX + shiftX
            let valueX = shiftX
            let arrowBaselineOffset = -(value.box.ascent + gap + arrow.box.descent)
            let placements = [
                add(value, at: valueX),
                add(arrow, at: arrowX, baselineOffset: arrowBaselineOffset),
            ]
            return (placements, box(placements))

        case .logarithmWithBase:
            let name = try shaped("log")
            let lower = try branch(.lower, context: subscriptContext)
            let left = try shaped("(", .delimiter)
            let argument = try branch(.argument)
            let right = try shaped(")", .delimiter)
            let nameWidth = name.box.width
            let subX = nameWidth + metrics.nodeSpacing * scale * 0.25
            let argumentX = max(nameWidth, subX + lower.box.width) + metrics.nodeSpacing * scale
            var placements = [add(name, at: 0), add(lower, at: subX, baselineOffset: scriptOffset(up: false, scale: scale))]
            placements += row([left, argument, right], gap: metrics.nodeSpacing * scale, x: argumentX)
            return (placements, box(placements))

        case .power(let form):
            let base = try branch(.base)
            let exponentFactor = scriptScale / max(1e-9, scale)
            let exponent: MeasuredTemplatePart
            switch form {
            case .square: exponent = try shaped("2", .number, factor: exponentFactor)
            case .cube: exponent = try shaped("3", .number, factor: exponentFactor)
            case .reciprocal: exponent = try shaped("−1", .number, factor: exponentFactor)
            case .general: exponent = try branch(.exponent, context: scriptContext)
            }
            let shiftUp: Double
            let italicCorrection: Double
            if case .branch(_, let baseSeq, _) = base {
                shiftUp = resolvedSuperscriptShiftUp(base: baseSeq, script: exponent.box, context: context)
                italicCorrection = trailingItalicsCorrection(in: baseSeq) * scale
            } else {
                shiftUp = (context.cramped ? metrics.mathConstants.superscriptShiftUpCramped : metrics.superscriptShiftUp) * scale
                italicCorrection = 0
            }
            let placements = [add(base, at: 0), add(exponent, at: base.box.width + italicCorrection,
                baselineOffset: -shiftUp)]
            return (placements, box(placements))

        case .indexedRoot:
            let index = try branch(.rootIndex, context: MathLayoutContext(style: .scriptScript, cramped: true))
            let radicand = try branch(.radicand, context: context.crampedContext)
            let radical = try resolvedShape("√", role: .radical)
            let constants = metrics.mathConstants
            let kernBefore = max(0, constants.radicalKernBeforeDegree * scale)
            let kernAfter = constants.radicalKernAfterDegree * scale
            let radicalX = max(metrics.nodeSpacing * scale, kernBefore + index.box.width + kernAfter)
            let assembly = try measuredRadical(radical, radicand: radicand.box, scale: scale, path: path)
            let radicalPart = MeasuredTemplatePart.radical(assembly, scale)
            let radicandX = radicalX + assembly.radicandOriginX * scale
            let raisePercent = constants.radicalDegreeBottomRaisePercent / 100.0
            let totalRadicalHeight = (assembly.ascent + assembly.descent) * scale
            let indexBaseline = assembly.descent * scale - totalRadicalHeight * raisePercent - index.box.descent
            let placements = [
                add(index, at: kernBefore, baselineOffset: indexBaseline),
                add(radicalPart, at: radicalX),
                add(radicand, at: radicandX),
            ]
            return (placements, box(placements))

        case .cubeRoot:
            let radicand = try branch(.radicand, context: context.crampedContext)
            let radical = try resolvedShape("√", role: .radical)
            let assembly = try measuredRadical(radical, radicand: radicand.box, scale: scale, path: path)
            let radicalPart = MeasuredTemplatePart.radical(assembly, scale)
            let constants = metrics.mathConstants
            let index = try shaped("3", .number, factor: constants.scriptScriptScale / max(1e-9, scale))
            let kernBefore = max(0, constants.radicalKernBeforeDegree * scale)
            let kernAfter = constants.radicalKernAfterDegree * scale
            let radicalX = max(metrics.nodeSpacing * scale, kernBefore + index.box.width + kernAfter)
            let radicandX = radicalX + assembly.radicandOriginX * scale
            let raisePercent = constants.radicalDegreeBottomRaisePercent / 100.0
            let totalRadicalHeight = (assembly.ascent + assembly.descent) * scale
            let indexBaseline = assembly.descent * scale - totalRadicalHeight * raisePercent - index.box.descent
            let placements = [add(index, at: kernBefore, baselineOffset: indexBaseline),
                              add(radicalPart, at: radicalX), add(radicand, at: radicandX)]
            return (placements, box(placements))

        case .binomial:
            let upper = try branch(.upper, context: context.fractionNumeratorContext)
            let lower = try branch(.lower, context: context.fractionDenominatorContext)
            let content = centeredStack(upper, lower, gap: metrics.nodeSpacing * 2 * scale)
            let contentWidth = max(upper.box.width, lower.box.width)
            let contentBox = box(content)
            let leftPart = MeasuredTemplatePart.delimiter(
                try measuredDelimiter("(", content: contentBox, scale: scale, path: path)
            )
            let rightPart = MeasuredTemplatePart.delimiter(
                try measuredDelimiter(")", content: contentBox, scale: scale, path: path)
            )
            let shift = leftPart.box.width + metrics.nodeSpacing * scale
            var placements = [add(leftPart, at: 0)]
            placements += content.map { add($0.part, at: $0.x + shift, baselineOffset: $0.baselineOffset) }
            placements.append(add(rightPart, at: shift + contentWidth + metrics.nodeSpacing * scale))
            return (placements, box(placements))

        case .piecewise(let caseCount):
            let rows = try (0..<caseCount).map { index -> (MeasuredTemplatePart, MeasuredTemplatePart) in
                (try branch(.caseValue(index)), try branch(.caseCondition(index)))
            }
            let gap = metrics.nodeSpacing * 2 * scale
            let comma = try shaped(",", .operation)
            let commaGap = metrics.nodeSpacing * 0.3 * scale
            let valueColumnWidth = rows.map { $0.0.box.width }.max() ?? 0
            let rowExtents = rows.map { pair in
                (ascent: max(pair.0.box.ascent, max(comma.box.ascent, pair.1.box.ascent)),
                 descent: max(pair.0.box.descent, max(comma.box.descent, pair.1.box.descent)))
            }
            let totalHeight = rowExtents.reduce(0) { $0 + $1.ascent + $1.descent }
                + Double(max(0, rows.count - 1)) * gap
            let contentBox = LayoutBox(width: 0, ascent: totalHeight / 2 + metrics.mathAxisHeight * scale,
                                       descent: max(0, totalHeight / 2 - metrics.mathAxisHeight * scale))
            let brace = MeasuredTemplatePart.delimiter(
                try measuredDelimiter("{", content: contentBox, scale: scale, path: path)
            )
            var placements = [add(brace, at: 0)]
            var top = -totalHeight / 2
            for (index, pair) in rows.enumerated() {
                let extent = rowExtents[index]
                let baselineOffset = top + extent.ascent
                let columnsX = brace.box.width + gap
                let commaX = columnsX + valueColumnWidth + commaGap
                placements.append(add(pair.0, at: columnsX,
                                      baselineOffset: baselineOffset))
                placements.append(add(comma, at: commaX, baselineOffset: baselineOffset))
                placements.append(add(pair.1, at: commaX + comma.box.width + gap,
                                      baselineOffset: baselineOffset))
                top += extent.ascent + extent.descent + (index + 1 < rows.count ? gap : 0)
            }
            return (placements, box(placements))

        case .parametric(let dimensions):
            let axisLabels = ["x", "y", "z"]
            let rows = try (0..<dimensions).map { index -> (MeasuredTemplatePart, MeasuredTemplatePart, MeasuredTemplatePart) in
                let label = index < axisLabels.count ? axisLabels[index] : "x\(index + 1)"
                return (
                    try shaped(label, .symbol),
                    try shaped("=", .operation),
                    try branch(.component(index))
                )
            }
            let rowGap = metrics.nodeSpacing * 1.6 * scale
            let partGap = metrics.nodeSpacing * 0.8 * scale
            let totalHeight = rows.reduce(0) { total, triple in
                let rowHeight = max(triple.0.box.height, max(triple.1.box.height, triple.2.box.height))
                return total + rowHeight
            } + Double(max(0, rows.count - 1)) * rowGap
            let contentBox = LayoutBox(
                width: 0,
                ascent: totalHeight / 2 + metrics.mathAxisHeight * scale,
                descent: max(0, totalHeight / 2 - metrics.mathAxisHeight * scale)
            )
            let brace = MeasuredTemplatePart.delimiter(
                try measuredDelimiter("{", content: contentBox, scale: scale, path: path)
            )
            var placements = [add(brace, at: 0)]
            let columnsX = brace.box.width + metrics.nodeSpacing * 1.4 * scale
            var top = -totalHeight / 2
            for (index, triple) in rows.enumerated() {
                let rowAscent = max(triple.0.box.ascent, max(triple.1.box.ascent, triple.2.box.ascent))
                let rowDescent = max(triple.0.box.descent, max(triple.1.box.descent, triple.2.box.descent))
                let rowHeight = rowAscent + rowDescent
                let baselineOffset = top + rowHeight / 2 + (rowAscent - rowDescent) / 2
                placements += row([triple.0, triple.1, triple.2], gap: partGap, x: columnsX, baselineOffset: baselineOffset)
                top += rowHeight + (index + 1 < rows.count ? rowGap : 0)
            }
            return (placements, box(placements))

        case .limit:
            let name = try shaped("lim")
            let variable = try branch(.variable, context: subscriptContext)
            let arrow = try shaped("→", .operation, factor: scriptScale / max(1e-9, scale))
            let approach = try branch(.approach, context: subscriptContext)
            let body = try branch(.body)
            let subparts = [variable, arrow, approach]
            let subWidth = hWidth(subparts, gap: metrics.nodeSpacing * scale * 0.5)
            let startX = max(name.box.width * 0.25, (name.box.width - subWidth) / 2)
            var placements = [add(name, at: 0)]
            placements += row(subparts, gap: metrics.nodeSpacing * scale * 0.5, x: startX,
                              baselineOffset: scriptOffset(up: false, scale: scale) * 0.7)
            placements.append(add(body, at: name.box.width + max(metrics.nodeSpacing * scale, subWidth * 0.15)))
            return (placements, box(placements))

        case .integral(let form):
            let symbolText: String = switch form { case .simple, .bounded: "∫"; case .double: "∬"; case .triple: "∭"; case .contour: "∮" }
            let symbol = try largeOperatorSymbol(symbolText, context: context, fallbackFactor: 1.35)
            let body = try branch(.body)
            var operatorPlacements = [add(symbol, at: 0)]
            var minOperatorX = 0.0
            var maxOperatorX = symbol.box.width
            if form == .bounded {
                let upper = try branch(.upperBound, context: scriptContext)
                let lower = try branch(.lowerBound, context: subscriptContext)
                let limitsWidth = max(upper.box.width, lower.box.width)
                let limitsX = symbol.box.width - limitsWidth * 0.45
                let gap = metrics.nodeSpacing * scale
                let upperX = limitsX + (limitsWidth - upper.box.width) / 2
                let lowerX = limitsX + (limitsWidth - lower.box.width) / 2
                operatorPlacements.append(add(upper, at: upperX,
                                              baselineOffset: -symbol.box.ascent - gap - upper.box.descent))
                operatorPlacements.append(add(lower, at: lowerX,
                                              baselineOffset: symbol.box.descent + gap + lower.box.ascent))
                minOperatorX = min(minOperatorX, min(upperX, lowerX))
                maxOperatorX = max(maxOperatorX, max(upperX + upper.box.width, lowerX + lower.box.width))
            }
            let shiftX = minOperatorX < 0 ? -minOperatorX : 0
            var placements = operatorPlacements.map { add($0.part, at: $0.x + shiftX, baselineOffset: $0.baselineOffset) }
            let bodyX = maxOperatorX + shiftX + metrics.nodeSpacing * 2 * scale
            placements.append(add(body, at: bodyX))
            let d = try shaped("d", .operation)
            let variable = try branch(.variable)
            placements += row([d, variable], gap: metrics.nodeSpacing * scale,
                              x: bodyX + body.box.width + metrics.nodeSpacing * scale)
            return (placements, box(placements))

        case .summation(let bounded), .product(let bounded):
            let symbolText = { if case .summation = template.kind { "∑" } else { "∏" } }()
            let symbol = try largeOperatorSymbol(symbolText, context: context, fallbackFactor: 1.4)
            let body = try branch(.body)
            var placements: [MeasuredTemplatePlacement] = []
            let operatorWidth: Double
            if bounded {
                let variable = try branch(.variable, context: subscriptContext)
                let lower = try branch(.lowerBound, context: subscriptContext)
                let equals = try shaped("=", .operation, factor: scriptScale / max(1e-9, scale))
                let lowerParts = [variable, equals, lower]
                let upper = try branch(.upperBound, context: scriptContext)
                let stackWidth = max(hWidth(lowerParts, gap: metrics.nodeSpacing * scale * 0.4), upper.box.width)
                operatorWidth = max(symbol.box.width, stackWidth)
                let symbolX = (operatorWidth - symbol.box.width) / 2
                let centerX = (operatorWidth - stackWidth) / 2
                let upperOffset = -symbol.box.ascent - metrics.nodeSpacing * scale * 0.4 - upper.box.descent
                let lowerOffset = symbol.box.descent + metrics.nodeSpacing * scale * 0.4
                    + (lowerParts.map { $0.box.ascent }.max() ?? 0)
                placements.append(add(symbol, at: symbolX))
                placements.append(add(upper, at: centerX + (stackWidth - upper.box.width) / 2, baselineOffset: upperOffset))
                placements += row(lowerParts, gap: metrics.nodeSpacing * scale * 0.4,
                                  x: centerX, baselineOffset: lowerOffset)
            } else {
                let variable = try branch(.variable, context: subscriptContext)
                let variableX = symbol.box.width * 0.35
                placements.append(add(symbol, at: 0))
                placements.append(add(variable, at: variableX,
                                      baselineOffset: symbol.box.descent + metrics.nodeSpacing * scale * 0.35))
                operatorWidth = max(symbol.box.width, variableX + variable.box.width)
            }
            placements.append(add(body, at: operatorWidth + metrics.nodeSpacing * 2 * scale))
            return (placements, box(placements))

        case .derivative(let order, let partial):
            let d = try shaped(partial ? "∂" : "d")
            let variable = try branch(.variable, context: subscriptContext)
            let exponent: MeasuredTemplatePart? = order != 1
                ? (try branch(.exponent, context: scriptContext)) : nil
            let exponentShift = metrics.superscriptShiftUp * scale
            let numerator = exponent.map { [d, $0] } ?? [d]
            let denominator = try shaped(partial ? "∂" : "d")
            let denominatorParts = [denominator, variable]
            let numeratorWidth = hWidth(numerator, gap: 0)
            let denominatorWidth = hWidth(denominatorParts, gap: 0)
            let width = max(numeratorWidth, denominatorWidth) + 4 * scale
            let thickness = metrics.fractionRuleThickness * scale
            let numeratorMaxY = max(d.box.descent, exponent.map { -exponentShift + $0.box.descent } ?? d.box.descent)
            let numeratorTargetBottom = -metrics.mathAxisHeight * scale - thickness / 2 - metrics.fractionNumeratorGap * scale
            let numeratorBaseline = numeratorTargetBottom - numeratorMaxY
            let numeratorX = (width - numeratorWidth) / 2
            var upper = [add(d, at: numeratorX, baselineOffset: numeratorBaseline)]
            if let exponent {
                upper.append(add(exponent, at: numeratorX + d.box.width,
                                 baselineOffset: numeratorBaseline - exponentShift))
            }
            let denominatorMinY = -(denominatorParts.map { $0.box.ascent }.max() ?? denominator.box.ascent)
            let denominatorTargetTop = -metrics.mathAxisHeight * scale + thickness / 2 + metrics.fractionDenominatorGap * scale
            let denominatorBaseline = denominatorTargetTop - denominatorMinY
            let lower = row(denominatorParts, gap: 0, x: (width - denominatorWidth) / 2,
                            baselineOffset: denominatorBaseline)
            let rule = MeasuredTemplatePart.rule(width: width, thickness: thickness)
            var placements = upper + [add(rule, at: 0, baselineOffset: -metrics.mathAxisHeight * scale)] + lower
            let body = try branch(.body)
            placements.append(add(body, at: width + metrics.nodeSpacing * 2 * scale))
            return (placements, box(placements))

        default:
            let parts = try Self.templateDisplayParts(for: template.kind).map { display -> MeasuredTemplatePart in
                switch display {
                case .literal(let text, let role): try shaped(text, role)
                case .branch(let role): try branch(role)
                }
            }
            let placements = row(parts, gap: metrics.nodeSpacing * scale)
            return (placements, box(placements))
        }
    }

    private mutating func measuredDelimiter(
        _ text: String,
        content: LayoutBox,
        scale: Double,
        path: [FormulaPathComponent]
    ) throws -> MeasuredDelimiter {
        let glyph = try resolvedShape(text, role: .delimiter)
        let axis = metrics.mathAxisHeight * scale
        let topFromAxis = max(0, content.ascent - axis)
        let bottomFromAxis = max(0, content.descent + axis)
        let requiredHeight = 2 * max(topFromAxis, bottomFromAxis) + 2 * metrics.nodeSpacing * scale
        let stretch = metrics.resolveVerticalGlyphStretch(glyph, minimumHeight: requiredHeight / scale)
        if let stretch, stretch.minimumHeightSatisfied,
           stretch.pieces.allSatisfy({ isValidShapedRun($0.shapedRun) && $0.origin.x.isFinite && $0.origin.y.isFinite }) {
            let extent = stretch.extent * scale
            let box = LayoutBox(
                width: stretch.advance * scale,
                ascent: max(content.ascent, axis + extent / 2),
                descent: max(content.descent, max(0, extent / 2 - axis))
            )
            return MeasuredDelimiter(glyph: glyph, stretch: stretch, scale: scale, box: box)
        }
        diagnostics.append(.stretchyDelimiterUsesFallback(path: path, glyph: text, requestedHeight: requiredHeight))
        return MeasuredDelimiter(
            glyph: glyph,
            stretch: nil,
            scale: scale,
            box: LayoutBox(
                width: glyph.advance * scale,
                ascent: max(content.ascent, glyph.typographicAscent * scale),
                descent: max(content.descent, glyph.typographicDescent * scale)
            )
        )
    }

    private mutating func measuredRadical(
        _ glyph: ResolvedShapedRun,
        radicand: LayoutBox,
        scale: Double,
        path: [FormulaPathComponent]
    ) throws -> ResolvedRadicalAssembly {
        let minimumHeight = (radicand.height + (metrics.radicalVerticalGap
            + metrics.radicalRuleThickness + metrics.radicalExtraAscender) * scale) / scale
        let resolution = metrics.resolveRadical(
            minimumHeight: minimumHeight,
            radicandAscent: radicand.ascent / scale,
            radicandDescent: radicand.descent / scale,
            radicandWidth: max(radicand.width, metrics.emptyBranchAdvance * scale) / scale,
            radical: glyph
        )
        switch resolution {
        case .assembled(let assembly):
            return assembly
        case .limited(let assembly, let maximumHeight):
            diagnostics.append(.radicalUsesLimitedSingleGlyph(
                path: path,
                requestedHeight: assembly.requestedMinimumHeight * scale,
                maximumGlyphHeight: maximumHeight * scale
            ))
            return assembly
        case .unsupported:
            throw LayoutPlanError.invalidGeometry
        }
    }

    private static func templateDisplayParts(for kind: FormulaTemplateKind) -> [TemplateDisplayPart] {
        func literal(_ text: String, _ role: LayoutGlyphRole = .operation) -> TemplateDisplayPart { .literal(text, role) }
        func branch(_ role: FormulaTemplateBranch) -> TemplateDisplayPart { .branch(role) }
        switch kind {
        case .application(let function):
            let name = function.name
            if function == .minimum || function == .maximum {
                return [literal("\(name)("), branch(.component(0)), literal(","), branch(.component(1)), literal(")", .delimiter)]
            }
            return [literal("\(name)("), branch(.argument), literal(")", .delimiter)]
        case .logarithmWithBase:
            return [literal("log₍"), branch(.lower), literal("₎("), branch(.argument), literal(")", .delimiter)]
        case .indexedRoot:
            return [literal("root₍"), branch(.rootIndex), literal("₎("), branch(.radicand), literal(")", .delimiter)]
        case .cubeRoot:
            return [literal("∛("), branch(.radicand), literal(")", .delimiter)]
        case .binomial:
            return [literal("C("), branch(.upper), literal(","), branch(.lower), literal(")", .delimiter)]
        case .matrix(let rows, let columns, let determinant):
            let open = determinant ? "det[" : "["
            var parts: [TemplateDisplayPart] = [literal(open)]
            for row in 0..<rows {
                if row > 0 { parts.append(literal(";")) }
                for column in 0..<columns {
                    if column > 0 { parts.append(literal(",")) }
                    parts.append(branch(.matrixCell(row: row, column: column)))
                }
            }
            parts.append(literal("]", .delimiter))
            return parts
        case .parenthesizedMatrix(let rows, let columns):
            var parts: [TemplateDisplayPart] = [literal("(", .delimiter)]
            for row in 0..<rows {
                if row > 0 { parts.append(literal(";")) }
                for column in 0..<columns {
                    if column > 0 { parts.append(literal(",")) }
                    parts.append(branch(.matrixCell(row: row, column: column)))
                }
            }
            parts.append(literal(")", .delimiter))
            return parts
        case .piecewise(let count):
            var parts: [TemplateDisplayPart] = [literal("cases{")]
            for index in 0..<count {
                if index > 0 { parts.append(literal(";")) }
                parts += [branch(.caseValue(index)), literal(" if "), branch(.caseCondition(index))]
            }
            parts.append(literal("}", .delimiter))
            return parts
        case .quantifier(let quantifier):
            return [literal(quantifier.glyph), branch(.variable), literal(" "), branch(.body)]
        case .parametric(let dimensions):
            var parts: [TemplateDisplayPart] = [literal("(", .delimiter)]
            for index in 0..<dimensions {
                if index > 0 { parts.append(literal(",")) }
                parts += [literal(index == 0 ? "x=" : (index == 1 ? "y=" : "z=")), branch(.component(index))]
            }
            parts.append(literal(")", .delimiter))
            return parts
        case .vector: return [literal("vec(") , branch(.value), literal(")", .delimiter)]
        case .overline: return [branch(.value)]
        case .setBuilder: return [literal("{" , .delimiter), branch(.variable), literal(" | "), branch(.predicate), literal("}", .delimiter)]
        case .powerSet: return [literal("P("), branch(.base), literal(")", .delimiter)]
        case .integral(let form):
            let symbol = switch form { case .simple: "∫"; case .bounded: "∫"; case .double: "∬"; case .triple: "∭"; case .contour: "∮" }
            var parts: [TemplateDisplayPart] = [literal(symbol)]
            if form == .bounded { parts += [literal("₍"), branch(.lowerBound), literal("₎ᵘ"), branch(.upperBound)] }
            parts += [branch(.body), literal(" d "), branch(.variable)]
            return parts
        case .summation(let bounded), .product(let bounded):
            let symbol = if case .summation = kind { "Σ" } else { "∏" }
            var parts: [TemplateDisplayPart] = [literal(symbol)]
            if bounded { parts += [literal("₍"), branch(.lowerBound), literal("₎ᵘ"), branch(.upperBound)] }
            parts += [branch(.body), literal("; "), branch(.variable)]
            return parts
        case .limit: return [literal("lim₍"), branch(.variable), literal("→"), branch(.approach), literal("₎ "), branch(.body)]
        case .derivative(let order, let partial):
            var parts: [TemplateDisplayPart] = [literal(partial ? "∂" : "d")]
            if order != 1 { parts += [literal("^"), branch(.exponent)] }
            parts += [literal("/d"), branch(.variable), literal("(", .delimiter), branch(.body), literal(")", .delimiter)]
            return parts
        case .gradientApplication: return [literal("∇(") , branch(.body), literal(")", .delimiter)]
        case .power(let form):
            let exponent: String? = switch form { case .square: "2"; case .cube: "3"; case .reciprocal: "−1"; case .general: nil }
            var parts: [TemplateDisplayPart] = [branch(.base), literal("^")]
            if let exponent { parts.append(literal(exponent)) } else { parts.append(branch(.exponent)) }
            return parts
        }
    }

    private static func comparisonText(_ relation: FormulaComparisonOperator) -> String {
        switch relation {
        case .equal: "="
        case .notEqual: "≠"
        case .lessThan: "<"
        case .lessThanOrEqual: "≤"
        case .greaterThan: ">"
        case .greaterThanOrEqual: "≥"
        }
    }

    private static func resolvedAtomClasses(for nodes: [FormulaNode]) -> [MathAtomClass] {
        var classes = nodes.map(atomClass(for:))
        for index in classes.indices where classes[index] == .binaryOperator {
            let precededByNonValue = index == 0 || {
                switch classes[index - 1] {
                case .binaryOperator, .relation, .open, .punctuation, .largeOperator:
                    return true
                case .ordinary, .close, .inner:
                    return false
                }
            }()
            let followedByCloserOrRelation = index + 1 < classes.count && {
                switch classes[index + 1] {
                case .close, .relation, .punctuation:
                    return true
                default:
                    return false
                }
            }()
            if precededByNonValue || followedByCloserOrRelation {
                classes[index] = .ordinary
            }
        }
        return classes
    }

    private static func atomClass(for node: FormulaNode) -> MathAtomClass {
        switch node {
        case .symbol, .number, .pi, .incomplete, .squareRoot, .superscript, .subscripted, .scripts, .slot:
            return .ordinary
        case .sine, .cosine:
            return .ordinary
        case .fraction, .group:
            return .inner
        case .condition(let condition):
            switch condition {
            case .comparison: return .relation
            case .allOf, .isDefined: return .ordinary
            }
        case .typedOperation(let op):
            switch op {
            case .add, .subtract, .multiply, .divide, .dot, .plusMinus, .minusPlus,
                 .composition, .modulo, .tensorProduct, .cartesianProduct,
                 .union, .intersection, .setDifference, .logicalAnd, .logicalOr:
                return .binaryOperator
            case .equal, .notEqual, .lessThan, .lessThanOrEqual, .greaterThan, .greaterThanOrEqual,
                 .approximatelyEqual, .equivalent, .proportional,
                 .membership, .notMembership, .contains,
                 .subset, .strictSubset, .notSubset, .superset, .strictSuperset, .notSuperset,
                 .implies, .iff, .turnstile, .models, .muchLess, .muchGreater:
                return .relation
            case .decimalPoint, .factorial, .gradient, .infinity, .perpendicular, .parallel,
                 .angle, .degree, .logicalNot, .therefore, .because:
                return .ordinary
            }
        case .operation(let text):
            switch text {
            case "+", "−", "-", "*", "×", "·", "/", "÷", "±", "∓":
                return .binaryOperator
            case "=", "≠", "<", ">", "≤", "≥", "≈", "≡", "∈", "∉", "⊂", "⊆", "⊃", "⊇", "→", "⇒", "⇔":
                return .relation
            case ",", ";", ":":
                return .punctuation
            case "(", "[", "{":
                return .open
            case ")", "]", "}":
                return .close
            default:
                return .ordinary
            }
        case .template(let template):
            switch template.kind {
            case .integral, .summation, .product, .limit:
                return .largeOperator
            case .binomial, .matrix, .parenthesizedMatrix, .piecewise:
                return .inner
            default:
                return .ordinary
            }
        }
    }

    /// Standard TeXbook Chapter 18 inter-atom spacing matrix (0=none, 1=thin 3mu, 2=med 4mu, 3=thick 5mu).
    private func texSpacing(left: MathAtomClass, right: MathAtomClass, context: MathLayoutContext) -> Double {
        let matrix: [[Int]] = [
            // ord, op, bin, rel, open, close, punct, inner
            [0,    1,  2,   3,   0,    0,     0,     1], // ordinary
            [1,    1,  0,   3,   0,    0,     0,     1], // largeOperator
            [2,    2,  0,   0,   2,    0,     0,     2], // binaryOperator
            [3,    3,  0,   0,   3,    0,     0,     3], // relation
            [0,    0,  0,   0,   0,    0,     0,     0], // open
            [0,    1,  2,   3,   0,    0,     0,     1], // close
            [1,    1,  0,   1,   1,    1,     1,     1], // punctuation
            [1,    1,  2,   3,   1,    0,     1,     1], // inner
        ]
        let code = matrix[left.rawValue][right.rawValue]
        let muCount: Double
        switch code {
        case 1:
            muCount = 3
        case 2:
            muCount = context.isScript ? 0 : 4
        case 3:
            muCount = context.isScript ? 0 : 5
        default:
            return 0
        }
        let muUnit = (metrics.ascent + metrics.descent) / 18.0 * context.scale(using: metrics)
        return muCount * muUnit
    }

    private func comparisonRelationGap(context: MathLayoutContext) -> Double {
        5.0 * (metrics.ascent + metrics.descent) / 18.0 * context.scale(using: metrics)
    }

    func glyphBox(_ run: ResolvedShapedRun, scale: Double) -> LayoutBox {
        LayoutBox(width: run.advance * scale, ascent: run.typographicAscent * scale, descent: run.typographicDescent * scale)
    }

    func resolvedShape(_ text: String, role: LayoutGlyphRole) throws -> ResolvedShapedRun {
        let run = metrics.shape(text, role: role)
        guard isValidShapedRun(run) else { throw LayoutPlanError.invalidGeometry }
        return run
    }

    private func isSimpleAtomBase(_ sequence: MeasuredSequence) -> Bool {
        guard sequence.nodes.count == 1, let node = sequence.nodes.first else { return false }
        switch node {
        case .symbol, .operation, .number, .pi, .incomplete:
            return true
        default:
            return false
        }
    }

    private func largeOperatorSymbol(
        _ text: String,
        context: MathLayoutContext,
        fallbackFactor: Double
    ) throws -> MeasuredTemplatePart {
        let scale = context.scale(using: metrics)
        let base = try resolvedShape(text, role: .operation)
        if context.style == .display,
           let stretch = metrics.resolveVerticalGlyphStretch(base, minimumHeight: metrics.mathConstants.displayOperatorMinHeight),
           let piece = stretch.pieces.first, stretch.pieces.count == 1 {
            return .literal(piece.shapedRun, .operation, scale)
        }
        return .literal(base, .operation, scale * (context.style == .display ? fallbackFactor : 1.0))
    }

    private func singleGlyphTopAccentX(in sequence: MeasuredSequence) -> Double? {
        guard sequence.nodes.count == 1, let node = sequence.nodes.first else { return nil }
        let run: ResolvedShapedRun?
        switch node {
        case .symbol(let r, _), .pi(let r, _), .number(let r, _): run = r
        default: run = nil
        }
        guard let fontRun = run?.fontRuns.first,
              fontRun.glyphs.count == 1,
              let glyph = fontRun.glyphs.first else { return nil }
        return metrics.topAccentAttachment(for: glyph, in: fontRun.font)
    }

    private func resolvedSuperscriptShiftUp(base: MeasuredSequence, script: LayoutBox, context: MathLayoutContext) -> Double {
        let scale = context.scale(using: metrics)
        let constants = metrics.mathConstants
        let baseShift = (context.cramped ? constants.superscriptShiftUpCramped : metrics.superscriptShiftUp) * scale
        let dropShift = isSimpleAtomBase(base) ? 0 : (base.box.ascent - constants.superscriptBaselineDropMax * scale)
        let bottomClearance = constants.superscriptBottomMin * scale + script.descent
        return max(baseShift, max(dropShift, bottomClearance))
    }

    private func resolvedSubscriptShiftDown(base: MeasuredSequence, script: LayoutBox, scale: Double) -> Double {
        let constants = metrics.mathConstants
        let baseShift = metrics.subscriptShiftDown * scale
        let dropShift = isSimpleAtomBase(base) ? 0 : (base.box.descent + constants.subscriptBaselineDropMin * scale)
        let topClearance = script.ascent - constants.subscriptTopMax * scale
        return max(baseShift, max(dropShift, topClearance))
    }

    private func resolvedCombinedScripts(
        base: MeasuredSequence,
        superscript: MeasuredSequence,
        subscripted: MeasuredSequence,
        context: MathLayoutContext
    ) -> (shiftUp: Double, shiftDown: Double, italicCorrection: Double) {
        let scale = context.scale(using: metrics)
        var shiftUp = resolvedSuperscriptShiftUp(base: base, script: superscript.box, context: context)
        var shiftDown = resolvedSubscriptShiftDown(base: base, script: subscripted.box, scale: scale)
        let constants = metrics.mathConstants
        let gap = (shiftUp - superscript.box.descent) + (shiftDown - subscripted.box.ascent)
        let minimumGap = constants.subSuperscriptGapMin * scale
        if gap < minimumGap {
            var needed = minimumGap - gap
            let currentSuperBottom = shiftUp - superscript.box.descent
            let maxPushUp = max(0, constants.superscriptBottomMaxWithSubscript * scale - currentSuperBottom)
            let pushUp = min(needed, maxPushUp)
            shiftUp += pushUp
            needed -= pushUp
            if needed > 0 {
                shiftDown += needed
            }
        }
        let italicCorrection = trailingItalicsCorrection(in: base) * scale
        return (shiftUp, shiftDown, italicCorrection)
    }

    private func trailingItalicsCorrection(in sequence: MeasuredSequence) -> Double {
        guard let lastNode = sequence.nodes.last else { return 0 }
        let run: ResolvedShapedRun?
        switch lastNode {
        case .symbol(let r, _), .operation(let r, _), .number(let r, _), .pi(let r, _), .incomplete(let r, _):
            run = r
        case .group(_, let right, _, _):
            run = right.stretch?.pieces.last?.shapedRun ?? right.glyph
        case .sine(_, _, _, let right, _), .cosine(_, _, _, let right, _), .isDefined(_, _, _, let right, _):
            run = right
        case .slot(let child, _):
            return trailingItalicsCorrection(in: child)
        default:
            run = nil
        }
        guard let fontRun = run?.fontRuns.last,
              let glyph = fontRun.glyphs.last else { return 0 }
        return max(0, metrics.italicsCorrection(for: glyph, in: fontRun.font))
    }

    mutating func layoutSequence(_ sequence: MeasuredSequence, path: [FormulaPathComponent], x: Double,
                                 baselineY: Double, emptyWidth: Double) throws -> Double {
        let scale = sequence.scale
        let box = sequence.box
        let actualWidth = sequence.nodes.isEmpty ? emptyWidth : box.width
        let startX = x + max(0, (emptyWidth - box.width) / 2)
        var cursor = startX
        for boundary in 0...sequence.nodes.count {
            try addStop(path: path, location: .sequenceGap(boundary), x: cursor, baselineY: baselineY, scale: scale)
            guard boundary < sequence.nodes.count else { continue }
            if boundary > 0 { cursor += sequence.gaps[boundary - 1] }
            let nodePath = path + [.item(boundary)]
            let before = try formula.position(at: FormulaAddress(path: path, location: .sequenceGap(boundary)))
            let after = try formula.position(at: FormulaAddress(path: path, location: .sequenceGap(boundary + 1)))
            let node = sequence.nodes[boundary]
            try layoutNode(node, path: nodePath, before: before, after: after, x: cursor, baselineY: baselineY, scale: scale)
            cursor += node.box.width
        }
        if !path.isEmpty {
            regions.append(LayoutStructureRegion(path: path, kind: .branch,
                bounds: LayoutRect(x: startX, y: baselineY - box.ascent, width: max(box.width, emptyWidth),
                                   height: max(box.height, (metrics.ascent + metrics.descent) * scale)), depth: path.count))
        }
        return actualWidth
    }

    mutating func layoutNode(_ node: MeasuredNode, path: [FormulaPathComponent], before: FormulaPosition,
                             after: FormulaPosition, x: Double, baselineY: Double, scale: Double) throws {
        let box = node.box
        let nodeTop = baselineY - box.ascent
        switch node {
        case .symbol(let run, _):
            addShapedFragment(run, kind: .symbol, path: path, boundaries: [before, after], x: x, baselineY: baselineY, scale: scale)
        case .operation(let run, _):
            addShapedFragment(run, kind: .operation, path: path, boundaries: [before, after], x: x, baselineY: baselineY, scale: scale)
        case .number(let run, _):
            let scalarCount = run.text.unicodeScalars.count
            guard run.scalarBoundaryOffsets.count == scalarCount + 1 else { throw LayoutPlanError.invalidGeometry }
            var boundaries: [FormulaPosition] = []
            for offset in 0...scalarCount {
                let position = try formula.position(at: FormulaAddress(path: path, location: .leafOffset(offset)))
                boundaries.append(position)
                if offset > 0 && offset < scalarCount {
                    try addStop(path: path, location: .leafOffset(offset), x: x + run.scalarBoundaryOffsets[offset] * scale,
                                baselineY: baselineY, scale: scale)
                }
            }
            addShapedFragment(run, kind: .numberRun, path: path, boundaries: boundaries, x: x, baselineY: baselineY, scale: scale)
        case .pi(let run, _):
            addShapedFragment(run, kind: .symbol, path: path, boundaries: [before, after], x: x, baselineY: baselineY, scale: scale)
        case .incomplete(let run, _):
            addShapedFragment(run, kind: .incomplete, path: path, boundaries: [before, after], x: x, baselineY: baselineY, scale: scale)
            diagnostics.append(.incompleteNode(path: path))
        case .sine(let name, let left, let argument, let right, _):
            try layoutNamedBranch(
                name: name, nameKind: .functionName, leftDelimiter: left, content: argument,
                rightDelimiter: right, branchComponent: .sineArgument, path: path,
                before: before, after: after, x: x, baselineY: baselineY, scale: scale
            )
        case .cosine(let name, let left, let argument, let right, _):
            try layoutNamedBranch(
                name: name, nameKind: .functionName, leftDelimiter: left, content: argument,
                rightDelimiter: right, branchComponent: .cosineArgument, path: path,
                before: before, after: after, x: x, baselineY: baselineY, scale: scale
            )
        case .comparison(let lhs, let relation, let rhs, _):
            try layoutComparison(
                lhs: lhs, relation: relation, rhs: rhs, path: path, before: before, after: after,
                x: x, baselineY: baselineY, scale: scale, nodeTop: nodeTop, box: box
            )
        case .allOf(let children, let separators, let emptyPlaceholder, _):
            try layoutAllOf(
                children: children, separators: separators, emptyPlaceholder: emptyPlaceholder,
                path: path, before: before, after: after, x: x, baselineY: baselineY,
                scale: scale, nodeTop: nodeTop, box: box
            )
        case .isDefined(let label, let left, let expression, let right, _):
            try layoutNamedBranch(
                name: label, nameKind: .conditionName, leftDelimiter: left, content: expression,
                rightDelimiter: right, branchComponent: .conditionExpression, path: path,
                before: before, after: after, x: x, baselineY: baselineY, scale: scale
            )
        case .fraction(let numerator, let denominator, let numShiftUp, let denShiftDown, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            let innerWidth = max(max(numerator.box.width, denominator.box.width), metrics.emptyBranchAdvance * scale)
            let childX = x + (box.width - innerWidth) / 2
            let thickness = metrics.fractionRuleThickness * scale
            let ruleCenter = baselineY - metrics.mathAxisHeight * scale
            let ruleY = ruleCenter - thickness / 2
            let numeratorBaseline = baselineY - numShiftUp
            let denominatorBaseline = baselineY + denShiftDown
            _ = try layoutSequence(numerator, path: path + [.numerator], x: childX, baselineY: numeratorBaseline, emptyWidth: innerWidth)
            _ = try layoutSequence(denominator, path: path + [.denominator], x: childX, baselineY: denominatorBaseline, emptyWidth: innerWidth)
            addStroke(.fractionRule, bounds: LayoutRect(x: childX, y: ruleY, width: innerWidth, height: thickness), path: path, start: before, end: after)
        case .root(let radicand, _, let assembly, let limited, let maximumHeight, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            if limited {
                diagnostics.append(.radicalUsesLimitedSingleGlyph(path: path,
                    requestedHeight: assembly.requestedMinimumHeight * scale, maximumGlyphHeight: maximumHeight * scale))
            }
            fragments.append(LayoutFragment(kind: .radical, bounds: LayoutRect(x: x, y: nodeTop, width: box.width, height: box.height),
                sourcePath: path, sourceStart: before, sourceEnd: after, shapedRun: nil,
                glyphOrigin: LayoutPoint(x: x, y: baselineY), scale: scale, sourceBoundaries: [before, after], radicalAssembly: assembly))
            let childX = x + assembly.radicandOriginX * scale
            _ = try layoutSequence(radicand, path: path + [.radicand], x: childX, baselineY: baselineY,
                                   emptyWidth: max(radicand.box.width, metrics.emptyBranchAdvance * scale))
        case .group(let left, let right, let content, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            let centerY = baselineY - metrics.mathAxisHeight * scale
            let leftWidth = left.box.width
            let childX = x + leftWidth
            layoutDelimiter(left, path: path, boundaries: [before, after], x: x, centerY: centerY)
            _ = try layoutSequence(content, path: path + [.groupContent], x: childX, baselineY: baselineY, emptyWidth: 0)
            layoutDelimiter(right, path: path, boundaries: [before, after],
                            x: childX + content.box.width, centerY: centerY)
        case .superscript(let base, let script, let shiftUp, let italicCorrection, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            _ = try layoutSequence(base, path: path + [.scriptBase], x: x, baselineY: baselineY, emptyWidth: 0)
            _ = try layoutSequence(script, path: path + [.superscriptContent], x: x + base.box.width + italicCorrection,
                baselineY: baselineY - shiftUp, emptyWidth: 0)
        case .subscripted(let base, let script, let shiftDown, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            _ = try layoutSequence(base, path: path + [.scriptBase], x: x, baselineY: baselineY, emptyWidth: 0)
            _ = try layoutSequence(script, path: path + [.subscriptContent], x: x + base.box.width,
                baselineY: baselineY + shiftDown, emptyWidth: 0)
        case .combinedScripts(let base, let superscript, let subscripted, let outerHasSuperscript,
                              let shiftUp, let shiftDown, let italicCorrection, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            let basePath = path + [.scriptBase]
            let nestedPath = basePath + [.item(0)]
            let superPath = outerHasSuperscript ? path + [.superscriptContent] : nestedPath + [.superscriptContent]
            let subPath = outerHasSuperscript ? nestedPath + [.subscriptContent] : path + [.subscriptContent]
            try addStop(path: basePath, location: .sequenceGap(0), x: x, baselineY: baselineY, scale: scale)
            try addStop(path: basePath, location: .sequenceGap(1), x: x + base.box.width, baselineY: baselineY, scale: scale)
            regions.append(LayoutStructureRegion(path: basePath, kind: .branch,
                bounds: LayoutRect(x: x, y: baselineY - base.box.ascent, width: base.box.width, height: base.box.height), depth: basePath.count))
            regions.append(LayoutStructureRegion(path: nestedPath, kind: .node,
                bounds: LayoutRect(x: x, y: nodeTop, width: box.width, height: box.height), depth: nestedPath.count))
            _ = try layoutSequence(base, path: nestedPath + [.scriptBase], x: x,
                                   baselineY: baselineY, emptyWidth: 0)
            _ = try layoutSequence(superscript, path: superPath, x: x + base.box.width + italicCorrection,
                                   baselineY: baselineY - shiftUp, emptyWidth: 0)
            _ = try layoutSequence(subscripted, path: subPath, x: x + base.box.width,
                                   baselineY: baselineY + shiftDown, emptyWidth: 0)
        case .unifiedScripts(let base, let subScript, let supScript, let shiftUp, let shiftDown, let italicCorrection, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            _ = try layoutSequence(base, path: path + [.scriptBase], x: x, baselineY: baselineY, emptyWidth: 0)
            if let supScript {
                _ = try layoutSequence(supScript, path: path + [.superscriptContent],
                                       x: x + base.box.width + italicCorrection,
                                       baselineY: baselineY - shiftUp, emptyWidth: 0)
            }
            if let subScript {
                _ = try layoutSequence(subScript, path: path + [.subscriptContent],
                                       x: x + base.box.width,
                                       baselineY: baselineY + shiftDown, emptyWidth: 0)
            }
        case .slot(let content, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            _ = try layoutSequence(content, path: path + [.slotContent], x: x + metrics.slotPadding * scale,
                baselineY: baselineY, emptyWidth: metrics.emptyBranchAdvance * scale)
        case .template(let placements, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            for placement in placements {
                let partX = x + placement.x
                let partBaseline = baselineY + placement.baselineOffset
                switch placement.part {
                case .literal(let run, let role, let partScale):
                    let kind: LayoutFragmentKind = role == .delimiter ? .groupDelimiter : .operation
                    addShapedFragment(run, kind: kind, path: path, boundaries: [before, after],
                                      x: partX, baselineY: partBaseline, scale: partScale)
                case .delimiter(let delimiter):
                    let centerY = partBaseline - metrics.mathAxisHeight * delimiter.scale
                    layoutDelimiter(delimiter, path: path, boundaries: [before, after],
                                    x: partX, centerY: centerY)
                case .radical(let assembly, let partScale):
                    fragments.append(LayoutFragment(
                        kind: .radical,
                        bounds: LayoutRect(x: partX, y: partBaseline - assembly.ascent * partScale,
                                           width: assembly.width * partScale,
                                           height: (assembly.ascent + assembly.descent) * partScale),
                        sourcePath: path, sourceStart: before, sourceEnd: after, shapedRun: nil,
                        glyphOrigin: LayoutPoint(x: partX, y: partBaseline), scale: partScale,
                        sourceBoundaries: [before, after], radicalAssembly: assembly
                    ))
                case .branch(let branch, let sequence, let partScale):
                    let branchPath = path + [.templateBranch(branch)]
                    let width = max(sequence.box.width, metrics.emptyBranchAdvance * partScale)
                    _ = try layoutSequence(sequence, path: branchPath, x: partX, baselineY: partBaseline,
                                           emptyWidth: width)
                    if sequence.nodes.isEmpty { diagnostics.append(.emptyRequiredBranch(path: branchPath)) }
                case .rule(let width, let thickness):
                    addStroke(.fractionRule,
                              bounds: LayoutRect(x: partX, y: partBaseline - thickness / 2,
                                                 width: width, height: thickness),
                              path: path, start: before, end: after)
                }
            }
        case .matrix(let rows, let left, let right, _):
            addNodeRegion(path: path, x: x, y: nodeTop, box: box)
            guard let columns = rows.first?.count, columns > 0 else { throw LayoutPlanError.invalidGeometry }
            let columnWidths = (0..<columns).map { column in
                max(metrics.emptyBranchAdvance * scale,
                    rows.map { $0[column].box.width }.max() ?? 0)
            }
            let rowHeights = rows.map { row in
                max(metrics.ascent * scale + metrics.descent * scale,
                    (row.map { $0.box.ascent }.max() ?? 0) + (row.map { $0.box.descent }.max() ?? 0))
            }
            let columnGap = metrics.nodeSpacing * 2 * scale
            let rowGap = metrics.nodeSpacing * scale
            let contentHeight = rowHeights.reduce(0, +) + Double(max(0, rows.count - 1)) * rowGap
            let centerY = baselineY - metrics.mathAxisHeight * scale
            var rowTop = centerY - contentHeight / 2
            var leftX = x
            layoutDelimiter(left, path: path, boundaries: [before, after], x: leftX, centerY: centerY)
            leftX += left.box.width + metrics.nodeSpacing * scale
            for rowIndex in rows.indices {
                let row = rows[rowIndex]
                let rowAscent = max(metrics.ascent * scale, row.map { $0.box.ascent }.max() ?? 0)
                let rowBaseline = rowTop + rowAscent
                var cellX = leftX
                for column in 0..<columns {
                    let branch = FormulaTemplateBranch.matrixCell(row: rowIndex, column: column)
                    let sequence = row[column]
                    _ = try layoutSequence(sequence, path: path + [.templateBranch(branch)], x: cellX,
                                           baselineY: rowBaseline,
                                           emptyWidth: columnWidths[column])
                    if sequence.nodes.isEmpty {
                        diagnostics.append(.emptyRequiredBranch(path: path + [.templateBranch(branch)]))
                    }
                    cellX += columnWidths[column] + columnGap
                }
                rowTop += rowHeights[rowIndex] + rowGap
            }
            let rightX = leftX + columnWidths.reduce(0, +) + Double(max(0, columns - 1)) * columnGap + metrics.nodeSpacing * scale
            layoutDelimiter(right, path: path, boundaries: [before, after], x: rightX, centerY: centerY)
        }
    }

    private mutating func layoutNamedBranch(
        name: ResolvedShapedRun,
        nameKind: LayoutFragmentKind,
        leftDelimiter: ResolvedShapedRun,
        content: MeasuredSequence,
        rightDelimiter: ResolvedShapedRun,
        branchComponent: FormulaPathComponent,
        path: [FormulaPathComponent],
        before: FormulaPosition,
        after: FormulaPosition,
        x: Double,
        baselineY: Double,
        scale: Double
    ) throws {
        let contentBox = content.box
        let emptyWidth = max(contentBox.width, metrics.emptyBranchAdvance * scale)
        let wrapperBox = LayoutBox(
            width: (name.advance + leftDelimiter.advance + rightDelimiter.advance) * scale + emptyWidth,
            ascent: max(contentBox.ascent, max(name.typographicAscent,
                max(leftDelimiter.typographicAscent, rightDelimiter.typographicAscent)) * scale),
            descent: max(contentBox.descent, max(name.typographicDescent,
                max(leftDelimiter.typographicDescent, rightDelimiter.typographicDescent)) * scale)
        )
        addNodeRegion(path: path, x: x, y: baselineY - wrapperBox.ascent, box: wrapperBox)
        var cursor = x
        addShapedFragment(name, kind: nameKind, path: path, boundaries: [before, after],
                          x: cursor, baselineY: baselineY, scale: scale)
        cursor += name.advance * scale
        addShapedFragment(leftDelimiter, kind: .groupDelimiter, path: path, boundaries: [before, after],
                          x: cursor, baselineY: baselineY, scale: scale)
        cursor += leftDelimiter.advance * scale
        let branchPath = path + [branchComponent]
        _ = try layoutSequence(content, path: branchPath, x: cursor, baselineY: baselineY,
                               emptyWidth: emptyWidth)
        if content.nodes.isEmpty {
            diagnostics.append(.emptyRequiredBranch(path: branchPath))
        }
        cursor += emptyWidth
        addShapedFragment(rightDelimiter, kind: .groupDelimiter, path: path, boundaries: [before, after],
                          x: cursor, baselineY: baselineY, scale: scale)
    }

    private mutating func layoutDelimiter(
        _ delimiter: MeasuredDelimiter,
        path: [FormulaPathComponent],
        boundaries: [FormulaPosition],
        x: Double,
        centerY: Double
    ) {
        if let stretch = delimiter.stretch {
            for piece in stretch.pieces {
                addShapedFragment(
                    piece.shapedRun,
                    kind: .groupDelimiter,
                    path: path,
                    boundaries: boundaries,
                    x: x + piece.origin.x * delimiter.scale,
                    baselineY: centerY + piece.origin.y * delimiter.scale,
                    scale: delimiter.scale
                )
            }
        } else {
            let baseline = centerY + (delimiter.glyph.typographicAscent - delimiter.glyph.typographicDescent)
                * delimiter.scale / 2
            addShapedFragment(delimiter.glyph, kind: .groupDelimiter, path: path,
                              boundaries: boundaries, x: x, baselineY: baseline,
                              scale: delimiter.scale)
        }
    }

    private mutating func layoutComparison(
        lhs: MeasuredSequence,
        relation: ResolvedShapedRun,
        rhs: MeasuredSequence,
        path: [FormulaPathComponent],
        before: FormulaPosition,
        after: FormulaPosition,
        x: Double,
        baselineY: Double,
        scale: Double,
        nodeTop: Double,
        box: LayoutBox
    ) throws {
        addNodeRegion(path: path, x: x, y: nodeTop, box: box)
        let lhsPath = path + [.conditionLeft]
        let rhsPath = path + [.conditionRight]
        let lhsWidth = max(lhs.box.width, metrics.emptyBranchAdvance * scale)
        let rhsWidth = max(rhs.box.width, metrics.emptyBranchAdvance * scale)
        let gap = 5.0 * (metrics.ascent + metrics.descent) / 18.0 * scale
        _ = try layoutSequence(lhs, path: lhsPath, x: x, baselineY: baselineY,
                               emptyWidth: lhsWidth)
        if lhs.nodes.isEmpty { diagnostics.append(.emptyRequiredBranch(path: lhsPath)) }

        let lhsEnd = try formula.position(at: FormulaAddress(
            path: lhsPath, location: .sequenceGap(lhs.nodes.count)
        ))
        let rhsStart = try formula.position(at: FormulaAddress(path: rhsPath, location: .sequenceGap(0)))
        let relationX = x + lhsWidth + gap
        addShapedFragment(relation, kind: .comparisonOperator, path: path,
                          boundaries: [lhsEnd, rhsStart], x: relationX, baselineY: baselineY, scale: scale)

        let rhsX = relationX + relation.advance * scale + gap
        _ = try layoutSequence(rhs, path: rhsPath, x: rhsX, baselineY: baselineY,
                               emptyWidth: rhsWidth)
        if rhs.nodes.isEmpty { diagnostics.append(.emptyRequiredBranch(path: rhsPath)) }
        _ = before
        _ = after
    }

    private mutating func layoutAllOf(
        children: [MeasuredNode],
        separators: [ResolvedShapedRun],
        emptyPlaceholder: ResolvedShapedRun?,
        path: [FormulaPathComponent],
        before: FormulaPosition,
        after: FormulaPosition,
        x: Double,
        baselineY: Double,
        scale: Double,
        nodeTop: Double,
        box: LayoutBox
    ) throws {
        addNodeRegion(path: path, x: x, y: nodeTop, box: box)
        let branchPath = path + [.conditionItems]
        if children.isEmpty {
            guard let placeholder = emptyPlaceholder else { throw LayoutPlanError.invalidGeometry }
            let emptySequence = MeasuredSequence(nodes: [], atomClasses: [], gaps: [], scale: scale, box: LayoutBox(
                width: 0, ascent: box.ascent, descent: box.descent
            ))
            _ = try layoutSequence(emptySequence, path: branchPath, x: x, baselineY: baselineY,
                                   emptyWidth: box.width)
            let placeholderPosition = try formula.position(at: FormulaAddress(
                path: branchPath, location: .sequenceGap(0)
            ))
            let placeholderX = x + (box.width - placeholder.advance * scale) / 2
            addShapedFragment(placeholder, kind: .emptyBranchPlaceholder, path: branchPath,
                              boundaries: [placeholderPosition], x: placeholderX,
                              baselineY: baselineY, scale: scale)
            diagnostics.append(.emptyAllOfPlaceholder(path: path))
            _ = before
            _ = after
            return
        }

        let branchWidth = box.width
        regions.append(LayoutStructureRegion(
            path: branchPath, kind: .branch,
            bounds: LayoutRect(x: x, y: baselineY - box.ascent, width: branchWidth, height: box.height),
            depth: branchPath.count
        ))
        var cursor = x
        let first = try formula.position(at: FormulaAddress(path: branchPath, location: .sequenceGap(0)))
        try addStop(path: branchPath, location: .sequenceGap(0), x: cursor, baselineY: baselineY, scale: scale)
        _ = first
        for index in children.indices {
            let beforeChild = try formula.position(at: FormulaAddress(
                path: branchPath, location: .sequenceGap(index)
            ))
            let afterChild = try formula.position(at: FormulaAddress(
                path: branchPath, location: .sequenceGap(index + 1)
            ))
            let childPath = branchPath + [.item(index)]
            try layoutNode(children[index], path: childPath, before: beforeChild, after: afterChild,
                           x: cursor, baselineY: baselineY, scale: scale)
            cursor += children[index].box.width
            try addStop(path: branchPath, location: .sequenceGap(index + 1),
                        x: cursor, baselineY: baselineY, scale: scale)

            if index < separators.count {
                cursor += metrics.nodeSpacing * scale
                let separator = separators[index]
                let anchor = afterChild
                addShapedFragment(separator, kind: .conditionSeparator, path: branchPath,
                                  boundaries: [anchor], x: cursor, baselineY: baselineY, scale: scale)
                cursor += separator.advance * scale + metrics.nodeSpacing * scale
            }
        }
    }

    private mutating func layoutWrappedTopLevel(
        _ sequence: MeasuredSequence,
        availableWidth: Double
    ) throws -> (bounds: LayoutRect, firstBaseline: Double) {
        let count = sequence.nodes.count
        var lines: [Range<Int>] = []
        var lineStart = 0
        var lineWidth = 0.0
        var lastBreakAfterOperator: Int?

        for index in 0..<count {
            let nodeWidth = sequence.nodes[index].box.width
            let gap = index > lineStart ? sequence.gaps[index - 1] : 0
            if index > lineStart, lineWidth + gap + nodeWidth > availableWidth {
                let breakIndex = lastBreakAfterOperator ?? index
                lines.append(lineStart..<breakIndex)
                lineStart = breakIndex
                lastBreakAfterOperator = nil
                lineWidth = 0
                for replay in lineStart...index {
                    let replayGap = replay > lineStart ? sequence.gaps[replay - 1] : 0
                    lineWidth += replayGap + sequence.nodes[replay].box.width
                    let cls = sequence.atomClasses[replay]
                    if replay + 1 < count, cls == .relation || cls == .binaryOperator {
                        lastBreakAfterOperator = replay + 1
                    }
                }
            } else {
                lineWidth += gap + nodeWidth
                let cls = sequence.atomClasses[index]
                if index + 1 < count, cls == .relation || cls == .binaryOperator {
                    lastBreakAfterOperator = index + 1
                }
            }
        }
        if lineStart < count {
            lines.append(lineStart..<count)
        }

        let scale = sequence.scale
        let lineSpacing = metrics.nodeSpacing * 2 * scale
        var yCursor = 0.0
        var maxLineWidth = 0.0
        var firstBaseline = metrics.ascent * scale
        let previousVisualLine = currentVisualLine
        defer { currentVisualLine = previousVisualLine }

        for (lineIndex, range) in lines.enumerated() {
            currentVisualLine = lineIndex
            let lineNodes = range.map { sequence.nodes[$0] }
            let lineAscent = max(metrics.ascent * scale, lineNodes.map(\.box.ascent).max() ?? 0)
            let lineDescent = max(metrics.descent * scale, lineNodes.map(\.box.descent).max() ?? 0)
            let baselineY = yCursor + lineAscent
            if lineIndex == 0 { firstBaseline = baselineY }

            var cursor = 0.0
            for index in range {
                if index == range.lowerBound {
                    try addStop(path: [], location: .sequenceGap(index), x: cursor, baselineY: baselineY, scale: scale)
                } else {
                    cursor += sequence.gaps[index - 1]
                }
                let nodePath: [FormulaPathComponent] = [.item(index)]
                let before = try formula.position(at: FormulaAddress(path: [], location: .sequenceGap(index)))
                let after = try formula.position(at: FormulaAddress(path: [], location: .sequenceGap(index + 1)))
                let node = sequence.nodes[index]
                try layoutNode(node, path: nodePath, before: before, after: after, x: cursor, baselineY: baselineY, scale: scale)
                cursor += node.box.width
                try addStop(path: [], location: .sequenceGap(index + 1), x: cursor, baselineY: baselineY, scale: scale)
            }
            maxLineWidth = max(maxLineWidth, cursor)
            yCursor += lineAscent + lineDescent
            if lineIndex + 1 < lines.count { yCursor += lineSpacing }
        }
        return (LayoutRect(x: 0, y: 0, width: maxLineWidth, height: yCursor), firstBaseline)
    }

    mutating func addStop(path: [FormulaPathComponent], location: FormulaPositionLocation, x: Double, baselineY: Double, scale: Double) throws {
        let position = try formula.position(at: FormulaAddress(path: path, location: location))
        rawStops[position] = LayoutCaretStop(position: position,
            caretBounds: LayoutRect(x: x, y: baselineY - metrics.ascent * scale, width: 0,
                                    height: (metrics.ascent + metrics.descent) * scale), visualLine: currentVisualLine)
    }

    mutating func addShapedFragment(_ run: ResolvedShapedRun, kind: LayoutFragmentKind, path: [FormulaPathComponent],
                                    boundaries: [FormulaPosition], x: Double, baselineY: Double, scale: Double) {
        guard let start = boundaries.first, let end = boundaries.last else {
            preconditionFailure("A shaped fragment must have Formula boundaries")
        }
        fragments.append(LayoutFragment(kind: kind,
            bounds: LayoutRect(x: x, y: baselineY - run.typographicAscent * scale, width: run.advance * scale,
                               height: (run.typographicAscent + run.typographicDescent) * scale),
            sourcePath: path, sourceStart: start, sourceEnd: end, shapedRun: run,
            glyphOrigin: LayoutPoint(x: x, y: baselineY), scale: scale, sourceBoundaries: boundaries, radicalAssembly: nil))
    }

    mutating func addStroke(_ kind: LayoutFragmentKind, bounds: LayoutRect, path: [FormulaPathComponent], start: FormulaPosition, end: FormulaPosition) {
        fragments.append(LayoutFragment(kind: kind, bounds: bounds, sourcePath: path, sourceStart: start, sourceEnd: end,
            shapedRun: nil, glyphOrigin: LayoutPoint(x: bounds.minX, y: bounds.minY), scale: 1,
            sourceBoundaries: [start, end], radicalAssembly: nil))
    }

    mutating func addNodeRegion(path: [FormulaPathComponent], x: Double, y: Double, box: LayoutBox) {
        regions.append(LayoutStructureRegion(path: path, kind: .node, bounds: LayoutRect(x: x, y: y, width: box.width, height: box.height), depth: path.count))
    }
}

private func isValidShapedRun(_ run: ResolvedShapedRun) -> Bool {
    let scalarCount = run.text.unicodeScalars.count
    guard [run.advance, run.typographicAscent, run.typographicDescent].allSatisfy({ $0.isFinite && $0 >= 0 }),
          run.inkBounds.isFiniteAndNonnegative,
          run.scalarBoundaryOffsets.count == scalarCount + 1,
          run.scalarBoundaryOffsets.allSatisfy(\.isFinite) else { return false }
    return run.fontRuns.allSatisfy { fontRun in
        let range = fontRun.sourceScalars
        guard range.lowerBound >= 0, range.upperBound >= range.lowerBound, range.upperBound <= scalarCount else { return false }
        return fontRun.glyphs.allSatisfy { glyph in
            let source = glyph.sourceScalars
            return source.lowerBound >= 0 && source.upperBound >= source.lowerBound && source.upperBound <= scalarCount
                && glyph.position.x.isFinite && glyph.position.y.isFinite
                && glyph.advance.width.isFinite && glyph.advance.width >= 0
                && glyph.advance.height.isFinite && glyph.advance.height >= 0
        }
    }
}

private func isValidRadicalAssembly(_ assembly: ResolvedRadicalAssembly) -> Bool {
    guard assembly.requestedMinimumHeight.isFinite && assembly.requestedMinimumHeight >= 0,
          [assembly.width, assembly.ascent, assembly.descent].allSatisfy({ $0.isFinite && $0 >= 0 }),
          assembly.vinculumBounds.isFiniteAndNonnegative,
          !assembly.pieces.isEmpty else { return false }
    if let maximum = assembly.maximumSingleGlyphHeight, !maximum.isFinite || maximum < 0 { return false }
    return assembly.pieces.allSatisfy {
        $0.origin.x.isFinite && $0.origin.y.isFinite && isValidShapedRun($0.shapedRun)
    }
}

private extension Array where Element == FormulaPathComponent {
    func hasPrefix(_ prefix: [FormulaPathComponent]) -> Bool {
        count >= prefix.count && zip(prefix, self).allSatisfy { $0 == $1 }
    }
}
