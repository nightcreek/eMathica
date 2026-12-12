#if FORMULA_PERFORMANCE_PROBE
import Formula
@testable import FormulaUI
import Dispatch
import Testing

@Suite("FormulaUI layout performance probe", .serialized)
struct LayoutPerformanceProbeTests {
    private let metrics = FixedLayoutMetrics()
    private let request = LayoutRequest(availableWidth: 10_000_000)

    @Test func characterizeWideAndNestedFormulas() throws {
        print("PERF,kind,size,nodes,stops,fragments,regions,maxDepth,construct_ms,plan_ms,measure_ms,place_ms,stops_ms,finalize_ms,place_measure_node_visits,total_measure_node_visits")
        let maximumFlatWidth = FormulaResourceBudget.firstStage.maximumSequenceChildCount
        for size in [100, maximumFlatWidth] {
            let nodes = wideNodes(size)
            try measureFixture(kind: "wide", label: size, nodes: nodes, repeats: size >= 5_000 ? 3 : 7)
        }
        for size in [500, 1_000, 5_000, 10_000] {
            try reportRejectedWideFixture(size)
            try measureFixture(
                kind: "wide-grouped", label: size, nodes: wideGroupedNodes(size),
                repeats: size >= 5_000 ? 3 : 7
            )
        }

        let nearMaximumDepth = FormulaResourceBudget.firstStage.maximumStructuralDepth - 1
        for depth in [10, 25, nearMaximumDepth] {
            let nodes = deepNodes(depth)
            try measureFixture(kind: "deep", label: depth, nodes: nodes, repeats: 7)
        }
        for depth in [50, 100] {
            do {
                _ = try Formula(content: deepNodes(depth))
                Issue.record("Formula unexpectedly accepted depth \(depth), above its first-stage budget")
            } catch FormulaError.resourceLimitExceeded(limit: .structuralDepth, maximum: _, observedAtLeast: _) {
                print("SKIP,deep,\(depth),reason=FormulaResourceBudget.firstStage.maximumStructuralDepth:\(FormulaResourceBudget.firstStage.maximumStructuralDepth)")
            }
        }

        for repeats in [10, 50, 100] {
            let nodes = realisticNodes(repeats)
            try measureFixture(kind: "mixed", label: repeats, nodes: nodes, repeats: repeats >= 100 ? 3 : 5)
        }
    }

