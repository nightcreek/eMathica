import Foundation

// Standalone geometry/navigation experiment. It consumes basis-bound typed
// Formula positions and hand-authored LayoutPlan fixtures; it is not UI code.

enum Branch: Hashable {
    case sequence(Int)
    case numerator, denominator, radicand, base, superscript, subscriptBranch
    case matrixRow(String), matrixCell(String)
    case casesRow(String), value, condition
    case slot(String)
}

struct FormulaPosition: Hashable, CustomStringConvertible {
    let basis: Int
    let path: [Branch]
    let offset: Int

    var description: String { "b\(basis):\(path):\(offset)" }
}

extension Array where Element: Equatable {
    func hasPrefix(_ prefix: [Element]) -> Bool {
        count >= prefix.count && self.prefix(prefix.count).elementsEqual(prefix)
    }
}

enum HorizontalDirection: Equatable { case left, right }
enum VerticalDirection: Hashable { case up, down }
enum NavigationError: Error, Equatable { case staleBasis, invalidPosition, boundary, noTarget }

struct VerticalRule {
    let sourcePath: [Branch]
    let direction: VerticalDirection
    let targetPath: [Branch]
}

struct FormulaNavigationIndex {
    let basis: Int
    let orderedPositions: [FormulaPosition]
    let verticalRules: [VerticalRule]
    private let ranks: [FormulaPosition: Int]

    init(basis: Int, orderedPositions: [FormulaPosition], verticalRules: [VerticalRule]) {
        self.basis = basis
        self.orderedPositions = orderedPositions
        self.verticalRules = verticalRules
        ranks = Dictionary(uniqueKeysWithValues: orderedPositions.enumerated().map { ($1, $0) })
    }

    func move(_ position: FormulaPosition, _ direction: HorizontalDirection) -> Result<FormulaPosition, NavigationError> {
        guard position.basis == basis else { return .failure(.staleBasis) }
        guard let rank = ranks[position] else { return .failure(.invalidPosition) }
        let next = direction == .right ? rank + 1 : rank - 1
        guard orderedPositions.indices.contains(next) else { return .failure(.boundary) }
        return .success(orderedPositions[next])
    }

    func structuralVerticalTargets(from position: FormulaPosition,
                                   direction: VerticalDirection) -> [FormulaPosition] {
        guard position.basis == basis else { return [] }
        guard let rule = verticalRules
            .filter({ $0.direction == direction && position.path.hasPrefix($0.sourcePath) })
            .max(by: { $0.sourcePath.count < $1.sourcePath.count }) else { return [] }
        return orderedPositions.filter { $0.path.hasPrefix(rule.targetPath) }
    }

    func structuralVertical(_ position: FormulaPosition,
                            direction: VerticalDirection) -> Result<FormulaPosition, NavigationError> {
        guard position.basis == basis else { return .failure(.staleBasis) }
        guard ranks[position] != nil else { return .failure(.invalidPosition) }
        let candidates = structuralVerticalTargets(from: position, direction: direction)
        guard !candidates.isEmpty else { return .failure(.noTarget) }
        return .success(candidates.min {
            let leftDistance = abs($0.offset - position.offset)
            let rightDistance = abs($1.offset - position.offset)
            if leftDistance != rightDistance { return leftDistance < rightDistance }
            return (ranks[$0] ?? .max) < (ranks[$1] ?? .max)
        }!)
    }
}

struct Point: Equatable {
    let x: Double
    let y: Double
}

struct Rect: Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    var area: Double { width * height }
    var midX: Double { x + width / 2 }
    var midY: Double { y + height / 2 }
    func contains(_ point: Point) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }
}

struct LayoutBasis: Equatable {
    let formulaBasis: Int
    let metricsRevision: Int
    let width: Double
    let direction: String
    let policy: String
}

// Scroll and container offset are composed with zoom here. Layout geometry
// remains in plan-local coordinates and does not get re-derived by callers.
struct ViewportTransform {
    let scale: Double
    let containerOffset: Point
    let scrollOffset: Point

    func toScreen(_ point: Point) -> Point {
        Point(
            x: point.x * scale + containerOffset.x - scrollOffset.x,
            y: point.y * scale + containerOffset.y - scrollOffset.y
        )
    }

    func toLocal(_ point: Point) -> Point? {
        guard scale.isFinite, scale > 0 else { return nil }
        return Point(
            x: (point.x - containerOffset.x + scrollOffset.x) / scale,
            y: (point.y - containerOffset.y + scrollOffset.y) / scale
        )
    }
}

struct CaretStop {
    let position: FormulaPosition
    let rect: Rect
    let lineID: Int
    var point: Point { Point(x: rect.midX, y: rect.midY) }
}

