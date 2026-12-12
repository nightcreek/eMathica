import Foundation

// Isolated exchange-format comparison. These codecs are experimental probes,
// not product codecs, Package APIs, or a complete TeX implementation.

struct MatrixCell: Equatable {
    var id: String
    var value: Formula
}

struct CaseRow: Equatable {
    var id: String
    var value: Formula
    var condition: Formula
}

indirect enum Formula: Equatable {
    case sequence([Formula])
    case symbol(String)
    case number(String)
    case operation(String)
    case fraction(Formula, Formula)
    case root(Formula)
    case subscripted(Formula, Formula)
    case superscripted(Formula, Formula)
    case group(String, String, Formula)
    case slot(String)
    case incomplete(String, Formula)
    case matrix([[MatrixCell]])
    case cases([CaseRow])
    case opaque(namespace: String, version: Int, payload: String)
}

struct SemanticSnapshot: Equatable {
    var sourceBasis: String
    var resultKind: String
    var symbolDeclarationID: String
}

struct DecodedExchange: Equatable {
    var formula: Formula
    var semantics: SemanticSnapshot?
    var normalizedVersion: Int
}

enum CodecError: Error, CustomStringConvertible {
    case malformed(String)
    case unsupportedVersion(Int)
    case unsupportedNode(String)

    var description: String {
        switch self {
        case .malformed(let s): return "malformed: \(s)"
        case .unsupportedVersion(let v): return "unsupported version: \(v)"
        case .unsupportedNode(let k): return "unsupported node: \(k)"
        }
    }
}

func countNodes(_ node: Formula) -> Int {
    switch node {
    case .sequence(let values): return 1 + values.reduce(0) { $0 + countNodes($1) }
    case .fraction(let a, let b), .subscripted(let a, let b), .superscripted(let a, let b): return 1 + countNodes(a) + countNodes(b)
    case .root(let value), .group(_, _, let value), .incomplete(_, let value): return 1 + countNodes(value)
    case .matrix(let rows): return 1 + rows.flatMap { $0 }.reduce(0) { $0 + 1 + countNodes($1.value) }
    case .cases(let rows): return 1 + rows.reduce(0) { $0 + 1 + countNodes($1.value) + countNodes($1.condition) }
    default: return 1
    }
}

// MARK: tagged structure encoding

struct TaggedEnvelope: Codable {
    var format: String
    var version: Int
    var root: TaggedNode
    var semantics: TaggedSemantics? = nil
}

struct TaggedSemantics: Codable {
    var kind: String
    var sourceBasis: String
    var resultKind: String
    var symbolDeclarationID: String
}

struct TaggedNode: Codable {
    var kind: String
    var text: String? = nil
    var attributes: [String: String] = [:]
    var children: [TaggedNode] = []
}

func tagged(_ value: Formula) -> TaggedNode {
    switch value {
    case .sequence(let values): return TaggedNode(kind: "sequence", children: values.map(tagged))
    case .symbol(let text): return TaggedNode(kind: "symbol", text: text)
    case .number(let text): return TaggedNode(kind: "number", text: text)
    case .operation(let text): return TaggedNode(kind: "operation", text: text)
    case .fraction(let a, let b): return TaggedNode(kind: "fraction", children: [tagged(a), tagged(b)])
    case .root(let child): return TaggedNode(kind: "root", children: [tagged(child)])
    case .subscripted(let base, let sub): return TaggedNode(kind: "subscript", children: [tagged(base), tagged(sub)])
    case .superscripted(let base, let sup): return TaggedNode(kind: "superscript", children: [tagged(base), tagged(sup)])
    case .group(let open, let close, let child): return TaggedNode(kind: "group", attributes: ["open": open, "close": close], children: [tagged(child)])
    case .slot(let role): return TaggedNode(kind: "slot", text: role)
    case .incomplete(let reason, let child): return TaggedNode(kind: "incomplete", text: reason, children: [tagged(child)])
    case .matrix(let rows):
        let cells = rows.flatMap { $0 }.map { TaggedNode(kind: "cell", text: $0.id, children: [tagged($0.value)]) }
        return TaggedNode(kind: "matrix", attributes: ["rows": "\(rows.count)", "columns": "\(rows.first?.count ?? 0)"], children: cells)
    case .cases(let rows):
        let values = rows.map { TaggedNode(kind: "caseRow", text: $0.id, children: [tagged($0.value), tagged($0.condition)]) }
        return TaggedNode(kind: "cases", children: values)
    case .opaque(let namespace, let version, let payload):
        return TaggedNode(kind: "extension", text: payload, attributes: ["namespace": namespace, "version": "\(version)"])
    }
}

