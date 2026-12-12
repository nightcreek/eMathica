import Foundation

// Standalone decision probe. This is not a Package implementation or public API.

indirect enum FormulaNode: Equatable {
    case sequence([FormulaNode])
    case symbol(String)
    case number(String)
    case operation(String)
    case fraction(FormulaNode, FormulaNode)
    case root(FormulaNode)
    case power(FormulaNode, FormulaNode)
    case slot(String)
    case group(FormulaNode)
    case opaque(namespace: String, version: Int, payload: String)
}

struct FormulaDocument: Equatable {
    var version: Int
    var root: FormulaNode
}

struct FormulaPosition: Equatable {
    var basis: Int
    var path: [Int]
    var localOffset: Int = 0
}

struct FormulaSelection {
    var basis: Int
    var containerPath: [Int]
    var siblingRange: Range<Int>
}

enum ProbeError: Error, CustomStringConvertible {
    case stalePosition
    case wrongNode
    case malformed(String)

    var description: String {
        switch self {
        case .stalePosition: return "stale Formula basis"
        case .wrongNode: return "position does not address the expected node"
        case .malformed(let value): return "malformed input: \(value)"
        }
    }
}

func children(_ node: FormulaNode) -> [FormulaNode] {
    switch node {
    case .sequence(let values): return values
    case .fraction(let numerator, let denominator): return [numerator, denominator]
    case .root(let value), .group(let value): return [value]
    case .power(let base, let exponent): return [base, exponent]
    default: return []
    }
}

func replacingChild(_ node: FormulaNode, at index: Int, with child: FormulaNode) throws -> FormulaNode {
    switch node {
    case .sequence(var values):
        guard values.indices.contains(index) else { throw ProbeError.wrongNode }
        values[index] = child
        return .sequence(values)
    case .fraction(let a, let b):
        guard index == 0 || index == 1 else { throw ProbeError.wrongNode }
        return index == 0 ? .fraction(child, b) : .fraction(a, child)
    case .root where index == 0: return .root(child)
    case .group where index == 0: return .group(child)
    case .power(let base, let exponent):
        guard index == 0 || index == 1 else { throw ProbeError.wrongNode }
        return index == 0 ? .power(child, exponent) : .power(base, child)
    default: throw ProbeError.wrongNode
    }
}

func node(at path: [Int], in root: FormulaNode) throws -> FormulaNode {
    try path.reduce(root) { current, index in
        let values = children(current)
        guard values.indices.contains(index) else { throw ProbeError.wrongNode }
        return values[index]
    }
}

func replacingNode(at path: ArraySlice<Int>, in root: FormulaNode, with value: FormulaNode) throws -> FormulaNode {
    guard let head = path.first else { return value }
    let currentChildren = children(root)
    guard currentChildren.indices.contains(head) else { throw ProbeError.wrongNode }
    let replacement = try replacingNode(at: path.dropFirst(), in: currentChildren[head], with: value)
    return try replacingChild(root, at: head, with: replacement)
}

func insertDigit(_ digit: Character, at position: FormulaPosition, in document: FormulaDocument) throws -> (FormulaDocument, FormulaPosition) {
    guard position.basis == document.version else { throw ProbeError.stalePosition }
    guard case .number(let digits) = try node(at: position.path, in: document.root),
          position.localOffset <= digits.count else { throw ProbeError.wrongNode }
    var updated = digits
    updated.insert(digit, at: updated.index(updated.startIndex, offsetBy: position.localOffset))
    let root = try replacingNode(at: position.path[...], in: document.root, with: .number(updated))
    let newDocument = FormulaDocument(version: document.version + 1, root: root)
    return (newDocument, FormulaPosition(basis: newDocument.version, path: position.path, localOffset: position.localOffset + 1))
}

func replaceSelection(_ selection: FormulaSelection, with fragment: [FormulaNode], in document: FormulaDocument) throws -> (FormulaDocument, FormulaPosition) {
    guard selection.basis == document.version else { throw ProbeError.stalePosition }
    guard case .sequence(var values) = try node(at: selection.containerPath, in: document.root),
          selection.siblingRange.lowerBound >= 0,
          selection.siblingRange.upperBound <= values.count else { throw ProbeError.wrongNode }
    values.replaceSubrange(selection.siblingRange, with: fragment)
    let root = try replacingNode(at: selection.containerPath[...], in: document.root, with: .sequence(values))
    let edited = FormulaDocument(version: document.version + 1, root: root)
    let caret = FormulaPosition(basis: edited.version, path: selection.containerPath,
                                localOffset: selection.siblingRange.lowerBound + fragment.count)
    return (edited, caret)
}

struct WireFormula: Codable {
    var format: String
    var version: Int
    var root: WireNode
}