struct GlyphGeometry {
    let formulaBasis: Int
    let path: [Branch]
    let offsets: Range<Int>
    let text: String
    let rect: Rect
}

struct SelectionFragment {
    let formulaBasis: Int
    let start: FormulaPosition
    let end: FormulaPosition
    let rect: Rect
}

struct StructureRegion {
    let path: [Branch]
    let rect: Rect
}

struct SelectionRange {
    let anchor: FormulaPosition
    let focus: FormulaPosition
}

enum HitStrategy: Equatable { case nearestStop, structureRegionFirst }
enum HitError: Error, Equatable { case staleLayout, invalidTransform, noStops }
enum VerticalStrategy: Equatable { case structure, nearestGeometry, preferredX, structureAndPreferredX }

struct VerticalMove {
    let position: FormulaPosition
    let preferredX: Double?
}

// Preferred x is view-local transient state, scoped to a layout basis. It is
// intentionally absent from FormulaPosition and does not survive click/left/
// right/selection changes or a reflow with different metric constraints.
struct PreferredXMemory {
    private(set) var localX: Double?
    private var layoutBasis: LayoutBasis?

    mutating func target(currentX: Double, in basis: LayoutBasis) -> Double {
        if layoutBasis != basis {
            localX = nil
            layoutBasis = basis
        }
        return localX ?? currentX
    }

    mutating func record(_ move: VerticalMove, in basis: LayoutBasis) {
        layoutBasis = basis
        localX = move.preferredX
    }

    mutating func reset() {
        localX = nil
        layoutBasis = nil
    }
}

struct LayoutPlan {
    let basis: LayoutBasis
    let glyphs: [GlyphGeometry]
    let caretStops: [CaretStop]
    let selectionFragments: [SelectionFragment]
    let structureRegions: [StructureRegion]
    private let logicalRanks: [FormulaPosition: Int]
    private let stopsByPosition: [FormulaPosition: CaretStop]

    init(basis: LayoutBasis,
         glyphs: [GlyphGeometry],
         caretStops: [CaretStop],
         selectionFragments: [SelectionFragment],
         structureRegions: [StructureRegion]) {
        self.basis = basis
        self.glyphs = glyphs
        self.caretStops = caretStops
        self.selectionFragments = selectionFragments
        self.structureRegions = structureRegions
        logicalRanks = Dictionary(uniqueKeysWithValues: caretStops.enumerated().map { ($1.position, $0) })
        stopsByPosition = Dictionary(uniqueKeysWithValues: caretStops.map { ($0.position, $0) })
    }

    func isInternallyConsistent() -> Bool {
        let formulaBasis = basis.formulaBasis
        return caretStops.allSatisfy { $0.position.basis == formulaBasis }
            && glyphs.allSatisfy { $0.formulaBasis == formulaBasis }
            && selectionFragments.allSatisfy {
                $0.formulaBasis == formulaBasis
                    && $0.start.basis == formulaBasis
                    && $0.end.basis == formulaBasis
            }
            && Set(caretStops.map(\.position)).count == caretStops.count
    }

    func caretGeometry(for position: FormulaPosition,
                       expected: LayoutBasis) -> Result<Rect, HitError> {
        guard expected == basis, position.basis == basis.formulaBasis else { return .failure(.staleLayout) }
        guard let stop = stopsByPosition[position] else { return .failure(.noStops) }
        return .success(stop.rect)
    }

    func selectionGeometry(for selection: SelectionRange,
                          expected: LayoutBasis) -> Result<[Rect], HitError> {
        guard expected == basis,
              selection.anchor.basis == basis.formulaBasis,
              selection.focus.basis == basis.formulaBasis else { return .failure(.staleLayout) }
        let selected = selectionFragments.filter {
            ($0.start == selection.anchor && $0.end == selection.focus)
                || ($0.start == selection.focus && $0.end == selection.anchor)
        }
        return .success(selected.map(\.rect))
    }

    func hitTest(screenPoint: Point,
                 expected: LayoutBasis,
                 viewport: ViewportTransform,
                 strategy: HitStrategy) -> Result<FormulaPosition, HitError> {
        guard expected == basis else { return .failure(.staleLayout) }
        guard !caretStops.isEmpty else { return .failure(.noStops) }
        guard let point = viewport.toLocal(screenPoint) else { return .failure(.invalidTransform) }

        var candidates = caretStops
        if strategy == .structureRegionFirst {
            let containing = structureRegions
                .filter { $0.rect.contains(point) }
                .sorted {
                    if $0.path.count != $1.path.count { return $0.path.count > $1.path.count }
                    return $0.rect.area < $1.rect.area
                }
            for region in containing {
                let scoped = caretStops.filter { $0.position.path.hasPrefix(region.path) }
                if !scoped.isEmpty { candidates = scoped; break }
            }
        }
        return .success(nearest(to: point, among: candidates).position)
    }