func untagged(_ value: TaggedNode, version: Int) throws -> Formula {
    let children = value.kind == "matrix" || value.kind == "cases"
        ? [] : try value.children.map { try untagged($0, version: version) }
    func arity(_ expected: Int) throws {
        guard children.count == expected else { throw CodecError.malformed("\(value.kind) arity") }
    }
    switch value.kind {
    case "sequence": return .sequence(children)
    case "symbol": return .symbol(try required(value.text, "symbol.text"))
    case "number": return .number(try required(value.text, "number.text"))
    case "operation": return .operation(try required(value.text, "operation.text"))
    case "fraction": try arity(2); return .fraction(children[0], children[1])
    case "root": try arity(1); return .root(children[0])
    case "subscript": try arity(2); return .subscripted(children[0], children[1])
    case "superscript": try arity(2); return .superscripted(children[0], children[1])
    case "group":
        try arity(1)
        return .group(try required(value.attributes["open"], "group.open"),
                      try required(value.attributes["close"], "group.close"), children[0])
    case "slot": return .slot(try required(value.text, "slot.text"))
    case "empty" where version == 0: return .slot(try required(value.text, "empty.role"))
    case "incomplete": try arity(1); return .incomplete(try required(value.text, "incomplete.reason"), children[0])
    case "matrix":
        let rows = Int(try required(value.attributes["rows"], "matrix.rows")) ?? -1
        let columns = Int(try required(value.attributes["columns"], "matrix.columns")) ?? -1
        guard rows >= 0, columns >= 0, rows * columns == value.children.count else { throw CodecError.malformed("matrix dimensions") }
        var matrix = Array(repeating: [MatrixCell](), count: rows)
        for index in 0..<value.children.count {
            let cell = value.children[index]
            guard cell.kind == "cell", cell.children.count == 1 else { throw CodecError.malformed("matrix cell") }
            matrix[index / max(columns, 1)].append(MatrixCell(id: try required(cell.text, "cell.id"), value: try untagged(cell.children[0], version: version)))
        }
        return .matrix(matrix)
    case "cases":
        var rows: [CaseRow] = []
        for child in value.children {
            guard child.kind == "caseRow", child.children.count == 2 else { throw CodecError.malformed("case row") }
            rows.append(CaseRow(id: try required(child.text, "case.id"),
                                value: try untagged(child.children[0], version: version),
                                condition: try untagged(child.children[1], version: version)))
        }
        return .cases(rows)
    case "extension":
        return .opaque(namespace: try required(value.attributes["namespace"], "extension.namespace"),
                       version: Int(try required(value.attributes["version"], "extension.version")) ?? -1,
                       payload: try required(value.text, "extension.payload"))
    default: throw CodecError.unsupportedNode(value.kind)
    }
}

func required<T>(_ value: T?, _ field: String) throws -> T {
    guard let value else { throw CodecError.malformed("missing \(field)") }
    return value
}

func encodeTagged(_ value: Formula, semantics: SemanticSnapshot? = nil, version: Int = 1) throws -> Data {
    let root: TaggedNode
    if version == 0, case .slot(let role) = value { root = TaggedNode(kind: "empty", text: role) }
    else { root = tagged(value) }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let semantic = semantics.map { TaggedSemantics(kind: "symbolReference", sourceBasis: $0.sourceBasis,
                                                   resultKind: $0.resultKind, symbolDeclarationID: $0.symbolDeclarationID) }
    return try encoder.encode(TaggedEnvelope(format: "emathica-formula", version: version, root: root, semantics: semantic))
}

func decodeTagged(_ data: Data) throws -> DecodedExchange {
    let envelope = try JSONDecoder().decode(TaggedEnvelope.self, from: data)
    guard envelope.format == "emathica-formula", envelope.version == 0 || envelope.version == 1 else {
        throw CodecError.unsupportedVersion(envelope.version)
    }
    let semantic: SemanticSnapshot?
    if let wire = envelope.semantics {
        guard wire.kind == "symbolReference" else { throw CodecError.unsupportedNode("semantic.\(wire.kind)") }
        semantic = SemanticSnapshot(sourceBasis: wire.sourceBasis, resultKind: wire.resultKind, symbolDeclarationID: wire.symbolDeclarationID)
    } else { semantic = nil }
    return DecodedExchange(formula: try untagged(envelope.root, version: envelope.version), semantics: semantic, normalizedVersion: 1)
}