    @Test func compareStopEnumerationMeasurementAndFallbackVariants() throws {
        print("COMPARE,operation,fixture,size,A_ms,B_ms,B_build_ms,B_placeLookup_ms,nodes,stops,fragments,regions")
        print("FALLBACK,fixture,size,nodes,stops,plan_median_us,plan_p95_us,test_index_build_ms,test_index_median_us")
        for size in [100, FormulaResourceBudget.firstStage.maximumSequenceChildCount, 500, 1_000, 5_000, 10_000] {
            let kind = size <= FormulaResourceBudget.firstStage.maximumSequenceChildCount ? "wide" : "wide-grouped"
            let nodes = size <= FormulaResourceBudget.firstStage.maximumSequenceChildCount
                ? wideNodes(size) : wideGroupedNodes(size)
            let formula = try Formula(content: nodes)
            let measured = try FormulaLayoutEngine.makePlanForPerformanceProbe(for: formula, metrics: metrics, request: request)
            let plan = measured.plan

            let onePass = try timeSamples(count: size >= 5_000 ? 3 : 7) {
                let positions = formula.logicalPositions()
                guard positions == plan.caretStops.map(\.position) else {
                    throw ProbeFailure.mismatchedStopOrder
                }
            }
            print("COMPARE,stop-enumeration,\(kind),\(size),\(ms(measured.breakdown.stopEnumerationSeconds)),\(ms(median(onePass))),,,\(size),\(plan.caretStops.count),\(plan.fragments.count),\(plan.structureRegions.count)")

            let memoized = timeMemoizedMeasurement(formula: formula)
            guard abs(memoized.width - plan.bounds.size.width) < 0.0001,
                  abs(memoized.ascent - plan.baseline) < 0.0001,
                  abs(memoized.descent - (plan.bounds.size.height - plan.baseline)) < 0.0001 else {
                throw ProbeFailure.mismatchedMeasuredBox
            }
            let cachedPlacement = memoized.buildSeconds + memoized.placeLookupSeconds
            print("COMPARE,measure-cache,\(kind),\(size),\(ms(measured.breakdown.placeSeconds)),\(ms(cachedPlacement)),\(ms(memoized.buildSeconds)),\(ms(memoized.placeLookupSeconds)),\(size),\(plan.caretStops.count),\(plan.fragments.count),\(plan.structureRegions.count)")

            let index = VisualLineStopIndex(plan.caretStops)
            let point = LayoutPoint(x: -100, y: plan.baseline)
            let sink = ProbePositionSink()
            let currentFallback = try timeSamples(count: 101) {
                sink.store(try plan.hitTest(point, formula: formula, metrics: metrics, request: request))
            }
            let indexedFallback = timeSamples(count: 101) {
                sink.store(index.hitTest(point))
            }
            guard sink.position != nil else { throw ProbeFailure.missingStructureRegion }
            print("FALLBACK,\(kind),\(size),\(plan.caretStops.count),\(us(median(currentFallback))),\(us(percentile95(currentFallback))),\(ms(index.buildSeconds)),\(us(median(indexedFallback)))")
        }
        for size in [500, 1_000, 5_000, 10_000] {
            try reportRejectedWideFixture(size)
        }

        try compareMemoizedFixture(
            kind: "deep\(FormulaResourceBudget.firstStage.maximumStructuralDepth - 1)",
            nodes: deepNodes(FormulaResourceBudget.firstStage.maximumStructuralDepth - 1),
            repeats: 5
        )
        try compareMemoizedFixture(kind: "mixed100", nodes: realisticNodes(100), repeats: 3)

        let mixedFormula = try Formula(content: realisticNodes(30))
        let mixedPlan = try FormulaLayoutEngine.makePlan(for: mixedFormula, metrics: metrics, request: request)
        guard let region = mixedPlan.structureRegions.first(where: { $0.kind == .node }) else {
            throw ProbeFailure.missingStructureRegion
        }
        let regionPoint = LayoutPoint(x: region.bounds.midX, y: region.bounds.midY)
        let sink = ProbePositionSink()
        let regionTimes = try timeSamples(count: 21) {
            sink.store(try mixedPlan.hitTest(regionPoint, formula: mixedFormula, metrics: metrics, request: request))
        }
        let fallbackTimes = try timeSamples(count: 21) {
            sink.store(try mixedPlan.hitTest(LayoutPoint(x: -100, y: mixedPlan.baseline), formula: mixedFormula, metrics: metrics, request: request))
        }
        guard sink.position != nil else { throw ProbeFailure.missingStructureRegion }
        print("BASELINE,hit-region,mixed30,median_us=\(us(median(regionTimes))),p95_us=\(us(percentile95(regionTimes)))")
        print("BASELINE,hit-fallback,mixed30,median_us=\(us(median(fallbackTimes))),p95_us=\(us(percentile95(fallbackTimes)))")
        try measureSelectionAndVertical()
    }

    private func measureFixture(kind: String, label: Int, nodes: [FormulaNode], repeats: Int) throws {
        let (nodeCount, maxDepth) = shape(of: nodes)
        var construction: [Double] = []
        var planTimes: [Double] = []
        var measureTimes: [Double] = []
        var placeTimes: [Double] = []
        var stopTimes: [Double] = []
        var finalizationTimes: [Double] = []
        var placeMeasureNodeCalls: [Double] = []
        var totalMeasureNodeCalls: [Double] = []
        var latest: LayoutPlan?
        for _ in 0..<repeats {
            let start = DispatchTime.now().uptimeNanoseconds
            let formula = try Formula(content: nodes)
            construction.append(seconds(since: start))
            let result = try FormulaLayoutEngine.makePlanForPerformanceProbe(for: formula, metrics: metrics, request: request)
            latest = result.plan
            planTimes.append(result.breakdown.totalSeconds)
            measureTimes.append(result.breakdown.initialMeasureSeconds)
            placeTimes.append(result.breakdown.placeSeconds)
            stopTimes.append(result.breakdown.stopEnumerationSeconds)
            finalizationTimes.append(result.breakdown.finalizationSeconds)
            placeMeasureNodeCalls.append(Double(result.breakdown.measureNodeCallsAfterInitialMeasure))
            totalMeasureNodeCalls.append(Double(result.breakdown.totalMeasureNodeCalls))
        }
        guard let plan = latest else { throw ProbeFailure.noSamples }
        let fields: [String] = [
            "PERF", kind, String(label), String(nodeCount), String(plan.caretStops.count),
            String(plan.fragments.count), String(plan.structureRegions.count), String(maxDepth),
            ms(median(construction)), ms(median(planTimes)), ms(median(measureTimes)),
            ms(median(placeTimes)), ms(median(stopTimes)), ms(median(finalizationTimes)),
            String(Int(median(placeMeasureNodeCalls))), String(Int(median(totalMeasureNodeCalls))),
        ]
        print(fields.joined(separator: ","))
    }