    func moveVertical(from position: FormulaPosition,
                      direction: VerticalDirection,
                      strategy: VerticalStrategy,
                      preferredX: Double?,
                      model: FormulaNavigationIndex,
                      expected: LayoutBasis) -> Result<VerticalMove, NavigationError> {
        guard expected == basis, model.basis == basis.formulaBasis,
              position.basis == basis.formulaBasis else { return .failure(.staleBasis) }
        guard let source = stopsByPosition[position] else { return .failure(.invalidPosition) }

        if strategy == .structure {
            return model.structuralVertical(position, direction: direction)
                .map { VerticalMove(position: $0, preferredX: nil) }
        }

        let xTarget = preferredX ?? source.point.x
        if strategy == .structureAndPreferredX {
            let paths = model.structuralVerticalTargets(from: position, direction: direction)
                .map(\.path)
            if !paths.isEmpty {
                let scoped = caretStops.filter { stop in paths.contains { stop.position.path.hasPrefix($0) } }
                guard !scoped.isEmpty else { return .failure(.noTarget) }
                return .success(VerticalMove(
                    position: nearest(to: Point(x: xTarget, y: source.point.y), among: scoped).position,
                    preferredX: xTarget
                ))
            }
        }

        guard let targetLine = adjacentLine(from: source, direction: direction) else {
            return .failure(.noTarget)
        }
        let candidates = caretStops.filter { $0.lineID == targetLine }
        let target = nearest(to: Point(x: xTarget, y: source.point.y), among: candidates)
        return .success(VerticalMove(
            position: target.position,
            preferredX: strategy == .nearestGeometry ? nil : xTarget
        ))
    }

    private func adjacentLine(from source: CaretStop, direction: VerticalDirection) -> Int? {
        var lineY: [Int: Double] = [:]
        for stop in caretStops where lineY[stop.lineID] == nil {
            lineY[stop.lineID] = stop.point.y
        }
        let candidates = lineY.filter { _, y in
            direction == .down ? y > source.point.y : y < source.point.y
        }
        return candidates.min { lhs, rhs in
            let lhsDistance = abs(lhs.value - source.point.y)
            let rhsDistance = abs(rhs.value - source.point.y)
            if lhsDistance != rhsDistance { return lhsDistance < rhsDistance }
            return direction == .down ? lhs.value < rhs.value : lhs.value > rhs.value
        }?.key
    }

    private func nearest(to point: Point, among candidates: [CaretStop]) -> CaretStop {
        candidates.min { lhs, rhs in
            let left = squaredDistance(lhs.point, point)
            let right = squaredDistance(rhs.point, point)
            if abs(left - right) > 1e-9 { return left < right }
            return (logicalRanks[lhs.position] ?? .max) < (logicalRanks[rhs.position] ?? .max)
        }!
    }
}

func squaredDistance(_ lhs: Point, _ rhs: Point) -> Double {
    let dx = lhs.x - rhs.x
    let dy = lhs.y - rhs.y
    return dx * dx + dy * dy
}

func position(_ basis: Int, _ path: [Branch], _ offset: Int) -> FormulaPosition {
    FormulaPosition(basis: basis, path: path, offset: offset)
}

func appendRun(_ output: inout [FormulaPosition], basis: Int, path: [Branch], lastOffset: Int) {
    for offset in 0...lastOffset { output.append(position(basis, path, offset)) }
}

func path(_ branches: Branch...) -> [Branch] { branches }