// MARK: LaTeX-like text codec support

func escapeText(_ value: String) -> String {
    value.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "{", with: "\\{")
        .replacingOccurrences(of: "}", with: "\\}")
}

func base64(_ value: String) -> String { Data(value.utf8).base64EncodedString() }
func unbase64(_ value: String) throws -> String {
    guard let data = Data(base64Encoded: value), let text = String(data: data, encoding: .utf8) else { throw CodecError.malformed("base64 text") }
    return text
}

func standardLatex(_ value: Formula, semantics: SemanticSnapshot? = nil, version: Int = 1) throws -> String {
    let body = try standardNode(value, version: version)
    let semantic = semantics.map {
        "\\eSemanticProjection{\(escapeText($0.sourceBasis))}{\(escapeText($0.resultKind))}{\\eSymbolRef{\(escapeText($0.symbolDeclarationID))}}"
    } ?? ""
    return "\\eMathicaVersion{\(version)}" + body + semantic
}

func standardNode(_ value: Formula, version: Int = 1) throws -> String {
    switch value {
    case .sequence(let values): return try values.map { try standardNode($0, version: version) }.joined()
    case .symbol(let text):
        guard text.count == 1 else { return "\\eSymbol{\(escapeText(text))}" }
        return text
    case .number(let text): return text
    case .operation(let text): return text
    case .fraction(let a, let b): return "\\frac{\(try standardNode(a, version: version))}{\(try standardNode(b, version: version))}"
    case .root(let child): return "\\sqrt{\(try standardNode(child, version: version))}"
    case .subscripted(let base, let sub): return "{\(try standardNode(base, version: version))}_{\(try standardNode(sub, version: version))}"
    case .superscripted(let base, let sup): return "{\(try standardNode(base, version: version))}^{\(try standardNode(sup, version: version))}"
    case .group(let open, let close, let child): return "\\left\(open)\(try standardNode(child, version: version))\\right\(close)"
    case .slot(let role): return version == 0 ? "\\eEmpty{\(escapeText(role))}" : "\\eSlot{\(escapeText(role))}"
    case .incomplete(let reason, let child): return "\\eIncomplete{\(escapeText(reason))}{\(try standardNode(child, version: version))}"
    case .matrix(let rows):
        let body = try rows.map { row in
            try row.map { "\\eCell{\(escapeText($0.id))}{\(try standardNode($0.value, version: version))}" }.joined(separator: "&")
        }.joined(separator: "\\\\")
        return "\\begin{matrix}\(body)\\end{matrix}"
    case .cases(let rows):
        let body = try rows.map { row in
            "\\eCase{\(escapeText(row.id))}{\(try standardNode(row.value, version: version))}{\(try standardNode(row.condition, version: version))}"
        }.joined(separator: "\\\\")
        return "\\begin{cases}\(body)\\end{cases}"
    case .opaque(let namespace, let extVersion, let payload):
        return "\\eOpaque{\(escapeText(namespace))}{\(extVersion)}{\(base64(payload))}"
    }
}

func customLatex(_ value: Formula, semantics: SemanticSnapshot? = nil, version: Int = 1) throws -> String {
    let body = "\\emFormula{\(version)}{\(try customNode(value, version: version))}"
    let semantic = semantics.map {
        "\\emSemanticProjection{\(escapeText($0.sourceBasis))}{\(escapeText($0.resultKind))}{\\emSymbolRef{\(escapeText($0.symbolDeclarationID))}}"
    } ?? ""
    return body + semantic
}