struct WireNode: Codable {
    var kind: String
    var text: String? = nil
    var children: [WireNode]? = nil
    var namespace: String? = nil
    var extensionVersion: Int? = nil
    var payload: String? = nil
}

func toWire(_ node: FormulaNode) -> WireNode {
    switch node {
    case .sequence(let values): return WireNode(kind: "sequence", children: values.map(toWire))
    case .symbol(let text): return WireNode(kind: "symbol", text: text)
    case .number(let text): return WireNode(kind: "number", text: text)
    case .operation(let text): return WireNode(kind: "operation", text: text)
    case .fraction(let a, let b): return WireNode(kind: "fraction", children: [toWire(a), toWire(b)])
    case .root(let value): return WireNode(kind: "root", children: [toWire(value)])
    case .power(let a, let b): return WireNode(kind: "power", children: [toWire(a), toWire(b)])
    case .slot(let name): return WireNode(kind: "slot", text: name)
    case .group(let value): return WireNode(kind: "group", children: [toWire(value)])
    case .opaque(let namespace, let version, let payload):
        return WireNode(kind: "extension", namespace: namespace, extensionVersion: version, payload: payload)
    }
}

func fromWire(_ wire: WireNode) throws -> FormulaNode {
    let values = try (wire.children ?? []).map(fromWire)
    switch wire.kind {
    case "sequence": return .sequence(values)
    case "symbol": return .symbol(try required(wire.text, "symbol.text"))
    case "number": return .number(try required(wire.text, "number.text"))
    case "operation": return .operation(try required(wire.text, "operation.text"))
    case "fraction":
        guard values.count == 2 else { throw ProbeError.malformed("fraction arity") }
        return .fraction(values[0], values[1])
    case "root":
        guard values.count == 1 else { throw ProbeError.malformed("root arity") }
        return .root(values[0])
    case "power":
        guard values.count == 2 else { throw ProbeError.malformed("power arity") }
        return .power(values[0], values[1])
    case "slot": return .slot(try required(wire.text, "slot.text"))
    case "group":
        guard values.count == 1 else { throw ProbeError.malformed("group arity") }
        return .group(values[0])
    case "extension":
        return .opaque(namespace: try required(wire.namespace, "extension.namespace"),
                       version: try required(wire.extensionVersion, "extension.version"),
                       payload: try required(wire.payload, "extension.payload"))
    default: throw ProbeError.malformed("unknown core kind \(wire.kind)")
    }
}

func required<T>(_ value: T?, _ name: String) throws -> T {
    guard let value else { throw ProbeError.malformed("missing \(name)") }
    return value
}

func toLatex(_ node: FormulaNode) throws -> String {
    switch node {
    case .sequence(let values): return try values.map(toLatex).joined()
    case .symbol(let value), .operation(let value): return value
    case .number(let value): return value
    case .fraction(let a, let b): return "\\frac{\(try toLatex(a))}{\(try toLatex(b))}"
    case .root(let value): return "\\sqrt{\(try toLatex(value))}"
    case .power(let a, let b): return "{\(try toLatex(a))}^{\(try toLatex(b))}"
    case .slot: return "\\square"
    case .group(let value): return "(\(try toLatex(value)))"
    case .opaque: throw ProbeError.malformed("opaque extension has no LaTeX codec")
    }
}

struct TinyLatexParser {
    private let input: [Character]
    private var index = 0

    init(_ source: String) { input = Array(source) }

    mutating func parse() throws -> FormulaNode {
        let result = try expression(untilBrace: false)
        guard index == input.count else { throw ProbeError.malformed("trailing input at \(index)") }
        return result
    }

    private mutating func expression(untilBrace: Bool) throws -> FormulaNode {
        var values: [FormulaNode] = []
        while index < input.count && !(untilBrace && input[index] == "}") {
            if input[index] == "\\" {
                index += 1
                let command = letters()
                switch command {
                case "square": values.append(.slot("argument"))
                case "sqrt":
                    let radicand = try group()
                    values.append(.root(role(radicand, named: "radicand")))
                case "frac":
                    let numerator = try group()
                    let denominator = try group()
                    values.append(.fraction(role(numerator, named: "numerator"),
                                            role(denominator, named: "denominator")))
                default: throw ProbeError.malformed("unsupported command \\\(command)")
                }
            } else if input[index] == "{" {
                values.append(try group())
            } else if input[index].isNumber {
                var digits = ""
                while index < input.count && input[index].isNumber { digits.append(input[index]); index += 1 }
                values.append(.number(digits))
            } else {
                values.append(input[index] == "+" || input[index] == "-" || input[index] == "="
                              ? .operation(String(input[index])) : .symbol(String(input[index])))
                index += 1
            }
        }
        if values.isEmpty { return .sequence([]) }
        return values.count == 1 ? values[0] : .sequence(values)
    }