func makeNavigationFixture(basis: Int) -> FormulaNavigationIndex {
    var ordered: [FormulaPosition] = []
    let seq0 = path(.sequence(0))
    let numerator = path(.sequence(1), .numerator)
    let denominator = path(.sequence(1), .denominator)
    let rootSlot = path(.sequence(2), .radicand, .slot("root"))
    let powerBase = path(.sequence(3), .base)
    let superscript = path(.sequence(3), .superscript)
    let subBase = path(.sequence(4), .base)
    let subscriptPath = path(.sequence(4), .subscriptBranch)
    appendRun(&ordered, basis: basis, path: seq0, lastOffset: 2)
    appendRun(&ordered, basis: basis, path: numerator, lastOffset: 2)
    appendRun(&ordered, basis: basis, path: denominator, lastOffset: 3)
    appendRun(&ordered, basis: basis, path: rootSlot, lastOffset: 0)
    appendRun(&ordered, basis: basis, path: powerBase, lastOffset: 2)
    appendRun(&ordered, basis: basis, path: superscript, lastOffset: 1)
    appendRun(&ordered, basis: basis, path: subBase, lastOffset: 1)
    appendRun(&ordered, basis: basis, path: subscriptPath, lastOffset: 1)
    appendRun(&ordered, basis: basis, path: path(.sequence(5), .slot("empty")), lastOffset: 0)

    for row in 0..<3 {
        for cell in 0..<2 {
            let rowID = "r\(row)"
            let cellID = "c\(cell)"
            let length = row == 0 && cell == 0 ? 5 : (row == 2 && cell == 0 ? 2 : 1)
            appendRun(&ordered, basis: basis,
                      path: path(.sequence(6), .matrixRow(rowID), .matrixCell(cellID)),
                      lastOffset: length)
        }
    }
    for row in 0..<2 {
        let rowID = "r\(row)"
        appendRun(&ordered, basis: basis, path: path(.sequence(7), .casesRow(rowID), .value), lastOffset: 1)
        appendRun(&ordered, basis: basis, path: path(.sequence(7), .casesRow(rowID), .condition), lastOffset: 2)
    }
    appendRun(&ordered, basis: basis, path: path(.sequence(8)), lastOffset: 1)

    var rules: [VerticalRule] = [
        VerticalRule(sourcePath: numerator, direction: .down, targetPath: denominator),
        VerticalRule(sourcePath: denominator, direction: .up, targetPath: numerator),
        VerticalRule(sourcePath: powerBase, direction: .up, targetPath: superscript),
        VerticalRule(sourcePath: superscript, direction: .down, targetPath: powerBase),
        VerticalRule(sourcePath: subBase, direction: .down, targetPath: subscriptPath),
        VerticalRule(sourcePath: subscriptPath, direction: .up, targetPath: subBase)
    ]
    for row in 0..<2 {
        for cell in 0..<2 {
            let from = path(.sequence(6), .matrixRow("r\(row)"), .matrixCell("c\(cell)"))
            let to = path(.sequence(6), .matrixRow("r\(row + 1)"), .matrixCell("c\(cell)"))
            rules.append(VerticalRule(sourcePath: from, direction: .down, targetPath: to))
            rules.append(VerticalRule(sourcePath: to, direction: .up, targetPath: from))
        }
    }
    for branch in [Branch.value, .condition] {
        let from = path(.sequence(7), .casesRow("r0"), branch)
        let to = path(.sequence(7), .casesRow("r1"), branch)
        rules.append(VerticalRule(sourcePath: from, direction: .down, targetPath: to))
        rules.append(VerticalRule(sourcePath: to, direction: .up, targetPath: from))
    }
    return FormulaNavigationIndex(basis: basis, orderedPositions: ordered, verticalRules: rules)
}