func customNode(_ value: Formula, version: Int = 1) throws -> String {
    switch value {
    case .sequence(let values): return "\\emSeq{\(try values.map { try customNode($0, version: version) }.joined())}"
    case .symbol(let text): return "\\emSymbol{\(escapeText(text))}"
    case .number(let text): return "\\emNumber{\(escapeText(text))}"
    case .operation(let text): return "\\emOp{\(escapeText(text))}"
    case .fraction(let a, let b): return "\\emFrac{\(try customNode(a, version: version))}{\(try customNode(b, version: version))}"
    case .root(let child): return "\\emRoot{\(try customNode(child, version: version))}"
    case .subscripted(let base, let sub): return "\\emSub{\(try customNode(base, version: version))}{\(try customNode(sub, version: version))}"
    case .superscripted(let base, let sup): return "\\emSup{\(try customNode(base, version: version))}{\(try customNode(sup, version: version))}"
    case .group(let open, let close, let child): return "\\emGroup{\(escapeText(open))}{\(escapeText(close))}{\(try customNode(child, version: version))}"
    case .slot(let role): return version == 0 ? "\\emHole{\(escapeText(role))}" : "\\emSlot{\(escapeText(role))}"
    case .incomplete(let reason, let child): return "\\emIncomplete{\(escapeText(reason))}{\(try customNode(child, version: version))}"
    case .matrix(let rows):
        let columns = rows.first?.count ?? 0
        var cells = ""
        for (rowIndex, row) in rows.enumerated() {
            for (columnIndex, cell) in row.enumerated() {
                cells += "\\emCell{\(rowIndex)}{\(columnIndex)}{\(escapeText(cell.id))}{\(try customNode(cell.value, version: version))}"
            }
        }
        return "\\emMatrix{\(rows.count)}{\(columns)}{\(cells)}"
    case .cases(let rows):
        var body = ""
        for row in rows {
            body += "\\emCase{\(escapeText(row.id))}{\(try customNode(row.value, version: version))}{\(try customNode(row.condition, version: version))}"
        }
        return "\\emCases{\(rows.count)}{\(body)}"
    case .opaque(let namespace, let extVersion, let payload):
        return "\\emOpaque{\(escapeText(namespace))}{\(extVersion)}{\(base64(payload))}"
    }
}

struct TextParser {
    enum Dialect { case standard, custom }
    private var input: [Character]
    private var index = 0
    private let dialect: Dialect
    private var version = 1

    init(_ source: String, dialect: Dialect) { self.input = Array(source); self.dialect = dialect }

    mutating func parse() throws -> DecodedExchange {
        switch dialect {
        case .standard:
            guard try command() == "eMathicaVersion" else { throw CodecError.malformed("missing version marker") }
            version = Int(try rawGroup()) ?? -1
            try checkVersion()
            let result = try expression(untilBrace: false, untilRight: false)
            let semantics = try parseSemanticProjection(commandName: "eSemanticProjection", referenceCommand: "eSymbolRef")
            guard index == input.count else { throw CodecError.malformed("trailing source") }
            return DecodedExchange(formula: result, semantics: semantics, normalizedVersion: 1)
        case .custom:
            guard try command() == "emFormula" else { throw CodecError.malformed("missing emFormula wrapper") }
            version = Int(try rawGroup()) ?? -1
            try checkVersion()
            let result = try nodeGroup()
            let semantics = try parseSemanticProjection(commandName: "emSemanticProjection", referenceCommand: "emSymbolRef")
            guard index == input.count else { throw CodecError.malformed("trailing source") }
            return DecodedExchange(formula: result, semantics: semantics, normalizedVersion: 1)
        }
    }

    private mutating func parseSemanticProjection(commandName: String, referenceCommand: String) throws -> SemanticSnapshot? {
        guard index < input.count else { return nil }
        guard try command() == commandName else { throw CodecError.malformed("unexpected trailing command") }
        let basis = try rawGroup()
        let resultKind = try rawGroup()
        try openGroup()
        guard try command() == referenceCommand else { throw CodecError.malformed("expected semantic reference") }
        let symbolID = try rawGroup()
        try closeGroup()
        return SemanticSnapshot(sourceBasis: basis, resultKind: resultKind, symbolDeclarationID: symbolID)
    }

    private mutating func checkVersion() throws {
        guard version == 0 || version == 1 else { throw CodecError.unsupportedVersion(version) }
    }

