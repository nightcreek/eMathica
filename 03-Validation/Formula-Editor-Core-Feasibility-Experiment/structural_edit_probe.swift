import Foundation

// Isolated Formula back-end probe. Not product code, a package, or a public API.

indirect enum Node: Equatable {
    case sequence(id: String, [Node])
    case symbol(id: String, String)
    case operation(id: String, String)
    case number(id: String, String) // Preserve the exact author lexeme, including incomplete forms such as "1."
    case fraction(id: String, numerator: Node, denominator: Node)
    case root(id: String, radicand: Node)
    case power(id: String, base: Node, exponent: Node)
    case subscripted(id: String, base: Node, index: Node)
    case slot(id: String, role: String, content: [Node])
    case matrix(id: String, cells: [MatrixCell])
    case cases(id: String, rows: [CaseRow])

    var id: String {
        switch self {
        case .sequence(let id, _), .symbol(let id, _), .operation(let id, _), .number(let id, _),
             .fraction(let id, _, _), .root(let id, _), .power(let id, _, _), .subscripted(let id, _, _), .slot(let id, _, _),
             .matrix(let id, _), .cases(let id, _): return id
        }
    }
}

struct MatrixCell: Equatable { let id: String; var content: [Node] }
struct CaseRow: Equatable { let id: String; var value: [Node]; var condition: [Node] }
struct Formula: Equatable { var basis: Int; var root: Node }

enum Step: Hashable {
    case item(Int), numerator, denominator, radicand, base, exponent, subscriptIndex, slotContent
    case matrixCell(String), caseValue(String), caseCondition(String)
}

enum Address: Hashable {
    case gap(path: [Step], boundary: Int)
    case number(path: [Step], offset: Int)
}

struct Position: Equatable { let basis: Int; let address: Address }
struct Selection { let anchor: Position; let focus: Position }

enum ProbeError: Error, CustomStringConvertible {
    case stale, invalid(String), unsupported(String)
    var description: String {
        switch self {
        case .stale: return "stale basis"
        case .invalid(let why): return "invalid position: \(why)"
        case .unsupported(let why): return "unsupported probe operation: \(why)"
        }
    }
}

func child(_ node: Node, _ step: Step) -> Node? {
    switch (node, step) {
    case (.sequence(_, let values), .item(let i)) where values.indices.contains(i): return values[i]
    case (.fraction(_, let n, _), .numerator): return n
    case (.fraction(_, _, let d), .denominator): return d
    case (.root(_, let r), .radicand): return r
    case (.power(_, let b, _), .base): return b
    case (.power(_, _, let e), .exponent): return e
    case (.subscripted(_, let b, _), .base): return b
    case (.subscripted(_, _, let i), .subscriptIndex): return i
    case (.slot(let id, _, let values), .slotContent): return .sequence(id: "\(id).content", values)
    case (.matrix(_, let cells), .matrixCell(let id)):
        return cells.first(where: { $0.id == id }).map { .sequence(id: $0.id, $0.content) }
    case (.cases(_, let rows), .caseValue(let id)):
        return rows.first(where: { $0.id == id }).map { .sequence(id: "\(id).value", $0.value) }
    case (.cases(_, let rows), .caseCondition(let id)):
        return rows.first(where: { $0.id == id }).map { .sequence(id: "\(id).condition", $0.condition) }
    default: return nil
    }
}

func node(at path: [Step], in root: Node) throws -> Node {
    try path.reduce(root) { current, step in
        guard let next = child(current, step) else { throw ProbeError.invalid("path component \(step)") }
        return next
    }
}

func replacingChild(_ node: Node, step: Step, with replacement: Node) throws -> Node {
    switch (node, step) {
    case (.sequence(let id, var values), .item(let i)) where values.indices.contains(i):
        values[i] = replacement; return .sequence(id: id, values)
    case (.fraction(let id, _, let d), .numerator): return .fraction(id: id, numerator: replacement, denominator: d)
    case (.fraction(let id, let n, _), .denominator): return .fraction(id: id, numerator: n, denominator: replacement)
    case (.root(let id, _), .radicand): return .root(id: id, radicand: replacement)
    case (.power(let id, _, let e), .base): return .power(id: id, base: replacement, exponent: e)
    case (.power(let id, let b, _), .exponent): return .power(id: id, base: b, exponent: replacement)
    case (.subscripted(let id, _, let i), .base): return .subscripted(id: id, base: replacement, index: i)
    case (.subscripted(let id, let b, _), .subscriptIndex): return .subscripted(id: id, base: b, index: replacement)
    case (.slot(let id, let role, _), .slotContent):
        guard case .sequence(_, let values) = replacement else { throw ProbeError.invalid("slot content must be a sequence") }
        return .slot(id: id, role: role, content: values)
    case (.matrix(let id, var cells), .matrixCell(let cellID)):
        guard let i = cells.firstIndex(where: { $0.id == cellID }), case .sequence(_, let values) = replacement else {
            throw ProbeError.invalid("unknown matrix cell or non-sequence content")
        }
        cells[i].content = values; return .matrix(id: id, cells: cells)
    case (.cases(let id, var rows), .caseValue(let rowID)):
        guard let i = rows.firstIndex(where: { $0.id == rowID }), case .sequence(_, let values) = replacement else {
            throw ProbeError.invalid("unknown cases value row")
        }
        rows[i].value = values; return .cases(id: id, rows: rows)
    case (.cases(let id, var rows), .caseCondition(let rowID)):
        guard let i = rows.firstIndex(where: { $0.id == rowID }), case .sequence(_, let values) = replacement else {
            throw ProbeError.invalid("unknown cases condition row")
        }
        rows[i].condition = values; return .cases(id: id, rows: rows)
    default: throw ProbeError.invalid("path cannot be replaced")
    }
}

func replacingNode(at path: ArraySlice<Step>, in root: Node, with replacement: Node) throws -> Node {
    guard let first = path.first else { return replacement }
    guard let currentChild = child(root, first) else { throw ProbeError.invalid("missing child at \(first)") }
    let updatedChild = try replacingNode(at: path.dropFirst(), in: currentChild, with: replacement)
    return try replacingChild(root, step: first, with: updatedChild)
}

func requireCurrent(_ position: Position, in formula: Formula) throws {
    guard position.basis == formula.basis else { throw ProbeError.stale }
    switch position.address {
    case .gap(let path, let boundary):
        guard case .sequence(_, let values) = try node(at: path, in: formula.root), (0...values.count).contains(boundary) else {
            throw ProbeError.invalid("gap is outside its sequence")
        }
    case .number(let path, let offset):
        guard case .number(_, let raw) = try node(at: path, in: formula.root), (0...raw.count).contains(offset) else {
            throw ProbeError.invalid("number offset is outside its lexeme")
        }
    }
}

struct Mapping {
    enum Change {
        case number(path: [Step], at: Int, removed: Int, inserted: Int)
        case splice(path: [Step], range: Range<Int>, insertedCount: Int)
        case collapseAddresses(start: Address, end: Address, caretPath: [Step], caretBoundary: Int)
    }
    let from: Int; let to: Int; let change: Change

    func map(_ old: Position) -> Position? {
        guard old.basis == from else { return nil }
        var address = old.address
        switch (change, address) {
        case (.number(let path, let at, let removed, let inserted), .number(let p, let offset)) where p == path:
            let end = at + removed
            let mapped = offset < at ? offset : (offset >= end ? offset + inserted - removed : at + inserted)
            address = .number(path: p, offset: mapped)
        case (.splice(let path, let range, let count), .gap(let p, let boundary)) where p == path:
            let delta = count - range.count
            let mapped = boundary < range.lowerBound ? boundary : (boundary > range.upperBound ? boundary + delta : range.lowerBound + count)
            address = .gap(path: p, boundary: mapped)
        case (.collapseAddresses(let start, let end, let caretPath, let caretBoundary), let current) where current == start || current == end:
            address = .gap(path: caretPath, boundary: caretBoundary)
        default: break
        }
        return Position(basis: to, address: address)
    }
}

struct EditResult { let formula: Formula; let mapping: Mapping; let caret: Position }