func makeLayoutPlan(basis: Int, model: FormulaNavigationIndex) -> LayoutPlan {
    let layoutBasis = LayoutBasis(
        formulaBasis: basis,
        metricsRevision: 4,
        width: 320,
        direction: "ltr",
        policy: "display"
    )
    var stops: [CaretStop] = []
    func add(_ path: [Branch], _ xs: [Double], _ y: Double, _ lineID: Int) {
        for (offset, x) in xs.enumerated() {
            let p = position(basis, path, offset)
            stops.append(CaretStop(position: p, rect: Rect(x: x - 0.5, y: y - 6, width: 1, height: 12), lineID: lineID))
        }
    }

    add(path(.sequence(0)), [10, 20, 30, 40, 50, 60], 0, 0) // 12345
    add(path(.sequence(1), .numerator), [100, 112, 124], 22, 1)
    add(path(.sequence(1), .denominator), [95, 111, 127, 143], 45, 2)
    add(path(.sequence(2), .radicand, .slot("root")), [105], 82, 3)
    add(path(.sequence(3), .base), [155, 170, 185], 120, 4)
    add(path(.sequence(3), .superscript), [165, 180, 195], 109, 5)
    add(path(.sequence(4), .base), [220, 235, 250], 120, 4)
    add(path(.sequence(4), .subscriptBranch), [230, 245], 132, 6)
    add(path(.sequence(5), .slot("empty")), [280], 0, 0)

    add(path(.sequence(6), .matrixRow("r0"), .matrixCell("c0")), [5, 15, 25, 35, 45, 55], 160, 7)
    add(path(.sequence(6), .matrixRow("r0"), .matrixCell("c1")), [80, 100], 160, 7)
    add(path(.sequence(6), .matrixRow("r1"), .matrixCell("c0")), [20, 48], 180, 8)
    add(path(.sequence(6), .matrixRow("r1"), .matrixCell("c1")), [82, 102], 180, 8)
    add(path(.sequence(6), .matrixRow("r2"), .matrixCell("c0")), [19, 34, 50], 200, 9)
    add(path(.sequence(6), .matrixRow("r2"), .matrixCell("c1")), [80, 100], 200, 9)

    add(path(.sequence(7), .casesRow("r0"), .value), [130, 145], 240, 10)
    add(path(.sequence(7), .casesRow("r0"), .condition), [170, 185, 200], 240, 10)
    add(path(.sequence(7), .casesRow("r1"), .value), [130, 145], 260, 11)
    add(path(.sequence(7), .casesRow("r1"), .condition), [170, 185], 260, 11)
    add(path(.sequence(8)), [220, 240], 240, 10) // ordinary symbol x

    let glyphs = [
        GlyphGeometry(formulaBasis: basis, path: path(.sequence(0)), offsets: 0..<5, text: "12345", rect: Rect(x: 10, y: -6, width: 50, height: 12)),
        GlyphGeometry(formulaBasis: basis, path: path(.sequence(1), .numerator), offsets: 0..<2, text: "12", rect: Rect(x: 100, y: 16, width: 24, height: 12)),
        GlyphGeometry(formulaBasis: basis, path: path(.sequence(1), .denominator), offsets: 0..<3, text: "123", rect: Rect(x: 95, y: 39, width: 48, height: 12)),
        GlyphGeometry(formulaBasis: basis, path: path(.sequence(8)), offsets: 0..<1, text: "x", rect: Rect(x: 220, y: 234, width: 20, height: 12))
    ]
    let numberPath = path(.sequence(0))
    let selection = SelectionFragment(
        formulaBasis: basis,
        start: position(basis, numberPath, 1),
        end: position(basis, numberPath, 4),
        rect: Rect(x: 20, y: -6, width: 30, height: 12)
    )
    let regions = [
        StructureRegion(path: path(.sequence(0)), rect: Rect(x: 8, y: -8, width: 55, height: 16)),
        StructureRegion(path: path(.sequence(1)), rect: Rect(x: 92, y: 12, width: 58, height: 42)),
        StructureRegion(path: path(.sequence(1), .numerator), rect: Rect(x: 96, y: 14, width: 52, height: 16)),
        StructureRegion(path: path(.sequence(1), .denominator), rect: Rect(x: 92, y: 37, width: 56, height: 16)),
        StructureRegion(path: path(.sequence(2), .radicand), rect: Rect(x: 78, y: 71, width: 60, height: 28)),
        StructureRegion(path: path(.sequence(2), .radicand, .slot("root")), rect: Rect(x: 99, y: 74, width: 24, height: 16)),
        StructureRegion(path: path(.sequence(3), .base), rect: Rect(x: 150, y: 113, width: 42, height: 15)),
        StructureRegion(path: path(.sequence(3), .superscript), rect: Rect(x: 176, y: 100, width: 8, height: 18)),
        StructureRegion(path: path(.sequence(4), .subscriptBranch), rect: Rect(x: 222, y: 127, width: 30, height: 15)),
        StructureRegion(path: path(.sequence(5), .slot("empty")), rect: Rect(x: 269, y: -10, width: 22, height: 20)),
        StructureRegion(path: path(.sequence(6), .matrixRow("r1"), .matrixCell("c0")), rect: Rect(x: 14, y: 173, width: 40, height: 14)),
        StructureRegion(path: path(.sequence(7), .casesRow("r0"), .condition), rect: Rect(x: 166, y: 233, width: 38, height: 14))
    ]
    return LayoutPlan(basis: layoutBasis, glyphs: glyphs, caretStops: stops,
                      selectionFragments: [selection], structureRegions: regions)
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError("FAIL: \(message)") }
}

func expectPosition(_ result: Result<FormulaPosition, NavigationError>, _ expected: FormulaPosition, _ message: String) {
    guard case .success(let actual) = result else { fatalError("FAIL: \(message) returned \(result)") }
    expect(actual == expected, message)
}

func expectVertical(_ result: Result<VerticalMove, NavigationError>, _ expected: FormulaPosition, _ message: String) -> VerticalMove {
    guard case .success(let actual) = result else { fatalError("FAIL: \(message) returned \(result)") }
    expect(actual.position == expected, message)
    return actual
}

func expectHit(_ result: Result<FormulaPosition, HitError>, _ expected: FormulaPosition, _ message: String) {
    guard case .success(let actual) = result else { fatalError("FAIL: \(message) returned \(result)") }
    expect(actual == expected, message)
}