    private mutating func expression(untilBrace: Bool, untilRight: Bool) throws -> Formula {
        var values: [Formula] = []
        while index < input.count {
            if untilBrace && input[index] == "}" { break }
            if untilRight && startsCommand("right") { break }
            if !untilBrace && !untilRight && (startsCommand("eSemanticProjection") || startsCommand("emSemanticProjection")) { break }
            if case .standard = dialect, (input[index] == "&" || startsDoubleBackslash || startsCommand("end")) { break }
            var value = try atom()
            if case .standard = dialect {
                var scriptHandled = true
                while scriptHandled {
                    scriptHandled = false
                    if index < input.count && input[index] == "_" {
                        index += 1
                        value = .subscripted(value, try scriptArgument())
                        scriptHandled = true
                    } else if index < input.count && input[index] == "^" {
                        index += 1
                        value = .superscripted(value, try scriptArgument())
                        scriptHandled = true
                    }
                }
            }
            values.append(value)
        }
        if values.isEmpty { return .sequence([]) }
        return values.count == 1 ? values[0] : .sequence(values)
    }

    private mutating func scriptArgument() throws -> Formula {
        if index < input.count && input[index] == "{" { return try nodeGroup() }
        return try atom()
    }

    private mutating func atom() throws -> Formula {
        guard index < input.count else { throw CodecError.malformed("unexpected end") }
        if input[index] == "\\" {
            let name = try command()
            switch dialect {
            case .standard: return try standardAtom(name)
            case .custom: return try customAtom(name)
            }
        }
        if input[index] == "{" { return try nodeGroup() }
        if input[index].isNumber || input[index] == "." {
            var text = ""
            while index < input.count && (input[index].isNumber || input[index] == ".") { text.append(input[index]); index += 1 }
            return .number(text)
        }
        let ch = input[index]
        index += 1
        if ch == "+" || ch == "-" || ch == "=" { return .operation(String(ch)) }
        return .symbol(String(ch))
    }

    private mutating func standardAtom(_ name: String) throws -> Formula {
        switch name {
        case "frac": return .fraction(try nodeGroup(), try nodeGroup())
        case "sqrt": return .root(try nodeGroup())
        case "left":
            let open = try delimiter()
            let inner = try expression(untilBrace: false, untilRight: true)
            guard try command() == "right" else { throw CodecError.malformed("missing right delimiter") }
            return .group(open, try delimiter(), inner)
        case "eMathicaVersion": throw CodecError.malformed("nested version marker")
        case "eSymbol": return .symbol(try rawGroup())
        case "eSlot": return .slot(try rawGroup())
        case "eEmpty" where version == 0: return .slot(try rawGroup())
        case "eIncomplete": return .incomplete(try rawGroup(), try nodeGroup())
        case "eOpaque":
            let namespace = try rawGroup()
            let extVersion = Int(try rawGroup()) ?? -1
            return .opaque(namespace: namespace, version: extVersion, payload: try unbase64(rawGroup()))
        case "begin": return try standardEnvironment(try rawGroup())
        default: throw CodecError.unsupportedNode("\\\(name)")
        }
    }

    private mutating func standardEnvironment(_ name: String) throws -> Formula {
        if name == "matrix" {
            var rows: [[MatrixCell]] = []
            var row: [MatrixCell] = []
            while true {
                guard try command() == "eCell" else { throw CodecError.malformed("matrix expects eCell") }
                let id = try rawGroup()
                row.append(MatrixCell(id: id, value: try nodeGroup()))
                if consumeChar("&") { continue }
                if consumeDoubleBackslash { rows.append(row); row = []; continue }
                guard try command() == "end", try rawGroup() == name else { throw CodecError.malformed("matrix terminator") }
                rows.append(row)
                return .matrix(rows)
            }
        }
        if name == "cases" {
            var rows: [CaseRow] = []
            while true {
                guard try command() == "eCase" else { throw CodecError.malformed("cases expects eCase") }
                let id = try rawGroup()
                let value = try nodeGroup()
                let condition = try nodeGroup()
                rows.append(CaseRow(id: id, value: value, condition: condition))
                if consumeDoubleBackslash { continue }
                guard try command() == "end", try rawGroup() == name else { throw CodecError.malformed("cases terminator") }
                return .cases(rows)
            }
        }
        throw CodecError.unsupportedNode("environment \(name)")
    }