func insertDigit(_ character: Character, at position: Position, in formula: Formula) throws -> EditResult {
    try requireCurrent(position, in: formula)
    guard case .number(let path, let offset) = position.address,
          case .number(let id, let raw) = try node(at: path, in: formula.root) else {
        throw ProbeError.invalid("digit insertion requires a number leaf")
    }
    var next = raw; next.insert(character, at: next.index(next.startIndex, offsetBy: offset))
    let updated = try replacingNode(at: path[...], in: formula.root, with: .number(id: id, next))
    let edited = Formula(basis: formula.basis + 1, root: updated)
    let map = Mapping(from: formula.basis, to: edited.basis, change: .number(path: path, at: offset, removed: 0, inserted: 1))
    return EditResult(formula: edited, mapping: map,
                      caret: Position(basis: edited.basis, address: .number(path: path, offset: offset + 1)))
}

func deleteDigit(at position: Position, in formula: Formula) throws -> EditResult {
    try requireCurrent(position, in: formula)
    guard case .number(let path, let offset) = position.address,
          case .number(let id, let raw) = try node(at: path, in: formula.root), offset > 0 else {
        throw ProbeError.invalid("backspace requires a number offset greater than zero")
    }
    var next = raw; next.remove(at: next.index(next.startIndex, offsetBy: offset - 1))
    let updated = try replacingNode(at: path[...], in: formula.root, with: .number(id: id, next))
    let edited = Formula(basis: formula.basis + 1, root: updated)
    let map = Mapping(from: formula.basis, to: edited.basis, change: .number(path: path, at: offset - 1, removed: 1, inserted: 0))
    return EditResult(formula: edited, mapping: map,
                      caret: Position(basis: edited.basis, address: .number(path: path, offset: offset - 1)))
}

func replaceRange(_ selection: Selection, in path: [Step], with inserted: [Node], formula: Formula) throws -> EditResult {
    guard selection.anchor.basis == formula.basis, selection.focus.basis == formula.basis else { throw ProbeError.stale }
    guard case .gap(let anchorPath, let anchorIndex) = selection.anchor.address,
          case .gap(let focusPath, let focusIndex) = selection.focus.address,
          anchorPath == path, focusPath == path else {
        throw ProbeError.unsupported("same-parent replacement requires both endpoints in the target sequence")
    }
    let range = min(anchorIndex, focusIndex)..<max(anchorIndex, focusIndex)
    guard case .sequence(let id, var values) = try node(at: path, in: formula.root), range.lowerBound >= 0,
          range.upperBound <= values.count else { throw ProbeError.invalid("selection must be a range in one sequence") }
    values.replaceSubrange(range, with: inserted)
    let updated = try replacingNode(at: path[...], in: formula.root, with: .sequence(id: id, values))
    let edited = Formula(basis: formula.basis + 1, root: updated)
    let map = Mapping(from: formula.basis, to: edited.basis, change: .splice(path: path, range: range, insertedCount: inserted.count))
    let caret = Position(basis: edited.basis, address: .gap(path: path, boundary: range.lowerBound + inserted.count))
    return EditResult(formula: edited, mapping: map, caret: caret)
}

// Deliberately narrow cross-parent operation: a range from a numerator suffix to a denominator prefix.
// It preserves both required branches and reports the collapsed caret at the replacement fragment end.
func replaceAcrossFraction(_ selection: Selection, fractionPath: [Step], with fragment: [Node], formula: Formula) throws -> EditResult {
    guard selection.anchor.basis == formula.basis, selection.focus.basis == formula.basis else { throw ProbeError.stale }
    let numPath = fractionPath + [.numerator]
    let denPath = fractionPath + [.denominator]
    try requireCurrent(selection.anchor, in: formula); try requireCurrent(selection.focus, in: formula)
    guard case .gap(let anchorPath, let numeratorStart) = selection.anchor.address,
          case .gap(let focusPath, let denominatorEnd) = selection.focus.address,
          anchorPath == numPath, focusPath == denPath else {
        throw ProbeError.unsupported("cross-fraction probe supports numerator anchor to denominator focus")
    }
    guard case .fraction(let id, let n, let d) = try node(at: fractionPath, in: formula.root),
          case .sequence(let nID, var numerator) = n, case .sequence(let dID, var denominator) = d,
          numeratorStart >= 0, numeratorStart <= numerator.count,
          denominatorEnd >= 0, denominatorEnd <= denominator.count else {
        throw ProbeError.invalid("cross-branch selection is not a numerator-suffix/denominator-prefix range")
    }
    numerator.removeSubrange(numeratorStart..<numerator.count)
    numerator.append(contentsOf: fragment)
    denominator.removeSubrange(0..<denominatorEnd)
    let replacement = Node.fraction(id: id, numerator: .sequence(id: nID, numerator), denominator: .sequence(id: dID, denominator))
    let updated = try replacingNode(at: fractionPath[...], in: formula.root, with: replacement)
    let edited = Formula(basis: formula.basis + 1, root: updated)
    let caret = Position(basis: edited.basis, address: .gap(path: numPath, boundary: numeratorStart + fragment.count))
    let map = Mapping(from: formula.basis, to: edited.basis,
                      change: .collapseAddresses(
                        start: .gap(path: numPath, boundary: numeratorStart),
                        end: .gap(path: denPath, boundary: denominatorEnd),
                        caretPath: numPath, caretBoundary: numeratorStart + fragment.count))
    return EditResult(formula: edited, mapping: map, caret: caret)
}

func stops(in node: Node, path: [Step] = []) -> [Address] {
    switch node {
    case .sequence(_, let values):
        var result: [Address] = []
        for i in values.indices {
            result.append(.gap(path: path, boundary: i))
            result += stops(in: values[i], path: path + [.item(i)])
        }
        result.append(.gap(path: path, boundary: values.count))
        return result
    case .number(_, let raw):
        guard raw.count > 1 else { return [] }
        return (1..<raw.count).map { .number(path: path, offset: $0) }
    case .fraction(_, let n, let d): return stops(in: n, path: path + [.numerator]) + stops(in: d, path: path + [.denominator])
    case .root(_, let r): return stops(in: r, path: path + [.radicand])
    case .power(_, let b, let e): return stops(in: b, path: path + [.base]) + stops(in: e, path: path + [.exponent])
    case .subscripted(_, let b, let i): return stops(in: b, path: path + [.base]) + stops(in: i, path: path + [.subscriptIndex])
    case .slot(_, _, let values): return stops(in: .sequence(id: "slot", values), path: path + [.slotContent])
    case .matrix(_, let cells): return cells.flatMap { stops(in: .sequence(id: $0.id, $0.content), path: path + [.matrixCell($0.id)]) }
    case .cases(_, let rows): return rows.flatMap { stops(in: .sequence(id: "\($0.id).value", $0.value), path: path + [.caseValue($0.id)]) + stops(in: .sequence(id: "\($0.id).condition", $0.condition), path: path + [.caseCondition($0.id)]) }
    case .symbol, .operation: return []
    }
}

func allNodes(_ node: Node, into result: inout [String: Node]) {
    result[node.id] = node
    switch node {
    case .sequence(_, let xs), .slot(_, _, let xs): xs.forEach { allNodes($0, into: &result) }
    case .fraction(_, let a, let b): allNodes(a, into: &result); allNodes(b, into: &result)
    case .root(_, let x): allNodes(x, into: &result)
    case .power(_, let a, let b), .subscripted(_, let a, let b): allNodes(a, into: &result); allNodes(b, into: &result)
    case .matrix(_, let cells): cells.forEach { $0.content.forEach { allNodes($0, into: &result) } }
    case .cases(_, let rows): rows.forEach { $0.value.forEach { allNodes($0, into: &result) }; $0.condition.forEach { allNodes($0, into: &result) } }
    case .symbol, .operation, .number: break
    }
}