func testHorizontalTraversal(_ model: FormulaNavigationIndex) {
    let positions = model.orderedPositions
    expect(Set(positions).count == positions.count, "logical stops have unique typed paths and offsets")
    for index in 0..<positions.count {
        if index + 1 < positions.count {
            expectPosition(model.move(positions[index], .right), positions[index + 1], "right traverses the Formula logical order")
        }
        if index > 0 {
            expectPosition(model.move(positions[index], .left), positions[index - 1], "left reverses the Formula logical order")
        }
    }
    if case .failure(.boundary) = model.move(positions[0], .left) {} else { fatalError("left edge must be a boundary") }
    if case .failure(.boundary) = model.move(positions[positions.count - 1], .right) {} else { fatalError("right edge must be a boundary") }

    let numeratorEnd = position(model.basis, path(.sequence(1), .numerator), 2)
    let denominatorStart = position(model.basis, path(.sequence(1), .denominator), 0)
    expectPosition(model.move(numeratorEnd, .right), denominatorStart, "fraction crosses numerator into denominator")
    let powerBaseEnd = position(model.basis, path(.sequence(3), .base), 2)
    let superscriptStart = position(model.basis, path(.sequence(3), .superscript), 0)
    expectPosition(model.move(powerBaseEnd, .right), superscriptStart, "power enters exponent")
    let matrixCellEnd = position(model.basis, path(.sequence(6), .matrixRow("r0"), .matrixCell("c0")), 5)
    let nextCellStart = position(model.basis, path(.sequence(6), .matrixRow("r0"), .matrixCell("c1")), 0)
    expectPosition(model.move(matrixCellEnd, .right), nextCellStart, "matrix traverses row-major cells")
    let caseValueEnd = position(model.basis, path(.sequence(7), .casesRow("r0"), .value), 1)
    let caseConditionStart = position(model.basis, path(.sequence(7), .casesRow("r0"), .condition), 0)
    expectPosition(model.move(caseValueEnd, .right), caseConditionStart, "cases value enters condition")
}

func testVerticalStrategies(_ model: FormulaNavigationIndex, _ plan: LayoutPlan) {
    let basis = plan.basis
    let numerator = position(model.basis, path(.sequence(1), .numerator), 2)
    let denominator = position(model.basis, path(.sequence(1), .denominator), 2)
    let structFrac = model.structuralVertical(numerator, direction: .down)
    expectPosition(structFrac, denominator, "pure structural fraction counterpart")
    let geomFrac = expectVertical(plan.moveVertical(from: numerator, direction: .down, strategy: .structureAndPreferredX,
        preferredX: nil, model: model, expected: basis), position(model.basis, path(.sequence(1), .denominator), 2), "hybrid numerator to denominator")
    expect(geomFrac.preferredX == 124, "vertical move captures the original local x")
    _ = expectVertical(plan.moveVertical(from: denominator, direction: .up, strategy: .structureAndPreferredX,
        preferredX: geomFrac.preferredX, model: model, expected: basis), numerator, "hybrid denominator to numerator")

    let base = position(model.basis, path(.sequence(3), .base), 1)
    let sup = position(model.basis, path(.sequence(3), .superscript), 1)
    expectPosition(model.structuralVertical(base, direction: .up), sup, "base maps structurally to superscript")
    _ = expectVertical(plan.moveVertical(from: base, direction: .up, strategy: .structureAndPreferredX,
        preferredX: nil, model: model, expected: basis), position(model.basis, path(.sequence(3), .superscript), 0), "hybrid base to nearest superscript caret")
    let subBase = position(model.basis, path(.sequence(4), .base), 1)
    _ = expectVertical(plan.moveVertical(from: subBase, direction: .down, strategy: .structureAndPreferredX,
        preferredX: nil, model: model, expected: basis), position(model.basis, path(.sequence(4), .subscriptBranch), 0), "hybrid base to nearest subscript caret")

    let matrixStart = position(model.basis, path(.sequence(6), .matrixRow("r0"), .matrixCell("c0")), 3)
    let nearest1 = expectVertical(plan.moveVertical(from: matrixStart, direction: .down, strategy: .nearestGeometry,
        preferredX: nil, model: model, expected: basis), position(model.basis, path(.sequence(6), .matrixRow("r1"), .matrixCell("c0")), 1), "geometric nearest first row")
    let nearest2 = expectVertical(plan.moveVertical(from: nearest1.position, direction: .down, strategy: .nearestGeometry,
        preferredX: nil, model: model, expected: basis), position(model.basis, path(.sequence(6), .matrixRow("r2"), .matrixCell("c0")), 2), "nearest geometry follows its last x")
    expect(nearest2.position.offset == 2, "nearest geometry may drift to the last line's closest stop")

    var preferredX = PreferredXMemory()
    let firstX = preferredX.target(currentX: 35, in: basis)
    let preferred1 = expectVertical(plan.moveVertical(from: matrixStart, direction: .down, strategy: .preferredX,
        preferredX: preferredX.localX, model: model, expected: basis), nearest1.position, "preferred-x first matrix row")
    preferredX.record(preferred1, in: basis)
    let secondX = preferredX.target(currentX: 48, in: basis)
    expect(firstX == 35 && secondX == 35, "vertical sequence retains the original local x")
    let preferred2 = expectVertical(plan.moveVertical(from: preferred1.position, direction: .down, strategy: .preferredX,
        preferredX: secondX, model: model, expected: basis), position(model.basis, path(.sequence(6), .matrixRow("r2"), .matrixCell("c0")), 1), "preferred-x preserves the initial target")
    preferredX.record(preferred2, in: basis)
    expect(preferredX.localX == 35, "preferred-x remains transient and stable across vertical moves")
    preferredX.reset() // horizontal movement, pointer hit or selection change
    expect(preferredX.localX == nil && preferredX.target(currentX: 48, in: basis) == 48,
           "non-vertical cursor actions reset preferred-x")

    let hybrid1 = expectVertical(plan.moveVertical(from: matrixStart, direction: .down, strategy: .structureAndPreferredX,
        preferredX: nil, model: model, expected: basis), nearest1.position, "hybrid follows matrix row structure")
    let hybrid2 = expectVertical(plan.moveVertical(from: hybrid1.position, direction: .down, strategy: .structureAndPreferredX,
        preferredX: hybrid1.preferredX, model: model, expected: basis), preferred2.position, "hybrid restricts target to corresponding cell and preserves x")
    expect(hybrid2.preferredX == 35, "hybrid retains local preferred-x")

    let caseValue = position(model.basis, path(.sequence(7), .casesRow("r0"), .value), 1)
    let nextCaseValue = position(model.basis, path(.sequence(7), .casesRow("r1"), .value), 1)
    _ = expectVertical(plan.moveVertical(from: caseValue, direction: .down, strategy: .structureAndPreferredX,
        preferredX: nil, model: model, expected: basis), nextCaseValue, "cases moves to the corresponding next-row branch")
}