    private mutating func customAtom(_ name: String) throws -> Formula {
        switch name {
        case "emSeq":
            var values: [Formula] = []
            try openGroup()
            while index < input.count && input[index] != "}" { values.append(try atom()) }
            try closeGroup()
            return .sequence(values)
        case "emSymbol": return .symbol(try rawGroup())
        case "emNumber": return .number(try rawGroup())
        case "emOp": return .operation(try rawGroup())
        case "emFrac": return .fraction(try nodeGroup(), try nodeGroup())
        case "emRoot": return .root(try nodeGroup())
        case "emSub": return .subscripted(try nodeGroup(), try nodeGroup())
        case "emSup": return .superscripted(try nodeGroup(), try nodeGroup())
        case "emGroup": return .group(try rawGroup(), try rawGroup(), try nodeGroup())
        case "emSlot": return .slot(try rawGroup())
        case "emHole" where version == 0: return .slot(try rawGroup())
        case "emIncomplete": return .incomplete(try rawGroup(), try nodeGroup())
        case "emMatrix": return try customMatrix()
        case "emCases": return try customCases()
        case "emOpaque":
            let namespace = try rawGroup()
            let extVersion = Int(try rawGroup()) ?? -1
            return .opaque(namespace: namespace, version: extVersion, payload: try unbase64(rawGroup()))
        default: throw CodecError.unsupportedNode("\\\(name)")
        }
    }

    private mutating func customMatrix() throws -> Formula {
        let rowCount = Int(try rawGroup()) ?? -1
        let columnCount = Int(try rawGroup()) ?? -1
        guard rowCount >= 0, columnCount >= 0 else { throw CodecError.malformed("matrix dimensions") }
        try openGroup()
        var rows = Array(repeating: [MatrixCell](), count: rowCount)
        for _ in 0..<(rowCount * columnCount) {
            guard try command() == "emCell" else { throw CodecError.malformed("expected cell") }
            let row = Int(try rawGroup()) ?? -1
            let column = Int(try rawGroup()) ?? -1
            let id = try rawGroup()
            guard rows.indices.contains(row), column == rows[row].count else { throw CodecError.malformed("cell coordinate/order") }
            rows[row].append(MatrixCell(id: id, value: try nodeGroup()))
        }
        try closeGroup()
        return .matrix(rows)
    }

    private mutating func customCases() throws -> Formula {
        let count = Int(try rawGroup()) ?? -1
        guard count >= 0 else { throw CodecError.malformed("case count") }
        try openGroup()
        var rows: [CaseRow] = []
        for _ in 0..<count {
            guard try command() == "emCase" else { throw CodecError.malformed("expected case") }
            rows.append(CaseRow(id: try rawGroup(), value: try nodeGroup(), condition: try nodeGroup()))
        }
        try closeGroup()
        return .cases(rows)
    }

    private mutating func nodeGroup() throws -> Formula {
        try openGroup()
        let value: Formula
        switch dialect {
        case .standard: value = try expression(untilBrace: true, untilRight: false)
        case .custom: value = try atom()
        }
        try closeGroup()
        return value
    }

    private mutating func rawGroup() throws -> String {
        try openGroup()
        var text = ""
        while index < input.count && input[index] != "}" {
            if input[index] == "\\" {
                index += 1
                guard index < input.count else { throw CodecError.malformed("dangling text escape") }
                text.append(input[index])
                index += 1
            } else { text.append(input[index]); index += 1 }
        }
        try closeGroup()
        return text
    }

    private mutating func command() throws -> String {
        guard index < input.count && input[index] == "\\" else { throw CodecError.malformed("expected command at \(index)") }
        index += 1
        if index < input.count && input[index].isLetter {
            var name = ""
            while index < input.count && input[index].isLetter { name.append(input[index]); index += 1 }
            return name
        }
        guard index < input.count else { throw CodecError.malformed("truncated command") }
        let result = String(input[index]); index += 1
        return result
    }

    private mutating func delimiter() throws -> String {
        guard index < input.count else { throw CodecError.malformed("missing delimiter") }
        let result = String(input[index]); index += 1
        return result
    }

    private mutating func openGroup() throws {
        guard index < input.count && input[index] == "{" else { throw CodecError.malformed("expected {") }
        index += 1
    }

    private mutating func closeGroup() throws {
        guard index < input.count && input[index] == "}" else { throw CodecError.malformed("expected }") }
        index += 1
    }

    private mutating func consumeChar(_ value: Character) -> Bool {
        guard index < input.count && input[index] == value else { return false }
        index += 1
        return true
    }

    private var consumeDoubleBackslash: Bool {
        mutating get {
            guard index + 1 < input.count && input[index] == "\\" && input[index + 1] == "\\" else { return false }
            index += 2
            return true
        }
    }

    private var startsDoubleBackslash: Bool {
        index + 1 < input.count && input[index] == "\\" && input[index + 1] == "\\"
    }