func sequenceIDs(_ node: Node, into result: inout [String: [String]]) {
    switch node {
    case .sequence(let id, let values):
        result[id] = values.map(\.id); values.forEach { sequenceIDs($0, into: &result) }
    case .fraction(_, let n, let d): sequenceIDs(n, into: &result); sequenceIDs(d, into: &result)
    case .root(_, let r): sequenceIDs(r, into: &result)
    case .power(_, let b, let e), .subscripted(_, let b, let e): sequenceIDs(b, into: &result); sequenceIDs(e, into: &result)
    case .slot(let id, _, let values): result["\(id).content"] = values.map(\.id); values.forEach { sequenceIDs($0, into: &result) }
    case .matrix(_, let cells): cells.forEach { result[$0.id] = $0.content.map(\.id); $0.content.forEach { sequenceIDs($0, into: &result) } }
    case .cases(_, let rows): rows.forEach { result["\($0.id).value"] = $0.value.map(\.id); result["\($0.id).condition"] = $0.condition.map(\.id); $0.value.forEach { sequenceIDs($0, into: &result) }; $0.condition.forEach { sequenceIDs($0, into: &result) } }
    case .symbol, .operation, .number: break
    }
}

// Four candidate position encodings. All are basis-bound in this probe.
struct PathPosition { let basis: Int; let path: [Step]; let boundary: Int }
struct StructuralPoint { let basis: Int; let parentSequenceID: String; let leftID: String?; let rightID: String? }
struct ZipperPosition { let basis: Int; let anchorNodeID: String; let side: Side }
enum Side { case before, after }
struct HybridPosition { let basis: Int; let path: [Step]; let boundary: Int; let leftID: String?; let rightID: String? }

func resolvePath(_ position: PathPosition, in formula: Formula) -> Bool {
    guard position.basis == formula.basis, case .sequence(_, let values)? = try? node(at: position.path, in: formula.root) else { return false }
    return (0...values.count).contains(position.boundary)
}

struct IdentityIndex {
    let parentByChild: [String: String]
    let indexByParentAndChild: [String: [String: Int]]
    let countByParent: [String: Int]
}

func identityIndex(_ sequences: [String: [String]]) -> IdentityIndex {
    var parents: [String: String] = [:]
    var indices: [String: [String: Int]] = [:]
    var counts: [String: Int] = [:]
    for (parent, children) in sequences {
        counts[parent] = children.count
        var local: [String: Int] = [:]
        for (index, child) in children.enumerated() { local[child] = index; parents[child] = parent }
        indices[parent] = local
    }
    return IdentityIndex(parentByChild: parents, indexByParentAndChild: indices, countByParent: counts)
}

func resolvePoint(_ position: StructuralPoint, formula: Formula, nodes: [String: Node], index: IdentityIndex) -> Bool {
    guard position.basis == formula.basis, let parent = nodes[position.parentSequenceID],
          case .sequence = parent, let count = index.countByParent[position.parentSequenceID],
          let positions = index.indexByParentAndChild[position.parentSequenceID] else { return false }
    let leftIndex = position.leftID.flatMap { positions[$0] }
    let rightIndex = position.rightID.flatMap { positions[$0] }
    if let li = leftIndex, let ri = rightIndex { return ri == li + 1 }
    if let li = leftIndex { return li == count - 1 }
    if let ri = rightIndex { return ri == 0 }
    return count == 0
}

func resolveZipper(_ position: ZipperPosition, formula: Formula, index: IdentityIndex) -> Bool {
    guard position.basis == formula.basis, let parent = index.parentByChild[position.anchorNodeID],
          let childIndex = index.indexByParentAndChild[parent]?[position.anchorNodeID],
          let count = index.countByParent[parent] else { return false }
    return position.side == .before ? childIndex < count : childIndex + 1 <= count
}

func resolveHybrid(_ position: HybridPosition, formula: Formula) -> Bool {
    guard resolvePath(PathPosition(basis: position.basis, path: position.path, boundary: position.boundary), in: formula),
          case .sequence(_, let values)? = try? node(at: position.path, in: formula.root) else { return false }
    let left = position.boundary > 0 ? values[position.boundary - 1].id : nil
    let right = position.boundary < values.count ? values[position.boundary].id : nil
    return left == position.leftID && right == position.rightID
}

// General structural-selection probe. Tree order is deterministic depth-first reading
// order: numerator before denominator; base before exponent/subscript; matrix cells
// row-major; each cases row's value before its condition.
func orderedAddresses(in node: Node, path: [Step] = []) -> [Address] {
    switch node {
    case .sequence(_, let values):
        var result: [Address] = []
        for i in 0...values.count {
            result.append(.gap(path: path, boundary: i))
            if i < values.count { result += orderedAddresses(in: values[i], path: path + [.item(i)]) }
        }
        return result
    case .number(_, let raw): return (0...raw.count).map { .number(path: path, offset: $0) }
    case .fraction(_, let n, let d):
        return orderedAddresses(in: n, path: path + [.numerator]) + orderedAddresses(in: d, path: path + [.denominator])
    case .root(_, let r): return orderedAddresses(in: r, path: path + [.radicand])
    case .power(_, let b, let e):
        return orderedAddresses(in: b, path: path + [.base]) + orderedAddresses(in: e, path: path + [.exponent])
    case .subscripted(_, let b, let i):
        return orderedAddresses(in: b, path: path + [.base]) + orderedAddresses(in: i, path: path + [.subscriptIndex])
    case .slot(let id, _, let values):
        return orderedAddresses(in: .sequence(id: "\(id).content", values), path: path + [.slotContent])
    case .matrix(_, let cells):
        return cells.flatMap { orderedAddresses(in: .sequence(id: $0.id, $0.content), path: path + [.matrixCell($0.id)]) }
    case .cases(_, let rows):
        return rows.flatMap {
            orderedAddresses(in: .sequence(id: "\($0.id).value", $0.value), path: path + [.caseValue($0.id)]) +
            orderedAddresses(in: .sequence(id: "\($0.id).condition", $0.condition), path: path + [.caseCondition($0.id)])
        }
    case .symbol, .operation: return []
    }
}

struct NormalizedSelection {
    let lower: Address
    let upper: Address
    let lowerRank: Int
    let upperRank: Int
    let isForward: Bool
}

func normalize(_ selection: Selection, in formula: Formula) throws -> NormalizedSelection {
    try requireCurrent(selection.anchor, in: formula)
    try requireCurrent(selection.focus, in: formula)
    let ranks = Dictionary(uniqueKeysWithValues: orderedAddresses(in: formula.root).enumerated().map { ($0.element, $0.offset) })
    guard let a = ranks[selection.anchor.address], let f = ranks[selection.focus.address] else {
        throw ProbeError.invalid("selection endpoint has no position in deterministic tree order")
    }
    return a <= f
        ? NormalizedSelection(lower: selection.anchor.address, upper: selection.focus.address, lowerRank: a, upperRank: f, isForward: true)
        : NormalizedSelection(lower: selection.focus.address, upper: selection.anchor.address, lowerRank: f, upperRank: a, isForward: false)
}

struct NumberOffsetTarget { let path: [Step]; let offset: Int }

struct SelectionMapping {
    let from: Int
    let to: Int
    let oldFormula: Formula
    let newFormula: Formula
    let oldRanks: [Address: Int]
    let lowerRank: Int
    let upperRank: Int
    let caret: Position
    let pathTargets: [[Step]: [Step]]
    let gapTargets: [Address: Int]
    let numberTargets: [[Step]: [Int: NumberOffsetTarget]]

    func map(_ old: Position) -> Position? {
        guard old.basis == from, let rank = oldRanks[old.address] else { return nil }
        if (lowerRank...upperRank).contains(rank) { return caret }
        switch old.address {
        case .gap(let oldPath, _):
            guard let targetBoundary = gapTargets[old.address],
                  let newPath = pathTargets[oldPath],
                  case .sequence(_, let newValues) = try? node(at: newPath, in: newFormula.root),
                  (0...newValues.count).contains(targetBoundary) else { return nil }
            return Position(basis: to, address: .gap(path: newPath, boundary: targetBoundary))
        case .number(let oldPath, let offset):
            if let target = numberTargets[oldPath]?[offset] {
                return Position(basis: to, address: .number(path: target.path, offset: target.offset))
            }
            guard let newPath = pathTargets[oldPath],
                  case .number(_, let raw) = try? node(at: newPath, in: newFormula.root), (0...raw.count).contains(offset) else { return nil }
            return Position(basis: to, address: .number(path: newPath, offset: offset))
        }
    }
}

struct SelectionEditResult { let formula: Formula; let mapping: SelectionMapping; let caret: Position }