func testHitTestingAndSharedGeometry(_ model: FormulaNavigationIndex, _ plan: LayoutPlan) {
    let basis = plan.basis
    let identity = ViewportTransform(scale: 1, containerOffset: Point(x: 0, y: 0), scrollOffset: Point(x: 0, y: 0))
    expect(plan.isInternallyConsistent(), "glyph/caret/selection positions share the plan basis")
    expect(!plan.glyphs.isEmpty && !plan.caretStops.isEmpty && !plan.selectionFragments.isEmpty,
           "one immutable plan carries draw, caret and selection geometry")

    let digitPath = path(.sequence(0))
    let clickAt: (Double, Double) -> Result<FormulaPosition, HitError> = { x, y in
        plan.hitTest(screenPoint: Point(x: x, y: y), expected: basis, viewport: identity, strategy: .structureRegionFirst)
    }
    expectHit(clickAt(24, 0), position(model.basis, digitPath, 1), "number click maps to inner leaf offset")
    expectHit(clickAt(46, 0), position(model.basis, digitPath, 4), "different number region maps to another leaf offset")

    let numerator = position(model.basis, path(.sequence(1), .numerator), 1)
    let denominator = position(model.basis, path(.sequence(1), .denominator), 1)
    expectHit(clickAt(112, 22), numerator, "fraction numerator hit")
    expectHit(clickAt(111, 45), denominator, "fraction denominator hit")
    expectHit(clickAt(105, 82), position(model.basis, path(.sequence(2), .radicand, .slot("root")), 0), "root empty slot hit")
    expectHit(clickAt(280, 0), position(model.basis, path(.sequence(5), .slot("empty")), 0), "standalone empty slot hit")

    let supPoint = Point(x: 180, y: 117)
    let nearestSup = plan.hitTest(screenPoint: supPoint, expected: basis, viewport: identity, strategy: .nearestStop)
    let regionSup = plan.hitTest(screenPoint: supPoint, expected: basis, viewport: identity, strategy: .structureRegionFirst)
    expectHit(regionSup, position(model.basis, path(.sequence(3), .superscript), 1), "superscript region keeps hit inside its structure")
    if case .success(let nearestPosition) = nearestSup {
        expect(nearestPosition.path != path(.sequence(3), .superscript), "global nearest can cross into the nearby base")
    } else { fatalError("nearest-stop should return a candidate") }
    expectHit(clickAt(245, 132), position(model.basis, path(.sequence(4), .subscriptBranch), 1), "subscript hit maps to its structural branch")

    expectHit(clickAt(48, 180), position(model.basis, path(.sequence(6), .matrixRow("r1"), .matrixCell("c0")), 1), "matrix cell hit maps to row/cell path")
    expectHit(clickAt(185, 240), position(model.basis, path(.sequence(7), .casesRow("r0"), .condition), 1), "cases condition hit maps to typed branch")
    expectHit(clickAt(225, 240), position(model.basis, path(.sequence(8)), 0), "ordinary symbol hit uses the same position map")

    let midpoint = Point(x: 25, y: 0)
    let expectedTie = position(model.basis, digitPath, 1)
    for _ in 0..<20 {
        expectHit(plan.hitTest(screenPoint: midpoint, expected: basis, viewport: identity, strategy: .nearestStop),
                  expectedTie, "midpoint ties deterministically to earlier logical stop")
    }
    expectHit(clickAt(-100, 0), position(model.basis, digitPath, 0), "left formula-edge whitespace clamps to first stop")
    expectHit(clickAt(80, 0), position(model.basis, digitPath, 5), "right formula-edge whitespace clamps to last stop")

    let selection = SelectionRange(anchor: position(model.basis, digitPath, 1), focus: position(model.basis, digitPath, 4))
    guard case .success(let selectionRects) = plan.selectionGeometry(for: selection, expected: basis) else {
        fatalError("selection geometry is available from LayoutPlan")
    }
    expect(selectionRects == [Rect(x: 20, y: -6, width: 30, height: 12)], "selection uses the plan's stored fragment geometry")
    guard case .success(let caretRect) = plan.caretGeometry(for: numerator, expected: basis) else {
        fatalError("caret geometry is available from LayoutPlan")
    }
    expect(caretRect.midX == 112 && caretRect.midY == 22, "caret geometry agrees with hit-test stop")
}