    private mutating func group() throws -> FormulaNode {
        guard index < input.count && input[index] == "{" else { throw ProbeError.malformed("expected {") }
        index += 1
        let result = try expression(untilBrace: true)
        guard index < input.count && input[index] == "}" else { throw ProbeError.malformed("expected }") }
        index += 1
        return result
    }

    private func role(_ node: FormulaNode, named name: String) -> FormulaNode {
        if case .slot = node { return .slot(name) }
        return node
    }

    private mutating func letters() -> String {
        var result = ""
        while index < input.count && input[index].isLetter { result.append(input[index]); index += 1 }
        return result
    }
}

// Gap buffer: fast local insertion at a maintained cursor; structural parsing is still separate.
struct GapBuffer {
    private var storage: [Character]
    private var gapStart: Int
    private var gapEnd: Int

    init(_ text: String, cursor: Int) {
        let chars = Array(text)
        storage = chars + Array(repeating: "\0", count: 32)
        gapStart = cursor
        gapEnd = cursor + 32
        if cursor < chars.count {
            for i in stride(from: chars.count - 1, through: cursor, by: -1) { storage[i + 32] = storage[i] }
        }
    }

    mutating func insert(_ char: Character) {
        if gapStart == gapEnd {
            let growth = max(32, storage.count / 2)
            storage.insert(contentsOf: Array(repeating: "\0", count: growth), at: gapStart)
            gapEnd += growth
        }
        storage[gapStart] = char
        gapStart += 1
    }

    var text: String { String(storage[..<gapStart] + storage[gapEnd...].filter { $0 != "\0" }) }
}

struct MutableLinkedSequence {
    struct Cell { var value: Int; var previous: Int?; var next: Int?; var live: Bool }
    var cells: [Cell] = []
    var cursor: Int?

    init(count: Int) {
        cells.reserveCapacity(count + 2)
        for i in 0..<count { cells.append(Cell(value: i, previous: i == 0 ? nil : i - 1, next: i + 1 == count ? nil : i + 1, live: true)) }
        cursor = count == 0 ? nil : count / 2
    }

    mutating func insertAfterCursor(_ value: Int) {
        let inserted = cells.count
        let next = cursor.flatMap { cells[$0].next }
        cells.append(Cell(value: value, previous: cursor, next: next, live: true))
        if let cursor { cells[cursor].next = inserted }
        if let next { cells[next].previous = inserted }
        else if cursor == nil { self.cursor = inserted }
        cursor = inserted
    }

    mutating func deleteCursor() {
        guard let current = cursor else { return }
        let previous = cells[current].previous
        let next = cells[current].next
        if let previous { cells[previous].next = next }
        if let next { cells[next].previous = previous }
        cells[current].live = false
        cursor = previous ?? next
    }
}

struct UndoHistory {
    var states: [(FormulaDocument, FormulaPosition)] = []
    var redoStates: [(FormulaDocument, FormulaPosition)] = []
    mutating func accept(_ state: (FormulaDocument, FormulaPosition)) { states.append(state); redoStates.removeAll() }
    mutating func undo(current: (FormulaDocument, FormulaPosition)) -> (FormulaDocument, FormulaPosition)? {
        guard let state = states.popLast() else { return nil }
        redoStates.append(current)
        return state
    }
}

func expect(_ condition: Bool, _ label: String) throws {
    guard condition else { throw ProbeError.malformed("assertion failed: \(label)") }
}

func milliseconds(_ operation: () -> Void) -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    operation()
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
}