    private func startsCommand(_ name: String) -> Bool {
        guard index < input.count && input[index] == "\\" else { return false }
        let start = index + 1
        let found = String(input[start...].prefix { $0.isLetter })
        return found == name
    }
}

func expect(_ condition: Bool, _ message: String) throws {
    guard condition else { throw CodecError.malformed("assertion failed: \(message)") }
}

func timedMilliseconds(_ operation: () throws -> Void) rethrows -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    try operation()
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
}

func median(_ values: [Double]) -> Double {
    values.sorted()[values.count / 2]
}

func run() throws {
    let core: Formula = .sequence([
        .fraction(.number("1.00"), .symbol("x")),
        .root(.slot("radicand")),
        .subscripted(.symbol("x"), .symbol("i")),
        .superscripted(.symbol("y"), .number("2")),
        .group("(", ")", .sequence([.symbol("x"), .operation("+"), .number("001.20")]))
    ])
    let fixtures: [(String, Formula)] = [
        ("core", core),
        ("incomplete", .incomplete("empty-denominator", .fraction(.number("1"), .slot("denominator")))),
        ("matrix", .matrix([
            [MatrixCell(id: "m00", value: .number("001.20")), MatrixCell(id: "m01", value: .slot("cell-1-2"))],
            [MatrixCell(id: "m10", value: .symbol("x")), MatrixCell(id: "m11", value: .number("2"))]
        ])),
        ("cases", .cases([
            CaseRow(id: "case-A", value: .root(.slot("radicand")), condition: .symbol("x")),
            CaseRow(id: "case-B", value: .number("0"), condition: .incomplete("condition", .slot("condition")))
        ])),
        ("extension", .sequence([.symbol("x"), .opaque(namespace: "vendor.example", version: 4, payload: "{\"future\":true,\"raw\":\"\\\\alpha\"}")]))
    ]
    let coreSemantics = SemanticSnapshot(sourceBasis: "FormulaBasis:core-v1", resultKind: "Expr",
                                         symbolDeclarationID: "scope-A/symbol-x-17")

    var standardSizes: [(String, Int)] = []
    var customSizes: [(String, Int)] = []
    var taggedSizes: [(String, Int)] = []
    for (name, fixture) in fixtures {
        let semantics = name == "core" ? coreSemantics : nil
        let standard = try standardLatex(fixture, semantics: semantics)
        var standardParser = TextParser(standard, dialect: .standard)
        let standardDecoded = try standardParser.parse()
        try expect(standardDecoded == DecodedExchange(formula: fixture, semantics: semantics, normalizedVersion: 1), "standard+extensions roundtrip \(name)")
        standardSizes.append((name, standard.utf8.count))

        let custom = try customLatex(fixture, semantics: semantics)
        var customParser = TextParser(custom, dialect: .custom)
        let customDecoded = try customParser.parse()
        try expect(customDecoded == DecodedExchange(formula: fixture, semantics: semantics, normalizedVersion: 1), "custom semantic latex-like roundtrip \(name)")
        customSizes.append((name, custom.utf8.count))

        let data = try encodeTagged(fixture, semantics: semantics)
        let decoded = try decodeTagged(data)
        try expect(decoded == DecodedExchange(formula: fixture, semantics: semantics, normalizedVersion: 1), "tagged structure roundtrip \(name)")
        taggedSizes.append((name, data.count))
    }

    // Deliberately small, explicit v0 -> v1 migrations for one slot in each codec.
    let legacyStandard = "\\eMathicaVersion{0}\\eEmpty{denominator}"
    var legacyStandardParser = TextParser(legacyStandard, dialect: .standard)
    try expect(try legacyStandardParser.parse() == DecodedExchange(formula: .slot("denominator"), semantics: nil, normalizedVersion: 1), "standard extension v0 slot migration")
    let legacyCustom = "\\emFormula{0}{\\emHole{denominator}}"
    var legacyCustomParser = TextParser(legacyCustom, dialect: .custom)
    try expect(try legacyCustomParser.parse() == DecodedExchange(formula: .slot("denominator"), semantics: nil, normalizedVersion: 1), "custom syntax v0 slot migration")
    let legacyJSON = try encodeTagged(.slot("denominator"), version: 0)
    try expect(try decodeTagged(legacyJSON) == DecodedExchange(formula: .slot("denominator"), semantics: nil, normalizedVersion: 1), "tagged v0 slot migration")

    do {
        var parser = TextParser("\\eMathicaVersion{99}x", dialect: .standard)
        _ = try parser.parse()
        throw CodecError.malformed("future standard profile accepted")
    } catch CodecError.unsupportedVersion { }
    do {
        var parser = TextParser("\\emFormula{99}{\\emSymbol{x}}", dialect: .custom)
        _ = try parser.parse()
        throw CodecError.malformed("future custom profile accepted")
    } catch CodecError.unsupportedVersion { }
    do {
        let bad = try JSONEncoder().encode(TaggedEnvelope(format: "emathica-formula", version: 99, root: tagged(.symbol("x"))))
        _ = try decodeTagged(bad)
        throw CodecError.malformed("future tagged version accepted")
    } catch CodecError.unsupportedVersion { }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let standardText = try standardLatex(core, semantics: coreSemantics)
    let customText = try customLatex(core, semantics: coreSemantics)
    let taggedData = try encodeTagged(core, semantics: coreSemantics)
    var customEncodedBytes = 0
    var customDecodedNodes = 0
    var taggedEncodedBytes = 0
    var taggedDecodedNodes = 0
    var standardEncodedBytes = 0
    var standardDecodedNodes = 0

    func sample(_ operation: () throws -> Void) rethrows -> Double { try timedMilliseconds(operation) }
    let repetitions = 100
    let trials = 5
    var standardEncodeTimes: [Double] = [], standardDecodeTimes: [Double] = []
    var customEncodeTimes: [Double] = [], customDecodeTimes: [Double] = []
    var taggedEncodeTimes: [Double] = [], taggedDecodeTimes: [Double] = []
    for _ in 0..<trials {
        standardEncodeTimes.append(try sample { for _ in 0..<repetitions { standardEncodedBytes += try standardLatex(core, semantics: coreSemantics).utf8.count } })
        standardDecodeTimes.append(try sample { for _ in 0..<repetitions { var p = TextParser(standardText, dialect: .standard); standardDecodedNodes += countNodes(try p.parse().formula) } })
        customEncodeTimes.append(try sample { for _ in 0..<repetitions { customEncodedBytes += try customLatex(core, semantics: coreSemantics).utf8.count } })
        customDecodeTimes.append(try sample { for _ in 0..<repetitions { var p = TextParser(customText, dialect: .custom); customDecodedNodes += countNodes(try p.parse().formula) } })
        taggedEncodeTimes.append(try sample { for _ in 0..<repetitions { taggedEncodedBytes += try encodeTagged(core, semantics: coreSemantics).count } })
        taggedDecodeTimes.append(try sample { for _ in 0..<repetitions { taggedDecodedNodes += countNodes(try decodeTagged(taggedData).formula) } })
    }

    print("PASS: 5 shared fixtures round-trip through all 3 experimental codecs; v0 slot migrations pass; v99 is rejected by each codec.")
    print("Core standard LaTeX + extensions: \(standardText)")
    print("Core custom eMathica LaTeX-like: \(customText)")
    print("Core tagged JSON bytes: \(taggedData.count)")
    print("UTF-8 / JSON byte sizes per fixture:")
    for index in fixtures.indices {
        print("  \(fixtures[index].0): standard+ext=\(standardSizes[index].1), custom=\(customSizes[index].1), tagged=\(taggedSizes[index].1)")
    }
    print("combined fixture bytes: standard+ext=\(standardSizes.reduce(0) { $0 + $1.1 }), custom=\(customSizes.reduce(0) { $0 + $1.1 }), tagged=\(taggedSizes.reduce(0) { $0 + $1.1 })")
    print("encode/decode median of \(trials) x \(repetitions) operations (ms per 100; not a product benchmark):")
    print("  standard+ext encode=\(median(standardEncodeTimes)), decode=\(median(standardDecodeTimes))")
    print("  custom latex-like encode=\(median(customEncodeTimes)), decode=\(median(customDecodeTimes))")
    print("  tagged JSON encode=\(median(taggedEncodeTimes)), decode=\(median(taggedDecodeTimes))")
    print("  anti-elision counters: \(standardEncodedBytes)/\(standardDecodedNodes), \(customEncodedBytes)/\(customDecodedNodes), \(taggedEncodedBytes)/\(taggedDecodedNodes)")
}

do { try run() }
catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