    private func measureSelectionAndVertical() throws {
        let nodes = realisticNodes(50)
        let formula = try Formula(content: nodes)
        let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(nodes.count)))
        let selection = FormulaSelection(anchor: start, focus: end)
        let selectionTimes = try timeSamples(count: 21) {
            _ = try plan.selectionGeometry(for: selection, formula: formula, metrics: metrics, request: request)
        }
        print("BASELINE,selection,mixed50,median_ms=\(ms(median(selectionTimes))),p95_ms=\(ms(percentile95(selectionTimes)))")

        let fraction = try Formula(content: [.fraction(
            numerator: [.number("1234567890"), .operation("+"), .symbol("x")],
            denominator: [.squareRoot(radicand: [.number("24680"), .symbol("y")])]
        )])
        let fractionPlan = try FormulaLayoutEngine.makePlan(for: fraction, metrics: metrics, request: request)
        let source = try fraction.position(at: FormulaAddress(path: [.item(0), .numerator, .item(0)], location: .leafOffset(5)))
        let verticalTimes = try timeSamples(count: 51) {
            _ = try fractionPlan.verticalCandidate(from: source, direction: .down, preferredX: nil, formula: fraction, metrics: metrics, request: request)
        }
        print("BASELINE,vertical-candidate,fraction,median_ms=\(ms(median(verticalTimes))),p95_ms=\(ms(percentile95(verticalTimes)))")
    }

    private func compareMemoizedFixture(kind: String, nodes: [FormulaNode], repeats: Int) throws {
        let formula = try Formula(content: nodes)
        var recursivePlaceTimes: [Double] = []
        var cachedTimes: [Double] = []
        var cacheBuildTimes: [Double] = []
        var cacheLookupTimes: [Double] = []
        var latestPlan: LayoutPlan?
        for _ in 0..<repeats {
            let recursive = try FormulaLayoutEngine.makePlanForPerformanceProbe(for: formula, metrics: metrics, request: request)
            recursivePlaceTimes.append(recursive.breakdown.placeSeconds)
            latestPlan = recursive.plan
            let cached = timeMemoizedMeasurement(formula: formula)
            guard abs(cached.width - recursive.plan.bounds.size.width) < 0.0001,
                  abs(cached.ascent - recursive.plan.baseline) < 0.0001,
                  abs(cached.descent - (recursive.plan.bounds.size.height - recursive.plan.baseline)) < 0.0001 else {
                throw ProbeFailure.mismatchedMeasuredBox
            }
            cachedTimes.append(cached.buildSeconds + cached.placeLookupSeconds)
            cacheBuildTimes.append(cached.buildSeconds)
            cacheLookupTimes.append(cached.placeLookupSeconds)
        }
        guard let plan = latestPlan else { throw ProbeFailure.noSamples }
        print("COMPARE,measure-cache-\(kind),\(nodes.count),\(ms(median(recursivePlaceTimes))),\(ms(median(cachedTimes))),\(ms(median(cacheBuildTimes))),\(ms(median(cacheLookupTimes))),\(shape(of: nodes).nodes),\(plan.caretStops.count),\(plan.fragments.count),\(plan.structureRegions.count)")
    }

    private func wideNodes(_ count: Int) -> [FormulaNode] {
        (0..<count).map { index in
            switch index % 5 {
            case 0: .symbol("x")
            case 1: .operation("+")
            case 2: .number("1234")
            case 3: .symbol("y")
            default: .number("56")
            }
        }
    }

    private func wideGroupedNodes(_ count: Int) -> [FormulaNode] {
        let leaves = wideNodes(count)
        let chunkSize = FormulaResourceBudget.firstStage.maximumSequenceChildCount - 6
        return stride(from: 0, to: leaves.count, by: chunkSize).map { start in
            let end = min(leaves.count, start + chunkSize)
            return .group(delimiter: .parentheses, content: Array(leaves[start..<end]))
        }
    }

    private func deepNodes(_ depth: Int) -> [FormulaNode] {
        var node: FormulaNode = .symbol("x")
        for index in 0..<depth {
            switch index % 4 {
            case 0: node = .squareRoot(radicand: [node])
            case 1: node = .fraction(numerator: [node], denominator: [.number("2")])
            case 2: node = .group(delimiter: .parentheses, content: [node])
            default: node = .superscript(base: [node], script: [.symbol("n")])
            }
        }
        return [node]
    }

    private func reportRejectedWideFixture(_ size: Int) throws {
        do {
            _ = try Formula(content: wideNodes(size))
            Issue.record("Formula unexpectedly accepted flat width \(size), above its first-stage sequence-child limit")
        } catch FormulaError.resourceLimitExceeded(limit: .sequenceChildCount, maximum: _, observedAtLeast: _) {
            print("SKIP,wide,\(size),reason=FormulaResourceBudget.firstStage.maximumSequenceChildCount:\(FormulaResourceBudget.firstStage.maximumSequenceChildCount)")
        }
    }

    private func realisticNodes(_ count: Int) -> [FormulaNode] {
        (0..<count).map { index in
            .fraction(
                numerator: [
                    .group(delimiter: .parentheses, content: [.number(String(index + 10)), .operation("+")]),
                    .superscript(base: [.symbol("x")], script: [.number("2")]),
                ],
                denominator: [
                    .squareRoot(radicand: [.slot(role: .radicand, content: []), .number("123")]),
                    .operation("-") ,
                    .subscripted(base: [.symbol("a")], script: [.number("1")]),
                ]
            )
        }
    }

    private func shape(of nodes: [FormulaNode]) -> (nodes: Int, depth: Int) {
        func visit(_ sequence: [FormulaNode], depth: Int) -> (Int, Int) {
            var count = 0
            var maximum = depth
            for node in sequence {
                count += 1
                let children: [[FormulaNode]]
                switch node {
                case .fraction(let numerator, let denominator): children = [numerator, denominator]
                case .squareRoot(let radicand): children = [radicand]
                case .group(_, let content): children = [content]
                case .superscript(let base, let script), .subscripted(let base, let script): children = [base, script]
                case .scripts(let base, let subScript, let supScript):
                    children = [base] + [subScript, supScript].compactMap { $0 }
                case .slot(_, let content): children = [content]
                case .sine(let argument), .cosine(let argument): children = [argument]
                case .condition(let condition):
                    switch condition {
                    case .comparison(_, let lhs, let rhs): children = [lhs, rhs]
                    case .allOf(let conditions): children = [conditions]
                    case .isDefined(let expression): children = [expression]
                    }
                case .symbol, .operation, .number, .pi, .incomplete: children = []
                }
                for child in children {
                    let result = visit(child, depth: depth + 1)
                    count += result.0
                    maximum = max(maximum, result.1)
                }
            }
            return (count, maximum)
        }
        return visit(nodes, depth: 0)
    }

    private func timeMemoizedMeasurement(formula: Formula) -> (buildSeconds: Double, placeLookupSeconds: Double, width: Double, ascent: Double, descent: Double) {
        let started = DispatchTime.now().uptimeNanoseconds
        var tree = MemoizedMeasureTree(metrics: metrics)
        let measured = tree.build(formula.content)
        let buildSeconds = seconds(since: started)
        let placementStarted = DispatchTime.now().uptimeNanoseconds
        tree.simulatePlacementLookups(formula.content, path: [], scale: 1)
        return (buildSeconds, seconds(since: placementStarted), measured.width, measured.ascent, measured.descent)
    }

    private func timeSamples(count: Int, _ operation: () throws -> Void) rethrows -> [Double] {
        var values: [Double] = []
        values.reserveCapacity(count)
        for _ in 0..<count {
            let start = DispatchTime.now().uptimeNanoseconds
            try operation()
            values.append(seconds(since: start))
        }
        return values
    }

    private func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return .nan }
        return sorted[sorted.count / 2]
    }

    private func percentile95(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return .nan }
        return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))]
    }

    private func seconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
    }

    private func ms(_ seconds: Double) -> String { String(format: "%.3f", seconds * 1_000) }
    private func us(_ seconds: Double) -> String { String(format: "%.3f", seconds * 1_000_000) }
}