struct RewriteContext {
    let selection: NormalizedSelection
    let ranks: [Address: Int]
    let anchor: Address
    let inserted: [Node]
    let nextBasis: Int
    var caretAddress: Address?
    var pathTargets: [[Step]: [Step]] = [:]
    var gapTargets: [Address: Int] = [:]
    var numberTargets: [[Step]: [Int: NumberOffsetTarget]] = [:]
}

func selectedUnit(_ start: Address, _ end: Address, _ context: RewriteContext) throws -> Bool {
    guard let a = context.ranks[start], let b = context.ranks[end] else {
        throw ProbeError.invalid("missing tree-order boundary while slicing selection")
    }
    return context.selection.lowerRank <= a && b <= context.selection.upperRank
}

func rewriteSequence(_ values: [Node], path: [Step], newPath: [Step], context: inout RewriteContext) throws -> [Node] {
    context.pathTargets[path] = newPath
    var result: [Node] = []
    for boundary in 0...values.count {
        let gap = Address.gap(path: path, boundary: boundary)
        if let gapRank = context.ranks[gap], !(context.selection.lowerRank...context.selection.upperRank).contains(gapRank) {
            context.gapTargets[gap] = result.count
        }
        if gap == context.anchor {
            result.append(contentsOf: context.inserted)
            context.caretAddress = .gap(path: path, boundary: result.count)
        }
        if boundary == values.count { break }
        let endGap = Address.gap(path: path, boundary: boundary + 1)
        if try selectedUnit(gap, endGap, context) { continue }

        let itemPath = path + [.item(boundary)]
        if case .number(let id, let raw) = values[boundary],
           case .number(let anchorPath, let anchorOffset) = context.anchor,
           anchorPath == itemPath, !context.inserted.isEmpty {
            let kept = (0..<raw.count).filter { i in
                guard let a = context.ranks[.number(path: itemPath, offset: i)],
                      let b = context.ranks[.number(path: itemPath, offset: i + 1)] else { return true }
                return !(context.selection.lowerRank <= a && b <= context.selection.upperRank)
            }
            let leftIndices = kept.filter { $0 < anchorOffset }
            let rightIndices = kept.filter { $0 >= anchorOffset }
            let leftID = leftIndices.isEmpty ? nil : id
            let rightID = rightIndices.isEmpty ? nil : (leftIndices.isEmpty ? id : "\(id).tail.\(context.nextBasis)")
            let leftText = String(leftIndices.map { raw[raw.index(raw.startIndex, offsetBy: $0)] })
            let rightText = String(rightIndices.map { raw[raw.index(raw.startIndex, offsetBy: $0)] })
            let leftPath = newPath + [.item(result.count)]
            if let leftID { result.append(.number(id: leftID, leftText)) }
            result.append(contentsOf: context.inserted)
            context.caretAddress = .gap(path: path, boundary: result.count)
            let rightPath = newPath + [.item(result.count)]
            if let rightID { result.append(.number(id: rightID, rightText)) }

            var targets: [Int: NumberOffsetTarget] = [:]
            for oldOffset in 0...raw.count {
                if oldOffset < anchorOffset, leftID != nil {
                    targets[oldOffset] = NumberOffsetTarget(path: leftPath, offset: leftIndices.filter { $0 < oldOffset }.count)
                } else if oldOffset > anchorOffset, rightID != nil {
                    targets[oldOffset] = NumberOffsetTarget(path: rightPath, offset: rightIndices.filter { $0 < oldOffset }.count)
                }
            }
            context.numberTargets[itemPath] = targets
            continue
        }
        let rewritten = try rewriteNode(values[boundary], path: itemPath, newPath: newPath + [.item(result.count)], context: &context)
        result.append(contentsOf: rewritten)
    }
    return result
}

func rewriteNumber(id: String, raw: String, path: [Step], newPath: [Step], context: inout RewriteContext) throws -> Node {
    let kept = (0..<raw.count).filter { i in
        guard let a = context.ranks[.number(path: path, offset: i)],
              let b = context.ranks[.number(path: path, offset: i + 1)] else { return true }
        return !(context.selection.lowerRank <= a && b <= context.selection.upperRank)
    }
    let text = String(kept.map { raw[raw.index(raw.startIndex, offsetBy: $0)] })
    if text != raw {
        var targets: [Int: NumberOffsetTarget] = [:]
        for offset in 0...raw.count {
            guard let positionRank = context.ranks[.number(path: path, offset: offset)],
                  !(context.selection.lowerRank...context.selection.upperRank).contains(positionRank) else { continue }
            targets[offset] = NumberOffsetTarget(path: newPath, offset: kept.filter { $0 < offset }.count)
        }
        context.numberTargets[path] = targets
    }
    if case .number(let anchorPath, let anchorOffset) = context.anchor, anchorPath == path {
        context.caretAddress = .number(path: path, offset: kept.filter { $0 < anchorOffset }.count)
    }
    return .number(id: id, text)
}

func rewriteNode(_ node: Node, path: [Step], newPath: [Step], context: inout RewriteContext) throws -> [Node] {
    context.pathTargets[path] = newPath
    switch node {
    case .sequence(let id, let values):
        return [.sequence(id: id, try rewriteSequence(values, path: path, newPath: newPath, context: &context))]
    case .number(let id, let raw): return [try rewriteNumber(id: id, raw: raw, path: path, newPath: newPath, context: &context)]
    case .fraction(let id, let n, let d):
        guard case .sequence(let nID, let nv) = n, case .sequence(let dID, let dv) = d else { throw ProbeError.unsupported("fraction branches must be sequences") }
        let nn = try rewriteSequence(nv, path: path + [.numerator], newPath: newPath + [.numerator], context: &context)
        let dd = try rewriteSequence(dv, path: path + [.denominator], newPath: newPath + [.denominator], context: &context)
        return [.fraction(id: id, numerator: .sequence(id: nID, nn), denominator: .sequence(id: dID, dd))]
    case .root(let id, let r):
        guard case .sequence(let seqID, let values) = r else { throw ProbeError.unsupported("root radicand must be a sequence") }
        let rewritten = try rewriteSequence(values, path: path + [.radicand], newPath: newPath + [.radicand], context: &context)
        return [.root(id: id, radicand: .sequence(id: seqID, rewritten))]
    case .power(let id, let b, let e):
        guard case .sequence(let bID, let bv) = b, case .sequence(let eID, let ev) = e else { throw ProbeError.unsupported("power branches must be sequences") }
        let base = try rewriteSequence(bv, path: path + [.base], newPath: newPath + [.base], context: &context)
        let exponent = try rewriteSequence(ev, path: path + [.exponent], newPath: newPath + [.exponent], context: &context)
        return [.power(id: id, base: .sequence(id: bID, base), exponent: .sequence(id: eID, exponent))]
    case .subscripted(let id, let b, let i):
        guard case .sequence(let bID, let bv) = b, case .sequence(let iID, let iv) = i else { throw ProbeError.unsupported("subscript branches must be sequences") }
        let base = try rewriteSequence(bv, path: path + [.base], newPath: newPath + [.base], context: &context)
        let index = try rewriteSequence(iv, path: path + [.subscriptIndex], newPath: newPath + [.subscriptIndex], context: &context)
        return [.subscripted(id: id, base: .sequence(id: bID, base), index: .sequence(id: iID, index))]
    case .slot(let id, let role, let values):
        return [.slot(id: id, role: role, content: try rewriteSequence(values, path: path + [.slotContent], newPath: newPath + [.slotContent], context: &context))]
    case .matrix(let id, let cells):
        var updated: [MatrixCell] = []
        for cell in cells { updated.append(MatrixCell(id: cell.id, content: try rewriteSequence(cell.content, path: path + [.matrixCell(cell.id)], newPath: newPath + [.matrixCell(cell.id)], context: &context))) }
        return [.matrix(id: id, cells: updated)]
    case .cases(let id, let rows):
        var updated: [CaseRow] = []
        for row in rows {
            let value = try rewriteSequence(row.value, path: path + [.caseValue(row.id)], newPath: newPath + [.caseValue(row.id)], context: &context)
            let condition = try rewriteSequence(row.condition, path: path + [.caseCondition(row.id)], newPath: newPath + [.caseCondition(row.id)], context: &context)
            updated.append(CaseRow(id: row.id, value: value, condition: condition))
        }
        return [.cases(id: id, rows: updated)]
    case .symbol, .operation: return [node]
    }
}