func testStaleBasisAndViewportTransform(_ model: FormulaNavigationIndex, _ plan: LayoutPlan) {
    let position = position(model.basis, path(.sequence(0)), 2)
    let identity = ViewportTransform(scale: 1, containerOffset: Point(x: 0, y: 0), scrollOffset: Point(x: 0, y: 0))
    let local = Point(x: 30, y: 0)
    let baseHit = plan.hitTest(screenPoint: local, expected: plan.basis, viewport: identity, strategy: .structureRegionFirst)
    expectHit(baseHit, position, "identity viewport click")

    let changedFormula = LayoutBasis(formulaBasis: model.basis + 1, metricsRevision: 4, width: 320, direction: "ltr", policy: "display")
    if case .failure(.staleLayout) = plan.hitTest(screenPoint: local, expected: changedFormula, viewport: identity, strategy: .nearestStop) {} else {
        fatalError("old LayoutPlan must reject clicks after Formula basis changes")
    }
    if case .failure(.staleBasis) = plan.moveVertical(from: position, direction: .down, strategy: .preferredX,
        preferredX: nil, model: model, expected: changedFormula) {} else { fatalError("old LayoutPlan must reject vertical navigation") }

    let changedMetrics = LayoutBasis(formulaBasis: model.basis, metricsRevision: 5, width: 320, direction: "ltr", policy: "display")
    if case .failure(.staleLayout) = plan.caretGeometry(for: position, expected: changedMetrics) {} else {
        fatalError("metric revision changes invalidate layout geometry")
    }
    var preferredMemory = PreferredXMemory()
    preferredMemory.record(VerticalMove(position: position, preferredX: 30), in: plan.basis)
    expect(preferredMemory.target(currentX: 48, in: changedMetrics) == 48,
           "preferred-x resets when the layout basis changes")

    let viewport = ViewportTransform(scale: 1.7, containerOffset: Point(x: 75, y: 40), scrollOffset: Point(x: 13, y: 7))
    let transformedHit = plan.hitTest(screenPoint: viewport.toScreen(local), expected: plan.basis,
                                      viewport: viewport, strategy: .structureRegionFirst)
    expectHit(transformedHit, position, "scroll/scale/container transform preserves FormulaPosition")
    let badTransform = ViewportTransform(scale: 0, containerOffset: Point(x: 0, y: 0), scrollOffset: Point(x: 0, y: 0))
    if case .failure(.invalidTransform) = plan.hitTest(screenPoint: local, expected: plan.basis,
        viewport: badTransform, strategy: .nearestStop) {} else { fatalError("invalid viewport scale must fail") }
}

let basis = 11
let navigation = makeNavigationFixture(basis: basis)
let layout = makeLayoutPlan(basis: basis, model: navigation)
testHorizontalTraversal(navigation)
testVerticalStrategies(navigation, layout)
testHitTestingAndSharedGeometry(navigation, layout)
testStaleBasisAndViewportTransform(navigation, layout)
print("navigation and hit-test probe: 4 suites passed")