private enum ProbeFailure: Error {
    case mismatchedStopOrder
    case mismatchedMeasuredBox
    case missingStructureRegion
    case noSamples
}

private final class ProbePositionSink {
    private(set) var position: FormulaPosition?

    @inline(never)
    func store(_ position: FormulaPosition?) {
        self.position = position
    }
}

private struct VisualLineStopIndex {
    private struct Entry {
        let stop: LayoutCaretStop
        let logicalRank: Int
    }
    private let lines: [Int: [Entry]]
    let buildSeconds: Double

    init(_ stops: [LayoutCaretStop]) {
        let start = DispatchTime.now().uptimeNanoseconds
        let entries = stops.enumerated().map { Entry(stop: $0.element, logicalRank: $0.offset) }
        lines = Dictionary(grouping: entries, by: { $0.stop.visualLine }).mapValues {
            $0.sorted { $0.stop.x == $1.stop.x ? $0.logicalRank < $1.logicalRank : $0.stop.x < $1.stop.x }
        }
        buildSeconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
    }

    func hitTest(_ point: LayoutPoint) -> FormulaPosition? {
        guard let line = lines.min(by: { lhs, rhs in
            abs((lhs.value.first?.stop.y ?? .infinity) - point.y) < abs((rhs.value.first?.stop.y ?? .infinity) - point.y)
        })?.value, !line.isEmpty else { return nil }
        if point.x <= line[0].stop.x { return line[0].stop.position }
        if point.x >= line[line.count - 1].stop.x { return line[line.count - 1].stop.position }
        var low = 0
        var high = line.count
        while low < high {
            let middle = (low + high) / 2
            if line[middle].stop.x < point.x { low = middle + 1 } else { high = middle }
        }
        guard low < line.count else { return line.last?.stop.position }
        let right = line[low]
        let left = line[max(0, low - 1)]
        let rightDistance = abs(right.stop.x - point.x)
        let leftDistance = abs(left.stop.x - point.x)
        if rightDistance != leftDistance {
            return rightDistance < leftDistance ? right.stop.position : left.stop.position
        }
        return right.logicalRank < left.logicalRank ? right.stop.position : left.stop.position
    }
}

