import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public enum MathMLImportError: Error, Equatable, Sendable {
    case malformed
    case unsupported(String)
    case limitExceeded
}

public extension Formula {
    /// Imports a bounded Presentation MathML subset, not a general XML or content interpreter.
    init(presentationMathML source: String) throws {
        guard source.utf8.count <= 65_536 else { throw MathMLImportError.limitExceeded }
        // No DTD, entity declarations, CDATA, or comments. Process only plain UTF-8 math XML.
        guard !source.contains("<!") else { throw MathMLImportError.unsupported("XML declarations") }
        let reader = MathMLReader()
        let parser = XMLParser(data: Data(source.utf8))
        parser.shouldProcessNamespaces = true
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        let parsed = parser.parse()
        if let failure = reader.failure { throw failure }
        guard parsed, let root = reader.root, root.name == "math" else { throw MathMLImportError.malformed }
        let content = try MathMLReader.convert(root)
        guard !content.isEmpty else { throw MathMLImportError.malformed }
        try self.init(content: content)
    }
}

private final class MathMLReader: NSObject, XMLParserDelegate {
    struct Element {
        var name: String
        var text = ""
        var children: [Element] = []
    }

    var root: Element?
    var failure: MathMLImportError?
    private var stack: [Element] = []
    private var elementCount = 0

    private func reject(_ reason: MathMLImportError, on parser: XMLParser) {
        failure = reason
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes attributeDict: [String: String] = [:]) {
        guard namespaceURI == "http://www.w3.org/1998/Math/MathML" else {
            reject(.unsupported("namespace"), on: parser); return
        }
        guard stack.count < 24, elementCount < 2_048 else {
            reject(.limitExceeded, on: parser); return
        }
        let allowed: Set<String>
        switch elementName {
        case "math": allowed = ["display"]
        case "mstyle": allowed = ["displaystyle", "scriptlevel"]
        case "annotation": allowed = ["encoding"]
        case "mrow", "mi", "mn", "mo", "mfrac", "msqrt", "msub", "msup", "msubsup", "semantics":
            allowed = []
        default: reject(.unsupported(elementName), on: parser); return
        }
        guard Set(attributeDict.keys).isSubset(of: allowed) else {
            reject(.unsupported("attributes on " + elementName), on: parser); return
        }
        guard (!stack.isEmpty || (root == nil && elementName == "math")),
              (stack.isEmpty || elementName != "math") else {
            reject(.malformed, on: parser); return
        }
        elementCount += 1
        stack.append(.init(name: elementName))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if !stack.isEmpty { stack[stack.count - 1].text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        guard let element = stack.popLast(), element.name == elementName else { reject(.malformed, on: parser); return }
        if stack.isEmpty { root = element }
        else { stack[stack.count - 1].children.append(element) }
    }

    func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
        reject(.unsupported(target), on: parser)
    }

    static func convert(_ element: Element) throws -> [FormulaNode] {
        let text = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element.name {
        case "mi", "mo", "mn":
            guard element.children.isEmpty, !text.isEmpty,
                  !text.contains(where: { $0.isWhitespace }) else { throw MathMLImportError.malformed }
            switch element.name {
            case "mi": return text == "π" ? [.pi] : [.symbol(text)]
            case "mn":
                let parts = text.split(separator: ".", omittingEmptySubsequences: false)
                guard parts.count <= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } })
                else { throw MathMLImportError.unsupported("number") }
                return [.number(text)]
            default: return [operators[text].map(FormulaNode.typedOperation) ?? .operation(text)]
            }
        default: break
        }
        guard text.isEmpty else { throw MathMLImportError.malformed }
        if element.name == "semantics" {
            guard let first = element.children.first, first.name != "annotation",
                  element.children.dropFirst().allSatisfy({ $0.name == "annotation" && $0.children.isEmpty })
            else { throw MathMLImportError.malformed }
            return try convert(first)
        }
        let children = try element.children.map(convert)
        if element.name == "math" || element.name == "mstyle" || element.name == "mrow" {
            return children.flatMap { $0 }
        }
        guard children.allSatisfy({ !$0.isEmpty }) else { throw MathMLImportError.malformed }
        switch (element.name, children.count) {
        case ("mfrac", 2): return [.fraction(numerator: children[0], denominator: children[1])]
        case ("msqrt", 1...): return [.squareRoot(radicand: children.flatMap { $0 })]
        case ("msub", 2): return [.scripts(base: children[0], subscriptScript: children[1], superscriptScript: nil)]
        case ("msup", 2): return [.scripts(base: children[0], subscriptScript: nil, superscriptScript: children[1])]
        case ("msubsup", 3): return [.scripts(base: children[0], subscriptScript: children[1], superscriptScript: children[2])]
        default: throw MathMLImportError.malformed
        }
    }

    private static let operators: [String: FormulaOperator] = [
        "+": .add, "-": .subtract, "−": .subtract, "×": .multiply, "·": .dot, "/": .divide,
        "=": .equal, "≠": .notEqual, "<": .lessThan, ">": .greaterThan, "≤": .lessThanOrEqual, "≥": .greaterThanOrEqual
    ]
}