func applySelection(_ selection: Selection, in formula: Formula, replacingWith inserted: [Node] = []) throws -> SelectionEditResult {
    let normalized = try normalize(selection, in: formula)
    let oldAddresses = orderedAddresses(in: formula.root)
    let ranks = Dictionary(uniqueKeysWithValues: oldAddresses.enumerated().map { ($0.element, $0.offset) })
    let nextBasis = formula.basis + 1
    var context = RewriteContext(selection: normalized, ranks: ranks, anchor: normalized.lower, inserted: inserted,
                                 nextBasis: nextBasis, caretAddress: nil)
    let rewritten = try rewriteNode(formula.root, path: [], newPath: [], context: &context)
    guard rewritten.count == 1, let newRoot = rewritten.first else { throw ProbeError.invalid("root rewrite did not produce one formula root") }
    let newFormula = Formula(basis: nextBasis, root: newRoot)
    guard let caretAddress = context.caretAddress else {
        throw ProbeError.unsupported("normalized selection start did not resolve to a surviving insertion point")
    }
    let caret = Position(basis: nextBasis, address: caretAddress)
    let mapping = SelectionMapping(from: formula.basis, to: nextBasis, oldFormula: formula, newFormula: newFormula,
                                   oldRanks: ranks, lowerRank: normalized.lowerRank, upperRank: normalized.upperRank,
                                   caret: caret, pathTargets: context.pathTargets, gapTargets: context.gapTargets,
                                   numberTargets: context.numberTargets)
    try requireCurrent(caret, in: newFormula)
    return SelectionEditResult(formula: newFormula, mapping: mapping, caret: caret)
}