private struct MemoizedMeasureTree {
    private struct Key: Hashable {
        let path: [FormulaPathComponent]
        let scaleBits: UInt64
        let isSequence: Bool
    }
    private struct Box {
        let width: Double
        let ascent: Double
        let descent: Double
        var height: Double { ascent + descent }
    }

    let metrics: FixedLayoutMetrics
    private var boxes: [Key: Box] = [:]

    mutating func build(_ nodes: [FormulaNode]) -> (width: Double, ascent: Double, descent: Double) {
        let box = measureSequence(nodes, path: [], scale: 1)
        return (box.width, box.ascent, box.descent)
    }

    private mutating func measureSequence(_ nodes: [FormulaNode], path: [FormulaPathComponent], scale: Double) -> Box {
        let key = Key(path: path, scaleBits: scale.bitPattern, isSequence: true)
        if let box = boxes[key] { return box }
        let children = nodes.enumerated().map { measureNode($0.element, path: path + [.item($0.offset)], scale: scale) }
        let result = Box(
            width: children.reduce(0) { $0 + $1.width } + Double(max(0, children.count - 1)) * metrics.nodeSpacing * scale,
            ascent: children.map(\.ascent).max() ?? metrics.ascent * scale,
            descent: children.map(\.descent).max() ?? metrics.descent * scale
        )
        boxes[key] = result
        return result
    }