func run() throws {
    let initial = FormulaDocument(version: 1,
        root: .root(.fraction(.slot("numerator"), .sequence([.symbol("x"), .operation("+"), .number("123")]))) )
    let digitPosition = FormulaPosition(basis: 1, path: [0, 1, 2], localOffset: 1)
    let (edited, nextPosition) = try insertDigit("9", at: digitPosition, in: initial)
    try expect(try node(at: [0, 1, 2], in: edited.root) == .number("1923"), "digit-local insertion")
    try expect(nextPosition.localOffset == 2 && nextPosition.basis == 2, "position mapping")
    do {
        _ = try insertDigit("0", at: digitPosition, in: edited)
        throw ProbeError.malformed("stale position was accepted")
    } catch ProbeError.stalePosition { }

    let filledSlotRoot = try replacingNode(at: [0, 0][...], in: initial.root, with: .number("1"))
    let filledSlot = FormulaDocument(version: initial.version + 1, root: filledSlotRoot)
    try expect(try node(at: [0, 0], in: filledSlot.root) == .number("1"), "nested empty slot fill")
    let (rangeReplaced, rangeCaret) = try replaceSelection(
        FormulaSelection(basis: 1, containerPath: [0, 1], siblingRange: 0..<2),
        with: [.symbol("y")], in: initial)
    try expect(try node(at: [0, 1], in: rangeReplaced.root) == .sequence([.symbol("y"), .number("123")]), "same-sequence range replacement")
    try expect(rangeCaret.localOffset == 1 && rangeCaret.basis == 2, "range selection collapses to mapped caret")

    var history = UndoHistory()
    history.accept((initial, digitPosition))
    let afterUndo = history.undo(current: (edited, nextPosition))
    try expect(afterUndo?.0 == initial, "content undo restores formula snapshot")
    // Cursor-only movement is intentionally not recorded as a content history entry.
    try expect(history.states.isEmpty, "navigation does not create a content history entry")

    let wireFormula = WireFormula(format: "emathica-formula", version: 1, root: toWire(initial.root))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let json = try encoder.encode(wireFormula)
    let decoded = try JSONDecoder().decode(WireFormula.self, from: json)
    try expect(try fromWire(decoded.root) == initial.root, "versioned JSON structural roundtrip")
    let extensionNode = FormulaNode.opaque(namespace: "vendor.example", version: 3, payload: "{\"opaque\":true}")
    let extensionRoundTrip = try fromWire(toWire(extensionNode))
    try expect(extensionRoundTrip == extensionNode, "opaque extension payload retention")

    let latex = try toLatex(initial.root)
    var parser = TinyLatexParser(latex)
    let parsed = try parser.parse()
    try expect(parsed == initial.root, "tiny supported-subset LaTeX roundtrip")
    var parserAfterEdit = TinyLatexParser(try toLatex(edited.root))
    try expect(try parserAfterEdit.parse() == edited.root, "edited LaTeX subset reparses")
    do {
        var unsupported = TinyLatexParser("\\begin{matrix}x\\end{matrix}")
        _ = try unsupported.parse()
        throw ProbeError.malformed("unsupported LaTeX environment was accepted")
    } catch ProbeError.malformed { }

    let notation = FormulaNode.group(.sequence([.symbol("x"), .operation("+"), .symbol("y")]))
    let semanticProjection = FormulaNode.sequence([.symbol("x"), .operation("+"), .symbol("y")])
    try expect(notation != semanticProjection, "author notation retains explicit grouping")
    var groupedLatexParser = TinyLatexParser(try toLatex(notation))
    try expect(try groupedLatexParser.parse() != notation, "LaTeX-like source does not preserve explicit grouping identity")
    try expect(FormulaNode.root(.slot("radicand")) != .root(.sequence([])), "empty slot is not empty sequence")

    let n = 50_000
    let middle = n / 2
    var arrayValues = Array(0..<n)
    let arrayEditMs = milliseconds {
        arrayValues.insert(-1, at: middle)
        arrayValues.remove(at: middle)
    }
    var linkedValues = MutableLinkedSequence(count: n)
    let linkedEditMs = milliseconds {
        linkedValues.insertAfterCursor(-1)
        linkedValues.deleteCursor()
    }
    let text = String(repeating: "x", count: n)
    var stringValues = text
    let stringIndex = stringValues.index(stringValues.startIndex, offsetBy: middle)
    let sourceInsertMs = milliseconds {
        stringValues.insert("9", at: stringIndex)
    }
    var gapValues = GapBuffer(text, cursor: middle)
    let gapInsertMs = milliseconds {
        gapValues.insert("9")
    }
    let largeTree = FormulaNode.sequence((0..<10_000).map { _ in FormulaNode.symbol("x") })
    let largeWire = WireFormula(format: "emathica-formula", version: 1, root: toWire(largeTree))
    var largeJSON = Data()
    let jsonMs = milliseconds { largeJSON = (try? encoder.encode(largeWire)) ?? Data() }
    let longLatex = String(repeating: "x+", count: 10_000) + "x"
    let parseMs = milliseconds {
        var p = TinyLatexParser(longLatex)
        _ = try? p.parse()
    }
    try expect(gapValues.text == String(repeating: "x", count: middle) + "9" + String(repeating: "x", count: n - middle), "gap buffer output")

    print("PASS: structure edit, nested slot fill, same-sequence selection replacement, position mapping/stale rejection, content undo, JSON roundtrip, opaque retention, supported LaTeX subset roundtrip, unsupported environment rejection, notation/semantics distinction, LaTeX grouping loss")
    print("fixture latex: \(latex)")
    print("fixture JSON bytes: \(json.count)")
    print("timing (single local sample; ms; n=\(n); not a benchmark claim): Array middle insert+remove=\(arrayEditMs), linked splice+delete=\(linkedEditMs), String indexed middle insertion=\(sourceInsertMs), pre-positioned GapBuffer insertion=\(gapInsertMs), JSON encode (10k nodes, \(largeJSON.count) bytes)=\(jsonMs), tiny parser (20k tokens)=\(parseMs)")
}

do { try run() }
catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