func mapsEveryOldPosition(_ mapping: SelectionMapping) -> Bool {
    for address in orderedAddresses(in: mapping.oldFormula.root) {
        let old = Position(basis: mapping.from, address: address)
        guard let oldRank = mapping.oldRanks[address], let mapped = mapping.map(old) else { return false }
        if (mapping.lowerRank...mapping.upperRank).contains(oldRank) {
            guard mapped == mapping.caret else { return false }
        } else if (try? requireCurrent(mapped, in: mapping.newFormula)) == nil {
            return false
        }
    }
    return true
}

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) {
    let succeeded: Bool
    do { succeeded = try condition() } catch { fatalError("FAIL: \(message): \(error)") }
    if !succeeded { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

func main() throws {
    let numerator: Node = .sequence(id: "num", [.symbol(id: "x", "x"), .operation(id: "plus", "+"), .number(id: "n12", "12")])
    let denominator: Node = .sequence(id: "den", [.symbol(id: "y", "y"), .number(id: "n1dot", "1.")])
    let fixture = Formula(basis: 7, root: .sequence(id: "root", [
        .fraction(id: "frac", numerator: numerator, denominator: denominator),
        .power(id: "pow", base: .sequence(id: "base", [.symbol(id: "a", "a")]), exponent: .sequence(id: "exp", [.number(id: "exp2", "2")]))
    ]))
    let numberPath: [Step] = [.item(0), .numerator, .item(2)]
    let insertion = try insertDigit("3", at: Position(basis: 7, address: .number(path: numberPath, offset: 1)), in: fixture)
    check(try node(at: numberPath, in: insertion.formula.root) == .number(id: "n12", "132"), "insert inside a numeric leaf and preserve its stable identity")
    check(insertion.caret == Position(basis: 8, address: .number(path: numberPath, offset: 2)), "insert returns a basis-updated caret")
    let oldNumberPosition = Position(basis: 7, address: .number(path: numberPath, offset: 2))
    check(insertion.mapping.map(oldNumberPosition) == Position(basis: 8, address: .number(path: numberPath, offset: 3)), "map a later caret through a digit insertion")
    do { try requireCurrent(oldNumberPosition, in: insertion.formula); fatalError("old position was accepted") }
    catch ProbeError.stale { print("PASS: reject stale basis after edit") }
    do {
        try requireCurrent(Position(basis: 7, address: .gap(path: [.item(0), .numerator], boundary: 99)), in: fixture)
        fatalError("out-of-range position was accepted")
    } catch ProbeError.invalid { print("PASS: reject invalid path boundary") }

    let incompleteNumber = try deleteDigit(at: Position(basis: 7, address: .number(path: [.item(0), .denominator, .item(1)], offset: 2)), in: fixture)
    check(try node(at: [.item(0), .denominator, .item(1)], in: incompleteNumber.formula.root) == .number(id: "n1dot", "1"), "backspace preserves numeric token and raw lexeme shape")
    let dotDeletion = try deleteDigit(at: Position(basis: 7, address: .number(path: [.item(0), .denominator, .item(1)], offset: 1)), in: fixture)
    check(try node(at: [.item(0), .denominator, .item(1)], in: dotDeletion.formula.root) == .number(id: "n1dot", "."), "backspace can leave and preserve an incomplete numeric lexeme")

    let sameParentSelection = Selection(
        anchor: Position(basis: 7, address: .gap(path: [.item(0), .numerator], boundary: 3)),
        focus: Position(basis: 7, address: .gap(path: [.item(0), .numerator], boundary: 1)))
    let sameParent = try replaceRange(sameParentSelection, in: [.item(0), .numerator], with: [.symbol(id: "z", "z")], formula: fixture)
    check(try node(at: [.item(0), .numerator], in: sameParent.formula.root) == .sequence(id: "num", [.symbol(id: "x", "x"), .symbol(id: "z", "z")]), "same-parent selection replacement preserves surrounding siblings")
    check(sameParent.caret.address == .gap(path: [.item(0), .numerator], boundary: 2), "selection replacement collapses at the inserted fragment")
    let mappedAfter = Position(basis: 7, address: .gap(path: [.item(0), .numerator], boundary: 3))
    check(sameParent.mapping.map(mappedAfter) == Position(basis: 8, address: .gap(path: [.item(0), .numerator], boundary: 2)), "map a caret after a replaced range")
    check(sameParent.mapping.map(sameParentSelection.anchor) == sameParent.caret && sameParent.mapping.map(sameParentSelection.focus) == sameParent.caret, "map both reversed selection endpoints to the replacement caret")
    do {
        let staleSelection = Selection(anchor: Position(basis: 6, address: sameParentSelection.anchor.address),
                                       focus: Position(basis: 6, address: sameParentSelection.focus.address))
        _ = try replaceRange(staleSelection, in: [.item(0), .numerator], with: [], formula: fixture)
        fatalError("stale selection was accepted")
    } catch ProbeError.stale { print("PASS: reject stale selection basis before range replacement") }

    let crossSelection = Selection(
        anchor: Position(basis: 7, address: .gap(path: [.item(0), .numerator], boundary: 1)),
        focus: Position(basis: 7, address: .gap(path: [.item(0), .denominator], boundary: 1)))
    let cross = try replaceAcrossFraction(crossSelection, fractionPath: [.item(0)], with: [], formula: fixture)
    check(try node(at: [.item(0), .numerator], in: cross.formula.root) == .sequence(id: "num", [.symbol(id: "x", "x")]), "cross-parent deletion trims numerator suffix")
    check(try node(at: [.item(0), .denominator], in: cross.formula.root) == .sequence(id: "den", [.number(id: "n1dot", "1.")]), "cross-parent deletion trims denominator prefix and retains branch")
    check(cross.caret.address == .gap(path: [.item(0), .numerator], boundary: 1), "cross-parent selection maps to its original anchor")
    check(cross.mapping.map(crossSelection.focus) == cross.caret, "cross-parent selection focus maps to the collapsed caret")
    let crossReplacement = try replaceAcrossFraction(crossSelection, fractionPath: [.item(0)],
                                                    with: [.symbol(id: "cross-z", "z")], formula: fixture)
    check(try node(at: [.item(0), .numerator], in: crossReplacement.formula.root) == .sequence(id: "num", [.symbol(id: "x", "x"), .symbol(id: "cross-z", "z")]), "cross-parent replacement inserts at the selection anchor")
    check(crossReplacement.caret.address == .gap(path: [.item(0), .numerator], boundary: 2), "cross-parent replacement maps caret after inserted content")

    let filled = try replacingNode(at: [.item(0), .denominator, .item(0)][...], in: fixture.root, with: .slot(id: "empty-root", role: "radicand", content: []))
    let nested = Formula(basis: 8, root: filled)
    let slotPath: [Step] = [.item(0), .denominator, .item(0), .slotContent]
    check(try node(at: slotPath, in: nested.root) == .sequence(id: "empty-root.content", []), "nested empty slot remains an addressable empty branch")
    check(try node(at: [.item(0), .denominator], in: nested.root) == .sequence(id: "den", [.slot(id: "empty-root", role: "radicand", content: []), .number(id: "n1dot", "1.")]), "editing another branch does not collapse the incomplete template")
    check(stops(in: nested.root).contains(.gap(path: slotPath, boundary: 0)), "empty nested root slot participates in logical caret traversal")
    let filledSlotRoot = try replacingNode(at: slotPath[...], in: nested.root, with: .sequence(id: "empty-root.content", [.symbol(id: "radicand-x", "x")]))
    check(try node(at: [.item(0), .denominator, .item(0)], in: filledSlotRoot) == .slot(id: "empty-root", role: "radicand", content: [.symbol(id: "radicand-x", "x")]), "filling a nested slot retains the slot node and role")

    let structuralSelection = Selection(anchor: Position(basis: 7, address: .gap(path: [], boundary: 0)),
                                        focus: Position(basis: 7, address: .gap(path: [], boundary: 1)))
    let contracted = try replaceRange(structuralSelection, in: [], with: [], formula: fixture)
    check(contracted.formula.root == .sequence(id: "root", [.power(id: "pow", base: .sequence(id: "base", [.symbol(id: "a", "a")]), exponent: .sequence(id: "exp", [.number(id: "exp2", "2")]))]), "deleting a selected structural child contracts its parent sequence")
    let fixtureStops = stops(in: fixture.root)
    check(fixtureStops.firstIndex(of: .gap(path: [.item(0), .numerator], boundary: 3))! < fixtureStops.firstIndex(of: .gap(path: [.item(0), .denominator], boundary: 0))!, "fraction navigation crosses from numerator into denominator")
    check(fixtureStops.firstIndex(of: .gap(path: [.item(1), .base], boundary: 1))! < fixtureStops.firstIndex(of: .gap(path: [.item(1), .exponent], boundary: 0))!, "power navigation crosses from base into exponent")
    let powerRange = Selection(anchor: Position(basis: 7, address: .gap(path: [.item(1), .base], boundary: 0)),
                               focus: Position(basis: 7, address: .gap(path: [.item(1), .exponent], boundary: 1)))
    let editedPowerRange = try applySelection(powerRange, in: fixture)
    check(try node(at: [.item(1)], in: editedPowerRange.formula.root) == .power(id: "pow", base: .sequence(id: "base", []), exponent: .sequence(id: "exp", [])), "base-to-superscript selection clears both branches while preserving the power shell")

    let matrix = Formula(basis: 2, root: .sequence(id: "mr", [.matrix(id: "m", cells: [
        MatrixCell(id: "c11", content: [.number(id: "m1", "1")]), MatrixCell(id: "c12", content: []),
        MatrixCell(id: "c21", content: [.symbol(id: "mX", "x")]), MatrixCell(id: "c22", content: [.number(id: "m4", "4")])
    ])]))
    let matrixStops = stops(in: matrix.root)
    let c12Start = Address.gap(path: [.item(0), .matrixCell("c12")], boundary: 0)
    let c21Start = Address.gap(path: [.item(0), .matrixCell("c21")], boundary: 0)
    check(matrixStops.firstIndex(of: c12Start)! < matrixStops.firstIndex(of: c21Start)!, "matrix caret traversal is row-major and reaches empty cells")
    let matrixInsertion = Selection(anchor: Position(basis: 2, address: .gap(path: [.item(0), .matrixCell("c12")], boundary: 0)),
                                    focus: Position(basis: 2, address: .gap(path: [.item(0), .matrixCell("c12")], boundary: 0)))
    let editedMatrix = try replaceRange(matrixInsertion, in: [.item(0), .matrixCell("c12")], with: [.symbol(id: "newCell", "q")], formula: matrix)
    check(try node(at: [.item(0), .matrixCell("c12")], in: editedMatrix.formula.root) == .sequence(id: "c12", [.symbol(id: "newCell", "q")]), "matrix cell edit preserves cell identity and matrix shape")

    let cases = Formula(basis: 3, root: .sequence(id: "cr", [.cases(id: "cases", rows: [
        CaseRow(id: "r1", value: [.symbol(id: "v1", "x")], condition: [.symbol(id: "c1x", "x"), .operation(id: "lt", "<"), .number(id: "c10", "0")]),
        CaseRow(id: "r2", value: [.number(id: "v2", "0")], condition: [.symbol(id: "otherwise", "otherwise")])
    ])]))
    let caseStops = stops(in: cases.root)
    let firstCondition = Address.gap(path: [.item(0), .caseCondition("r1")], boundary: 0)
    let secondValue = Address.gap(path: [.item(0), .caseValue("r2")], boundary: 0)
    check(caseStops.firstIndex(of: firstCondition)! < caseStops.firstIndex(of: secondValue)!, "cases traversal visits value then condition, row by row")
    let casesSelection = Selection(anchor: Position(basis: 3, address: .gap(path: [.item(0), .caseValue("r2")], boundary: 0)),
                                   focus: Position(basis: 3, address: .gap(path: [.item(0), .caseValue("r2")], boundary: 1)))
    let changedCases = try replaceRange(casesSelection, in: [.item(0), .caseValue("r2")], with: [.symbol(id: "v2x", "u")], formula: cases)
    check(try node(at: [.item(0), .caseValue("r2")], in: changedCases.formula.root) == .sequence(id: "r2.value", [.symbol(id: "v2x", "u")]), "cases row identity and condition survive value edit")

    let general = Formula(basis: 20, root: .sequence(id: "gRoot", [
        .symbol(id: "gPre", "p"),
        .fraction(id: "gFrac",
                  numerator: .sequence(id: "gNum", [.symbol(id: "gN0", "x"), .operation(id: "gPlus", "+"), .root(id: "gRadical", radicand: .sequence(id: "gRadicand", [.symbol(id: "gR0", "u"), .symbol(id: "gR1", "v")]))]),
                  denominator: .sequence(id: "gDen", [.symbol(id: "gD0", "y"), .symbol(id: "gD1", "z")])),
        .subscripted(id: "gSub", base: .sequence(id: "gSubBase", [.symbol(id: "gB", "a")]), index: .sequence(id: "gSubIndex", [.number(id: "gI", "2")])),
        .slot(id: "gSlot", role: "radicand", content: [.symbol(id: "gSlotValue", "t")]),
        .matrix(id: "gMatrix", cells: [MatrixCell(id: "gCellA", content: [.symbol(id: "gMA", "m")]), MatrixCell(id: "gCellB", content: [.symbol(id: "gMB", "n")])]),
        .cases(id: "gCases", rows: [
            CaseRow(id: "gRow1", value: [.symbol(id: "gV1", "f")], condition: [.symbol(id: "gC1", "x")]),
            CaseRow(id: "gRow2", value: [.symbol(id: "gV2", "g")], condition: [.symbol(id: "gC2", "otherwise")])
        ]),
        .symbol(id: "gPost", "q")
    ]))
    let gNumPath: [Step] = [.item(1), .numerator]
    let gDenPath: [Step] = [.item(1), .denominator]
    let outerToNested = Selection(anchor: Position(basis: 20, address: .gap(path: gNumPath, boundary: 1)),
                                  focus: Position(basis: 20, address: .gap(path: [], boundary: 1)))
    let normalized = try normalize(outerToNested, in: general)
    check(!normalized.isForward && normalized.lower == .gap(path: [], boundary: 1) && normalized.upper == .gap(path: gNumPath, boundary: 1), "normalize reversed sibling-to-nested selection in stable tree order")
    let siblingToNested = try applySelection(outerToNested, in: general)
    check(try node(at: gNumPath, in: siblingToNested.formula.root) == .sequence(id: "gNum", [.operation(id: "gPlus", "+"), .root(id: "gRadical", radicand: .sequence(id: "gRadicand", [.symbol(id: "gR0", "u"), .symbol(id: "gR1", "v")]))]), "sibling-to-nested selection trims only the selected numerator prefix")
    check(siblingToNested.mapping.map(Position(basis: 20, address: .gap(path: gDenPath, boundary: 1))) == Position(basis: 21, address: .gap(path: [.item(1), .denominator], boundary: 1)), "unselected denominator caret remains at its structurally identified position")

    let numeratorToDenominator = Selection(anchor: Position(basis: 20, address: .gap(path: gNumPath, boundary: 1)),
                                           focus: Position(basis: 20, address: .gap(path: gDenPath, boundary: 1)))
    let acrossBranches = try applySelection(numeratorToDenominator, in: general)
    check(try node(at: gNumPath, in: acrossBranches.formula.root) == .sequence(id: "gNum", [.symbol(id: "gN0", "x")]), "numerator-to-denominator deletion preserves the unselected numerator prefix")
    check(try node(at: gDenPath, in: acrossBranches.formula.root) == .sequence(id: "gDen", [.symbol(id: "gD1", "z")]), "numerator-to-denominator deletion trims the denominator prefix")
    check(acrossBranches.mapping.map(numeratorToDenominator.anchor) == acrossBranches.caret && acrossBranches.mapping.map(numeratorToDenominator.focus) == acrossBranches.caret, "both cross-branch endpoints collapse to one confirmed caret")
    let acrossReplacement = try applySelection(numeratorToDenominator, in: general, replacingWith: [.symbol(id: "gReplacement", "w")])
    check(try node(at: gNumPath, in: acrossReplacement.formula.root) == .sequence(id: "gNum", [.symbol(id: "gN0", "x"), .symbol(id: "gReplacement", "w")]), "cross-branch replacement inserts at the normalized lower endpoint")
    check(acrossReplacement.caret == Position(basis: 21, address: .gap(path: gNumPath, boundary: 2)), "cross-branch replacement caret follows the inserted fragment")

    let outerToRadicand = Selection(anchor: Position(basis: 20, address: .gap(path: [], boundary: 1)),
                                    focus: Position(basis: 20, address: .gap(path: [.item(1), .numerator, .item(2), .radicand], boundary: 1)))
    let nestedCut = try applySelection(outerToRadicand, in: general)
    check(try node(at: [.item(1), .numerator], in: nestedCut.formula.root) == .sequence(id: "gNum", [.root(id: "gRadical", radicand: .sequence(id: "gRadicand", [.symbol(id: "gR1", "v")]))]), "outer-sequence to deep-root selection preserves the partial root shell and unselected radicand suffix")
    check(try node(at: gDenPath, in: nestedCut.formula.root) == .sequence(id: "gDen", [.symbol(id: "gD0", "y"), .symbol(id: "gD1", "z")]), "crossing into a nested root leaves later fraction branches untouched")

    let subscriptSelection = Selection(anchor: Position(basis: 20, address: .gap(path: [.item(2), .base], boundary: 0)),
                                       focus: Position(basis: 20, address: .gap(path: [.item(2), .subscriptIndex], boundary: 1)))
    let subscriptEdit = try applySelection(subscriptSelection, in: general)
    check(try node(at: [.item(2), .base], in: subscriptEdit.formula.root) == .sequence(id: "gSubBase", []), "base-to-subscript range removes base content")
    check(try node(at: [.item(2), .subscriptIndex], in: subscriptEdit.formula.root) == .sequence(id: "gSubIndex", []), "base-to-subscript range follows deterministic branch order")

    let slotContentsSelection = Selection(anchor: Position(basis: 20, address: .gap(path: [.item(3), .slotContent], boundary: 0)),
                                          focus: Position(basis: 20, address: .gap(path: [.item(3), .slotContent], boundary: 1)))
    let emptiedSlot = try applySelection(slotContentsSelection, in: general)
    check(try node(at: [.item(3)], in: emptiedSlot.formula.root) == .slot(id: "gSlot", role: "radicand", content: []), "deleting slot contents preserves the incomplete slot and its role")
    let wholeSlotSelection = Selection(anchor: Position(basis: 20, address: .gap(path: [], boundary: 3)),
                                        focus: Position(basis: 20, address: .gap(path: [], boundary: 4)))
    let removedSlot = try applySelection(wholeSlotSelection, in: general)
    check(try node(at: [], in: removedSlot.formula.root) == .sequence(id: "gRoot", [
        .symbol(id: "gPre", "p"),
        .fraction(id: "gFrac", numerator: .sequence(id: "gNum", [.symbol(id: "gN0", "x"), .operation(id: "gPlus", "+"), .root(id: "gRadical", radicand: .sequence(id: "gRadicand", [.symbol(id: "gR0", "u"), .symbol(id: "gR1", "v")]))]), denominator: .sequence(id: "gDen", [.symbol(id: "gD0", "y"), .symbol(id: "gD1", "z")])),
        .subscripted(id: "gSub", base: .sequence(id: "gSubBase", [.symbol(id: "gB", "a")]), index: .sequence(id: "gSubIndex", [.number(id: "gI", "2")])),
        .matrix(id: "gMatrix", cells: [MatrixCell(id: "gCellA", content: [.symbol(id: "gMA", "m")]), MatrixCell(id: "gCellB", content: [.symbol(id: "gMB", "n")])]),
        .cases(id: "gCases", rows: [CaseRow(id: "gRow1", value: [.symbol(id: "gV1", "f")], condition: [.symbol(id: "gC1", "x")]), CaseRow(id: "gRow2", value: [.symbol(id: "gV2", "g")], condition: [.symbol(id: "gC2", "otherwise")])]),
        .symbol(id: "gPost", "q")
    ]), "selecting the slot wrapper removes the slot while preserving neighboring structure")

    let matrixSelection = Selection(anchor: Position(basis: 20, address: .gap(path: [.item(4), .matrixCell("gCellA")], boundary: 0)),
                                    focus: Position(basis: 20, address: .gap(path: [.item(4), .matrixCell("gCellB")], boundary: 1)))
    let matrixRange = try applySelection(matrixSelection, in: general)
    check(try node(at: [.item(4), .matrixCell("gCellA")], in: matrixRange.formula.root) == .sequence(id: "gCellA", []), "cross-cell selection clears the selected first cell content")
    check(try node(at: [.item(4), .matrixCell("gCellB")], in: matrixRange.formula.root) == .sequence(id: "gCellB", []), "cross-cell selection clears the selected second cell content")
    check(try node(at: [.item(4)], in: matrixRange.formula.root) == .matrix(id: "gMatrix", cells: [MatrixCell(id: "gCellA", content: []), MatrixCell(id: "gCellB", content: [])]), "matrix cell identities and shape survive a cross-cell edit")

    let crossCasesSelection = Selection(anchor: Position(basis: 20, address: .gap(path: [.item(5), .caseValue("gRow1")], boundary: 0)),
                                        focus: Position(basis: 20, address: .gap(path: [.item(5), .caseCondition("gRow2")], boundary: 1)))
    let casesRange = try applySelection(crossCasesSelection, in: general)
    check(try node(at: [.item(5)], in: casesRange.formula.root) == .cases(id: "gCases", rows: [CaseRow(id: "gRow1", value: [], condition: []), CaseRow(id: "gRow2", value: [], condition: [])]), "cases value-to-next-row condition selection follows row-major branch order and preserves row identity")

    let contractionFormula = Formula(basis: 30, root: .sequence(id: "contractRoot", [
        .symbol(id: "contractBefore", "a"),
        .fraction(id: "contractFraction", numerator: .sequence(id: "contractNum", [.root(id: "contractRootNode", radicand: .sequence(id: "contractRadicand", [.symbol(id: "contractInside", "x")]))]), denominator: .sequence(id: "contractDen", [.symbol(id: "contractDenValue", "y")])),
        .symbol(id: "contractAfter", "b")
    ]))
    let fullTemplateRange = Selection(anchor: Position(basis: 30, address: .gap(path: [], boundary: 1)), focus: Position(basis: 30, address: .gap(path: [], boundary: 2)))
    let contractedGeneral = try applySelection(fullTemplateRange, in: contractionFormula)
    check(contractedGeneral.formula.root == .sequence(id: "contractRoot", [.symbol(id: "contractBefore", "a"), .symbol(id: "contractAfter", "b")]), "selecting the complete fraction node contracts its parent sequence")
    check(contractedGeneral.caret == Position(basis: 31, address: .gap(path: [], boundary: 1)), "full-template deletion restores caret at the parent splice boundary")
    let removedChildPosition = Position(basis: 30, address: .gap(path: [.item(1), .numerator], boundary: 0))
    check(contractedGeneral.mapping.map(removedChildPosition) == contractedGeneral.caret, "positions inside a removed template collapse to the replacement boundary")
    check(contractedGeneral.mapping.map(Position(basis: 30, address: .gap(path: [], boundary: 3))) == Position(basis: 31, address: .gap(path: [], boundary: 2)), "position after contracted template uses the rebuilt parent-sequence boundary")

    let removePrecedingSibling = Selection(anchor: Position(basis: 20, address: .gap(path: [], boundary: 0)), focus: Position(basis: 20, address: .gap(path: [], boundary: 1)))
    let shiftedAncestor = try applySelection(removePrecedingSibling, in: general)
    let oldNestedCaret = Position(basis: 20, address: .gap(path: [.item(1), .numerator], boundary: 2))
    check(shiftedAncestor.mapping.map(oldNestedCaret) == Position(basis: 21, address: .gap(path: [.item(0), .numerator], boundary: 2)), "removing an ancestor's preceding sibling rebases a surviving nested path")
    let removeNumeratorSibling = Selection(anchor: Position(basis: 20, address: .gap(path: gNumPath, boundary: 1)), focus: Position(basis: 20, address: .gap(path: gNumPath, boundary: 2)))
    let shiftedDescendant = try applySelection(removeNumeratorSibling, in: general)
    let oldRadicandCaret = Position(basis: 20, address: .gap(path: [.item(1), .numerator, .item(2), .radicand], boundary: 1))
    check(shiftedDescendant.mapping.map(oldRadicandCaret) == Position(basis: 21, address: .gap(path: [.item(1), .numerator, .item(1), .radicand], boundary: 1)), "deleting a preceding sibling inside a branch rebases a deeper descendant path")
    check(shiftedDescendant.mapping.map(Position(basis: 19, address: oldNestedCaret.address)) == nil, "mapping rejects a stale source basis instead of guessing")
    check(shiftedDescendant.mapping.map(Position(basis: 20, address: .gap(path: [.item(99)], boundary: 0))) == nil, "mapping rejects an invalid source path instead of guessing")

    let numericFormula = Formula(basis: 40, root: .sequence(id: "numericRoot", [.number(id: "splitNumber", "1234")]))
    let numericRange = Selection(anchor: Position(basis: 40, address: .number(path: [.item(0)], offset: 1)),
                                 focus: Position(basis: 40, address: .number(path: [.item(0)], offset: 3)))
    let numericReplacement = try applySelection(numericRange, in: numericFormula, replacingWith: [.symbol(id: "splitSymbol", "x")])
    check(numericReplacement.formula.root == .sequence(id: "numericRoot", [.number(id: "splitNumber", "1"), .symbol(id: "splitSymbol", "x"), .number(id: "splitNumber.tail.41", "4")]), "leaf-local selection replaces a digit span while retaining both unselected numeric sides")
    check(numericReplacement.mapping.map(Position(basis: 40, address: .number(path: [.item(0)], offset: 0))) == Position(basis: 41, address: .number(path: [.item(0)], offset: 0)), "surviving numeric prefix offset maps to the prefix leaf")
    check(numericReplacement.mapping.map(Position(basis: 40, address: .number(path: [.item(0)], offset: 4))) == Position(basis: 41, address: .number(path: [.item(2)], offset: 1)), "surviving numeric suffix offset maps to the split tail leaf")
    check(numericReplacement.mapping.map(Position(basis: 40, address: .gap(path: [], boundary: 1))) == Position(basis: 41, address: .gap(path: [], boundary: 3)), "the old gap after a split numeric leaf maps after the complete replacement")
    check(numericReplacement.mapping.map(numericRange.anchor) == numericReplacement.caret && numericReplacement.mapping.map(numericRange.focus) == numericReplacement.caret, "numeric selection endpoints map to the inserted-fragment caret")
    check(mapsEveryOldPosition(siblingToNested.mapping) && mapsEveryOldPosition(acrossBranches.mapping) &&
          mapsEveryOldPosition(acrossReplacement.mapping) && mapsEveryOldPosition(nestedCut.mapping) &&
          mapsEveryOldPosition(editedPowerRange.mapping) && mapsEveryOldPosition(subscriptEdit.mapping) && mapsEveryOldPosition(emptiedSlot.mapping) &&
          mapsEveryOldPosition(removedSlot.mapping) && mapsEveryOldPosition(matrixRange.mapping) &&
          mapsEveryOldPosition(casesRange.mapping) && mapsEveryOldPosition(contractedGeneral.mapping) &&
          mapsEveryOldPosition(shiftedAncestor.mapping) && mapsEveryOldPosition(shiftedDescendant.mapping) &&
          mapsEveryOldPosition(numericReplacement.mapping),
          "all enumerated old positions either map to a valid survivor or collapse inside the edited range")

    let deep: Node = (0..<96).reversed().reduce(Node.sequence(id: "deep-seq", [.number(id: "deep-num", "123")])) { partial, i in
        .root(id: "root\(i)", radicand: .sequence(id: "branch\(i)", [partial]))
    }
    let deepFormula = Formula(basis: 11, root: deep)
    let seqPath = Array((0..<95).flatMap { _ in [Step.radicand, .item(0)] }) + [.radicand]
    let pathCandidate = PathPosition(basis: 11, path: seqPath, boundary: 0)
    var nodes: [String: Node] = [:]; allNodes(deepFormula.root, into: &nodes)
    var sequences: [String: [String]] = [:]; sequenceIDs(deepFormula.root, into: &sequences)
    let identities = identityIndex(sequences)
    let point = StructuralPoint(basis: 11, parentSequenceID: "branch95", leftID: nil, rightID: "deep-seq")
    let zipper = ZipperPosition(basis: 11, anchorNodeID: "deep-num", side: .before)
    let hybrid = HybridPosition(basis: 11, path: seqPath, boundary: 0, leftID: nil, rightID: "deep-seq")
    check(resolvePath(pathCandidate, in: deepFormula), "hierarchical path resolves a deeply nested caret")
    check(resolvePoint(point, formula: deepFormula, nodes: nodes, index: identities), "neighbor point resolves against an indexed immutable snapshot")
    check(resolveZipper(zipper, formula: deepFormula, index: identities), "stable-node zipper resolves through a revision-local index")
    check(resolveHybrid(hybrid, formula: deepFormula), "hybrid path plus neighbor anchors detects structural mismatch")
    let wrongAnchor = HybridPosition(basis: 11, path: seqPath, boundary: 0, leftID: nil, rightID: "wrong-node")
    check(!resolveHybrid(wrongAnchor, formula: deepFormula), "hybrid rejects a path whose neighbor identity disagrees")

    let iterations = 20_000
    func elapsed(_ body: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
    let pathMs = elapsed { for _ in 0..<iterations { _ = resolvePath(pathCandidate, in: deepFormula) } }
    let pointMs = elapsed { for _ in 0..<iterations { _ = resolvePoint(point, formula: deepFormula, nodes: nodes, index: identities) } }
    let zipperMs = elapsed { for _ in 0..<iterations { _ = resolveZipper(zipper, formula: deepFormula, index: identities) } }
    let hybridMs = elapsed { for _ in 0..<iterations { _ = resolveHybrid(hybrid, formula: deepFormula) } }
    let indexMs = elapsed { _ = identityIndex(sequences) }
    print(String(format: "TIMING warmed lookup, %d operations (ms): path %.3f; point %.3f; zipper %.3f; hybrid %.3f", iterations, pathMs, pointMs, zipperMs, hybridMs))
    print(String(format: "TIMING one-time identity index build (ms): %.3f", indexMs))
    print("NOTE: indexed lookup excludes this one-time O(n) build; this tiny synthetic deep tree is not a product benchmark.")
}

try main()