    private mutating func measureNode(_ node: FormulaNode, path: [FormulaPathComponent], scale: Double) -> Box {
        let key = Key(path: path, scaleBits: scale.bitPattern, isSequence: false)
        if let box = boxes[key] { return box }
        let result: Box
        switch node {
        case .symbol(let text): result = glyph(text, scale: scale)
        case .operation(let text): result = glyph(text, scale: scale)
        case .number(let text): result = glyph(text, scale: scale)
        case .pi: result = glyph("π", scale: scale)
        case .incomplete: result = glyph("□", scale: scale)
        case .sine(let argument):
            result = namedBranchBox(name: "sin", argument: argument, branch: .sineArgument, path: path, scale: scale)
        case .cosine(let argument):
            result = namedBranchBox(name: "cos", argument: argument, branch: .cosineArgument, path: path, scale: scale)
        case .condition(let condition):
            switch condition {
            case .comparison(let relation, let lhsNodes, let rhsNodes):
                let lhs = measureSequence(lhsNodes, path: path + [.conditionLeft], scale: scale)
                let rhs = measureSequence(rhsNodes, path: path + [.conditionRight], scale: scale)
                let relationRun = metrics.shape(comparisonText(relation), role: .operation)
                result = Box(
                    width: max(lhs.width, metrics.emptyBranchAdvance * scale) + 2 * metrics.nodeSpacing * scale
                        + relationRun.advance * scale + max(rhs.width, metrics.emptyBranchAdvance * scale),
                    ascent: max(max(lhs.ascent, rhs.ascent), relationRun.typographicAscent * scale),
                    descent: max(max(lhs.descent, rhs.descent), relationRun.typographicDescent * scale)
                )
            case .allOf(let children):
                let boxes = children.enumerated().map {
                    measureNode($0.element, path: path + [.conditionItems, .item($0.offset)], scale: scale)
                }
                if children.isEmpty {
                    result = glyph("□", scale: scale)
                } else {
                    let separator = metrics.shape("∧", role: .operation)
                    let width = boxes.reduce(0) { $0 + $1.width }
                        + Double(max(0, boxes.count - 1)) * (separator.advance + 2 * metrics.nodeSpacing) * scale
                    result = Box(width: width, ascent: boxes.map(\.ascent).max() ?? metrics.ascent * scale,
                                 descent: boxes.map(\.descent).max() ?? metrics.descent * scale)
                }
            case .isDefined(let expression):
                let label = metrics.shape("isDefined", role: .operation)
                let left = metrics.shape("(", role: .delimiter)
                let right = metrics.shape(")", role: .delimiter)
                let child = measureSequence(expression, path: path + [.conditionExpression], scale: scale)
                result = Box(
                    width: (label.advance + left.advance + right.advance) * scale
                        + max(child.width, metrics.emptyBranchAdvance * scale),
                    ascent: max(child.ascent, max(label.typographicAscent, max(left.typographicAscent, right.typographicAscent)) * scale),
                    descent: max(child.descent, max(label.typographicDescent, max(left.typographicDescent, right.typographicDescent)) * scale)
                )
            }
        case .fraction(let numerator, let denominator):
            let n = measureSequence(numerator, path: path + [.numerator], scale: scale)
            let d = measureSequence(denominator, path: path + [.denominator], scale: scale)
            let halfRule = metrics.fractionRuleThickness * scale / 2
            result = Box(width: max(max(n.width, d.width), metrics.emptyBranchAdvance * scale) + 4 * scale,
                         ascent: max(0, metrics.mathAxisHeight * scale + halfRule + metrics.fractionNumeratorGap * scale + n.height),
                         descent: max(0, halfRule - metrics.mathAxisHeight * scale + metrics.fractionDenominatorGap * scale + d.height))
        case .squareRoot(let radicand):
            let child = measureSequence(radicand, path: path + [.radicand], scale: scale)
            let radical = metrics.shape("√", role: .radical)
            result = Box(width: radical.advance * scale + metrics.nodeSpacing * scale + max(child.width, metrics.emptyBranchAdvance * scale),
                         ascent: max(radical.typographicAscent * scale, child.ascent + (metrics.radicalVerticalGap + metrics.radicalRuleThickness + metrics.radicalExtraAscender) * scale),
                         descent: max(radical.typographicDescent * scale, child.descent))
        case .group(_, let content):
            let child = measureSequence(content, path: path + [.groupContent], scale: scale)
            let delimiter = (metrics.shape("(", role: .delimiter).advance + metrics.shape(")", role: .delimiter).advance) * scale
            result = Box(width: child.width + delimiter, ascent: child.ascent, descent: child.descent)
        case .superscript(let base, let script):
            result = scriptBox(base: base, script: script, path: path, scale: scale, superscript: true)
        case .subscripted(let base, let script):
            result = scriptBox(base: base, script: script, path: path, scale: scale, superscript: false)
        case .scripts(let base, let subScript, let supScript):
            let b = measureSequence(base, path: path + [.scriptBase], scale: scale)
            let subBox = subScript.map { measureSequence($0, path: path + [.subscriptContent], scale: scale * metrics.scriptScale) }
            let supBox = supScript.map { measureSequence($0, path: path + [.superscriptContent], scale: scale * metrics.scriptScale) }
            result = Box(
                width: b.width + max(subBox?.width ?? 0, supBox?.width ?? 0),
                ascent: max(b.ascent, (supBox.map { metrics.superscriptShiftUp * scale + $0.ascent } ?? 0)),
                descent: max(b.descent, (subBox.map { metrics.subscriptShiftDown * scale + $0.descent } ?? 0))
            )
        case .slot(_, let content):
            let child = measureSequence(content, path: path + [.slotContent], scale: scale)
            result = content.isEmpty
                ? Box(width: metrics.emptyBranchAdvance * scale, ascent: metrics.ascent * scale, descent: metrics.descent * scale)
                : Box(width: child.width + 2 * metrics.slotPadding * scale, ascent: child.ascent, descent: child.descent)
        }
        boxes[key] = result
        return result
    }

    private mutating func namedBranchBox(
        name text: String,
        argument: [FormulaNode],
        branch: FormulaPathComponent,
        path: [FormulaPathComponent],
        scale: Double
    ) -> Box {
        let name = metrics.shape(text, role: .operation)
        let left = metrics.shape("(", role: .delimiter)
        let right = metrics.shape(")", role: .delimiter)
        let child = measureSequence(argument, path: path + [branch], scale: scale)
        return Box(
            width: (name.advance + left.advance + right.advance) * scale
                + max(child.width, metrics.emptyBranchAdvance * scale),
            ascent: max(child.ascent, max(name.typographicAscent,
                max(left.typographicAscent, right.typographicAscent)) * scale),
            descent: max(child.descent, max(name.typographicDescent,
                max(left.typographicDescent, right.typographicDescent)) * scale)
        )
    }

    mutating func simulatePlacementLookups(_ nodes: [FormulaNode], path: [FormulaPathComponent], scale: Double) {
        _ = measureSequence(nodes, path: path, scale: scale)
        for (index, node) in nodes.enumerated() {
            let nodePath = path + [.item(index)]
            _ = measureNode(node, path: nodePath, scale: scale)
            simulateNodePlacementLookups(node, path: nodePath, scale: scale)
        }
    }

    private mutating func simulateNodePlacementLookups(_ node: FormulaNode, path: [FormulaPathComponent], scale: Double) {
        _ = measureNode(node, path: path, scale: scale)
        switch node {
        case .sine(let argument):
            simulatePlacementLookups(argument, path: path + [.sineArgument], scale: scale)
        case .cosine(let argument):
            simulatePlacementLookups(argument, path: path + [.cosineArgument], scale: scale)
        case .condition(let condition):
            switch condition {
            case .comparison(_, let lhs, let rhs):
                simulatePlacementLookups(lhs, path: path + [.conditionLeft], scale: scale)
                simulatePlacementLookups(rhs, path: path + [.conditionRight], scale: scale)
            case .allOf(let children):
                simulatePlacementLookups(children, path: path + [.conditionItems], scale: scale)
            case .isDefined(let expression):
                simulatePlacementLookups(expression, path: path + [.conditionExpression], scale: scale)
            }
        case .fraction(let numerator, let denominator):
            let nPath = path + [.numerator]
            let dPath = path + [.denominator]
            _ = measureSequence(numerator, path: nPath, scale: scale)
            _ = measureSequence(denominator, path: dPath, scale: scale)
            _ = measureSequence(numerator, path: nPath, scale: scale)
            _ = measureSequence(denominator, path: dPath, scale: scale)
            simulatePlacementLookups(numerator, path: nPath, scale: scale)
            simulatePlacementLookups(denominator, path: dPath, scale: scale)
        case .squareRoot(let radicand):
            let childPath = path + [.radicand]
            _ = measureSequence(radicand, path: childPath, scale: scale)
            _ = measureSequence(radicand, path: childPath, scale: scale)
            simulatePlacementLookups(radicand, path: childPath, scale: scale)
        case .group(_, let content):
            let childPath = path + [.groupContent]
            simulatePlacementLookups(content, path: childPath, scale: scale)
            _ = measureSequence(content, path: childPath, scale: scale)
        case .superscript(let base, let script):
            _ = measureSequence(base, path: path + [.scriptBase], scale: scale)
            _ = measureSequence(script, path: path + [.superscriptContent], scale: scale * metrics.scriptScale)
            simulatePlacementLookups(base, path: path + [.scriptBase], scale: scale)
            simulatePlacementLookups(script, path: path + [.superscriptContent], scale: scale * metrics.scriptScale)
        case .subscripted(let base, let script):
            _ = measureSequence(base, path: path + [.scriptBase], scale: scale)
            _ = measureSequence(script, path: path + [.subscriptContent], scale: scale * metrics.scriptScale)
            simulatePlacementLookups(base, path: path + [.scriptBase], scale: scale)
            simulatePlacementLookups(script, path: path + [.subscriptContent], scale: scale * metrics.scriptScale)
        case .scripts(let base, let subScript, let supScript):
            _ = measureSequence(base, path: path + [.scriptBase], scale: scale)
            simulatePlacementLookups(base, path: path + [.scriptBase], scale: scale)
            if let subScript {
                _ = measureSequence(subScript, path: path + [.subscriptContent], scale: scale * metrics.scriptScale)
                simulatePlacementLookups(subScript, path: path + [.subscriptContent], scale: scale * metrics.scriptScale)
            }
            if let supScript {
                _ = measureSequence(supScript, path: path + [.superscriptContent], scale: scale * metrics.scriptScale)
                simulatePlacementLookups(supScript, path: path + [.superscriptContent], scale: scale * metrics.scriptScale)
            }
        case .slot(_, let content):
            simulatePlacementLookups(content, path: path + [.slotContent], scale: scale)
        case .symbol, .operation, .number, .pi, .incomplete: break
        }
    }

    private func comparisonText(_ relation: FormulaComparisonOperator) -> String {
        switch relation {
        case .equal: "="
        case .notEqual: "≠"
        case .lessThan: "<"
        case .lessThanOrEqual: "≤"
        case .greaterThan: ">"
        case .greaterThanOrEqual: "≥"
        }
    }

    private mutating func scriptBox(base: [FormulaNode], script: [FormulaNode], path: [FormulaPathComponent], scale: Double, superscript: Bool) -> Box {
        let baseBox = measureSequence(base, path: path + [.scriptBase], scale: scale)
        let scriptBox = measureSequence(script, path: path + [superscript ? .superscriptContent : .subscriptContent], scale: scale * metrics.scriptScale)
        let shift = (superscript ? metrics.superscriptShiftUp : metrics.subscriptShiftDown) * scale
        return superscript
            ? Box(width: baseBox.width + scriptBox.width, ascent: max(baseBox.ascent, shift + scriptBox.ascent), descent: baseBox.descent)
            : Box(width: baseBox.width + scriptBox.width, ascent: baseBox.ascent, descent: max(baseBox.descent, shift + scriptBox.descent))
    }

    private func glyph(_ text: String, scale: Double) -> Box {
        let run = metrics.shape(text, role: .symbol)
        return Box(width: run.advance * scale, ascent: run.typographicAscent * scale, descent: run.typographicDescent * scale)
    }
}
#endif
